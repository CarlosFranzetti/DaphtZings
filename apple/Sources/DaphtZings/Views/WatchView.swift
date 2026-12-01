import SwiftUI
import AppKit
import DaphtZingsCore

// MARK: - Model

/// Local state for the Watch tab. Created per game detail view; holds no app-wide state.
@Observable @MainActor
final class WatchModel {
    private(set) var game: Game?
    private(set) var curated: [GameVideo] = []
    private(set) var userLinks: [GameVideo] = []
    private(set) var selection: GameVideo?
    private(set) var errorCode: Int?
    private(set) var errorDetail: String?
    private(set) var isPlaying = false
    private(set) var retryToken = 0
    var inputError: String?

    let controller = WatchPlayerController()

    nonisolated init() {}

    func load(game: Game, paths: LibraryPaths) {
        let changedGame = self.game?.id != game.id
        self.game = game
        GameVideos.configure(paths: paths)
        curated = GameVideos.curated(for: game)
        userLinks = GameVideos.userLinks(for: game)
        if changedGame {
            selection = nil
            errorCode = nil
            errorDetail = nil
            isPlaying = false
            inputError = nil
        }
    }

    var hasAnyVideo: Bool { !curated.isEmpty || !userLinks.isEmpty }

    func isSelected(_ video: GameVideo) -> Bool {
        return selection?.id == video.id && selection?.isUserLink == video.isUserLink
    }

    func select(_ video: GameVideo) {
        if isSelected(video), errorCode == nil { return }
        selection = video
        errorDetail = nil
        isPlaying = false
        // Known non-embeddable videos skip the embed and go straight to "Watch on YouTube".
        errorCode = (video.embeddable == false) ? 101 : nil
    }

    func retry() {
        errorCode = nil
        errorDetail = nil
        retryToken += 1
    }

    func handle(_ event: WatchPlayerEvent) {
        switch event {
        case .ready:
            break
        case .state(let state):
            isPlaying = (state == 1)
        case .error(let code):
            errorCode = code
            isPlaying = false
        case .title(let title):
            learnTitle(title)
        case .apiError:
            break // The iframe still plays; only error detection and titles are unavailable.
        case .loadFailed(let message):
            errorCode = 0
            errorDetail = message
            isPlaying = false
        }
    }

    var errorMessage: String {
        if let code = errorCode, code > 0 { return YouTubeEmbed.errorMessage(code: code) }
        return errorDetail ?? "The player couldn’t load. Check your internet connection."
    }

    /// Embedding errors can't be fixed by retrying; transient ones can.
    var canRetry: Bool {
        guard let code = errorCode else { return false }
        return !YouTubeEmbed.isEmbeddingBlocked(errorCode: code) && code != 100 && code != 2
    }

    func openOnYouTube(_ video: GameVideo? = nil) {
        guard let url = (video ?? selection)?.watchURL else { return }
        NSWorkspace.shared.open(url)
    }

    // MARK: User links

    /// Parses and stores a pasted link. Returns true on success.
    @discardableResult
    func addLink(_ text: String) -> Bool {
        guard let game else { return false }
        guard let link = YouTubeLink.parse(text) else {
            inputError = "That doesn’t look like a YouTube video link."
            return false
        }
        do {
            _ = try GameVideos.userStore.add(link, to: game.id)
        } catch {
            inputError = "Couldn’t save the link: \(error.localizedDescription)"
            return false
        }
        inputError = nil
        userLinks = GameVideos.userLinks(for: game)
        if let added = userLinks.first(where: { $0.id == link.id }) { select(added) }
        return true
    }

    func remove(_ video: GameVideo) {
        guard let game, video.isUserLink else { return }
        do { try GameVideos.userStore.remove(youtubeId: video.id, from: game.id) } catch {
            inputError = "Couldn’t update your links: \(error.localizedDescription)"
        }
        userLinks = GameVideos.userLinks(for: game)
        if isSelected(video) { selection = nil; errorCode = nil; isPlaying = false }
    }

    func move(_ video: GameVideo, by offset: Int) {
        guard let game, let index = userLinks.firstIndex(where: { $0.id == video.id }) else { return }
        let target = index + offset
        guard userLinks.indices.contains(target) else { return }
        do { try GameVideos.userStore.move(from: index, to: target, in: game.id) } catch {
            inputError = "Couldn’t reorder: \(error.localizedDescription)"
        }
        userLinks = GameVideos.userLinks(for: game)
    }

    private func learnTitle(_ title: String) {
        guard let game, let current = selection, current.isUserLink else { return }
        let stored = GameVideos.userStore.videos(for: game.id).first { $0.youtubeId == current.id }?.title
        guard stored != title else { return }
        try? GameVideos.userStore.setTitle(title, youtubeId: current.id, for: game.id)
        userLinks = GameVideos.userLinks(for: game)
        selection = userLinks.first { $0.id == current.id } ?? current
    }
}

