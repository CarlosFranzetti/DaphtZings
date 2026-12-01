import Foundation

/// Builds the tiny HTML page that hosts YouTube's official embedded player, plus helpers for
/// interpreting the IFrame API's error codes.
///
/// The page is loaded with `loadHTMLString(_:baseURL:)` using `YouTubeEmbed.baseURL`, so YouTube
/// sees a real https origin and referrer (this avoids "Error 153 / video player configuration error").
public enum YouTubeEmbed {
    /// Origin passed to the player (`origin=`) and used as the page's base URL.
    public static let origin = "https://daphtzings.vercel.app"
    public static var baseURL: URL { URL(string: origin + "/")! }

    /// `https://www.youtube-nocookie.com/embed/<id>?...` or nil when the ID is invalid.
    public static func iframeSource(videoID: String, startSeconds: Int? = nil, autoplay: Bool = true,
                                    showsControls: Bool = true) -> String? {
        guard YouTubeLink.isValidID(videoID) else { return nil }
        var items = [
            "playsinline=1",
            "rel=0",
            "modestbranding=1",
            "enablejsapi=1",
            "origin=" + origin
        ]
        if autoplay { items.append("autoplay=1") }
        if !showsControls { items.append("controls=0") }
        if let startSeconds, startSeconds > 0 { items.append("start=\(startSeconds)") }
        return "https://www.youtube-nocookie.com/embed/\(videoID)?" + items.joined(separator: "&")
    }

    /// The host page for the player, or nil when the ID is invalid.
    /// The page posts `{type: "ready" | "state" | "error" | "title" | "apiError", ...}` to the
    /// `dz` script message handler, and exposes `dzToggle()` / `dzFullscreen()`.
    public static func playerHTML(videoID: String, startSeconds: Int? = nil, autoplay: Bool = true,
                                  showsControls: Bool = true) -> String? {
        guard let src = iframeSource(videoID: videoID, startSeconds: startSeconds, autoplay: autoplay,
                                     showsControls: showsControls) else { return nil }
        let escapedSrc = src.replacingOccurrences(of: "&", with: "&amp;")
        return #"""
        <!doctype html>
        <html><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <meta name="referrer" content="strict-origin-when-cross-origin">
        <style>
        html,body{margin:0;padding:0;width:100%;height:100%;background:#000;overflow:hidden}
        iframe{position:absolute;top:0;left:0;width:100%;height:100%;border:0}
        </style></head>
        <body>
        <iframe id="yt" src="\#(escapedSrc)" title="YouTube video player" frameborder="0"
          allow="accelerometer; autoplay; clipboard-write; encrypted-media; gyroscope; picture-in-picture; web-share; fullscreen"
          referrerpolicy="strict-origin-when-cross-origin" allowfullscreen></iframe>
        <script>
        (function () {
          function post(m) { try { window.webkit.messageHandlers.dz.postMessage(m); } catch (e) {} }
          var player = null;
          function sendTitle() {
            try {
              var d = player && player.getVideoData && player.getVideoData();
              if (d && d.title) post({type: 'title', title: d.title});
            } catch (e) {}
          }
          window.onYouTubeIframeAPIReady = function () {
            try {
              player = new YT.Player('yt', {events: {
                onReady: function () { post({type: 'ready'}); sendTitle(); },
                onStateChange: function (e) { post({type: 'state', state: e.data}); sendTitle(); },
                onError: function (e) { post({type: 'error', code: e.data}); }
              }});
            } catch (err) { post({type: 'apiError', message: String(err)}); }
          };
          window.dzToggle = function () {
            if (!player || !player.getPlayerState) return;
            if (player.getPlayerState() === 1) { player.pauseVideo(); } else { player.playVideo(); }
          };
          window.dzFullscreen = function () {
            var cur = document.fullscreenElement || document.webkitFullscreenElement;
            if (cur) {
              var ex = document.exitFullscreen || document.webkitExitFullscreen;
              if (ex) { ex.call(document); }
              return;
            }
            var f = document.getElementById('yt');
            var r = f.requestFullscreen || f.webkitRequestFullscreen;
            if (r) { r.call(f); }
          };
          var s = document.createElement('script');
          s.src = 'https://www.youtube.com/iframe_api';
          s.onerror = function () { post({type: 'apiError', message: 'iframe_api failed to load'}); };
          document.head.appendChild(s);
        })();
        </script>
        </body></html>
        """#
    }

    // MARK: Errors

    /// IFrame API codes meaning "this video can't be played in an embed": 101/150 (owner disabled
    /// embedding) and 153 (embedder/referrer configuration problem).
    public static func isEmbeddingBlocked(errorCode: Int) -> Bool {
        return errorCode == 101 || errorCode == 150 || errorCode == 153
    }

    public static func errorMessage(code: Int) -> String {
        switch code {
        case 101, 150: return "The video’s owner doesn’t allow it to be played in other apps."
        case 153: return "YouTube couldn’t verify the player configuration for this video."
        case 100: return "This video was removed or is private."
        case 2: return "That video link isn’t valid."
        case 5: return "YouTube’s player hit an error loading this video."
        default: return "This video can’t be played here."
        }
    }
}
