import AppKit
import SceneKit
import SwiftUI
import DaphtZingsCore

// MARK: - SCNView subclass (input, display link)

/// Ground-plane controls only: drag left/right to turn, WASD/arrows/QE to move and turn. No mouse capture.
@MainActor
final class ArcadeSCNView: SCNView {
    weak var player: PlayerController?
    var onFrame: ((CGFloat) -> Void)?
    var onTeardown: (() -> Void)?
    /// Session-level keys (Watch mode). Return true to consume the key.
    var onKey: ((UInt16, Bool) -> Bool)?
    /// Strong reference: `SCNView.delegate` is weak.
    var renderDriver: ArcadeRenderDriver?

    private var displayLinkObject: CADisplayLink?
    private var lastStamp: CFTimeInterval = 0

    override var acceptsFirstResponder: Bool { true }
    override func becomeFirstResponder() -> Bool { true }
    override func resignFirstResponder() -> Bool {
        player?.releaseAllKeys()
        return true
    }

    // MARK: Lifecycle

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            DispatchQueue.main.async { [weak self] in
                guard let self, let w = self.window else { return }
                w.makeFirstResponder(self)
            }
            startLink()
        } else {
            stopLink()
            player?.releaseAllKeys()
        }
    }

    private func startLink() {
        guard displayLinkObject == nil else { return }
        let link = displayLink(target: self, selector: #selector(step(_:)))
        // Movement and patrons run in the render loop; this link only drives focus, streaming, lights and the HUD.
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        link.add(to: .main, forMode: .common)
        displayLinkObject = link
        lastStamp = 0
    }

    private func stopLink() {
        displayLinkObject?.invalidate()
        displayLinkObject = nil
    }

    @objc private func step(_ link: CADisplayLink) {
        let now = link.timestamp
        let dt = lastStamp == 0 ? 1.0 / 60.0 : min(now - lastStamp, 1.0 / 20.0)
        lastStamp = now
        onFrame?(CGFloat(dt))
    }

    func shutdown() {
        stopLink()
        onTeardown?()
    }

    // MARK: Mouse: click-drag left/right turns

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        player?.beginDrag()
    }

    override func mouseUp(with event: NSEvent) {
        player?.endDrag()
    }

    override func mouseDragged(with event: NSEvent) {
        player?.addTurn(dx: event.deltaX, viewWidth: bounds.width)
    }

    override func rightMouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        player?.beginDrag()
    }

    override func rightMouseUp(with event: NSEvent) {
        player?.endDrag()
    }

    override func rightMouseDragged(with event: NSEvent) {
        player?.addTurn(dx: event.deltaX, viewWidth: bounds.width)
    }

    // MARK: Keyboard

    override func keyDown(with event: NSEvent) {
        if onKey?(event.keyCode, event.isARepeat) == true { return }
        if player?.keyDown(event.keyCode, isRepeat: event.isARepeat) != true {
            super.keyDown(with: event)
        }
    }

    override func keyUp(with event: NSEvent) {
        if player?.keyUp(event.keyCode) != true {
            super.keyUp(with: event)
        }
    }

}

// MARK: - Render-loop driver

/// SceneKit calls `renderer(_:updateAtTime:)` on its render thread right before drawing each frame. Player
/// movement and patrons are simulated here with the real, clamped frame delta, so motion is frame-rate
/// independent and in lock-step with the picture. Both objects are lock-protected and nonisolated.
final class ArcadeRenderDriver: NSObject, SCNSceneRendererDelegate, @unchecked Sendable {
    private let player: PlayerController
    private let patrons: PatronSystem
    private var lastTime: TimeInterval = 0     // render thread only

    init(player: PlayerController, patrons: PatronSystem) {
        self.player = player
        self.patrons = patrons
        super.init()
    }

