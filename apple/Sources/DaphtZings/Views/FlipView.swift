import SwiftUI
import AppKit
import AVFoundation
import DaphtZingsCore

// MARK: - Scroll wheel / trackpad navigation

@MainActor
final class ScrollWheelMonitor {
    private var token: Any?
    private var handler: (@MainActor (Int) -> Void)?
    private var accumulator: CGFloat = 0
    private var lastStep = Date.distantPast

    func start(_ handler: @escaping @MainActor (Int) -> Void) {
        stop()
        self.handler = handler
        token = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            MainActor.assumeIsolated { self?.process(event) }
            return event
        }
    }

    func stop() {
        if let token { NSEvent.removeMonitor(token) }
        token = nil
        handler = nil
        accumulator = 0
    }

    private func process(_ event: NSEvent) {
        guard event.window?.isMainWindow == true, event.momentumPhase.isEmpty else { return }
        if event.phase.contains(.began) { accumulator = 0 }
        let dx = event.scrollingDeltaX, dy = event.scrollingDeltaY
        accumulator += -(abs(dx) > abs(dy) ? dx : dy)
        let threshold: CGFloat = event.hasPreciseScrollingDeltas ? 48 : 3
        guard abs(accumulator) >= threshold else { return }
        let now = Date()
        if now.timeIntervalSince(lastStep) > 0.06 {
            handler?(accumulator > 0 ? 1 : -1)
            lastStep = now
        }
        accumulator = 0
    }
}

// MARK: - Looping muted video

struct LoopingVideoView: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> PlayerLayerView {
        let view = PlayerLayerView()
        view.configure(url: url)
        return view
    }

    func updateNSView(_ view: PlayerLayerView, context: Context) {
        if view.currentURL != url { view.configure(url: url) }
    }

    static func dismantleNSView(_ view: PlayerLayerView, coordinator: ()) {
        view.stop()
    }
}

final class PlayerLayerView: NSView {
    private let playerLayer = AVPlayerLayer()
    private var player: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private(set) var currentURL: URL?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        playerLayer.videoGravity = .resizeAspectFill
        layer?.addSublayer(playerLayer)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        playerLayer.frame = bounds
        CATransaction.commit()
    }

    func configure(url: URL) {
        stop()
        currentURL = url
        let queue = AVQueuePlayer()
        queue.isMuted = true
        queue.volume = 0
        let item = AVPlayerItem(url: url)
        looper = AVPlayerLooper(player: queue, templateItem: item)
        player = queue
        playerLayer.player = queue
        queue.play()
    }

    func stop() {
        player?.pause()
        looper?.disableLooping()
        looper = nil
        playerLayer.player = nil
        player = nil
        currentURL = nil
    }
}

// MARK: - Flip view

