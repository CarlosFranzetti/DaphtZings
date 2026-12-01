import AppKit
import SceneKit
import SwiftUI
import DaphtZingsCore

// MARK: - SCNView subclass (input, display link)

@MainActor
final class ArcadeSCNView: SCNView {
    weak var player: PlayerController?
    var onFrame: ((CGFloat) -> Void)?
    var onCaptureChanged: ((Bool) -> Void)?
    var onTeardown: (() -> Void)?

    private(set) var mouseCaptured = false
    private var displayLinkObject: CADisplayLink?
    private var lastStamp: CFTimeInterval = 0
    private var resignObserver: NSObjectProtocol?

    override var acceptsFirstResponder: Bool { true }
    override func becomeFirstResponder() -> Bool { true }
    override func resignFirstResponder() -> Bool {
        player?.releaseAllKeys()
        return true
    }

    // MARK: Lifecycle

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let w = window {
            w.acceptsMouseMovedEvents = true
            DispatchQueue.main.async { [weak self] in
                guard let self, let w = self.window else { return }
                w.makeFirstResponder(self)
            }
            startLink()
            if let token = resignObserver { NotificationCenter.default.removeObserver(token) }
            resignObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didResignKeyNotification, object: w, queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.releaseMouse()
                    self?.player?.releaseAllKeys()
                }
            }
        } else {
            stopLink()
            releaseMouse()
            if let token = resignObserver {
                NotificationCenter.default.removeObserver(token)
                resignObserver = nil
            }
        }
    }

    private func startLink() {
        guard displayLinkObject == nil else { return }
        let link = displayLink(target: self, selector: #selector(step(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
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
        let dt = lastStamp == 0 ? 1.0 / 60.0 : now - lastStamp
        lastStamp = now
        onFrame?(CGFloat(dt))
    }

    func shutdown() {
        stopLink()
        releaseMouse()
        onTeardown?()
    }

    // MARK: Mouse: drag to look, double-click to capture, Esc to release

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for a in trackingAreas { removeTrackingArea(a) }
        addTrackingArea(NSTrackingArea(rect: .zero,
                                       options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        if event.clickCount >= 2, !mouseCaptured { captureMouse() }
    }

    override func mouseDragged(with event: NSEvent) {
        player?.addLook(dx: event.deltaX, dy: event.deltaY)
    }

    override func mouseMoved(with event: NSEvent) {
        if mouseCaptured { player?.addLook(dx: event.deltaX, dy: event.deltaY) }
    }

    override func rightMouseDragged(with event: NSEvent) {
        player?.addLook(dx: event.deltaX, dy: event.deltaY)
    }

    func captureMouse() {
        guard !mouseCaptured, window != nil else { return }
        mouseCaptured = true
        _ = CGAssociateMouseAndMouseCursorPosition(0)
        NSCursor.hide()
        if let w = window {
            let screenRect = w.convertToScreen(convert(bounds, to: nil))
            let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
            CGWarpMouseCursorPosition(CGPoint(x: screenRect.midX, y: primaryHeight - screenRect.midY))
        }
        onCaptureChanged?(true)
    }

    func releaseMouse() {
        guard mouseCaptured else { return }
        mouseCaptured = false
        _ = CGAssociateMouseAndMouseCursorPosition(1)
        NSCursor.unhide()
        onCaptureChanged?(false)
    }

    // MARK: Keyboard

    override func keyDown(with event: NSEvent) {
        if event.keyCode == PlayerController.Key.escape {
            if mouseCaptured {
                releaseMouse()
            } else {
                super.keyDown(with: event)
            }
            return
        }
        if player?.keyDown(event.keyCode, isRepeat: event.isARepeat) != true {
            super.keyDown(with: event)
        }
    }

    override func keyUp(with event: NSEvent) {
        if player?.keyUp(event.keyCode) != true {
            super.keyUp(with: event)
        }
    }

    override func flagsChanged(with event: NSEvent) {
        player?.setShift(event.modifierFlags.contains(.shift))
        super.flagsChanged(with: event)
    }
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

    @Published private(set) var focus: FocusInfo?
    @Published private(set) var isCaptured = false
    @Published private(set) var quality: ArcadeQuality

    private weak var view: ArcadeSCNView?
    private var focusIndex: Int?
    private var streamClock: CGFloat = 1

    init(model: AppModel) {
        self.model = model
        let q = ArcadeQuality.stored
        quality = q
        let scene = ArcadeScene(games: model.games, quality: q)
        arcade = scene
        player = PlayerController(playerNode: scene.playerNode, yawNode: scene.yawNode, cameraNode: scene.cameraNode)
        player.configure(layout: scene.layout, keepPosition: false)
        player.onPlay = { [weak self] in self?.playFocused() }
        player.onInfo = { [weak self] in self?.infoFocused() }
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
        v.preferredFramesPerSecond = 120
        v.antialiasingMode = quality.antialiasing
        v.audioListener = arcade.cameraNode
        v.player = player
        v.onFrame = { [weak self] dt in self?.frame(dt: dt) }
        v.onCaptureChanged = { [weak self] c in self?.isCaptured = c }
        v.onTeardown = { [weak self] in self?.arcade.teardown() }
        view = v
        return v
    }

    func setQuality(_ q: ArcadeQuality) {
        guard q != quality else { return }
        quality = q
        ArcadeQuality.stored = q
        arcade.applyQuality(q)
        view?.antialiasingMode = q.antialiasing
    }

    // MARK: Per-frame

    private func frame(dt: CGFloat) {
        SCNTransaction.begin()
        SCNTransaction.disableActions = true
        player.update(dt: dt)

        let idx = player.focusCandidate(in: arcade.cabinets, current: focusIndex)
        if idx != focusIndex { setFocus(idx) }

        streamClock += dt
        if streamClock >= 0.2 {
            streamClock = 0
            arcade.updateStreaming(playerX: player.x, playerZ: player.z, assets: { [weak self] g in
                self?.model.assets(for: g)
            })
        }
        arcade.tick(dt: dt, playerX: player.x, playerZ: player.z)
        SCNTransaction.commit()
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
        arcade.rebuild(games: model.games)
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

    // MARK: Actions

    private func playFocused() {
        guard let c = arcade.focusedCabinet() else { return }
        model.play(c.game)
        view?.releaseMouse()
    }

    private func infoFocused() {
        guard let c = arcade.focusedCabinet() else { return }
        model.showDetail(c.game)
        view?.releaseMouse()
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

// MARK: - HUD

private struct ArcadeHUD: View {
    @ObservedObject var session: ArcadeSession

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.white.opacity(session.focus == nil ? 0.55 : 0.95))
                .frame(width: session.focus == nil ? 4 : 7, height: session.focus == nil ? 4 : 7)
                .shadow(color: .black.opacity(0.6), radius: 2)
                .animation(.easeOut(duration: 0.15), value: session.focus != nil)
                .allowsHitTesting(false)

            VStack(spacing: 8) {
                HStack {
                    Spacer()
                    qualityMenu
                }
                Spacer()
                if let f = session.focus {
                    card(f)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
                Text("WASD move · drag to look · double-click to capture · Shift run · Esc release mouse")
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.6))
                    .shadow(color: .black.opacity(0.7), radius: 2)
                    .allowsHitTesting(false)
            }
            .padding(14)
            .animation(.spring(response: 0.35, dampingFraction: 0.85), value: session.focus)
        }
    }

    private var qualityMenu: some View {
        Menu {
            ForEach(ArcadeQuality.allCases) { q in
                Button {
                    session.setQuality(q)
                } label: {
                    if q == session.quality {
                        Label(q.label, systemImage: "checkmark")
                    } else {
                        Text(q.label)
                    }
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
        .onChange(of: model.games.map(\.id)) { _, _ in session.gamesChanged() }
        .onChange(of: model.installs) { _, _ in session.installsChanged() }
    }
}