    nonisolated func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
        let dt: CGFloat
        if lastTime == 0 {
            dt = 1.0 / 120.0
        } else {
            dt = CGFloat(min(max(time - lastTime, 0.0005), 1.0 / 30.0))
        }
        lastTime = time
        SCNTransaction.begin()
        SCNTransaction.disableActions = true
        let p = player.update(dt: dt)
        patrons.update(dt: dt, player: p)
        SCNTransaction.commit()
    }
}

// MARK: - Minimap state (updated a few times a second, not every frame)

@MainActor
final class ArcadeMapState: ObservableObject {
    @Published var x: CGFloat = 0
    @Published var z: CGFloat = 0
    @Published var yaw: CGFloat = .pi
    @Published var patrons: [CGPoint] = []
}

// MARK: - Session (scene + controller + HUD state)

@MainActor
final class ArcadeSession: ObservableObject {
    struct FocusInfo: Equatable {
        var id: String
        var title: String
        var subtitle: String
        var category: GameCategory
        var categoryName: String
        var availability: String
        var playable: Bool
    }

    let model: AppModel
    let arcade: ArcadeScene
    let player: PlayerController
    let map = ArcadeMapState()

    @Published private(set) var focus: FocusInfo?
    @Published private(set) var layout: ArcadeLayout
    @Published private(set) var quality: ArcadeQuality
    @Published private(set) var showsStats = false

    // Watch mode ("Watch on the machine"): the camera parks in front of a cabinet and a YouTube embed is laid
    // exactly over its CRT.
    struct WatchState: Equatable {
        var videos: [GameVideo]
        var index = 0
        var settled = false
        var blocked = false
        var current: GameVideo { videos[min(index, videos.count - 1)] }
    }
    @Published private(set) var watch: WatchState?
    @Published private(set) var watchRect: CGRect = .zero
    @Published private(set) var watchFullscreen = false
    @Published private(set) var toast: String?
    @Published private(set) var reloadToken = 0
    let watchController = WatchPlayerController()
    private var watchCabinet: CabinetNode?
    private var watchClock: CGFloat = 0
    private var keyMonitor: Any?
    private var toastTask: Task<Void, Never>?
    private var snapshotStarted = false

    private weak var view: ArcadeSCNView?
    private var focusIndex: Int?
    private var streamClock: CGFloat = 1
    private var mapClock: CGFloat = 1

    init(model: AppModel) {
        self.model = model
        let q = ArcadeQuality.stored
        quality = q
        let scene = ArcadeScene(games: model.filteredGames, quality: q)
        arcade = scene
        layout = scene.layout
        player = PlayerController(playerNode: scene.playerNode, yawNode: scene.yawNode, cameraNode: scene.cameraNode)
        player.configure(layout: scene.layout, keepPosition: false)
        // These can fire on the render thread (gamepad), so hop to the main actor.
        player.onPlay = { [weak self] in Task { @MainActor in self?.playFocused() } }
        player.onInfo = { [weak self] in Task { @MainActor in self?.infoFocused() } }
    }

    func makeView() -> ArcadeSCNView {
        let v = ArcadeSCNView(frame: NSRect(x: 0, y: 0, width: 960, height: 600),
                              options: [SCNView.Option.preferredRenderingAPI.rawValue: SCNRenderingAPI.metal.rawValue])
        v.scene = arcade.scene
        v.pointOfView = arcade.cameraNode
        v.backgroundColor = .black
        v.allowsCameraControl = false
        v.autoenablesDefaultLighting = false
        v.isPlaying = true
        v.rendersContinuously = true
        v.preferredFramesPerSecond = 120
        v.isJitteringEnabled = false
        v.antialiasingMode = Self.antialiasing(for: quality)
        v.showsStatistics = showsStats
        let driver = ArcadeRenderDriver(player: player, patrons: arcade.patrons)
        v.renderDriver = driver
        v.delegate = driver
        v.audioListener = arcade.cameraNode
        v.player = player
        v.onFrame = { [weak self] dt in self?.frame(dt: dt) }
        v.onTeardown = { [weak self] in
            self?.stopWatch()
            self?.arcade.teardown()
        }
        v.onKey = { [weak self] code, rep in self?.handleKey(code, isRepeat: rep) ?? false }
        view = v
        startSnapshotsIfRequested()
        startAutoWatchIfRequested()
        return v
    }