struct FlipView: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage("uiSounds") private var uiSounds = true

    @State private var focusIndex = 0
    @State private var dragOffset: CGFloat = 0
    @State private var videoURL: URL?
    @State private var scrollMonitor = ScrollWheelMonitor()
    @State private var flipSound: NSSound? = NSSound(named: NSSound.Name("Tink"))
    @FocusState private var hasFocus: Bool

    var body: some View {
        let games = model.filteredGames
        let idx = clamped(focusIndex, count: games.count)
        let focused: Game? = games.isEmpty ? nil : games[idx]

        GeometryReader { geo in
            ZStack {
                FlipBackground(game: focused, assets: focused.map { model.assets(for: $0) })

                if let focused {
                    VStack(spacing: 0) {
                        carousel(games: games, idx: idx, size: geo.size)
                            .frame(height: max(260, geo.size.height * 0.50))
                        FlipInfo(game: focused)
                            .padding(.top, 6)
                            .frame(maxWidth: 780)
                        Spacer(minLength: 0)
                        Text("\(idx + 1) / \(games.count)   ·   ← → to browse   ·   Return to play   ·   Space for info")
                            .font(Theme.label(11, weight: .medium))
                            .foregroundStyle(Theme.textTertiary)
                            .padding(.bottom, 12)
                            .accessibilityHidden(true)
                    }
                } else {
                    emptyState
                }
            }
        }
        .focusable()
        .focused($hasFocus)
        .focusEffectDisabled()
        .onKeyPress(phases: [.down, .repeat]) { press in handleKey(press) }
        .onAppear {
            syncFromSelection()
            hasFocus = true
            let m = model
            let binding = $focusIndex
            scrollMonitor.start { delta in
                guard m.detailGameID == nil, m.viewMode == .flip else { return }
                let count = m.filteredGames.count
                guard count > 0 else { return }
                let next = min(max(binding.wrappedValue + delta, 0), count - 1)
                if next != binding.wrappedValue {
                    withAnimation(Theme.flip) { binding.wrappedValue = next }
                }
            }
        }
        .onDisappear { scrollMonitor.stop() }
        .onChange(of: focusIndex) { _, _ in
            let games = model.filteredGames
            guard !games.isEmpty else { return }
            model.selection = games[clamped(focusIndex, count: games.count)].id
            if uiSounds, let sound = flipSound {
                sound.stop()
                sound.volume = 0.22
                sound.play()
            }
        }
        .onChange(of: model.filteredGames.count) { _, newCount in
            focusIndex = clamped(focusIndex, count: newCount)
        }
        .onChange(of: model.selection) { _, _ in syncFromSelection() }
        .onChange(of: model.contentFocusToken) { _, _ in hasFocus = true }
        .task(id: focused?.id) { await refreshVideo(for: focused) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Flip view")
    }

    /// Plays the focused game's preview clip after a short dwell so fast browsing doesn't thrash AVPlayer.
    private func refreshVideo(for game: Game?) async {
        videoURL = nil
        guard let game else { return }
        try? await Task.sleep(nanoseconds: 600_000_000)
        guard !Task.isCancelled else { return }
        videoURL = model.assets(for: game).previewVideo
    }

    // MARK: Carousel

    private func carousel(games: [Game], idx: Int, size: CGSize) -> some View {
        let cardW = min(size.width * 0.34, 470)
        let cardH = cardW / 1.5
        let pitch = cardW * 0.64
        let position = Double(idx) - Double(dragOffset / pitch)
        let lo = max(0, idx - 7)
        let hi = min(games.count - 1, idx + 7)

        return ZStack {
            ForEach(Array(lo...hi), id: \.self) { i in
                FlipCard(
                    game: games[i],
                    artURL: cardArt(for: games[i]),
                    videoURL: i == idx ? videoURL : nil,
                    distance: Double(i) - position,
                    cardWidth: cardW,
                    cardHeight: cardH,
                    pitch: pitch,
                    isFocused: i == idx
                )
                .onTapGesture(count: 2) {
                    if i == idx { model.play(games[i]) } else { jump(to: i) }
                }
                .onTapGesture {
                    if i == idx { model.showDetail(games[i]) } else { jump(to: i) }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 10)
                .onChanged { dragOffset = $0.translation.width }
                .onEnded { value in
                    let steps = Int((-value.predictedEndTranslation.width / pitch).rounded())
                    let next = clamped(idx + steps, count: games.count)
                    withAnimation(Theme.flip) {
                        focusIndex = next
                        dragOffset = 0
                    }
                }
        )
    }

    private func cardArt(for game: Game) -> URL? {
        let a = model.assets(for: game)
        return a.marquee ?? a.title ?? a.snap ?? a.boxart ?? a.fanart
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "magnifyingglass").font(.system(size: 44)).foregroundStyle(Theme.textTertiary)
            Text("No games match").font(Theme.display(28)).foregroundStyle(.white)
            Text("Try a different search or clear the filters.")
                .foregroundStyle(Theme.textSecondary)
            GlowButton(title: "Clear filters", systemImage: "xmark.circle", color: .cyan, prominent: false) {
                model.searchText = ""
                model.filter = GameFilter()
            }
        }
    }

    // MARK: Navigation

    private func clamped(_ value: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        return min(max(value, 0), count - 1)
    }

    private func jump(to index: Int) {
        let count = model.filteredGames.count
        withAnimation(Theme.flip) { focusIndex = clamped(index, count: count) }
    }

    private func move(by delta: Int) { jump(to: focusIndex + delta) }

    private func syncFromSelection() {
        let games = model.filteredGames
        guard let id = model.selection, let i = games.firstIndex(where: { $0.id == id }), i != focusIndex else {
            focusIndex = clamped(focusIndex, count: games.count)
            return
        }
        focusIndex = i
    }

    private func handleKey(_ press: KeyPress) -> KeyPress.Result {
        guard model.detailGameID == nil else { return .ignored }
        let games = model.filteredGames
        guard !games.isEmpty else { return .ignored }
        let current = games[clamped(focusIndex, count: games.count)]

        switch press.key {
        case .leftArrow: move(by: -1); return .handled
        case .rightArrow: move(by: 1); return .handled
        case .pageUp: move(by: -8); return .handled
        case .pageDown: move(by: 8); return .handled
        case .home: jump(to: 0); return .handled
        case .end: jump(to: games.count - 1); return .handled
        case .return:
            model.play(current)
            return .handled
        case .space:
            model.showDetail(current)
            return .handled
        default:
            // Type-ahead: jump to the next title starting with the typed character.
            guard let ch = press.characters.lowercased().first, ch.isLetter || ch.isNumber else { return .ignored }
            let start = clamped(focusIndex, count: games.count)
            let order = Array(games.indices.dropFirst(start + 1)) + Array(games.indices.prefix(start + 1))
            if let hit = order.first(where: { games[$0].title.lowercased().hasPrefix(String(ch)) }) {
                jump(to: hit)
                return .handled
            }
            return .ignored
        }
    }
}

