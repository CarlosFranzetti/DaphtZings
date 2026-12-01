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
        v.onTeardown = { [weak self] in self?.arcade.teardown() }
        view = v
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

        let idx = player.focusCandidate(in: arcade.cabinets, current: focusIndex)
        if idx != focusIndex { setFocus(idx) }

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
                if let f = session.focus {
                    card(f)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
                Text("W/S move · A/D strafe · drag or ←/→ or Q/E turn")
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
            Text("⏎ Play · I Info")
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white.opacity(0.75))
        }
        .padding(12)
        .frame(maxWidth: 340, alignment: .leading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(accent.opacity(0.45), lineWidth: 1))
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
        }
        .background(Color.black)
        .onChange(of: model.filteredGames.map(\.id)) { _, _ in session.gamesChanged() }
        .onChange(of: model.installs) { _, _ in session.installsChanged() }
    }
}
