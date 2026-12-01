import SwiftUI
import AppKit
import UniformTypeIdentifiers
import DaphtZingsCore

private final class DroppedURLCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [URL] = []
    func add(_ url: URL) { lock.lock(); storage.append(url); lock.unlock() }
    var urls: [URL] { lock.lock(); defer { lock.unlock() }; return storage }
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @FocusState private var searchFocused: Bool
    @State private var isDropTargeted = false
    @State private var windowWidth: CGFloat = 1320

    var body: some View {
        ZStack {
            DaphtBackground()

            HStack(spacing: 0) {
                if model.sidebarVisible {
                    SidebarView()
                        .transition(.move(edge: .leading).combined(with: .opacity))
                }
                VStack(spacing: 0) {
                    TopBar(searchFocused: $searchFocused)
                    content
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }

            detailOverlay

            if isDropTargeted { dropOverlay }

            VStack {
                Spacer()
                if let id = model.runningGameID, let game = model.game(id: id) {
                    NowPlayingPill(title: game.title) { model.stopPlaying() }
                        .padding(.bottom, 18)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .allowsHitTesting(model.runningGameID != nil)
            .animation(Theme.spring, value: model.runningGameID)

            if let game = model.launchingGame {
                LaunchOverlayView(game: game)
                    .id(game.id)
                    .transition(.opacity)
                    .zIndex(30)
            }
        }
        .animation(Theme.slide, value: model.sidebarVisible)
        .animation(.easeInOut(duration: 0.35), value: model.launchingGame?.id)
        .background {
            GeometryReader { geo in
                Color.clear
                    .onAppear { windowWidth = geo.size.width }
                    .onChange(of: geo.size.width) { _, width in windowWidth = width }
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted, perform: handleDrop)
        .onChange(of: model.focusSearchToken) { _, _ in searchFocused = true }
        .sheet(item: $model.importReportItem) { item in
            ImportReportView(report: item.report)
                .environmentObject(model)
        }
        .sheet(item: $model.importWizardRequest) { request in
            ImportWizardView(model: model, request: request)
        }
        .sheet(isPresented: $model.showHypseusMissing) {
            HypseusMissingView().environmentObject(model)
        }
        .sheet(item: $model.playFailure) { failure in
            PlayFailureView(failure: failure)
        }
        .alert("DaphtZings", isPresented: Binding(
            get: { model.lastError != nil },
            set: { if !$0 { model.lastError = nil } }
        )) {
            Button("OK", role: .cancel) { model.lastError = nil }
        } message: {
            Text(model.lastError ?? "")
        }
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        switch model.viewMode {
        case .arcade:
            ArcadeView(model: model)
                .transition(.opacity)
        case .flip:
            FlipView()
                .transition(.opacity)
        case .list:
            ListView()
                .transition(.opacity)
        }
    }

    // MARK: Detail panel

    @ViewBuilder
    private var detailOverlay: some View {
        if let id = model.detailGameID, let game = model.game(id: id) {
            ZStack(alignment: .trailing) {
                Color.black.opacity(0.35)
                    .ignoresSafeArea()
                    .onTapGesture { model.closeDetail() }
                    .accessibilityHidden(true)
                    .transition(.opacity)

                GameDetailView(game: game)
                    .frame(width: min(max(windowWidth * 0.64, 620), 1000))
                    .frame(maxHeight: .infinity)
                    .background(.ultraThinMaterial)
                    .background(Color.black.opacity(0.45))
                    .overlay(alignment: .leading) {
                        Rectangle().fill(game.category.themeColor.opacity(0.5)).frame(width: 1)
                    }
                    .shadow(color: .black.opacity(0.5), radius: 30, x: -10)
                    .transition(.move(edge: .trailing))
            }
            .zIndex(10)
        }
    }

    private var dropOverlay: some View {
        ZStack {
            Color.black.opacity(0.45)
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(style: StrokeStyle(lineWidth: 3, dash: [14, 10]))
                .foregroundStyle(Color.cyan)
                .padding(40)
                .neonGlow(.cyan, radius: 16)
            VStack(spacing: 10) {
                Image(systemName: "opticaldisc.fill").font(.system(size: 54))
                Text("Drop discs, ROMs and scripts to import")
                    .font(Theme.display(24))
                Text("Zips, .daphne folders, .m2v/.ogg media, frame files, .singe scripts, or whole folders")
                    .font(Theme.label(13, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
            }
            .foregroundStyle(.white)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .transition(.opacity)
        .zIndex(20)
    }

    // MARK: Drop

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        let collector = DroppedURLCollector()
        let group = DispatchGroup()
        var accepted = false
        for provider in providers where provider.canLoadObject(ofClass: URL.self) {
            accepted = true
            group.enter()
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                if let url, url.isFileURL { collector.add(url) }
                group.leave()
            }
        }
        let model = self.model
        group.notify(queue: .main) {
            let urls = collector.urls
            Task { @MainActor in model.importDropped(urls) }
        }
        return accepted
    }
}

// MARK: - Top bar

private struct TopBar: View {
    @EnvironmentObject private var model: AppModel
    var searchFocused: FocusState<Bool>.Binding

    var body: some View {
        HStack(spacing: 14) {
            if !model.sidebarVisible {
                IconButton(systemImage: "sidebar.left", label: "Show sidebar (⌃⌘S)") {
                    withAnimation(Theme.slide) { model.sidebarVisible = true }
                }
            }

            Text("DaphtZings")
                .font(Theme.display(22))
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(
                    LinearGradient(colors: [.white, Color(red: 0.55, green: 0.90, blue: 1.0)],
                                   startPoint: .leading, endPoint: .trailing)
                )
                .neonGlow(.cyan.opacity(0.6), radius: 10)
                .accessibilityAddTraits(.isHeader)

            Picker("View", selection: Binding(
                get: { model.viewMode },
                set: { newValue in withAnimation(Theme.spring) { model.viewMode = newValue } }
            )) {
                ForEach(ViewMode.allCases) { mode in
                    Label(mode.title, systemImage: mode.systemImage).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 250)
            .accessibilityLabel("View mode")

            searchField

            categoryMenu
            statusMenu

            Spacer(minLength: 8)

            Text(countSummary)
                .font(Theme.label(12, weight: .medium))
                .foregroundStyle(Theme.textTertiary)
                .monospacedDigit()

            IconButton(systemImage: "plus.square.on.square", label: "Add your own files\u{2026} (\u{21E7}\u{2318}I)") {
                model.openImportWizard(for: nil)
            }

            syncButton
        }
        .padding(.leading, model.sidebarVisible ? 18 : 82) // the traffic lights sit over the sidebar when it is shown
        .padding(.trailing, 18)
        .padding(.vertical, 12)
        .background { Rectangle().fill(.ultraThinMaterial).opacity(0.55) }
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
    }

    private var countSummary: String {
        let shown = model.filteredGames.count
        let total = model.games.count
        return shown == total ? "\(total) games" : "\(shown) of \(total)"
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.textSecondary)
            TextField("Search title, maker, year", text: $model.searchText)
                .textFieldStyle(.plain)
                .focused(searchFocused)
                .onSubmit {
                    searchFocused.wrappedValue = false
                    model.contentFocusToken += 1
                }
                .accessibilityLabel("Search games")
            if !model.searchText.isEmpty {
                Button {
                    model.searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.textSecondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(width: 230)
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
            .strokeBorder(searchFocused.wrappedValue ? Color.cyan.opacity(0.7) : Theme.hairline, lineWidth: 1))
    }

    private var categoryMenu: some View {
        Menu {
            Button {
                model.filter.category = nil
            } label: {
                Label("All categories", systemImage: model.filter.category == nil ? "checkmark" : "square.grid.2x2")
            }
            Divider()
            ForEach(GameCategory.allCases, id: \.self) { category in
                Button {
                    model.filter.category = category
                } label: {
                    Label(category.displayName, systemImage: model.filter.category == category ? "checkmark" : category.themeSymbol)
                }
            }
        } label: {
            HStack(spacing: 5) {
                Circle()
                    .fill(model.filter.category?.themeColor ?? Color.white.opacity(0.5))
                    .frame(width: 8, height: 8)
                Text(model.filter.category?.displayName ?? "Category")
            }
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .accessibilityLabel("Filter by category")
    }

    private var statusMenu: some View {
        Menu {
            Picker("Status", selection: $model.filter.status) {
                ForEach(StatusFilter.allCases) { status in
                    Text(status.title).tag(status)
                }
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "line.3.horizontal.decrease.circle\(model.filter.status == .all ? "" : ".fill")")
                Text(model.filter.status == .all ? "Status" : model.filter.status.title)
            }
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .accessibilityLabel("Filter by status")
    }

    private var syncButton: some View {
        Button {
            Task { await model.syncScripts() }
        } label: {
            HStack(spacing: 6) {
                if model.isSyncing {
                    ProgressView().controlSize(.small).scaleEffect(0.8)
                } else {
                    Image(systemName: "arrow.triangle.2.circlepath")
                }
                Text(model.isSyncing ? "Syncing…" : "Sync")
                    .lineLimit(1)
                    .fixedSize()
            }
            .font(Theme.label(13, weight: .bold))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.cyan.opacity(0.15), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.cyan.opacity(0.5), lineWidth: 1))
            .foregroundStyle(Color.cyan)
        }
        .buttonStyle(.plain)
        .disabled(model.isSyncing)
        .help(model.syncMessage ?? "Sync the latest fan-made Singe games (⇧⌘S)")
        .accessibilityLabel(model.isSyncing ? "Syncing fan games" : "Sync fan games")
    }
}

// MARK: - Now playing

private struct NowPlayingPill: View {
    let title: String
    let stop: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Circle().fill(Color.green).frame(width: 8, height: 8).neonGlow(.green, radius: 6)
            Text("Now playing: \(title)")
                .font(Theme.label(13, weight: .bold))
            Button("Stop", action: stop)
                .buttonStyle(.plain)
                .font(Theme.label(12, weight: .bold))
                .padding(.horizontal, 10).padding(.vertical, 3)
                .background(Color.red.opacity(0.25), in: Capsule())
                .accessibilityLabel("Stop \(title)")
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16).padding(.vertical, 9)
        .glassCard(cornerRadius: 22, tint: .green)
    }
}