    func setQuality(_ q: ArcadeQuality) {
        guard q != quality else { return }
        quality = q
        ArcadeQuality.stored = q
        arcade.applyQuality(q)
        view?.antialiasingMode = Self.antialiasing(for: q)
    }

    /// 2x MSAA on Medium and High (4x was too costly at 120 fps).
    static func antialiasing(for q: ArcadeQuality) -> SCNAntialiasingMode {
        q == .low ? .none : .multisampling2X
    }

    /// Debug: SceneKit's statistics overlay (FPS, draw calls). Option-click a Quality item, or use "Show FPS".
    func toggleStatistics() {
        showsStats.toggle()
        view?.showsStatistics = showsStats
    }

    // MARK: Per-frame

    private func frame(dt: CGFloat) {
        let pose = player.pose
        SCNTransaction.begin()
        SCNTransaction.disableActions = true

        if watch == nil {
            let idx = player.focusCandidate(in: arcade.cabinets, current: focusIndex)
            if idx != focusIndex { setFocus(idx) }
        } else {
            updateWatch(dt: dt)
        }

        // Streaming (level of detail, and which cabinets play video) is decided at most 4 times a second.
        streamClock += dt
        if streamClock >= 0.25 {
            streamClock = 0
            arcade.updateStreaming(playerX: pose.x, playerZ: pose.z, assets: { [weak self] g in
                self?.model.assets(for: g)
            })
        }
        arcade.tick(dt: dt, playerX: pose.x, playerZ: pose.z)
        SCNTransaction.commit()

        mapClock += dt
        if mapClock >= 1.0 / 12.0 {
            mapClock = 0
            map.x = pose.x
            map.z = pose.z
            map.yaw = pose.yaw
            map.patrons = arcade.patronPositions()
        }
    }

    private func setFocus(_ idx: Int?) {
        focusIndex = idx
        arcade.setFocus(idx)
        refreshFocusCard()
    }

    func refreshFocusCard() {
        if let c = arcade.focusedCabinet() {
            let next = info(for: c)
            if next != focus { focus = next }
        } else if focus != nil {
            focus = nil
        }
    }

    private func info(for c: CabinetNode) -> FocusInfo {
        let g = c.game
        let avail = model.availability(for: g)
        var parts: [String] = []
        if let y = g.year { parts.append(String(y)) }
        if let m = g.maker, !m.isEmpty { parts.append(m) }
        return FocusInfo(id: g.id, title: g.title, subtitle: parts.joined(separator: " · "),
                         category: g.category, categoryName: g.category.displayName,
                         availability: avail.label, playable: avail.isPlayable)
    }

    // MARK: Model changes

    func gamesChanged() {
        if watch != nil { NSLog("arcade: gamesChanged while watching (games=%d)", model.filteredGames.count) }
        stopWatch()
        arcade.rebuild(games: model.filteredGames)
        layout = arcade.layout
        player.configure(layout: arcade.layout, keepPosition: true)
        focusIndex = nil
        focus = nil
        streamClock = 1
    }

    func installsChanged() {
        arcade.invalidateAssets()
        streamClock = 1
        refreshFocusCard()
    }

    // MARK: Travel (minimap click, aisle menu)

    func goTo(point: CGPoint) {
        let pose = player.pose
        let path = arcade.route(from: CGPoint(x: pose.x, y: pose.z), to: point)
        player.glide(along: path)
    }

    func goToAisle(_ index: Int) {
        guard index >= 0, index < layout.aisles.count else { return }
        let pose = player.pose
        let path = arcade.route(toAisle: index, from: CGPoint(x: pose.x, y: pose.z))
        player.glide(along: path, finalYaw: layout.aisles[index].yaw)
    }

    // MARK: Snapshot mode

