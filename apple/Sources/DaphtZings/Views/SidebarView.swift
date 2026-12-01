import SwiftUI
import AppKit
import DaphtZingsCore

/// LaunchBox-style left sidebar: Library (categories), Playlists and Recently Played.
struct SidebarView: View {
    @EnvironmentObject private var model: AppModel

    private enum Editor: Identifiable {
        case create
        case rename(Playlist)

        var id: String {
            switch self {
            case .create: return "create"
            case .rename(let p): return "rename-" + p.id
            }
        }
    }

    @State private var editor: Editor?
    @State private var draftName = ""
    @State private var pendingDelete: Playlist?

    var body: some View {
        // Reading libraryVersion makes the sidebar refresh when user data changes.
        let _ = model.libraryVersion
        VStack(spacing: 0) {
            // Room for the traffic lights, which sit over the sidebar under the hidden title bar.
            HStack {
                Spacer()
                IconButton(systemImage: "sidebar.left", label: "Hide sidebar (⌃⌘S)") {
                    withAnimation(Theme.slide) { model.sidebarVisible = false }
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 46)

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    librarySection
                    playlistsSection
                    recentSection
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 20)
            }
            .scrollIndicators(.hidden)
        }
        .frame(width: 232)
        .frame(maxHeight: .infinity)
        .background { Rectangle().fill(.ultraThinMaterial).opacity(0.7) }
        .background(Color.black.opacity(0.28))
        .overlay(alignment: .trailing) { Rectangle().fill(Theme.hairline).frame(width: 1) }
        .alert(editorTitle, isPresented: Binding(
            get: { editor != nil },
            set: { if !$0 { editor = nil } }
        )) {
            TextField("Name", text: $draftName)
            Button("Cancel", role: .cancel) { editor = nil }
            Button(editorConfirmTitle) { commitEditor() }
        }
        .confirmationDialog(
            "Delete “\(pendingDelete?.name ?? "")”?",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("Delete Playlist", role: .destructive) {
                if let playlist = pendingDelete { model.deletePlaylist(playlist) }
                pendingDelete = nil
            }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        } message: {
            Text("The games stay in your library.")
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Sidebar")
    }

    // MARK: Library

    private var librarySection: some View {
        let counts = Dictionary(grouping: model.games, by: \.category).mapValues(\.count)
        let allSelected = model.selectedPlaylistID == nil && model.filter.category == nil
        return VStack(alignment: .leading, spacing: 2) {
            SectionHeader(title: "Library")
                .padding(.horizontal, 8)
                .padding(.bottom, 4)

            SidebarRow(
                title: "All Games",
                systemImage: "square.grid.2x2.fill",
                tint: .cyan,
                count: model.games.count,
                isSelected: allSelected
            ) { model.showAllGames() }

            ForEach(GameCategory.allCases, id: \.self) { category in
                if let count = counts[category], count > 0 {
                    SidebarRow(
                        title: category.displayName,
                        systemImage: category.themeSymbol,
                        tint: category.themeColor,
                        count: count,
                        isSelected: model.selectedPlaylistID == nil && model.filter.category == category
                    ) { model.showCategory(category) }
                }
            }
        }
    }

    // MARK: Playlists

    private var playlistsSection: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                SectionHeader(title: "Playlists")
                Spacer()
                Button {
                    draftName = ""
                    editor = .create
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(Color.white.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .help("New playlist")
                .accessibilityLabel("New playlist")
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 4)

            ForEach(model.playlists) { playlist in
                let builtIn = model.isBuiltInPlaylist(playlist)
                SidebarRow(
                    title: playlist.name,
                    systemImage: playlist.symbol,
                    tint: builtIn ? Color(red: 0.62, green: 0.70, blue: 1.0) : .cyan,
                    count: model.gamesInPlaylist(playlist).count,
                    isSelected: model.selectedPlaylistID == playlist.id
                ) { model.showPlaylist(playlist) }
                .contextMenu {
                    if !builtIn {
                        Button("Rename…") {
                            draftName = playlist.name
                            editor = .rename(playlist)
                        }
                        Button("Delete", role: .destructive) { pendingDelete = playlist }
                    } else {
                        Text("Smart playlist")
                    }
                }
            }
        }
    }

    // MARK: Recently played

    private var recentSection: some View {
        let recent = model.recentlyPlayed(limit: 5)
        return VStack(alignment: .leading, spacing: 2) {
            SectionHeader(title: "Recently Played")
                .padding(.horizontal, 8)
                .padding(.bottom, 4)

            if recent.isEmpty {
                Text("Games you play will show up here.")
                    .font(Theme.label(12, weight: .medium))
                    .foregroundStyle(Theme.textTertiary)
                    .padding(.horizontal, 8)
            } else {
                ForEach(recent) { game in
                    SidebarRow(
                        title: game.title,
                        systemImage: nil,
                        tint: game.category.themeColor,
                        count: nil,
                        isSelected: model.selection == game.id,
                        showsDot: true
                    ) { model.showDetail(game) }
                    .contextMenu {
                        Button("Play") { model.play(game) }
                            .disabled(!model.availability(for: game).isPlayable || model.runningGameID != nil)
                        Button("Show Details") { model.showDetail(game) }
                    }
                }
            }
        }
    }

    // MARK: Playlist editor

    private var editorTitle: String {
        switch editor {
        case .rename: return "Rename Playlist"
        default: return "New Playlist"
        }
    }

    private var editorConfirmTitle: String {
        if case .rename = editor { return "Rename" }
        return "Create"
    }

    private func commitEditor() {
        let name = draftName
        switch editor {
        case .create:
            if let created = model.createPlaylist(named: name) { model.showPlaylist(created) }
        case .rename(let playlist):
            model.renamePlaylist(playlist, to: name)
        case nil:
            break
        }
        editor = nil
    }
}

// MARK: - Row

private struct SidebarRow: View {
    let title: String
    let systemImage: String?
    let tint: Color
    let count: Int?
    let isSelected: Bool
    var showsDot = false
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(tint)
                        .frame(width: 18)
                } else if showsDot {
                    Circle().fill(tint).frame(width: 7, height: 7).frame(width: 18)
                }
                Text(title)
                    .font(Theme.label(13, weight: isSelected ? .bold : .medium))
                    .foregroundStyle(isSelected ? Color.white : Color.white.opacity(0.82))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let count {
                    Text("\(count)")
                        .font(Theme.label(11, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? tint.opacity(0.22) : (hovering ? Color.white.opacity(0.07) : .clear))
            )
            .overlay(alignment: .leading) {
                if isSelected {
                    Capsule().fill(tint).frame(width: 3, height: 16).neonGlow(tint.opacity(0.8), radius: 6)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(Theme.quick, value: hovering)
        .animation(Theme.quick, value: isSelected)
        .accessibilityLabel(count.map { "\(title), \($0) games" } ?? title)
        .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : .isButton)
    }
}
