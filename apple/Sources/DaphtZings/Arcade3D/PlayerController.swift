import AppKit
import GameController
import SceneKit

/// First-person controller: keyboard, mouse look, gamepad, AABB collision, head bob,
/// and nearest-cabinet detection by distance plus facing angle.
@MainActor
final class PlayerController {
    enum Key {
        static let a: UInt16 = 0
        static let s: UInt16 = 1
        static let d: UInt16 = 2
        static let w: UInt16 = 13
        static let i: UInt16 = 34
        static let enter: UInt16 = 36
        static let keypadEnter: UInt16 = 76
        static let escape: UInt16 = 53
        static let left: UInt16 = 123
        static let right: UInt16 = 124
        static let down: UInt16 = 125
        static let up: UInt16 = 126
    }

    static let eyeHeight: CGFloat = 1.65
    static let radius: CGFloat = 0.28
    private let walkSpeed: CGFloat = 2.1
    private let runSpeed: CGFloat = 4.3
    private let mouseSensitivity: CGFloat = 0.0022

    // Pose.
    private(set) var x: CGFloat = 0
    private(set) var z: CGFloat = -4
    private(set) var yaw: CGFloat = .pi
    private(set) var pitch: CGFloat = 0

    // Scene rig: playerNode (position) > yawNode (yaw) > cameraNode (pitch, eye height, bob).
    private let playerNode: SCNNode
    private let yawNode: SCNNode
    private let cameraNode: SCNNode

    // World.
    private var bounds = CGRect(x: -4, y: -9, width: 8, height: 14)
    private var colliders: [CGRect] = []

    // Input state.
    private var keys = Set<UInt16>()
    private var shiftDown = false
    private var lookDX: CGFloat = 0
    private var lookDY: CGFloat = 0
    private var padA = false
    private var padY = false

    // Motion.
    private var vx: CGFloat = 0
    private var vz: CGFloat = 0
    private var bobPhase: CGFloat = 0
    private var bobAmount: CGFloat = 0

    // Callbacks.
    var onPlay: (() -> Void)?
    var onInfo: (() -> Void)?

    init(playerNode: SCNNode, yawNode: SCNNode, cameraNode: SCNNode) {
        self.playerNode = playerNode
        self.yawNode = yawNode
        self.cameraNode = cameraNode
        applyTransforms()
    }

    func configure(layout: ArcadeLayout, keepPosition: Bool) {
        bounds = layout.bounds
        colliders = layout.colliders
        let r = Self.radius
        let inside = x > bounds.minX + r && x < bounds.maxX - r && z > bounds.minY + r && z < bounds.maxY - r
        if !(keepPosition && inside && !isBlocked(x, z)) {
            x = layout.spawn.x
            z = layout.spawn.y
            yaw = layout.spawnYaw
            pitch = 0
            vx = 0
            vz = 0
        }
        applyTransforms()
    }

    // MARK: Input

    /// Returns true if the key was consumed.
    func keyDown(_ code: UInt16, isRepeat: Bool) -> Bool {
        switch code {
        case Key.w, Key.a, Key.s, Key.d, Key.up, Key.down, Key.left, Key.right:
            keys.insert(code)
            return true
        case Key.enter, Key.keypadEnter:
            if !isRepeat { onPlay?() }
            return true
        case Key.i:
            if !isRepeat { onInfo?() }
            return true
        default:
            return false
        }
    }

    func keyUp(_ code: UInt16) -> Bool {
        if keys.remove(code) != nil { return true }
        return code == Key.enter || code == Key.keypadEnter || code == Key.i
    }

    func setShift(_ down: Bool) { shiftDown = down }

    func releaseAllKeys() {
        keys.removeAll()
        shiftDown = false
    }

    func addLook(dx: CGFloat, dy: CGFloat) {
        lookDX += dx
        lookDY += dy
    }

    // MARK: Gamepad

    private struct PadSample {
        var moveX: CGFloat = 0, moveY: CGFloat = 0
        var lookX: CGFloat = 0, lookY: CGFloat = 0
        var run = false, a = false, y = false
    }

    private func samplePad() -> PadSample? {
        for controller in GCController.controllers() {
            guard let pad = controller.extendedGamepad else { continue }
            func dz(_ v: Float) -> CGFloat {
                let c = CGFloat(v)
                return abs(c) < 0.14 ? 0 : c
            }
            var s = PadSample()
            s.moveX = dz(pad.leftThumbstick.xAxis.value)
            s.moveY = dz(pad.leftThumbstick.yAxis.value)
            s.lookX = dz(pad.rightThumbstick.xAxis.value)
            s.lookY = dz(pad.rightThumbstick.yAxis.value)
            s.run = pad.rightTrigger.value > 0.3 || (pad.leftThumbstickButton?.isPressed ?? false)
            s.a = pad.buttonA.isPressed
            s.y = pad.buttonY.isPressed
            return s
        }
        return nil
    }