// MARK: - Background

private struct FlipBackground: View {
    let game: Game?
    let assets: GameAssets?

    var body: some View {
        ZStack {
            DaphtBackground(tint: game?.category.themeColor)
            if let game, let url = backgroundURL {
                AsyncFileImage(url: url) { Color.clear }
                    .scaleEffect(1.2)
                    .blur(radius: 48)
                    .opacity(0.55)
                    .overlay(Color.black.opacity(0.35))
                    .id(game.id)
                    .transition(.opacity)
            }
            LinearGradient(colors: [.clear, Color.black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
        }
        .clipped()
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.45), value: game?.id)
        .accessibilityHidden(true)
    }

    private var backgroundURL: URL? {
        guard let a = assets else { return nil }
        return a.background ?? a.fanart ?? a.snap ?? a.title ?? a.boxart ?? a.marquee
    }
}

// MARK: - Card

private struct FlipCard: View {
    let game: Game
    let artURL: URL?
    let videoURL: URL?
    let distance: Double
    let cardWidth: CGFloat
    let cardHeight: CGFloat
    let pitch: CGFloat
    let isFocused: Bool

    var body: some View {
        let a = abs(distance)
        let sign: Double = distance < 0 ? -1 : 1
        let x: CGFloat = a <= 1 ? CGFloat(distance) * pitch : CGFloat(sign) * (pitch + CGFloat(a - 1) * cardWidth * 0.28)
        let angle = -max(-1.0, min(1.0, distance)) * 52
        let scale = max(0.55, 1 - min(a, 1) * 0.2 - max(a - 1, 0) * 0.07)
        let opacity = max(0, 1 - max(a - 1, 0) * 0.28 - min(a, 1) * 0.1)
        let color = game.category.themeColor

        ZStack {
            GameArt(game: game, url: artURL)
            if isFocused, let videoURL {
                LoopingVideoView(url: videoURL)
                    .transition(.opacity)
            }
            LinearGradient(colors: [.white.opacity(0.14), .clear], startPoint: .topLeading, endPoint: .center)
                .allowsHitTesting(false)
        }
        .frame(width: cardWidth, height: cardHeight)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(color.opacity(isFocused ? 0.95 : 0.35), lineWidth: isFocused ? 2.5 : 1)
        )
        .shadow(color: color.opacity(isFocused ? 0.55 : 0.12), radius: isFocused ? 34 : 10, y: 10)
        .animation(.easeInOut(duration: 0.35), value: videoURL)
        .scaleEffect(scale)
        .rotation3DEffect(.degrees(angle), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
        .offset(x: x)
        .opacity(opacity)
        .zIndex(-a)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(game.title), \(game.category.displayName)")
        .accessibilityAddTraits(isFocused ? [.isButton, .isSelected] : .isButton)
    }
}

// MARK: - Info

private struct FlipInfo: View {
    @EnvironmentObject private var model: AppModel
    let game: Game

    var body: some View {
        let color = game.category.themeColor
        let availability = model.availability(for: game)

        VStack(spacing: 10) {
            titleView(color: color)

            HStack(spacing: 10) {
                Text(metaLine)
                    .font(Theme.label(14, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
                CategoryChip(category: game.category)
                AvailabilityBadge(availability: availability)
            }

            Text(game.summary)
                .font(.system(size: 14, weight: .regular, design: .rounded))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .frame(maxWidth: 620)

            HStack(spacing: 14) {
                GlowButton(title: model.runningGameID == game.id ? "Running…" : "Play", systemImage: "play.fill", color: color) {
                    model.play(game)
                }
                .disabled(!availability.isPlayable || model.runningGameID != nil)
                .help(availability.isPlayable ? "Play \(game.title)" : availability.label)

                GlowButton(title: "Info", systemImage: "info.circle", color: color, prominent: false) {
                    model.showDetail(game)
                }
            }
            .padding(.top, 4)
        }
        .id(game.id)
        .transition(.opacity)
        .animation(.easeInOut(duration: 0.25), value: game.id)
    }

    private var metaLine: String {
        [game.year.map(String.init), game.maker].compactMap { $0 }.joined(separator: " · ")
    }

    /// The clear logo when we have one, otherwise the title set in the display font.
    @ViewBuilder
    private func titleView(color: Color) -> some View {
        let text = Text(game.title)
            .font(Theme.display(44))
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .neonGlow(color.opacity(0.8), radius: 14)
        if let logo = model.assets(for: game).logo {
            AsyncFileImage(url: logo, contentMode: .fit) { text }
                .frame(maxWidth: 520)
                .frame(height: 96)
                .shadow(color: .black.opacity(0.65), radius: 10, y: 4)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(game.title)
                .accessibilityAddTraits(.isHeader)
        } else {
            text.accessibilityAddTraits(.isHeader)
        }
    }
}