// MARK: - View

struct WatchView: View {
    @EnvironmentObject private var appModel: AppModel
    let game: Game
    var accent: Color = .cyan

    @State private var watch = WatchModel()
    @State private var input = ""
    @FocusState private var playerFocused: Bool

    private let youTubeRed = Color(red: 1.0, green: 0.30, blue: 0.30)

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            playerSection
            curatedSection
            userLinksSection
            Text("Videos play through YouTube’s official embedded player. Nothing is downloaded or saved by DaphtZings.")
                .font(Theme.label(11, weight: .medium))
                .foregroundStyle(Theme.textTertiary)
        }
        .onAppear { watch.load(game: game, paths: appModel.paths) }
        .onChange(of: game.id) { _, _ in
            input = ""
            watch.load(game: game, paths: appModel.paths)
        }
    }

    // MARK: Player

    @ViewBuilder
    private var playerSection: some View {
        if let selection = watch.selection {
            VStack(alignment: .leading, spacing: 10) {
                ZStack {
                    Color.black
                    if watch.errorCode != nil {
                        fallback(for: selection)
                    } else {
                        YouTubeEmbedView(videoID: selection.id, startSeconds: selection.startSeconds)
                            .attach(watch.controller)
                            .onPlayerEvent { watch.handle($0) }
                            .reloading(watch.retryToken)
                    }
                }
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
                .shadow(color: accent.opacity(0.25), radius: 18)
                .focusable()
                .focusEffectDisabled()
                .focused($playerFocused)
                .onKeyPress("f") {
                    watch.controller.toggleFullscreen()
                    return .handled
                }
                .accessibilityLabel("Video player: \(selection.title)")

                playerToolbar(selection)
            }
        } else if watch.hasAnyVideo {
            placeholder(symbol: "play.rectangle", text: "Pick a video below to watch it here.")
        } else {
            placeholder(symbol: "video.slash",
                        text: "No curated videos for this title yet. Paste a YouTube link below to add your own.")
        }
    }

    private func playerToolbar(_ selection: GameVideo) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(selection.title)
                    .font(Theme.label(14, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                if let channel = selection.channel {
                    Text(channel)
                        .font(Theme.label(12, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            Spacer(minLength: 8)
            if watch.errorCode == nil {
                WatchPill(title: watch.isPlaying ? "Pause" : "Play",
                          systemImage: watch.isPlaying ? "pause.fill" : "play.fill", tint: accent) {
                    watch.controller.togglePlayPause()
                }
                WatchPill(title: "Fullscreen", systemImage: "arrow.up.left.and.arrow.down.right", tint: .white) {
                    watch.controller.toggleFullscreen()
                }
                .help("Toggle fullscreen (F while the player area is focused)")
            }
            WatchPill(title: "Watch on YouTube", systemImage: "arrow.up.right.square", tint: youTubeRed) {
                watch.openOnYouTube()
            }
        }
    }

    private func fallback(for selection: GameVideo) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "play.slash.fill")
                .font(.system(size: 30))
                .foregroundStyle(Theme.textTertiary)
            Text(watch.errorMessage)
                .font(Theme.label(13, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            HStack(spacing: 10) {
                GlowButton(title: "Watch on YouTube", systemImage: "arrow.up.right.square", color: youTubeRed) {
                    watch.openOnYouTube(selection)
                }
                if watch.canRetry {
                    GlowButton(title: "Try again", systemImage: "arrow.clockwise", color: .white, prominent: false) {
                        watch.retry()
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.white.opacity(0.04))
    }

    private func placeholder(symbol: String, text: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 30))
                .foregroundStyle(Theme.textTertiary)
            Text(text)
                .font(Theme.label(13, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
        .background(Color.black.opacity(0.30), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
    }

    // MARK: Lists

    @ViewBuilder
    private var curatedSection: some View {
        if !watch.curated.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "Gameplay videos", systemImage: "play.rectangle.on.rectangle")
                ForEach(watch.curated) { video in
                    WatchVideoRow(video: video, selected: watch.isSelected(video), accent: accent,
                                  onPlay: { watch.select(video) },
                                  onOpen: { watch.openOnYouTube(video) })
                }
            }
        }
    }

    private var userLinksSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Your links", systemImage: "link")
            HStack(spacing: 8) {
                TextField("Paste a YouTube link…", text: $input)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13, design: .rounded))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .onSubmit(submit)
                    .accessibilityLabel("YouTube link")
                WatchPill(title: "Paste", systemImage: "doc.on.clipboard", tint: .white) {
                    if let text = NSPasteboard.general.string(forType: .string) {
                        input = text.trimmingCharacters(in: .whitespacesAndNewlines)
                        submit()
                    }
                }
                WatchPill(title: "Add", systemImage: "plus", tint: accent, action: submit)
            }
            if let error = watch.inputError {
                Text(error)
                    .font(Theme.label(12, weight: .medium))
                    .foregroundStyle(Color(red: 1.0, green: 0.55, blue: 0.45))
            }
            ForEach(watch.userLinks) { video in
                WatchVideoRow(video: video, selected: watch.isSelected(video), accent: accent,
                              onPlay: { watch.select(video) },
                              onOpen: { watch.openOnYouTube(video) },
                              onMove: { watch.move(video, by: $0) },
                              onRemove: { watch.remove(video) },
                              canMoveUp: watch.userLinks.first?.id != video.id,
                              canMoveDown: watch.userLinks.last?.id != video.id)
            }
        }
    }

    private func submit() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if watch.addLink(text) { input = "" }
    }
}