    // MARK: Update

    func update(dt rawDt: CGFloat) {
        let dt = min(max(rawDt, 0.0005), 0.05)
        let pad = samplePad()

        // Gamepad buttons are edge-triggered.
        if let pad {
            if pad.a && !padA { onPlay?() }
            if pad.y && !padY { onInfo?() }
            padA = pad.a
            padY = pad.y
        } else {
            padA = false
            padY = false
        }

        // Look.
        yaw -= lookDX * mouseSensitivity
        pitch -= lookDY * mouseSensitivity
        lookDX = 0
        lookDY = 0
        var turn: CGFloat = 0
        if keys.contains(Key.left) { turn += 1 }
        if keys.contains(Key.right) { turn -= 1 }
        yaw += turn * 1.9 * dt
        if let pad {
            yaw -= pad.lookX * 2.6 * dt
            pitch += pad.lookY * 2.2 * dt
        }
        pitch = min(max(pitch, -1.25), 1.25)
        if yaw > .pi * 2 || yaw < -.pi * 2 { yaw = yaw.truncatingRemainder(dividingBy: .pi * 2) }

        // Movement intent in local space (forward, right).
        var forward: CGFloat = 0
        var strafe: CGFloat = 0
        if keys.contains(Key.w) || keys.contains(Key.up) { forward += 1 }
        if keys.contains(Key.s) || keys.contains(Key.down) { forward -= 1 }
        if keys.contains(Key.d) { strafe += 1 }
        if keys.contains(Key.a) { strafe -= 1 }
        if let pad {
            forward += pad.moveY
            strafe += pad.moveX
        }
        let mag = (forward * forward + strafe * strafe).squareRoot()
        if mag > 1 {
            forward /= mag
            strafe /= mag
        }
        let running = shiftDown || (pad?.run ?? false)
        let speed = running ? runSpeed : walkSpeed

        let fx = -sin(yaw), fz = -cos(yaw)
        let rx = cos(yaw), rz = -sin(yaw)
        let tx = (fx * forward + rx * strafe) * speed
        let tz = (fz * forward + rz * strafe) * speed
        let k = 1 - exp(-12 * dt)
        vx += (tx - vx) * k
        vz += (tz - vz) * k

        // Collision: resolve each axis separately so the player slides along obstacles.
        let nx = x + vx * dt
        if isBlocked(nx, z) { vx = 0 } else { x = nx }
        let nz = z + vz * dt
        if isBlocked(x, nz) { vz = 0 } else { z = nz }

        // Head bob.
        let planar = (vx * vx + vz * vz).squareRoot()
        let targetBob = min(1, planar / walkSpeed)
        bobAmount += (targetBob - bobAmount) * min(1, dt * 8)
        bobPhase += planar * dt * (running ? 3.6 : 4.4)
        if bobPhase > .pi * 2000 { bobPhase = 0 }

        applyTransforms()
    }

    private func isBlocked(_ px: CGFloat, _ pz: CGFloat) -> Bool {
        let r = Self.radius
        if px < bounds.minX + r || px > bounds.maxX - r || pz < bounds.minY + r || pz > bounds.maxY - r {
            return true
        }
        for c in colliders {
            if px > c.minX - r && px < c.maxX + r && pz > c.minY - r && pz < c.maxY + r { return true }
        }
        return false
    }

    private func applyTransforms() {
        let bobY = sin(bobPhase) * 0.024 * bobAmount
        let bobX = cos(bobPhase * 0.5) * 0.012 * bobAmount
        playerNode.position = SCNVector3(x, 0, z)
        yawNode.eulerAngles = SCNVector3(0, yaw, 0)
        cameraNode.position = SCNVector3(bobX, Self.eyeHeight + bobY, 0)
        cameraNode.eulerAngles = SCNVector3(pitch, 0, 0)
    }

    // MARK: Focus detection

    /// Picks the cabinet the player is standing near and looking at.
    func focusCandidate(in cabinets: [CabinetNode], current: Int?) -> Int? {
        let fx = -sin(yaw) * cos(pitch)
        let fy = sin(pitch)
        let fz = -cos(yaw) * cos(pitch)
        let eyeY = Self.eyeHeight
        var best: Int?
        var bestScore = CGFloat.greatestFiniteMagnitude
        for (i, c) in cabinets.enumerated() {
            let dx = c.focusX - x
            let dz = c.focusZ - z
            if abs(dx) > 3.6 || abs(dz) > 3.6 { continue }
            let dy = 1.25 - eyeY
            let d = (dx * dx + dy * dy + dz * dz).squareRoot()
            if d > 3.4 || d < 0.01 { continue }
            let dot = (dx * fx + dy * fy + dz * fz) / d
            let need: CGFloat = (i == current) ? 0.72 : 0.82
            if dot < need { continue }
            let score = d * (2.2 - dot)
            if score < bestScore {
                bestScore = score
                best = i
            }
        }
        return best
    }
}