    private func startSnapshotsIfRequested() {
        guard ArcadeSnapshot.isActive, !snapshotStarted, let dir = ArcadeSnapshot.outputDirectory else { return }
        snapshotStarted = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            await ArcadeSnapshotRunner.run(
                arcade: self.arcade, player: self.player, view: self.view,
                stream: { [weak self] x, z in
                    guard let self else { return }
                    self.arcade.updateStreaming(playerX: x, playerZ: z, assets: { g in self.model.assets(for: g) }, budget: 64)
                },
                to: dir)
        }
    }

    /// Test hook: `--arcade-watch <gameID>` walks straight to that cabinet and starts watch mode
    /// (add `--arcade-watch-fullscreen` to also expand it).
    private var autoWatchStarted = false
    private func startAutoWatchIfRequested() {
        let args = CommandLine.arguments
        guard !autoWatchStarted, let i = args.firstIndex(of: "--arcade-watch"), i + 1 < args.count else { return }
        autoWatchStarted = true
        let id = args[i + 1]
        Task { @MainActor [weak self] in
            var waited = 0
            while let s = self, s.arcade.cabinets.isEmpty, waited < 80 {
                try? await Task.sleep(nanoseconds: 250_000_000)
                waited += 1
            }
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            var syncWait = 0
            while let s = self, s.model.isSyncing, syncWait < 240 {
                try? await Task.sleep(nanoseconds: 250_000_000)
                syncWait += 1
            }
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard let self, let idx = self.arcade.cabinets.firstIndex(where: { $0.game.id == id }) else {
                NSLog("arcade-watch: no cabinet for %@ (cabinets=%d)", id, self?.arcade.cabinets.count ?? -1)
                return
            }
            let c = self.arcade.cabinets[idx]
            let d = c.frontDepth + 1.6
            self.player.teleport(x: c.worldX + c.facingX * d, z: c.worldZ + c.facingZ * d,
                                 yaw: atan2(c.facingX, c.facingZ))
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            guard let idx2 = self.arcade.cabinets.firstIndex(where: { $0.game.id == id }) else { return }
            self.setFocus(idx2)
            NSLog("arcade-watch: focused=%@ videos=%d spot=%@", self.arcade.focusedCabinet()?.game.id ?? "nil",
                  GameVideos.videos(for: self.arcade.cabinets[idx2].game).count,
                  self.arcade.watchSpot(for: self.arcade.cabinets[idx2]) == nil ? "nil" : "ok")
            self.startWatch()
            NSLog("arcade-watch: started=%d toast=%@", self.watch != nil ? 1 : 0, self.toast ?? "-")
            try? await Task.sleep(nanoseconds: 7_000_000_000)
            NSLog("arcade-watch: settled=%d blocked=%d rect=%@ video=%@", (self.watch?.settled ?? false) ? 1 : 0,
                  (self.watch?.blocked ?? false) ? 1 : 0, NSStringFromRect(self.watchRect), self.watch?.current.id ?? "-")
            if args.contains("--arcade-watch-fullscreen") {
                try? await Task.sleep(nanoseconds: 9_000_000_000)
                self.toggleWatchFullscreen()
            }
        }
    }

    // MARK: Watch on the machine

    func showToast(_ text: String) {
        toast = text
        toastTask?.cancel()
        toastTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 3_200_000_000)
            if !Task.isCancelled { self?.toast = nil }
        }
    }

    func startWatch() {
        guard watch == nil, let c = arcade.focusedCabinet() else { return }
        let videos = GameVideos.videos(for: c.game)
        if videos.isEmpty {
            showToast("No videos yet — paste a link in the game's Watch tab")
            return
        }
        guard let target = arcade.watchSpot(for: c) else {
            showToast("Step closer to the screen to watch")
            return
        }
        let pose = player.pose
        let path = arcade.routeForWatch(from: CGPoint(x: pose.x, y: pose.z), spot: target.spot)
        player.beginWatch(spot: target.spot, yaw: target.yaw, eye: target.eye, via: path)
        watchCabinet = c
        watchClock = 0
        watchFullscreen = false
        var st = WatchState(videos: videos)
        st.blocked = videos[0].embeddable == false
        watch = st
        arcade.setAmbientDucked(true)
        installKeyMonitor()
    }

    func stopWatch() {
        guard watch != nil else { return }
        watch = nil
        watchFullscreen = false
        watchCabinet = nil
        watchRect = .zero
        player.endWatch()
        arcade.setAmbientDucked(false)
        removeKeyMonitor()
        view?.window?.makeFirstResponder(view)
    }

    func cycleVideo(_ delta: Int) {
        guard var w = watch, w.videos.count > 1 else { return }
        let n = w.videos.count
        w.index = ((w.index + delta) % n + n) % n
        w.blocked = w.current.embeddable == false
        reloadToken += 1
        watch = w
    }

    func toggleWatchFullscreen() {
        guard watch != nil else { return }
        withAnimation(.spring(response: 0.45, dampingFraction: 0.86)) { watchFullscreen.toggle() }
    }

    func playerError(_ code: Int) {
        if [101, 150, 153].contains(code) {
            watch?.blocked = true
        } else {
            showToast("This video could not be played (error \(code))")
        }
    }

    private func updateWatch(dt: CGFloat) {
        guard var w = watch, let c = watchCabinet else { return }
        watchClock += dt
        if !w.settled, player.isSettled || watchClock > 6 {
            w.settled = true
            watch = w
            // Zoom finished: the video grows from the cabinet's screen to fill the view.
            DispatchQueue.main.async { [weak self] in
                guard let self, self.watch != nil, !self.watchFullscreen else { return }
                withAnimation(.easeInOut(duration: 0.35)) { self.watchFullscreen = true }
            }
        }
        guard let v = view, let corners = arcade.screenCorners(of: c) else { return }
        var minX = CGFloat.greatestFiniteMagnitude, minY = CGFloat.greatestFiniteMagnitude
        var maxX = -CGFloat.greatestFiniteMagnitude, maxY = -CGFloat.greatestFiniteMagnitude
        for p in corners {
            let q = v.projectPoint(p)
            let y = v.isFlipped ? q.y : v.bounds.height - q.y
            minX = min(minX, q.x)
            maxX = max(maxX, q.x)
            minY = min(minY, y)
            maxY = max(maxY, y)
        }
        let r = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        guard r.width > 20, r.height > 20, r.width < 8000 else { return }
        let o = watchRect
        if abs(r.minX - o.minX) > 0.5 || abs(r.minY - o.minY) > 0.5 || abs(r.width - o.width) > 0.5 || abs(r.height - o.height) > 0.5 {
            watchRect = r
        }
    }

    /// Returns true if the key was consumed.
    func handleKey(_ code: UInt16, isRepeat: Bool) -> Bool {
        if watch != nil {
            switch code {
            case 9, 53:                       // V, Esc
                if !isRepeat { NSLog("arcade: watch stopped by key %d", Int(code)); stopWatch() }
                return true
            case 3:                           // F
                if !isRepeat { toggleWatchFullscreen() }
                return true
            case 123, 33:                     // left arrow, [
                if !isRepeat { cycleVideo(-1) }
                return true
            case 124, 30:                     // right arrow, ]
                if !isRepeat { cycleVideo(1) }
                return true
            default:
                return false
            }
        }
        if code == 9, focus != nil {
            if !isRepeat { startWatch() }
            return true
        }
        return false
    }

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            let handled = MainActor.assumeIsolated { self.handleKey(event.keyCode, isRepeat: event.isARepeat) }
            return handled ? nil : event
        }
    }

    private func removeKeyMonitor() {
        if let m = keyMonitor { NSEvent.removeMonitor(m) }
        keyMonitor = nil
    }

    // MARK: Actions

    private func playFocused() {
        guard let c = arcade.focusedCabinet() else { return }
        model.play(c.game)
    }

    private func infoFocused() {
        guard let c = arcade.focusedCabinet() else { return }
        model.showDetail(c.game)
    }
}

