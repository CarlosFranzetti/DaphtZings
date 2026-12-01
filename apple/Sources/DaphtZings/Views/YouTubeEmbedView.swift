import SwiftUI
import AppKit
import WebKit
import DaphtZingsCore

/// Events reported by the embedded YouTube player page.
enum WatchPlayerEvent: Equatable {
    case ready
    case state(Int)          // YT.PlayerState: -1 unstarted, 0 ended, 1 playing, 2 paused, 3 buffering, 5 cued
    case error(Int)          // IFrame API error code (2, 5, 100, 101, 150, 153)
    case title(String)
    case apiError(String)
    case loadFailed(String)
}

/// Lets SwiftUI code drive the player (play/pause, fullscreen) without owning the web view.
@MainActor
final class WatchPlayerController {
    fileprivate weak var webView: WKWebView?

    nonisolated init() {}

    func togglePlayPause() {
        webView?.evaluateJavaScript("window.dzToggle && window.dzToggle();", completionHandler: nil)
    }

    /// Toggles HTML element fullscreen on the player iframe (a native call counts as a user gesture).
    func toggleFullscreen() {
        webView?.evaluateJavaScript("window.dzFullscreen && window.dzFullscreen();", completionHandler: nil)
    }
}

/// YouTube's official embedded player (youtube-nocookie.com) inside a WKWebView.
///
/// The page is loaded with a real https base URL so YouTube receives a valid referrer/origin
/// (avoids "Error 153"). Nothing is downloaded, extracted or proxied.
struct YouTubeEmbedView: NSViewRepresentable {
    var videoID: String
    var startSeconds: Int?
    var autoplay: Bool
    var showsControls: Bool
    var onError: (Int) -> Void

    fileprivate var playerController: WatchPlayerController?
    fileprivate var eventHandler: (@MainActor (WatchPlayerEvent) -> Void)?
    fileprivate var reloadToken = 0

    init(videoID: String, startSeconds: Int? = nil, autoplay: Bool = true, showsControls: Bool = true,
         onError: @escaping (Int) -> Void = { _ in }) {
        self.videoID = videoID
        self.startSeconds = startSeconds
        self.autoplay = autoplay
        self.showsControls = showsControls
        self.onError = onError
    }

    func attach(_ controller: WatchPlayerController) -> YouTubeEmbedView {
        var copy = self
        copy.playerController = controller
        return copy
    }

    func onPlayerEvent(_ handler: @escaping @MainActor (WatchPlayerEvent) -> Void) -> YouTubeEmbedView {
        var copy = self
        copy.eventHandler = handler
        return copy
    }

    /// Changing the token forces the page to reload even when the video is the same (retry).
    func reloading(_ token: Int) -> YouTubeEmbedView {
        var copy = self
        copy.reloadToken = token
        return copy
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.mediaTypesRequiringUserActionForPlayback = []
        config.preferences.isElementFullscreenEnabled = true
        // Nothing is persisted: no cookies, cache or local storage survive the session.
        config.websiteDataStore = .nonPersistent()
        config.userContentController.add(ScriptHandler(context.coordinator), name: "dz")

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.underPageBackgroundColor = .black
        webView.setAccessibilityLabel("YouTube video player")
        playerController?.webView = webView
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        let coordinator = context.coordinator
        playerController?.webView = webView
        let onError = self.onError
        let handler = self.eventHandler
        coordinator.onEvent = { event in
            if case .error(let code) = event { onError(code) }
            handler?(event)
        }

        let key = "\(videoID)|\(startSeconds ?? 0)|\(autoplay)|\(showsControls)|\(reloadToken)"
        guard coordinator.loadedKey != key else { return }
        coordinator.loadedKey = key
        if let html = YouTubeEmbed.playerHTML(videoID: videoID, startSeconds: startSeconds,
                                              autoplay: autoplay, showsControls: showsControls) {
            webView.loadHTMLString(html, baseURL: YouTubeEmbed.baseURL)
        } else {
            coordinator.onEvent(.error(2))
        }
    }

    static func dismantleNSView(_ webView: WKWebView, coordinator: Coordinator) {
        // Stop playback/audio as soon as the view leaves the hierarchy.
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "dz")
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.loadHTMLString("", baseURL: nil)
        coordinator.onEvent = { _ in }
    }

    // MARK: Coordinator

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        var onEvent: (WatchPlayerEvent) -> Void = { _ in }
        var loadedKey: String?

        func handle(_ message: WKScriptMessage) {
            guard let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
            switch type {
            case "ready":
                onEvent(.ready)
            case "state":
                if let state = body["state"] as? Int { onEvent(.state(state)) }
            case "error":
                if let code = body["code"] as? Int { onEvent(.error(code)) }
            case "title":
                if let title = body["title"] as? String, !title.isEmpty { onEvent(.title(title)) }
            case "apiError":
                onEvent(.apiError(body["message"] as? String ?? ""))
            default:
                break
            }
        }

        private func openExternally(_ url: URL?) {
            guard let url, let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return }
            NSWorkspace.shared.open(url)
        }

        // Links clicked on the page (e.g. the YouTube logo) open in the user's browser, not in the player.
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
            if navigationAction.targetFrame?.isMainFrame == false { return .allow }
            if navigationAction.navigationType == .linkActivated || navigationAction.targetFrame == nil {
                openExternally(navigationAction.request.url)
                return .cancel
            }
            return .allow
        }

        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            openExternally(navigationAction.request.url)
            return nil
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            onEvent(.loadFailed(error.localizedDescription))
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            onEvent(.loadFailed(error.localizedDescription))
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            onEvent(.loadFailed("The player process ended unexpectedly."))
        }
    }

    /// Avoids a retain cycle between the user content controller and the coordinator.
    @MainActor
    private final class ScriptHandler: NSObject, WKScriptMessageHandler {
        weak var target: Coordinator?
        init(_ target: Coordinator) { self.target = target }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            target?.handle(message)
        }
    }
}