// MARK: - Rows and small controls

private struct WatchVideoRow: View {
    let video: GameVideo
    let selected: Bool
    let accent: Color
    let onPlay: () -> Void
    let onOpen: () -> Void
    var onMove: ((Int) -> Void)? = nil
    var onRemove: (() -> Void)? = nil
    var canMoveUp = false
    var canMoveDown = false

    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onPlay) {
                HStack(spacing: 12) {
                    Image(systemName: selected ? "play.circle.fill" : "play.circle")
                        .font(.system(size: 22))
                        .foregroundStyle(selected ? accent : Theme.textSecondary)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(video.title)
                            .font(Theme.label(13, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Text(subtitle)
                            .font(Theme.label(11, weight: .medium))
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                        if !badges.isEmpty {
                            FlowLayout(spacing: 6) {
                                ForEach(badges, id: \.text) { badge in
                                    TagChip(text: badge.text, color: badge.color)
                                }
                            }
                        }
                        if let condition = video.condition, !condition.isEmpty {
                            Text(condition)
                                .font(Theme.label(11, weight: .medium))
                                .foregroundStyle(Theme.textTertiary)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Play \(video.title)")

            if let onMove {
                IconButton(systemImage: "chevron.up", label: "Move up") { onMove(-1) }
                    .disabled(!canMoveUp)
                    .opacity(canMoveUp ? 1 : 0.3)
                IconButton(systemImage: "chevron.down", label: "Move down") { onMove(1) }
                    .disabled(!canMoveDown)
                    .opacity(canMoveDown ? 1 : 0.3)
            }
            IconButton(systemImage: "arrow.up.right.square", label: "Watch on YouTube", action: onOpen)
            if let onRemove {
                IconButton(systemImage: "trash", label: "Remove link", color: Color(red: 1.0, green: 0.45, blue: 0.40), action: onRemove)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Color.white.opacity(selected ? 0.13 : (hovering ? 0.10 : 0.06)),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(selected ? accent.opacity(0.7) : Color.clear, lineWidth: 1.5))
        .onHover { hovering = $0 }
        .animation(Theme.quick, value: hovering)
    }

    private var subtitle: String {
        var parts: [String] = []
        if let channel = video.channel { parts.append(channel) }
        if let duration = VideoFormat.duration(video.durationSec) { parts.append(duration) }
        if let start = video.startSeconds, let text = VideoFormat.duration(start) { parts.append("starts at \(text)") }
        if video.isUserLink { parts.append("youtu.be/\(video.id)") }
        return parts.joined(separator: " · ")
    }

    private struct Badge { let text: String; let color: Color }

    private var badges: [Badge] {
        var result: [Badge] = []
        if let kind = video.kindLabel { result.append(Badge(text: kind, color: accent)) }
        if video.complete { result.append(Badge(text: "Complete", color: Color(red: 0.40, green: 0.85, blue: 0.60))) }
        if let version = video.versionLabel {
            result.append(Badge(text: version, color: video.isArcadeVersion ? Color(red: 1.0, green: 0.78, blue: 0.30) : .white))
        }
        if video.embeddable == false {
            result.append(Badge(text: "Opens on YouTube", color: Color(red: 1.0, green: 0.45, blue: 0.40)))
        }
        return result
    }
}

private struct WatchPill: View {
    let title: String
    let systemImage: String
    var tint: Color = .white
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                Text(title)
            }
            .font(Theme.label(12, weight: .bold))
            .foregroundStyle(tint)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(tint.opacity(0.14), in: Capsule())
            .overlay(Capsule().strokeBorder(tint.opacity(0.35), lineWidth: 1))
            .fixedSize()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}
