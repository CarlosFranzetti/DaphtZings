import SwiftUI
import AppKit
import DaphtZingsCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Needed when launched as a bare SwiftUI executable (swift run) so the window gets focus.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct DaphtZingsApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup("DaphtZings", id: "main") {
            RootView()
                .environmentObject(model)
                .frame(minWidth: 1100, minHeight: 700)
                .preferredColorScheme(.dark)
                .onOpenURL { model.handle(url: $0) }
                .onAppear { if ArcadeSnapshot.isActive || CommandLine.arguments.contains("--arcade-watch") { model.viewMode = .arcade } }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1320, height: 840)
        .handlesExternalEvents(matching: ["*"])
        .commands { AppCommands(model: model) }

        Settings {
            SettingsView()
                .environmentObject(model)
                .preferredColorScheme(.dark)
        }
    }
}

struct AppCommands: Commands {
    @ObservedObject var model: AppModel

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Import…") { model.presentImportPanel() }
                .keyboardShortcut("o", modifiers: .command)
            Button("Add Your Own Files…") { model.openImportWizard(for: nil) }
                .keyboardShortcut("i", modifiers: [.command, .shift])
            Button("Check My Library…") { model.openLibraryCheck() }
        }

        CommandMenu("Library") {
            Button("Rescan") { model.rescan() }
                .keyboardShortcut("r", modifiers: .command)
            Button("Sync Fan Games") { Task { await model.syncScripts() } }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .disabled(model.isSyncing)
            Button("Download Artwork") { Task { await model.downloadArtwork() } }
                .keyboardShortcut("a", modifiers: [.command, .shift])
                .disabled(model.isScrapingArt)
            Divider()
            Button("Reveal Library in Finder") {
                NSWorkspace.shared.open(model.paths.root)
            }
        }

        CommandGroup(after: .toolbar) {
            Divider()
            Button("List View") { withAnimation(Theme.spring) { model.viewMode = .list } }
                .keyboardShortcut("1", modifiers: .command)
            Button("Arcade View") { withAnimation(Theme.spring) { model.viewMode = .arcade } }
                .keyboardShortcut("2", modifiers: .command)
            Button("Flip View") { withAnimation(Theme.spring) { model.viewMode = .flip } }
                .keyboardShortcut("3", modifiers: .command)
            Divider()
            Button(model.sidebarVisible ? "Hide Sidebar" : "Show Sidebar") {
                withAnimation(Theme.slide) { model.sidebarVisible.toggle() }
            }
            .keyboardShortcut("s", modifiers: [.command, .control])
            Button("Big Box Mode") { BigBoxWindowController.shared.open(model: model) }
                .keyboardShortcut("f", modifiers: [.command, .shift])
            Divider()
            Button("Find") { model.focusSearchToken += 1 }
                .keyboardShortcut("f", modifiers: .command)
        }
    }
}
