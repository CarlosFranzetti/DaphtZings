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
}

struct ListView: View {
    @EnvironmentObject private var model: AppModel
    @State private var sortOrder = [KeyPathComparator(\GameRow.sortTitle)]
    @State private var selection = Set<String>()

    var body: some View {
        let games = model.filteredGames
        let rows = makeRows(games).sorted(using: sortOrder)

        VStack(spacing: 0) {
            summaryBar(rows)

            if rows.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").font(.system(size: 40)).foregroundStyle(Theme.textTertiary)
                    Text("No games match").font(Theme.display(24)).foregroundStyle(.white)
                    Text("Try a different search or clear the filters.").foregroundStyle(Theme.textSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                table(rows)
            }
        }
        .onAppear { selection = model.selection.map { [$0] } ?? [] }
        .onChange(of: selection) { _, newValue in
            guard newValue.count == 1, let id = newValue.first, let game = model.game(id: id) else { return }
            model.showDetail(game)
        }
        .onChange(of: model.selection) { _, newValue in
            if let newValue, selection != [newValue] { selection = [newValue] }
        }
        .accessibilityLabel("Game list")
    }

    // MARK: Table

    private func table(_ rows: [GameRow]) -> some View {
        Table(rows, selection: $selection, sortOrder: $sortOrder) {
            TableColumn("Title", value: \.sortTitle) { row in
                HStack(spacing: 9) {
                    Circle()
                        .fill(row.game.category.themeColor)
                        .frame(width: 8, height: 8)
                        .neonGlow(row.game.category.themeColor, radius: 4)
                    Text(row.game.title)
                        .font(Theme.label(14, weight: .semibold))
                        .lineLimit(1)
                }
                .accessibilityElement(children: .combine)
            }
            .width(min: 200, ideal: 300)

            TableColumn("Year", value: \.year) { row in
                Text(row.year == 0 ? "—" : String(row.year))
                    .monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
            }
            .width(min: 50, ideal: 60, max: 80)

            TableColumn("Maker", value: \.maker) { row in
                Text(row.game.maker ?? "—")
                    .lineLimit(1)
                    .foregroundStyle(Theme.textSecondary)
            }
            .width(min: 120, ideal: 200)

            TableColumn("Category", value: \.category) { row in
                CategoryChip(category: row.game.category, compact: true)
            }
            .width(min: 110, ideal: 140)

            TableColumn("Engine", value: \.engine) { row in
                Text(row.engine)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(Theme.textSecondary)
            }
            .width(min: 60, ideal: 80, max: 100)

            TableColumn("Status", value: \.status) { row in
                AvailabilityBadge(availability: row.availability, compact: true)
            }
            .width(min: 120, ideal: 170)
        }
        .contextMenu(forSelectionType: String.self) { ids in
            if ids.count == 1, let id = ids.first, let game = model.game(id: id) {
                let playable = model.availability(for: game).isPlayable
                Button("Play") { model.play(game) }
                    .disabled(!playable || model.runningGameID != nil)
                Button("Show in Finder") { model.showInFinder(game) }
                Button("Open History") { model.showDetail(game) }
                Divider()
                Button("Reveal Missing Files") { model.revealMissingFiles(game) }
                    .disabled(game.category == .historyOnly)
            } else if ids.count > 1 {
                Text("\(ids.count) games selected")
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

    // MARK: Summary

    private func summaryBar(_ rows: [GameRow]) -> some View {
        let playable = rows.filter { $0.availability.isPlayable }.count
        let missing = rows.filter { $0.availability.isMissingFiles }.count
        let history = rows.filter { $0.game.category == .historyOnly || $0.availability == .historyOnly }.count
        return HStack(spacing: 18) {
            countPill("Games", rows.count, .white)
            countPill("Playable", playable, Availability.playable.badgeColor)
            countPill("Missing files", missing, Availability.missingScript.badgeColor)
            countPill("History only", history, GameCategory.historyOnly.themeColor)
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
            return GameRow(
                id: game.id,
                game: game,
                sortTitle: game.sortTitle.isEmpty ? game.title : game.sortTitle,
                year: game.year ?? 0,
                maker: game.maker ?? "",
                category: game.category.displayName,
                engine: game.engine.rawValue,
                status: availability.label,
                availability: availability
            )
        }
    }
}
