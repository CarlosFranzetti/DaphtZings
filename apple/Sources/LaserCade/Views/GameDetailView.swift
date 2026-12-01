import SwiftUI
import AppKit
import AVKit
import LaserCadeCore

private enum HistoryBlock: Identifiable {
    case heading(String)
    case paragraph(String)
    case bullets([String])

    var id: String {
        switch self {
        case .heading(let s): return "h:" + s
        case .paragraph(let s): return "p:" + s
        case .bullets(let items): return "b:" + items.joined(separator: "|")
        }
    }

    /// Minimal Markdown block parser: `#`/`##` headings, `-`/`*` bullets and paragraphs.
    static func parse(_ markdown: String) -> [HistoryBlock] {
        var blocks: [HistoryBlock] = []
        var paragraph: [String] = []
        var bullets: [String] = []

        func flushParagraph() {
            if !paragraph.isEmpty { blocks.append(.paragraph(paragraph.joined(separator: " "))); paragraph = [] }
        }
        func flushBullets() {
            if !bullets.isEmpty { blocks.append(.bullets(bullets)); bullets = [] }
        }

        for rawLine in markdown.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                flushParagraph(); flushBullets()
            } else if line.hasPrefix("#") {
                flushParagraph(); flushBullets()
                let text = line.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces)
                if !text.isEmpty { blocks.append(.heading(text)) }
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
                flushParagraph()
                bullets.append(String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces))
            } else {
                flushBullets()
                paragraph.append(line)
            }
        }
        flushParagraph(); flushBullets()
        return blocks
    }
}

private enum DetailTab: String, CaseIterable, Identifiable {
    case history, media, video, watch, notes, files

    var id: String { rawValue }

    var title: String {
        switch self {
        case .history: return "History"
        case .media: return "Media"
        case .video: return "Video"
        case .watch: return "Watch"
        case .notes: return "Notes"
        case .files: return "Files"
        }
    }

    var symbol: String {
        switch self {
        case .history: return "book"
        case .media: return "photo.on.rectangle"
        case .video: return "play.rectangle"
        case .watch: return "play.tv"
        case .notes: return "note.text"
        case .files: return "externaldrive"
        }
    }
}

private struct ExternalLink: Identifiable {
    let title: String
    let symbol: String
    let url: URL
    var id: String { url.absoluteString }
}

struct GameDetailView: View {
    @EnvironmentObject private var model: AppModel
    let game: Game

    @State private var tab: DetailTab = .history
    @State private var lightboxIndex: Int?
    @State private var overviewExpanded = false
    @State private var override: HypseusSettings?
    @State private var settingsExpanded = false
    @State private var revision: RevisionReport?

    var body: some View {
        let color = game.category.themeColor
        let availability = model.availability(for: game)
        let assets = model.assets(for: game)
        let meta = model.metadata(for: game)
        let user = model.userData(for: game)
        let media = MediaItem.all(for: assets)

        ZStack {
            backdrop(assets: assets, color: color)

            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header(assets: assets, color: color, availability: availability)
                    actionRow(availability: availability, meta: meta, user: user, color: color)
                    detailsCard(meta: meta, user: user, color: color)
                    overviewSection(meta: meta, color: color)
                    tabSection(color: color, assets: assets, meta: meta, media: media, availability: availability)
                }
                .padding(.horizontal, 28)
                .padding(.top, 28)
                .padding(.bottom, 44)
            }
            .scrollIndicators(.hidden)

            VStack {
                HStack {
                    Spacer()
                    IconButton(systemImage: "xmark", label: "Close details (Esc)") { model.closeDetail() }
                }
                Spacer()
            }
            .padding(14)

