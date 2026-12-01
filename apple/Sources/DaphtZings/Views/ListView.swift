import SwiftUI
import AppKit
import DaphtZingsCore

private struct GameRow: Identifiable, Hashable {
    let id: String
    let game: Game
    let sortTitle: String
    let year: Int
    let maker: String
    let category: String
    let engine: String
    let status: String
    let availability: Availability

    // LaunchBox-style columns
    let favorite: Bool
    let completed: Bool
    let hasVideo: Bool
    let hasBezel: Bool
    let genre: String
    let developer: String
    let players: Int
    let communityRating: Double
    let myRating: Int
    let playCount: Int
    let lastPlayed: Double      // seconds since 1970; 0 = never
    let playSeconds: Double

    var favoriteSort: Int { favorite ? 1 : 0 }
}

struct ListView: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage("listColumnCustomization") private var storedCustomization = ""

    @State private var sortOrder = [KeyPathComparator(\GameRow.sortTitle)]
    @State private var selection = Set<String>()
    @State private var customization = ListView.defaultCustomization()

    var body: some View {
        let games = model.filteredGames
        let rows = makeRows(games).sorted(using: sortOrder)

        VStack(spacing: 0) {
            summaryBar(rows)

            if rows.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").font(.system(size: 40)).foregroundStyle(Theme.textTertiary)
                    Text("No games match").font(Theme.display(24)).foregroundStyle(.white)
                    Text("Try a different search, playlist or filter.").foregroundStyle(Theme.textSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                table(rows)
            }
        }
        .onAppear {
            selection = model.selection.map { [$0] } ?? []
            restoreCustomization()
        }
        .onChange(of: selection) { _, newValue in
            guard newValue.count == 1, let id = newValue.first, let game = model.game(id: id) else { return }
            model.showDetail(game)
        }
        .onChange(of: model.selection) { _, newValue in
            if let newValue, selection != [newValue] { selection = [newValue] }
        }
        .accessibilityLabel("Game list")
    }

    // MARK: Column customization (persisted)

    private static func defaultCustomization() -> TableColumnCustomization<GameRow> {
        var c = TableColumnCustomization<GameRow>()
        for id in ["developer", "engine", "playTime", "plays"] {
            c[visibility: id] = .hidden
        }
        return c
    }

    private func restoreCustomization() {
        guard !storedCustomization.isEmpty,
              let data = storedCustomization.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(TableColumnCustomization<GameRow>.self, from: data)
        else { return }
        customization = decoded
    }

    private var customizationBinding: Binding<TableColumnCustomization<GameRow>> {
        Binding(
            get: { customization },
            set: { newValue in
                customization = newValue
                if let data = try? JSONEncoder().encode(newValue), let text = String(data: data, encoding: .utf8) {
                    storedCustomization = text
                }
            }
        )
    }

    // MARK: Table

    private func table(_ rows: [GameRow]) -> some View {
        Table(rows, selection: $selection, sortOrder: $sortOrder, columnCustomization: customizationBinding) {
            Group {
                TableColumn("Fav", value: \GameRow.favoriteSort) { (row: GameRow) in favCell(row) }
                    .width(min: 34, ideal: 40, max: 56)
                    .customizationID("fav")
                TableColumn("Title", value: \GameRow.sortTitle) { (row: GameRow) in titleCell(row) }
                    .width(min: 220, ideal: 320)
                    .customizationID("title")
                TableColumn("Year", value: \GameRow.year) { (row: GameRow) in numberCell(row.year) }
                    .width(min: 46, ideal: 56, max: 80)
                    .customizationID("year")
                TableColumn("Maker", value: \GameRow.maker) { (row: GameRow) in textCell(row.game.maker ?? "") }
                    .width(min: 100, ideal: 160)
                    .customizationID("maker")
                TableColumn("Genre", value: \GameRow.genre) { (row: GameRow) in textCell(row.genre) }
                    .width(min: 80, ideal: 130)
                    .customizationID("genre")
                TableColumn("Developer", value: \GameRow.developer) { (row: GameRow) in textCell(row.developer) }
                    .width(min: 100, ideal: 150)
                    .customizationID("developer")
                TableColumn("Players", value: \GameRow.players) { (row: GameRow) in numberCell(row.players) }
                    .width(min: 46, ideal: 56, max: 70)
                    .customizationID("players")
                TableColumn("Rating", value: \GameRow.communityRating) { (row: GameRow) in starsCell(row.communityRating, help: "Community rating") }
                    .width(min: 64, ideal: 76, max: 100)
                    .customizationID("rating")
            }
            Group {
                TableColumn("My Rating", value: \GameRow.myRating) { (row: GameRow) in starsCell(Double(row.myRating), help: "Your rating") }
                    .width(min: 64, ideal: 76, max: 100)
                    .customizationID("myRating")
                TableColumn("Plays", value: \GameRow.playCount) { (row: GameRow) in numberCell(row.playCount) }
                    .width(min: 40, ideal: 50, max: 70)
                    .customizationID("plays")
                TableColumn("Last Played", value: \GameRow.lastPlayed) { (row: GameRow) in lastPlayedCell(row.lastPlayed) }
                    .width(min: 80, ideal: 100, max: 130)
                    .customizationID("lastPlayed")
                TableColumn("Play Time", value: \GameRow.playSeconds) { (row: GameRow) in textCell(LibraryFormat.duration(row.playSeconds), mono: true) }
                    .width(min: 56, ideal: 70, max: 100)
                    .customizationID("playTime")
                TableColumn("Category", value: \GameRow.category) { (row: GameRow) in CategoryChip(category: row.game.category, compact: true) }
                    .width(min: 110, ideal: 140)
                    .customizationID("category")
                TableColumn("Engine", value: \GameRow.engine) { (row: GameRow) in textCell(row.engine, mono: true) }
                    .width(min: 60, ideal: 80, max: 100)
                    .customizationID("engine")
                TableColumn("Status", value: \GameRow.status) { (row: GameRow) in AvailabilityBadge(availability: row.availability, compact: true) }
                    .width(min: 120, ideal: 170)
                    .customizationID("status")
            }
        }
        .contextMenu(forSelectionType: String.self) { ids in
            if ids.count == 1, let id = ids.first, let game = model.game(id: id) {
                let playable = model.availability(for: game).isPlayable
                let data = model.userData(for: game)
                Button("Play") { model.play(game) }
                    .disabled(!playable || model.runningGameID != nil)
                Button(data.favorite ? "Remove from Favorites" : "Add to Favorites") { model.toggleFavorite(game) }
                Button(data.completed ? "Mark as Not Completed" : "Mark as Completed") {
                    model.setCompleted(game, !data.completed)
                }
                let userPlaylists = model.playlists.filter { !$0.isSmart }
                Menu("Add to Playlist") {
                    if userPlaylists.isEmpty {
                        Text("No playlists yet")
                    } else {
                        ForEach(userPlaylists) { playlist in
                            Button(playlist.name) { model.add(game, to: playlist) }
                                .disabled(model.contains(game, in: playlist))
                        }
                    }
                }
                Divider()
                Button("Show in Finder") { model.showInFinder(game) }
                Button("Show Details") { model.showDetail(game) }
                Divider()
                Button("Reveal Missing Files") { model.revealMissingFiles(game) }
                    .disabled(game.category == .historyOnly)
            } else if ids.count > 1 {
                Text("\(ids.count) games selected")
                Button("Add All to Favorites") {
                    for id in ids { model.setFavorite(id, true) }
                }
            }
        } primaryAction: { ids in
            if ids.count == 1, let id = ids.first, let game = model.game(id: id) {
                if model.availability(for: game).isPlayable {
                    model.play(game)
                } else {
                    model.showDetail(game)
                }
            }
        }
        .tableStyle(.inset(alternatesRowBackgrounds: false))
        .scrollContentBackground(.hidden)
        .padding(.horizontal, 10)
    }


    // MARK: Cell helpers (kept small so the Table builder type-checks quickly)

    private func favCell(_ row: GameRow) -> some View {
        let game = row.game
        let on = row.favorite
        return Button { model.toggleFavorite(game) } label: {
            Image(systemName: on ? "star.fill" : "star")
                .foregroundStyle(on ? RatingStyle.gold : Color.white.opacity(0.28))
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(on ? "Remove \(game.title) from favorites" : "Add \(game.title) to favorites")
    }

    private func textCell(_ value: String, mono: Bool = false) -> some View {
        Text(value.isEmpty ? "—" : value)
            .font(mono ? .system(size: 12, weight: .medium, design: .monospaced) : .body)
            .lineLimit(1)
            .foregroundStyle(Theme.textSecondary)
    }

    private func numberCell(_ value: Int) -> some View {
        Text(value == 0 ? "—" : String(value))
            .monospacedDigit()
            .foregroundStyle(Theme.textSecondary)
    }

    private func lastPlayedCell(_ seconds: Double) -> some View {
        let text: String = seconds == 0 ? "—" : LibraryFormat.date(Date(timeIntervalSince1970: seconds))
        return Text(text)
            .foregroundStyle(Theme.textSecondary)
            .lineLimit(1)
    }

    @ViewBuilder
    private func starsCell(_ rating: Double, help: String) -> some View {
        if rating > 0 {
            StarsView(rating: rating, size: 10)
                .help(String(format: "%@: %.1f / 5", help, rating))
        } else {
            Text("—").foregroundStyle(Theme.textTertiary)
        }
    }

    // MARK: Title cell with badges

    private func titleCell(_ row: GameRow) -> some View {
        HStack(spacing: 9) {
            Circle()
                .fill(row.game.category.themeColor)
                .frame(width: 8, height: 8)
                .neonGlow(row.game.category.themeColor, radius: 4)
            Text(row.game.title)
                .font(Theme.label(14, weight: .semibold))
                .lineLimit(1)
            HStack(spacing: 5) {
                if row.favorite { badge("star.fill", RatingStyle.gold, "Favorite") }
                if row.completed { badge("checkmark.seal.fill", Color(red: 0.40, green: 0.85, blue: 0.60), "Completed") }
                if row.availability.isPlayable { badge("play.circle.fill", Availability.playable.badgeColor, "Playable") }
                if row.hasVideo { badge("film.fill", Color(red: 0.55, green: 0.70, blue: 1.0), "Has preview video") }
                if row.hasBezel { badge("rectangle.inset.filled", Color(red: 0.80, green: 0.60, blue: 1.0), "Has bezel") }
            }
            .font(.system(size: 10))
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityTitle(row))
    }

    private func badge(_ symbol: String, _ color: Color, _ help: String) -> some View {
        Image(systemName: symbol)
            .foregroundStyle(color)
            .help(help)
    }

    private func accessibilityTitle(_ row: GameRow) -> String {
        var parts = [row.game.title]
        if row.favorite { parts.append("favorite") }
        if row.completed { parts.append("completed") }
        if row.availability.isPlayable { parts.append("playable") }
        if row.hasVideo { parts.append("has video") }
        if row.hasBezel { parts.append("has bezel") }
        return parts.joined(separator: ", ")
    }

    // MARK: Summary

    private func summaryBar(_ rows: [GameRow]) -> some View {
        let playable = rows.filter { $0.availability.isPlayable }.count
        let missing = rows.filter { $0.availability.isMissingFiles }.count
        let history = rows.filter { $0.game.category == .historyOnly || $0.availability == .historyOnly }.count
        let favorites = rows.filter(\.favorite).count
        return HStack(spacing: 18) {
            if let name = currentListName {
                Text(name)
                    .font(Theme.display(16))
                    .foregroundStyle(.white)
                    .padding(.trailing, 4)
            }
            countPill("Games", rows.count, .white)
            countPill("Playable", playable, Availability.playable.badgeColor)
            countPill("Missing files", missing, Availability.missingScript.badgeColor)
            countPill("History only", history, GameCategory.historyOnly.themeColor)
            countPill("Favorites", favorites, RatingStyle.gold)
            Spacer()
            if selection.count > 1 {
                Text("\(selection.count) selected")
                    .font(Theme.label(12, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }

    private var currentListName: String? {
        if let id = model.selectedPlaylistID, let playlist = model.playlists.first(where: { $0.id == id }) {
            return playlist.name
        }
        return model.filter.category?.displayName
    }

    private func countPill(_ title: String, _ count: Int, _ color: Color) -> some View {
        HStack(spacing: 6) {
            Text("\(count)")
                .font(Theme.display(16))
                .foregroundStyle(color)
                .monospacedDigit()
            Text(title)
                .font(Theme.label(12, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
        }
    }

    // MARK: Rows

    private func makeRows(_ games: [Game]) -> [GameRow] {
        games.map { game in
            let availability = model.availability(for: game)
            let user = model.userData(for: game)
            let meta = model.metadata(for: game)
            let assets = model.assets(for: game)
            return GameRow(
                id: game.id,
                game: game,
                sortTitle: game.sortTitle.isEmpty ? game.title : game.sortTitle,
                year: game.year ?? 0,
                maker: game.maker ?? "",
                category: game.category.displayName,
                engine: game.engine.rawValue,
                status: availability.label,
                availability: availability,
                favorite: user.favorite,
                completed: user.completed,
                hasVideo: assets.previewVideo != nil,
                hasBezel: assets.bezel != nil,
                genre: (meta?.genres ?? []).prefix(2).joined(separator: ", "),
                developer: meta?.developer ?? game.maker ?? "",
                players: meta?.maxPlayers ?? game.players,
                communityRating: meta?.communityRating ?? 0,
                myRating: user.userRating ?? 0,
                playCount: user.playCount,
                lastPlayed: user.lastPlayed?.timeIntervalSince1970 ?? 0,
                playSeconds: user.totalPlaySeconds
            )
        }
    }
}
