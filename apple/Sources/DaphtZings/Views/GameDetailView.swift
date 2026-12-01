import SwiftUI
import AppKit
import DaphtZingsCore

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

struct GameDetailView: View {
    @EnvironmentObject private var model: AppModel
    let game: Game

    @State private var override: HypseusSettings?
    @State private var settingsExpanded = false

    var body: some View {
        let color = game.category.themeColor
        let availability = model.availability(for: game)

        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                hero(color: color)

                VStack(alignment: .leading, spacing: 22) {
                    playRow(availability: availability, color: color)
                    availabilitySection(availability)
                    historySection(color: color)
                    linksSection
                    versionsSection
                    settingsSection
                }
                .padding(.horizontal, 22)
                .padding(.bottom, 30)
            }
        }
        .scrollIndicators(.hidden)
        .overlay(alignment: .topLeading) {
            // Escape closes the panel.
            Button("Close") { model.closeDetail() }
                .keyboardShortcut(.cancelAction)
                .frame(width: 0, height: 0)
                .opacity(0)
                .accessibilityHidden(true)
        }
        .onAppear { loadOverride() }
        .onChange(of: game.id) { _, _ in loadOverride() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Details for \(game.title)")
    }

    // MARK: Hero

    private func hero(color: Color) -> some View {
        ZStack(alignment: .bottomLeading) {
            GameArt(game: game, url: heroArtURL)
                .frame(height: 230)
                .overlay(
                    LinearGradient(colors: [.clear, Color.black.opacity(0.88)], startPoint: .center, endPoint: .bottom)
                )

            VStack(alignment: .leading, spacing: 8) {
                Text(game.title)
                    .font(Theme.display(30))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                    .neonGlow(color.opacity(0.7), radius: 10)
                HStack(spacing: 8) {
                    CategoryChip(category: game.category)
                    Text(metaLine)
                        .font(Theme.label(13, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
                HStack(spacing: 14) {
                    Label(controlsLabel, systemImage: controlsSymbol)
                    Label(game.players == 1 ? "1 player" : "\(game.players) players", systemImage: "person.2.fill")
                    Label(game.engine.rawValue.capitalized, systemImage: "cpu")
                }
                .font(Theme.label(12, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 16)
        }
        .overlay(alignment: .topTrailing) {
            IconButton(systemImage: "xmark", label: "Close details") { model.closeDetail() }
                .padding(14)
        }
    }

    private var heroArtURL: URL? {
        let a = model.assets(for: game)
        return a.marquee ?? a.title ?? a.fanart ?? a.snap ?? a.boxart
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

    // MARK: Play

    private func playRow(availability: Availability, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                GlowButton(title: model.runningGameID == game.id ? "Running…" : "Play",
                           systemImage: "play.fill", color: color) {
                    model.play(game)
                }
                .disabled(!availability.isPlayable || model.runningGameID != nil)
                AvailabilityBadge(availability: availability)
                Spacer(minLength: 0)
            }
            if !availability.isPlayable {
                Text("Can’t play yet: \(availability.label.lowercased()).")
                    .font(Theme.label(12, weight: .medium))
                    .foregroundStyle(availability.badgeColor)
            }
            if !game.summary.isEmpty {
                Text(game.summary)
                    .font(.system(size: 14, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let origin = game.origin, !origin.isEmpty {
                Text(origin)
                    .font(.system(size: 12, design: .rounded))
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: Availability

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
                }
                .controlSize(.small)
            } else if availability.isPlayable {
                Button("Show in Finder") { model.showInFinder(game) }
                    .controlSize(.small)
            }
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

    // MARK: History

    @ViewBuilder
    private func historySection(color: Color) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "History", systemImage: "book")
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
                                .foregroundStyle(.white.opacity(0.86))
                                .lineSpacing(3)
                                .fixedSize(horizontal: false, vertical: true)
                        case .bullets(let items):
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                                        Text("•").foregroundStyle(color)
                                        Text(inline(item))
                                            .font(.system(size: 14, design: .serif))
                                            .foregroundStyle(.white.opacity(0.86))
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

    // MARK: Links

    private var allLinks: [GameLink] {
        var seen = Set<String>()
        var result: [GameLink] = []
        let sources = model.history(for: game)?.sources ?? []
        for link in game.links + sources where seen.insert(link.url).inserted {
            result.append(link)
        }
        return result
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

    // MARK: Versions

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
                        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Open \(other.title)")
                }
            }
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