            if lightboxIndex != nil {
                ImageLightbox(items: media, index: $lightboxIndex)
                    .transition(.opacity)
                    .zIndex(5)
            }
        }
        .clipped()
        .animation(Theme.quick, value: lightboxIndex != nil)
        .overlay(alignment: .topLeading) {
            // Escape closes the panel (the lightbox handles Escape itself while it is open).
            Button("Close") { model.closeDetail() }
                .keyboardShortcut(.cancelAction)
                .disabled(lightboxIndex != nil)
                .frame(width: 0, height: 0)
                .opacity(0)
                .accessibilityHidden(true)
        }
        .onAppear { loadOverride() }
        .onChange(of: game.id) { _, _ in
            loadOverride()
            tab = .history
            lightboxIndex = nil
            overviewExpanded = false
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Details for \(game.title)")
    }

    // MARK: Backdrop

    private func backdrop(assets: GameAssets, color: Color) -> some View {
        let url = assets.background ?? assets.fanart ?? assets.snap ?? assets.title ?? assets.marquee
        return ZStack {
            LaserBackground(tint: color)
            if let url {
                AsyncFileImage(url: url) { Color.clear }
                    .scaleEffect(1.12)
                    .blur(radius: 16)
                    .opacity(0.7)
                    .id(url)
                    .transition(.opacity)
            }
            Color.black.opacity(0.52)
            LinearGradient(colors: [.clear, Color.black.opacity(0.65)], startPoint: .top, endPoint: .bottom)
        }
        .clipped()
        .accessibilityHidden(true)
    }

    // MARK: Header

    private func header(assets: GameAssets, color: Color, availability: Availability) -> some View {
        HStack(alignment: .top, spacing: 24) {
            if let boxURL = assets.box3D ?? assets.boxart {
                AsyncFileImage(url: boxURL, contentMode: .fit) { Color.clear }
                    .frame(width: 180, height: 250)
                    .shadow(color: .black.opacity(0.65), radius: 18, y: 10)
                    .shadow(color: color.opacity(0.35), radius: 24)
                    .accessibilityLabel("Box art for \(game.title)")
            }

            VStack(alignment: .leading, spacing: 12) {
                logoOrTitle(assets: assets, color: color)

                HStack(spacing: 8) {
                    CategoryChip(category: game.category)
                    AvailabilityBadge(availability: availability)
                    if !metaLine.isEmpty {
                        Text(metaLine)
                            .font(Theme.label(13, weight: .medium))
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                    }
                }

                HStack(spacing: 14) {
                    Label(controlsLabel, systemImage: controlsSymbol)
                    Label(game.engine.rawValue.capitalized, systemImage: "cpu")
                }
                .font(Theme.label(12, weight: .medium))
                .foregroundStyle(Theme.textSecondary)

                if !game.summary.isEmpty {
                    Text(game.summary)
                        .font(.system(size: 14, design: .rounded))
                        .foregroundStyle(.white.opacity(0.80))
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !availability.isPlayable {
                    Text("Can’t play yet: \(availability.label.lowercased()).")
                        .font(Theme.label(12, weight: .medium))
                        .foregroundStyle(availability.badgeColor)
                }
            }
            .padding(.trailing, 36)
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private func logoOrTitle(assets: GameAssets, color: Color) -> some View {
        let title = Text(game.title)
            .font(Theme.display(34))
            .foregroundStyle(.white)
            .lineLimit(2)
            .minimumScaleFactor(0.6)
            .neonGlow(color.opacity(0.7), radius: 10)
        if let logo = assets.logo {
            AsyncFileImage(url: logo, contentMode: .fit) { title }
                .frame(maxWidth: 440)
                .frame(height: 118)
                .shadow(color: .black.opacity(0.7), radius: 10, y: 4)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(game.title)
                .accessibilityAddTraits(.isHeader)
        } else {
            title.accessibilityAddTraits(.isHeader)
        }
    }

    private var metaLine: String {
        [game.year.map(String.init), game.maker].compactMap { $0 }.joined(separator: " · ")
    }

    private var controlsLabel: String {
        switch game.controls {
        case "lightgun": return "Light gun"
        case "joystick": return "Joystick"
        case "keyboard": return "Keyboard"
        default: return game.controls.capitalized
        }
    }

    private var controlsSymbol: String {
        switch game.controls {
        case "lightgun": return "scope"
        case "keyboard": return "keyboard"
        default: return "gamecontroller"
        }
    }

    // MARK: Actions

    private func actionRow(availability: Availability, meta: GameMetadata?, user: GameUserData, color: Color) -> some View {
        FlowLayout(spacing: 10) {
            GlowButton(title: model.runningGameID == game.id ? "Running…" : "Play",
                       systemImage: "play.fill", color: color) {
                model.play(game)
            }
            .disabled(!availability.isPlayable || model.runningGameID != nil)
            .help(availability.isPlayable ? "Play \(game.title)" : availability.label)

            PillButton(title: user.favorite ? "Favorited" : "Favorite",
                       systemImage: user.favorite ? "star.fill" : "star",
                       tint: RatingStyle.gold, isOn: user.favorite) {
                withAnimation(Theme.quick) { model.toggleFavorite(game) }
            }

            PillButton(title: user.completed ? "Completed" : "Mark Completed",
                       systemImage: user.completed ? "checkmark.seal.fill" : "checkmark.seal",
                       tint: Color(red: 0.40, green: 0.85, blue: 0.60), isOn: user.completed) {
                withAnimation(Theme.quick) { model.setCompleted(game, !user.completed) }
            }

            if !availability.isPlayable && game.engine != .none {
                PillButton(title: "Add your files\u{2026}", systemImage: "plus.square.on.square", tint: color) {
                    model.openImportWizard(for: game.id)
                }
                .help("Step-by-step help adding files you already own")
            }

            playlistMenu(color: color)

            ForEach(externalLinks(meta: meta)) { link in
                PillButton(title: link.title, systemImage: link.symbol, tint: .white) {
                    NSWorkspace.shared.open(link.url)
                }
                .help(link.url.absoluteString)
            }

            PillButton(title: "Show in Finder", systemImage: "folder", tint: .white) {
                model.showInFinder(game)
            }
        }
    }

    private func playlistMenu(color: Color) -> some View {
        let userPlaylists = model.playlists.filter { !$0.isSmart }
        return Menu {
            if userPlaylists.isEmpty {
                Text("No playlists yet. Create one with + in the sidebar.")
            } else {
                ForEach(userPlaylists) { playlist in
                    let member = model.contains(game, in: playlist)
                    Button {
                        if member { model.remove(game, from: playlist) } else { model.add(game, to: playlist) }
                    } label: {
                        Label(playlist.name, systemImage: member ? "checkmark" : playlist.symbol)
                    }
                }
            }
        } label: {
            PillLabel(title: "Add to Playlist", systemImage: "text.badge.plus", tint: color, isOn: false)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Add to playlist")
    }

    private var allLinks: [GameLink] {
        var seen = Set<String>()
        var result: [GameLink] = []
        let sources = model.history(for: game)?.sources ?? []
        for link in game.links + sources where seen.insert(link.url).inserted {
            result.append(link)
        }
        return result
    }

    private func externalLinks(meta: GameMetadata?) -> [ExternalLink] {
        var links: [ExternalLink] = []
        if let url = meta?.wikipediaURL {
            links.append(ExternalLink(title: "Wikipedia", symbol: "globe", url: url))
        }
        if let lair = allLinks.first(where: {
            $0.url.lowercased().contains("dragons-lair-project") || $0.label.lowercased().contains("dragon’s lair project")
                || $0.label.lowercased().contains("dragon's lair project")
        }), let url = URL(string: lair.url) {
            links.append(ExternalLink(title: "Dragon’s Lair Project", symbol: "flame", url: url))
        }
        if let id = meta?.databaseID, let url = URL(string: "https://gamesdb.launchbox-app.com/games/details/\(id)") {
            links.append(ExternalLink(title: "LaunchBox DB", symbol: "shippingbox", url: url))
        }
        return links
    }

    // MARK: Details grid

    private func detailsCard(meta: GameMetadata?, user: GameUserData, color: Color) -> some View {
        let genres = meta?.genres ?? []
        let developer = meta?.developer ?? game.maker
        let players = meta?.maxPlayers ?? (game.players > 0 ? game.players : nil)
        let rating = meta?.communityRating ?? 0

        return VStack(alignment: .leading, spacing: 16) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 18, alignment: .topLeading)],
                      alignment: .leading, spacing: 16) {
                if let release = releaseDisplay(meta) {
                    DetailField("Release Date") { Text(release) }
                }
                if let developer, !developer.isEmpty {
                    DetailField("Developer") { Text(developer) }
                }
                if let publisher = meta?.publisher, !publisher.isEmpty {
                    DetailField("Publisher") { Text(publisher) }
                }
                if let players {
                    DetailField("Players") { Text(players == 1 ? "1 player" : "\(players) players") }
                }
                if let coop = meta?.cooperative {
                    DetailField("Co-op") { Text(coop ? "Yes" : "No") }
                }
                if let esrb = meta?.esrb, !esrb.isEmpty {
                    DetailField("ESRB") { Text(esrb) }
                }
                if rating > 0 {
                    DetailField("Community Rating") {
                        HStack(spacing: 8) {
                            StarsView(rating: rating, size: 14)
                            Text(String(format: "%.1f", rating)).monospacedDigit()
                            if let count = meta?.communityRatingCount, count > 0 {
                                Text("(\(count.formatted()))")
                                    .font(Theme.label(12, weight: .medium))
                                    .foregroundStyle(Theme.textSecondary)
                            }
                        }
                    }
                }
                DetailField("Your Rating") {
                    InteractiveStars(rating: user.userRating, size: 18) { model.setRating(game, $0) }
                }
                if user.playCount > 0 {
                    DetailField("Played") {
                        Text("\(user.playCount)× · \(LibraryFormat.duration(user.totalPlaySeconds))")
                            .monospacedDigit()
                    }
                    DetailField("Last Played") { Text(LibraryFormat.relative(user.lastPlayed)) }
                }
            }

            if !genres.isEmpty {
                DetailField("Genres") {
                    FlowLayout(spacing: 6) {
                        ForEach(genres, id: \.self) { genre in
                            TagChip(text: genre, color: color)
                        }
                    }
                }
            }
        }
        .padding(18)
        .background(Color.black.opacity(0.38), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
    }

    private func releaseDisplay(_ meta: GameMetadata?) -> String? {
        if let raw = meta?.releaseDate, !raw.isEmpty {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withFullDate]
            formatter.timeZone = .current
            if let date = formatter.date(from: raw) { return date.formatted(date: .long, time: .omitted) }
            return raw
        }
        return game.year.map(String.init)
    }

    // MARK: Overview

    @ViewBuilder
    private func overviewSection(meta: GameMetadata?, color: Color) -> some View {
        let launchBox = meta?.overview?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let fallback = game.overview?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let text = launchBox.isEmpty ? fallback : launchBox
        if !text.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: "Overview", systemImage: "text.alignleft")
                Text(text)
                    .font(.system(size: 14, design: .rounded))
                    .foregroundStyle(.white.opacity(0.86))
                    .lineSpacing(4)
                    .lineLimit(overviewExpanded ? nil : 6)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                HStack(spacing: 12) {
                    if text.count > 380 {
                        Button(overviewExpanded ? "Show less" : "Show more") {
                            withAnimation(Theme.spring) { overviewExpanded.toggle() }
                        }
                        .buttonStyle(.plain)
                        .font(Theme.label(12, weight: .bold))
                        .foregroundStyle(color)
                    }
                    if !launchBox.isEmpty {
                        Text("Source: LaunchBox Games Database")
                            .font(Theme.label(11, weight: .medium))
                            .foregroundStyle(Theme.textTertiary)
                    }
                }
            }
        }
    }

    // MARK: Tabs

    private func tabSection(color: Color, assets: GameAssets, meta: GameMetadata?,
                            media: [MediaItem], availability: Availability) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            DetailTabBar(selection: $tab, color: color)

            Group {
                switch tab {
                case .history:
                    historyTab(color: color)
                case .media:
                    MediaGalleryGrid(items: media, accent: color) { index in
                        withAnimation(Theme.quick) { lightboxIndex = index }
                    }
                case .video:
                    videoTab(assets: assets, meta: meta, color: color)
                case .watch:
                    WatchView(game: game, accent: color)
                        .id(game.id)
                case .notes:
                    NotesTab(game: game, color: color)
                        .id(game.id)
                case .files:
                    filesTab(availability: availability)
                }
            }
            .id(tab)
            .transition(.opacity)
        }
        .animation(Theme.quick, value: tab)
    }

    // MARK: History tab

    private func historyTab(color: Color) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            historySection(color: color)
            linksSection
            versionsSection
        }
    }

    @ViewBuilder
    private func historySection(color: Color) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let doc = model.history(for: game) {
                let blocks = HistoryBlock.parse(doc.markdown)
                if blocks.isEmpty {
                    emptyHistory
                } else {
                    ForEach(blocks) { block in
                        switch block {
                        case .heading(let text):
                            Text(text)
                                .font(Theme.display(17))
                                .foregroundStyle(color)
                                .padding(.top, 6)
                                .accessibilityAddTraits(.isHeader)
                        case .paragraph(let text):
                            Text(inline(text))
                                .font(.system(size: 14, design: .serif))
                                .foregroundStyle(.white.opacity(0.88))
                                .lineSpacing(3)
                                .fixedSize(horizontal: false, vertical: true)
                        case .bullets(let items):
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                                        Text("•").foregroundStyle(color)
                                        Text(inline(item))
                                            .font(.system(size: 14, design: .serif))
                                            .foregroundStyle(.white.opacity(0.88))
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                            }
                        }
                    }
                    if let confidence = doc.confidence {
                        Text("Research confidence: \(confidence)")
                            .font(Theme.label(11, weight: .medium))
                            .foregroundStyle(Theme.textTertiary)
                    }
                }
            } else {
                emptyHistory
            }
        }
    }

    private var emptyHistory: some View {
        Text("No archive page has been written for this title yet.")
            .font(.system(size: 13, design: .rounded))
            .foregroundStyle(Theme.textTertiary)
    }

    private func inline(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }

    @ViewBuilder
    private var linksSection: some View {
        let links = allLinks
        if !links.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "Sources & links", systemImage: "link")
                ForEach(links, id: \.url) { link in
                    if let url = URL(string: link.url) {
                        Link(destination: url) {
                            HStack(spacing: 6) {
                                Image(systemName: "arrow.up.right.square")
                                Text(link.label.isEmpty ? link.url : link.label)
                                    .multilineTextAlignment(.leading)
                            }
                            .font(.system(size: 13, design: .rounded))
                        }
                        .accessibilityLabel("\(link.label), opens in browser")
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var versionsSection: some View {
        let others = model.versions(of: game)
        if !others.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "Versions", systemImage: "square.stack.3d.up")
                ForEach(others) { other in
                    Button {
                        model.showDetail(other)
                    } label: {
                        HStack(spacing: 10) {
                            Circle().fill(other.category.themeColor).frame(width: 8, height: 8)
                            Text(other.title).font(Theme.label(13, weight: .semibold))
                            Spacer()
                            AvailabilityBadge(availability: model.availability(for: other), compact: true)
                            Image(systemName: "chevron.right").font(.system(size: 10)).foregroundStyle(Theme.textTertiary)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Open \(other.title)")
                }
            }
        }
    }

    // MARK: Video tab

    @ViewBuilder
    private func videoTab(assets: GameAssets, meta: GameMetadata?, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if let video = assets.previewVideo {
                PreviewVideoPlayer(url: video)
                    .id(video)
            }
            if let youtube = meta?.videoURL {
                PillButton(title: "Watch on YouTube", systemImage: "play.rectangle.fill",
                           tint: Color(red: 1.0, green: 0.30, blue: 0.30)) {
                    NSWorkspace.shared.open(youtube)
                }
                .help(youtube.absoluteString)
            }
            if assets.previewVideo == nil && meta?.videoURL == nil {
                VStack(spacing: 8) {
                    Image(systemName: "video.slash")
                        .font(.system(size: 30))
                        .foregroundStyle(Theme.textTertiary)
                    Text("No video available for this title.")
                        .font(Theme.label(13, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 36)
            }
        }
    }

    // MARK: Files tab

    private func filesTab(availability: Availability) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            availabilitySection(availability)
            revisionSection
            settingsSection
        }
    }

    @ViewBuilder
    private func availabilitySection(_ availability: Availability) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Availability", systemImage: "externaldrive")
            switch availability {
            case .playable:
                row("All required files were found.", symbol: "checkmark.circle.fill", color: availability.badgeColor)
                if let install = model.installs[game.id], let home = install.homeDir {
                    Text(home.path)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(2)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                }
            case .missingMedia(let files):
                row("Missing video and audio:", symbol: "exclamationmark.triangle.fill", color: availability.badgeColor)
                ForEach(files, id: \.self) { file in
                    Text(file)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(Theme.textSecondary)
                        .padding(.leading, 26)
                        .textSelection(.enabled)
                }
            case .missingRom(let name):
                row("Missing ROM: \(name)", symbol: "exclamationmark.triangle.fill", color: availability.badgeColor)
            case .missingScript:
                row("Missing the Singe script (.singe file or zip ROM).", symbol: "exclamationmark.triangle.fill", color: availability.badgeColor)
            case .missingFramefile:
                row("Missing the frame file for this disc.", symbol: "exclamationmark.triangle.fill", color: availability.badgeColor)
            case .historyOnly:
                row("Archive entry only. Hypseus can’t emulate this title.", symbol: "book.closed.fill", color: availability.badgeColor)
            case .notInstalled:
                row("Not installed. Drop its files onto the window, or use File ▸ Import.", symbol: "arrow.down.circle", color: availability.badgeColor)
            }

            if availability.isMissingFiles || availability == .notInstalled {
                HStack(spacing: 10) {
                    Button("Reveal Missing Files") { model.revealMissingFiles(game) }
                    Button("Import…") { model.presentImportPanel() }
                    if game.engine != .none {
                        Button("Add Your Files…") { model.openImportWizard(for: game.id) }
                    }
                }
                .controlSize(.small)
            } else if availability.isPlayable {
                Button("Show in Finder") { model.showInFinder(game) }
                    .controlSize(.small)
            }
        }
    }

    @ViewBuilder
    private var revisionSection: some View {
        Group {
            if let report = revision {
                VStack(alignment: .leading, spacing: 10) {
                    SectionHeader(title: "Revisions", systemImage: "checkmark.seal")
                    RevisionReportView(
                        report: report,
                        variants: report.switchSuggestions.compactMap { suggestion in
                            model.variant(forGameType: suggestion.gameType, near: game)
                                .map { RevisionVariant(suggestion: suggestion, game: $0) }
                        },
                        onUse: { other in model.showDetail(other) })
                }
            }
        }
        .task(id: game.id + "|" + String(describing: model.availability(for: game))) {
            revision = await model.revisionReport(for: game)
        }
    }

    private func row(_ text: String, symbol: String, color: Color) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: symbol).foregroundStyle(color)
            Text(text)
                .font(.system(size: 13, design: .rounded))
                .foregroundStyle(.white.opacity(0.88))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Per-game settings

    private var settingsBinding: Binding<HypseusSettings> {
        Binding(
            get: { override ?? model.globalSettings },
            set: { newValue in
                override = newValue
                model.setOverride(newValue, for: game.id)
            }
        )
    }

    private var settingsSection: some View {
        DisclosureGroup(isExpanded: $settingsExpanded) {
            VStack(alignment: .leading, spacing: 10) {
                Toggle("Use custom settings for this game", isOn: Binding(
                    get: { override != nil },
                    set: { enabled in
                        if enabled {
                            let seeded = model.globalSettings
                            override = seeded
                            model.setOverride(seeded, for: game.id)
                        } else {
                            override = nil
                            model.setOverride(nil, for: game.id)
                        }
                    }
                ))
                if override != nil {
                    Form {
                        Section("Video") { VideoFields(s: settingsBinding) }
                        Section("Audio") { AudioFields(s: settingsBinding) }
                        Section("Input") { InputFields(s: settingsBinding) }
                        Section("Advanced") { AdvancedFields(s: settingsBinding) }
                    }
                    .formStyle(.columns)
                } else {
                    Text("This game uses your global Hypseus settings.")
                        .font(.system(size: 12, design: .rounded))
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            .padding(.top, 8)
        } label: {
            SectionHeader(title: "Hypseus settings for this game", systemImage: "slider.horizontal.3")
        }
    }

    private func loadOverride() {
        override = model.override(for: game.id)
        settingsExpanded = false
    }
}

// MARK: - Tab bar

private struct DetailTabBar: View {
    @Binding var selection: DetailTab
    let color: Color
    @Namespace private var underline

    var body: some View {
        HStack(spacing: 6) {
            ForEach(DetailTab.allCases) { tab in
                Button {
                    withAnimation(Theme.spring) { selection = tab }
                } label: {
                    VStack(spacing: 7) {
                        HStack(spacing: 6) {
                            Image(systemName: tab.symbol)
                            Text(tab.title)
                        }
                        .font(Theme.label(13, weight: .bold))
                        .foregroundStyle(selection == tab ? Color.white : Theme.textSecondary)

                        ZStack {
                            Rectangle().fill(Color.clear).frame(height: 2)
                            if selection == tab {
                                Rectangle()
                                    .fill(color)
                                    .frame(height: 2)
                                    .neonGlow(color.opacity(0.8), radius: 6)
                                    .matchedGeometryEffect(id: "underline", in: underline)
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(tab.title) tab")
                .accessibilityAddTraits(selection == tab ? [.isButton, .isSelected] : .isButton)
            }
            Spacer(minLength: 0)
        }
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
        .background {
            // ⌥⌘1…6 switch tabs.
            ZStack {
                ForEach(Array(DetailTab.allCases.enumerated()), id: \.element) { index, tab in
                    Button(tab.title) { withAnimation(Theme.spring) { selection = tab } }
                        .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: [.command, .option])
                }
            }
            .opacity(0)
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
        }
    }
}

// MARK: - Notes

private struct NotesTab: View {
    @EnvironmentObject private var model: AppModel
    let game: Game
    let color: Color

    @State private var text = ""
    @State private var loaded = false
    @State private var saveTask: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Your notes", systemImage: "note.text")
            TextEditor(text: $text)
                .font(.system(size: 14, design: .rounded))
                .foregroundStyle(.white)
                .scrollContentBackground(.hidden)
                .padding(10)
                .frame(minHeight: 220)
                .background(Color.black.opacity(0.4), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
                .overlay(alignment: .topLeading) {
                    if text.isEmpty {
                        Text("Cheats, tricks, scores, where you left off…")
                            .font(.system(size: 14, design: .rounded))
                            .foregroundStyle(Theme.textTertiary)
                            .padding(.horizontal, 15)
                            .padding(.vertical, 18)
                            .allowsHitTesting(false)
                    }
                }
                .accessibilityLabel("Notes for \(game.title)")
            Text("Saved automatically.")
                .font(Theme.label(11, weight: .medium))
                .foregroundStyle(Theme.textTertiary)
        }
        .onAppear {
            text = model.userData(for: game).notes
            loaded = true
        }
        .onChange(of: text) { _, newValue in
            guard loaded else { return }
            scheduleSave(newValue)
        }
        .onDisappear { flush() }
    }

    private func scheduleSave(_ value: String) {
        saveTask?.cancel()
        let gameID = game.id
        saveTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard !Task.isCancelled else { return }
            if model.userData(for: gameID).notes != value { model.setNotes(gameID, value) }
        }
    }

    private func flush() {
        saveTask?.cancel()
        saveTask = nil
        guard loaded, model.userData(for: game).notes != text else { return }
        model.setNotes(game, text)
    }
}

// MARK: - Video

private struct PreviewVideoPlayer: View {
    let url: URL
    @State private var player: AVPlayer?

    var body: some View {
        Group {
            if let player {
                VideoPlayer(player: player)
            } else {
                Color.black
            }
        }
        .frame(height: 360)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
        .onAppear { player = AVPlayer(url: url) }
        .onDisappear {
            player?.pause()
            player = nil
        }
        .accessibilityLabel("Preview video")
    }
}

// MARK: - Small building blocks

private struct DetailField<Content: View>: View {
    let label: String
    let content: Content

    init(_ label: String, @ViewBuilder content: () -> Content) {
        self.label = label
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label.uppercased())
                .font(.system(size: 10, weight: .heavy, design: .rounded))
                .tracking(1.1)
                .foregroundStyle(Theme.textTertiary)
            content
                .font(Theme.label(14, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct PillLabel: View {
    let title: String
    let systemImage: String
    let tint: Color
    let isOn: Bool

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: systemImage)
            Text(title)
        }
        .font(Theme.label(13, weight: .bold))
        .foregroundStyle(isOn ? tint : Color.white.opacity(0.9))
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Capsule().fill(isOn ? tint.opacity(0.20) : Color.white.opacity(0.09)))
        .overlay(Capsule().strokeBorder(isOn ? tint.opacity(0.7) : Color.white.opacity(0.16), lineWidth: 1))
        .contentShape(Capsule())
    }
}

private struct PillButton: View {
    let title: String
    let systemImage: String
    var tint: Color = .white
    var isOn = false
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            PillLabel(title: title, systemImage: systemImage, tint: tint, isOn: isOn)
                .scaleEffect(hovering ? 1.04 : 1)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(Theme.quick, value: hovering)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