// MARK: - NSViewRepresentable

struct ArcadeSceneView: NSViewRepresentable {
    let session: ArcadeSession

    func makeNSView(context: Context) -> ArcadeSCNView {
        session.makeView()
    }

    func updateNSView(_ nsView: ArcadeSCNView, context: Context) {}

    static func dismantleNSView(_ nsView: ArcadeSCNView, coordinator: Void) {
        nsView.shutdown()
    }
}

// MARK: - Minimap

private struct ArcadeMinimap: View {
    @ObservedObject var session: ArcadeSession
    @ObservedObject var map: ArcadeMapState

    private let width: CGFloat = 190

    var body: some View {
        let layout = session.layout
        let b = layout.bounds
        let scale = width / max(1, b.width)
        let height = max(40, b.height * scale)

        return Canvas { ctx, _ in
            func pt(_ x: CGFloat, _ z: CGFloat) -> CGPoint {
                CGPoint(x: (x - b.minX) * scale, y: (z - b.minY) * scale)
            }
            func rect(_ r: CGRect) -> CGRect {
                CGRect(x: (r.minX - b.minX) * scale, y: (r.minY - b.minY) * scale, width: r.width * scale, height: r.height * scale)
            }
            // Plaza and concourse.
            let plaza = CGRect(x: -9, y: 0, width: 18, height: layout.concourse.minY)
            ctx.fill(Path(rect(plaza)), with: .color(.white.opacity(0.14)))
            ctx.fill(Path(rect(layout.concourse)), with: .color(.white.opacity(0.18)))
            // Aisles.
            for a in layout.aisles {
                ctx.fill(Path(rect(a.rect)), with: .color(Color(nsColor: a.accent).opacity(0.22)))
                ctx.stroke(Path(rect(a.rect)), with: .color(Color(nsColor: a.accent).opacity(0.55)), lineWidth: 0.8)
            }
            // Cabinets.
            for d in layout.dots {
                let p = pt(d.point.x, d.point.y)
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - 1.4, y: p.y - 1.4, width: 2.8, height: 2.8)),
                         with: .color(Color(nsColor: d.accent).opacity(0.9)))
            }
            // Patrons.
            for pp in map.patrons {
                let p = pt(pp.x, pp.y)
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - 1.2, y: p.y - 1.2, width: 2.4, height: 2.4)),
                         with: .color(.white.opacity(0.55)))
            }
            // Player arrow: forward is (-sin yaw, -cos yaw) in x/z.
            let c = pt(map.x, map.z)
            let fx = -sin(map.yaw), fz = -cos(map.yaw)
            let tip = CGPoint(x: c.x + fx * 7, y: c.y + fz * 7)
            let left = CGPoint(x: c.x - fz * 3.5 - fx * 3, y: c.y + fx * 3.5 - fz * 3)
            let right = CGPoint(x: c.x + fz * 3.5 - fx * 3, y: c.y - fx * 3.5 - fz * 3)
            var arrow = Path()
            arrow.move(to: tip)
            arrow.addLine(to: left)
            arrow.addLine(to: right)
            arrow.closeSubpath()
            ctx.fill(arrow, with: .color(.yellow))
            ctx.stroke(arrow, with: .color(.black.opacity(0.7)), lineWidth: 0.8)
        }
        .frame(width: width, height: height)
        .background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(.white.opacity(0.25), lineWidth: 1))
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0).onEnded { value in
                let x = b.minX + value.location.x / scale
                let z = b.minY + value.location.y / scale
                session.goTo(point: CGPoint(x: x, y: z))
            }
        )
        .help("Click to walk there")
    }
}

