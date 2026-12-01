import SwiftUI
import AppKit
import DaphtZingsCore

/// Borderless windows can't become key by default; Big Box needs keyboard and controller focus.
private final class BigBoxWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// Opens `BigBoxView` (Sources/DaphtZings/BigBox/BigBoxView.swift) in a borderless, fullscreen window.
@MainActor
final class BigBoxWindowController {
    static let shared = BigBoxWindowController()

    private var window: NSWindow?
    private var previousPresentationOptions: NSApplication.PresentationOptions = []

    var isOpen: Bool { window != nil }

    func open(model: AppModel) {
        if let window {
            window.makeKeyAndOrderFront(nil)
            return
        }
        let screen = NSApp.keyWindow?.screen ?? NSScreen.main ?? NSScreen.screens.first
        guard let screen else { return }

        let window = BigBoxWindow(contentRect: screen.frame, styleMask: [.borderless],
                                  backing: .buffered, defer: false)
        window.setFrame(screen.frame, display: false)
        window.isReleasedWhenClosed = false
        window.backgroundColor = .black
        window.isOpaque = true
        window.hasShadow = false
        window.level = .normal
        window.collectionBehavior = [.fullScreenAuxiliary]

        let root = BigBoxView(model: model, onExit: {
            Task { @MainActor in BigBoxWindowController.shared.close() }
        })
        .environmentObject(model)
        .preferredColorScheme(.dark)

        window.contentView = NSHostingView(rootView: root)

        previousPresentationOptions = NSApp.presentationOptions
        NSApp.presentationOptions = [.hideDock, .hideMenuBar]

        self.window = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func close() {
        guard let window else { return }
        self.window = nil
        NSApp.presentationOptions = previousPresentationOptions
        window.orderOut(nil)
        window.contentView = nil
        // Hand focus back to the main window.
        NSApp.activate(ignoringOtherApps: true)
        NSApp.windows.first(where: { $0.canBecomeMain && $0 !== window })?.makeKeyAndOrderFront(nil)
    }
}