// MARK: - HUD

private struct ArcadeHUD: View {
    @ObservedObject var session: ArcadeSession

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.white.opacity(session.focus == nil ? 0.5 : 0.95))
                .frame(width: session.focus == nil ? 4 : 7, height: session.focus == nil ? 4 : 7)
                .shadow(color: .black.opacity(0.6), radius: 2)
                .allowsHitTesting(false)

            VStack(spacing: 8) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 6) {
                        aisleMenu
                        qualityMenu
                    }
                    Spacer()
                    ArcadeMinimap(session: session, map: session.map)
                }
                Spacer()
                if let f = session.focus, session.watch == nil {
                    card(f)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
                Text(session.watch == nil
                     ? "W/S move · A/D strafe · drag or ←/→ or Q/E turn · ⏎ play · I info · V watch"
                     : "←/→ or [ ] switch video · F fullscreen · V or Esc close")
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.6))
                    .shadow(color: .black.opacity(0.7), radius: 2)
                    .allowsHitTesting(false)
            }
            .padding(14)
            .animation(.spring(response: 0.35, dampingFraction: 0.85), value: session.focus)
        }
    }

    private var aisleMenu: some View {
        Menu {
            ForEach(Array(session.layout.aisles.enumerated()), id: \.offset) { i, aisle in
                Button(aisle.title) { session.goToAisle(i) }
            }
        } label: {
            Label("Go to aisle", systemImage: "figure.walk")
                .font(.system(size: 11, weight: .semibold))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(.ultraThinMaterial, in: Capsule())
    }

    private var qualityMenu: some View {
        Menu {
            ForEach(ArcadeQuality.allCases) { q in
                Button {
                    // Option-click toggles the FPS / statistics overlay.
                    if NSEvent.modifierFlags.contains(.option) {
                        session.toggleStatistics()
                    }
                    session.setQuality(q)
                } label: {
                    if q == session.quality {
                        Label(q.label, systemImage: "checkmark")
                    } else {
                        Text(q.label)
                    }
                }
            }
            Divider()
            Button {
                session.toggleStatistics()
            } label: {
                if session.showsStats {
                    Label("Show FPS", systemImage: "checkmark")
                } else {
                    Text("Show FPS")
                }
            }
        } label: {
            Label("Quality: \(session.quality.label)", systemImage: "sparkles")
                .font(.system(size: 11, weight: .semibold))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(.ultraThinMaterial, in: Capsule())
    }

    private func card(_ f: ArcadeSession.FocusInfo) -> some View {
        let accent = Color(nsColor: ArcadePalette.nsColor(for: f.category))
        return VStack(alignment: .leading, spacing: 5) {
            Text(f.title)
                .font(.system(size: 19, weight: .heavy, design: .rounded))
                .lineLimit(2)
            if !f.subtitle.isEmpty {
                Text(f.subtitle)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Text(f.categoryName)
                    .font(.system(size: 10.5, weight: .bold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(accent.opacity(0.28), in: Capsule())
                    .overlay(Capsule().stroke(accent.opacity(0.7), lineWidth: 1))
                HStack(spacing: 4) {
                    Circle()
                        .fill(f.playable ? Color.green : Color.orange)
                        .frame(width: 6, height: 6)
                    Text(f.availability)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 10) {
                Text("⏎ Play · I Info · V Watch")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.75))
                    .allowsHitTesting(false)
                Button {
                    session.startWatch()
                } label: {
                    Label("Watch", systemImage: "play.rectangle.fill")
                        .font(.system(size: 11, weight: .bold))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .tint(accent)
            }
        }
        .padding(12)
        .frame(maxWidth: 340, alignment: .leading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(accent.opacity(0.45), lineWidth: 1))
    }
}

// MARK: - Watch overlay

/// The YouTube embed laid exactly over the cabinet's CRT (rect projected from the glass corners every frame),
/// with black behind it, rounded corners and a scanline + vignette film on top.
private struct ArcadeWatchOverlay: View {
    @ObservedObject var session: ArcadeSession

    var body: some View {
        GeometryReader { geo in
            if let w = session.watch, w.settled, session.watchRect.width > 20 {
                let full = session.watchFullscreen
                let rect = full ? CGRect(origin: .zero, size: geo.size) : session.watchRect
                let radius = full ? 0 : min(rect.width, rect.height) * 0.06
                ZStack {
                    Color.black
                        .frame(width: rect.width + (full ? 0 : 10), height: rect.height + (full ? 0 : 10))
                        .position(x: rect.midX, y: rect.midY)
                    screen(w, size: rect.size)
                        .frame(width: rect.width, height: rect.height)
                        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                        .position(x: rect.midX, y: rect.midY)
                    strip(w)
                        .position(x: geo.size.width / 2, y: min(geo.size.height - 28, rect.maxY + 30))
                }
                .animation(.spring(response: 0.45, dampingFraction: 0.86), value: full)
            }
        }
    }

    private func screen(_ w: ArcadeSession.WatchState, size: CGSize) -> some View {
        let video = w.current
        return ZStack {
            Color.black
            if w.blocked {
                VStack(spacing: 10) {
                    Image(systemName: "play.slash.fill").font(.system(size: 26)).foregroundStyle(.white.opacity(0.7))
                    Text("The owner doesn't allow this video to be embedded.")
                        .font(.system(size: 12, weight: .medium))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white.opacity(0.85))
                    if let url = video.watchURL {
                        Button {
                            NSWorkspace.shared.open(url)
                        } label: {
                            Label("Watch on YouTube", systemImage: "arrow.up.right.square")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.red)
                    }
                }
                .padding(12)
            } else {
                YouTubeEmbedView(videoID: video.id, startSeconds: video.startSeconds, autoplay: true, showsControls: true,
                                 onError: { code in session.playerError(code) })
                    .attach(session.watchController)
                    .reloading(session.reloadToken)
            }
            // Scanlines and vignette; never intercept clicks.
            Canvas { ctx, sz in
                var y: CGFloat = 0
                while y < sz.height {
                    ctx.fill(Path(CGRect(x: 0, y: y, width: sz.width, height: 1)), with: .color(.black.opacity(0.16)))
                    y += 3
                }
            }
            .allowsHitTesting(false)
            RadialGradient(colors: [.clear, .black.opacity(0.5)], center: .center,
                           startRadius: min(size.width, size.height) * 0.35, endRadius: max(size.width, size.height) * 0.75)
                .allowsHitTesting(false)
        }
    }

    private func strip(_ w: ArcadeSession.WatchState) -> some View {
        HStack(spacing: 10) {
            Button { session.cycleVideo(-1) } label: { Image(systemName: "chevron.left") }
                .disabled(w.videos.count < 2)
            Text("\(w.index + 1)/\(w.videos.count)  \(w.current.title)")
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
                .frame(maxWidth: 320)
            Button { session.cycleVideo(1) } label: { Image(systemName: "chevron.right") }
                .disabled(w.videos.count < 2)
            Divider().frame(height: 14)
            Button { session.toggleWatchFullscreen() } label: {
                Image(systemName: session.watchFullscreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
            }
            Button { session.stopWatch() } label: { Image(systemName: "xmark") }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial, in: Capsule())
    }
}

private struct ArcadeToast: View {
    @ObservedObject var session: ArcadeSession

    var body: some View {
        VStack {
            Spacer()
            if let t = session.toast {
                Text(t)
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.ultraThinMaterial, in: Capsule())
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
            Spacer().frame(height: 90)
        }
        .animation(.easeOut(duration: 0.2), value: session.toast)
        .allowsHitTesting(false)
    }
}

// MARK: - Public entry point

@MainActor
struct ArcadeView: View {
    @ObservedObject private var model: AppModel
    @StateObject private var session: ArcadeSession

    init(model: AppModel) {
        _model = ObservedObject(wrappedValue: model)
        _session = StateObject(wrappedValue: ArcadeSession(model: model))
    }

    var body: some View {
        ZStack {
            ArcadeSceneView(session: session)
            ArcadeHUD(session: session)
            ArcadeWatchOverlay(session: session)
            ArcadeToast(session: session)
        }
        .background(Color.black)
        .onChange(of: model.filteredGames.map(\.id)) { _, _ in session.gamesChanged() }
        .onChange(of: model.installs) { _, _ in session.installsChanged() }
    }
}
