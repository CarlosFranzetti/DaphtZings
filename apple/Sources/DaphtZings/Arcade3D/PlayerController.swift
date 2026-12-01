import AppKit
import GameController
import SceneKit

/// First-person controller. Input arrives on the main thread; `update(dt:)` runs on SceneKit's render thread
/// (from `renderer(_:updateAtTime:)`) with the real frame delta, so motion is frame-rate independent and in
/// step with what is drawn. All mutable state is guarded by `lock`, and SceneKit nodes are only written after
/// the lock is released.
///
/// Motion model: one constant speed (4.6 m/s); velocity follows its target through a critically damped spring
/// (full speed in about 0.18 s, stop in about 0.15 s), a critically damped yaw-rate spring, slide-along-walls
/// collision, a stride-locked bounce gait (one bob per 0.75 m step, vertical + lateral + a touch of roll; never
/// any pitch) and a tiny camera lean. The player can also be locked in place while watching a cabinet screen.
final class PlayerController: @unchecked Sendable {
    enum Key {
        static let a: UInt16 = 0
        static let s: UInt16 = 1
        static let d: UInt16 = 2
        static let w: UInt16 = 13
        static let q: UInt16 = 12
        static let e: UInt16 = 14
        static let i: UInt16 = 34
        static let enter: UInt16 = 36
        static let keypadEnter: UInt16 = 76
        static let escape: UInt16 = 53
        static let left: UInt16 = 123
        static let right: UInt16 = 124
        static let down: UInt16 = 125
        static let up: UInt16 = 126
    }

    struct Pose: Sendable {
        var x: CGFloat
        var z: CGFloat
        var yaw: CGFloat
    }

    /// Hook for future footstep audio. Called on the render thread, once per footfall.
    /// `foot` alternates 0 (left) / 1 (right); `speed` is the planar speed in m/s.
    typealias FootstepHandler = @Sendable (_ foot: Int, _ speed: CGFloat) -> Void

    static let eyeHeight: CGFloat = 1.65
    static let radius: CGFloat = 0.28

    private enum Tuning {
        static let speed: CGFloat = 5.2            // the one and only speed (m/s)
        static let velOmegaUp: CGFloat = 22        // critically damped, ~0.22 s to full speed (1/s)
        static let velOmegaDown: CGFloat = 26      // ~0.18 s to stop
        static let keyTurnRate: CGFloat = 2.4      // rad/s
        static let padTurnRate: CGFloat = 2.6
        static let yawOmega: CGFloat = 14          // critically damped spring stiffness (1/s); softer = smoother
        static let dragRadiansPerWidth: CGFloat = 3.2
        static let dragTauHeld: CGFloat = 0.025
        static let dragTauReleased: CGFloat = 0.08 // the little inertia after letting go
        static let padDeadzone: CGFloat = 0.15
        static let padCurve: CGFloat = 1.6
        static let stepLength: CGFloat = 0.85      // metres per footfall (one bob per step, two per stride)
        static let bobVertical: CGFloat = 0.045    // peak-to-peak (a noticeable bounce)
        static let bobLateral: CGFloat = 0.010     // sway
        static let gaitRoll: CGFloat = 0.0105      // 0.6 degrees
        static let maxLean: CGFloat = 0.02         // total roll cap
        static let glideArriveDecel: CGFloat = 12
        static let eyeEase: CGFloat = 5
    }

    /// Camera pitch is fixed (about -4 degrees); only yaw ever changes.
    let pitch: CGFloat = -0.07

    // Scene rig: playerNode (position) > yawNode (yaw) > cameraNode (eye height, bob, pitch, lean).
    private let playerNode: SCNNode
    private let yawNode: SCNNode
    private let cameraNode: SCNNode

    private let lock = NSLock()

    // World (lock-protected).
    private struct Box { var minX: CGFloat, maxX: CGFloat, minZ: CGFloat, maxZ: CGFloat }
    private var boxes: [Box] = []
    private var worldMinX: CGFloat = -4, worldMaxX: CGFloat = 4, worldMinZ: CGFloat = -9, worldMaxZ: CGFloat = 5

    // Pose and motion (lock-protected).
    private var px: CGFloat = 0
    private var pz: CGFloat = -4
    private var yaw: CGFloat = .pi
    private var vx: CGFloat = 0
    private var vz: CGFloat = 0
    private var ax: CGFloat = 0            // spring state: d(vx)/dt
    private var az: CGFloat = 0
    private var yawRate: CGFloat = 0
    private var yawRateDot: CGFloat = 0
    private var stepPhase: CGFloat = 0     // in footsteps
    private var lastStepIndex = 0
    private var bobAmp: CGFloat = 0
    private var lean: CGFloat = 0
    private var eye: CGFloat = PlayerController.eyeHeight
    private var eyeTarget: CGFloat = PlayerController.eyeHeight
    private var locked = false
    private var glideExact = false
    // Watch zoom: a plain eased dolly from where the player stands to the screen (no walking, no bob).
    private struct Zoom {
        var sx: CGFloat, sz: CGFloat, syaw: CGFloat, seye: CGFloat
        var tx: CGFloat, tz: CGFloat, tyaw: CGFloat, teye: CGFloat
        var t: CGFloat = 0
    }
    private var zoom: Zoom?
    private static let zoomDuration: CGFloat = 0.65

    // Input (lock-protected).
    private var keys = Set<UInt16>(minimumCapacity: 16)
    private var dragAccum: CGFloat = 0     // radians queued by mouse movement
    private var dragRate: CGFloat = 0
    private var dragging = false
    private var glidePath: [CGPoint] = []
    private var glideIndex = 0
    private var glideStuck: CGFloat = 0
    private var pendingYaw: CGFloat?
    private var padA = false
    private var padY = false
    private var activePad: GCExtendedGamepad?
    private var observers: [NSObjectProtocol] = []

    // Callbacks (set once on the main thread before use).
    var onPlay: (@Sendable () -> Void)?
    var onInfo: (@Sendable () -> Void)?
    var onFootstep: FootstepHandler?

    init(playerNode: SCNNode, yawNode: SCNNode, cameraNode: SCNNode) {
        self.playerNode = playerNode
        self.yawNode = yawNode
        self.cameraNode = cameraNode
        applyTransforms(Transforms(x: px, z: pz, yaw: yaw, bobX: 0, bobY: 0, lean: 0, eye: eye))
        refreshPad()
        let nc = NotificationCenter.default
        let refresh: @Sendable (Notification) -> Void = { [weak self] _ in self?.refreshPad() }
        observers.append(nc.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main, using: refresh))
        observers.append(nc.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main, using: refresh))
    }

    deinit {
        for o in observers { NotificationCenter.default.removeObserver(o) }
    }

    private func refreshPad() {
        var found: GCExtendedGamepad?
        for c in GCController.controllers() {
            if let p = c.extendedGamepad { found = p; break }
        }
        lock.lock()
        activePad = found
        lock.unlock()
    }

    // MARK: Pose (readable from any thread)

    var pose: Pose {
        lock.lock()
        defer { lock.unlock() }
        return Pose(x: px, z: pz, yaw: yaw)
    }

    var x: CGFloat { pose.x }
    var z: CGFloat { pose.z }
    var currentYaw: CGFloat { pose.yaw }

    // MARK: World

    func configure(layout: ArcadeLayout, keepPosition: Bool) {
        let r = Self.radius
        var newBoxes: [Box] = []
        newBoxes.reserveCapacity(layout.colliders.count)
        for c in layout.colliders {
            newBoxes.append(Box(minX: c.minX - r, maxX: c.maxX + r, minZ: c.minY - r, maxZ: c.maxY + r))
        }
        let b = layout.bounds
        lock.lock()
        boxes = newBoxes
        worldMinX = b.minX + r
        worldMaxX = b.maxX - r
        worldMinZ = b.minY + r
        worldMaxZ = b.maxY - r
        let inside = px > worldMinX && px < worldMaxX && pz > worldMinZ && pz < worldMaxZ
        if !(keepPosition && inside && !blocked(px, pz)) {
            px = layout.spawn.x
            pz = layout.spawn.y
            yaw = layout.spawnYaw
            glidePath.removeAll(keepingCapacity: true)
            glideIndex = 0
            vx = 0
            vz = 0
            ax = 0
            az = 0
            yawRate = 0
            yawRateDot = 0
        }
        let t = Transforms(x: px, z: pz, yaw: yaw, bobX: 0, bobY: 0, lean: 0, eye: eye)
        lock.unlock()
        applyTransforms(t)
    }

    // MARK: Input (main thread)

    /// Returns true if the key was consumed.
    func keyDown(_ code: UInt16, isRepeat: Bool) -> Bool {
        switch code {
        case Key.w, Key.a, Key.s, Key.d, Key.q, Key.e, Key.up, Key.down, Key.left, Key.right:
            lock.lock()
            if locked {
                lock.unlock()
                return true
            }
            keys.insert(code)
            glidePath.removeAll(keepingCapacity: true)
            glideIndex = 0
            pendingYaw = nil
            lock.unlock()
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
        lock.lock()
        let removed = keys.remove(code) != nil
        lock.unlock()
        if removed { return true }
        return code == Key.enter || code == Key.keypadEnter || code == Key.i
    }

    func releaseAllKeys() {
        lock.lock()
        keys.removeAll(keepingCapacity: true)
        dragging = false
        lock.unlock()
    }

    func beginDrag() {
        lock.lock()
        dragging = true
        lock.unlock()
    }

    func endDrag() {
        lock.lock()
        dragging = false
        lock.unlock()
    }

    /// Horizontal mouse drag turns the view. Sensitivity is relative to the view width (resolution independent)
    /// with a light acceleration for fast flicks.
    func addTurn(dx: CGFloat, viewWidth: CGFloat) {
        guard dx != 0 else { return }
        let perPixel = Tuning.dragRadiansPerWidth / max(320, viewWidth)
        let accel = 1 + min(abs(dx), 30) * 0.012
        lock.lock()
        dragAccum -= dx * perPixel * accel
        pendingYaw = nil
        lock.unlock()
    }

    /// Glides the player along the given waypoints (minimap and aisle menu) using the same physics as walking.
    func glide(along path: [CGPoint], finalYaw: CGFloat? = nil) {
        lock.lock()
        glidePath.removeAll(keepingCapacity: true)
        glidePath.append(contentsOf: path)
        glideIndex = 0
        glideStuck = 0
        glideExact = false
        pendingYaw = finalYaw
        lock.unlock()
    }

    var isGliding: Bool {
        lock.lock()
        defer { lock.unlock() }
        return glideIndex < glidePath.count
    }

    func cancelGlide() {
        lock.lock()
        glidePath.removeAll(keepingCapacity: true)
        glideIndex = 0
        pendingYaw = nil
        lock.unlock()
    }

    /// Glides to an exact spot, squares up to `yaw`, drops the eye to `eye` metres, and ignores movement input
    /// until `endWatch()` (used by the "Watch on the machine" mode).
    func beginWatch(spot: CGPoint, yaw finalYaw: CGFloat, eye eyeY: CGFloat, via path: [CGPoint]) {
        lock.lock()
        locked = true
        keys.removeAll(keepingCapacity: true)
        glidePath.removeAll(keepingCapacity: true)
        glideIndex = 0
        glideStuck = 0
        glideExact = false
        pendingYaw = nil
        // Turn the short way round.
        var dyaw = (finalYaw - yaw).truncatingRemainder(dividingBy: 2 * .pi)
        if dyaw > .pi { dyaw -= 2 * .pi }
        if dyaw < -.pi { dyaw += 2 * .pi }
        zoom = Zoom(sx: px, sz: pz, syaw: yaw, seye: eye, tx: spot.x, tz: spot.y, tyaw: yaw + dyaw, teye: eyeY)
        eyeTarget = eyeY
        vx = 0; vz = 0; ax = 0; az = 0
        yawRate = 0; yawRateDot = 0
        dragAccum = 0; dragRate = 0
        lock.unlock()
    }

    func endWatch() {
        lock.lock()
        locked = false
        glideExact = false
        zoom = nil
        eyeTarget = Self.eyeHeight
        lock.unlock()
    }

    /// True once a watch glide has arrived, squared up and nearly stopped.
    var isSettled: Bool {
        lock.lock()
        defer { lock.unlock() }
        if let z = zoom { return z.t >= 1 }
        return glideIndex >= glidePath.count && pendingYaw == nil && abs(yawRate) < 0.05
            && (vx * vx + vz * vz) < 0.01 && abs(eye - eyeTarget) < 0.01
    }

    var isLocked: Bool {
        lock.lock()
        defer { lock.unlock() }
        return locked
    }

    /// Instantly places the player (snapshot mode and similar).
    func teleport(x: CGFloat, z: CGFloat, yaw newYaw: CGFloat) {
        lock.lock()
        px = x
        pz = z
        yaw = newYaw
        vx = 0
        vz = 0
        ax = 0
        az = 0
        yawRate = 0
        yawRateDot = 0
        glidePath.removeAll(keepingCapacity: true)
        glideIndex = 0
        pendingYaw = nil
        let t = Transforms(x: px, z: pz, yaw: yaw, bobX: 0, bobY: 0, lean: 0, eye: eye)
        lock.unlock()
        applyTransforms(t)
    }

    // MARK: Gamepad

    private struct PadSample {
        var moveX: CGFloat = 0, moveY: CGFloat = 0
        var lookX: CGFloat = 0
        var a = false, y = false
    }

    /// Radial deadzone (0.15), rescaled, then a x^1.6 response curve.
    private static func shape(_ x: Float, _ y: Float) -> (CGFloat, CGFloat) {
        let fx = CGFloat(x), fy = CGFloat(y)
        let mag = (fx * fx + fy * fy).squareRoot()
        if mag < Tuning.padDeadzone { return (0, 0) }
        let scaled = min(1, (mag - Tuning.padDeadzone) / (1 - Tuning.padDeadzone))
        let curved = pow(scaled, Tuning.padCurve)
        return (fx / mag * curved, fy / mag * curved)
    }

    private static func shape(_ v: Float) -> CGFloat {
        let c = CGFloat(v)
        let a = abs(c)
        if a < Tuning.padDeadzone { return 0 }
        let curved = pow(min(1, (a - Tuning.padDeadzone) / (1 - Tuning.padDeadzone)), Tuning.padCurve)
        return c < 0 ? -curved : curved
    }

    private func samplePad() -> PadSample? {
        guard let pad = activePad else { return nil }
        var s = PadSample()
        let m = Self.shape(pad.leftThumbstick.xAxis.value, pad.leftThumbstick.yAxis.value)
        s.moveX = m.0
        s.moveY = m.1
        s.lookX = Self.shape(pad.rightThumbstick.xAxis.value)
        s.a = pad.buttonA.isPressed
        s.y = pad.buttonY.isPressed
        return s
    }

    // MARK: Update (render thread)

    private struct Transforms {
        var x: CGFloat, z: CGFloat, yaw: CGFloat
        var bobX: CGFloat, bobY: CGFloat, lean: CGFloat, eye: CGFloat
    }

    private struct Events {
        var play = false
        var info = false
        var stepFoot = -1
        var stepSpeed: CGFloat = 0
    }

    /// Advances the player by `dt` seconds (already clamped by the caller) and returns the new ground position.
    @discardableResult
    func update(dt rawDt: CGFloat) -> CGPoint {
        let dt = min(max(rawDt, 0.0005), 1.0 / 30.0)
        var events = Events()
        lock.lock()
        let t = step(dt, &events)
        let result = CGPoint(x: px, y: pz)
        lock.unlock()
        applyTransforms(t)
        if events.play { onPlay?() }
        if events.info { onInfo?() }
        if events.stepFoot >= 0 { onFootstep?(events.stepFoot, events.stepSpeed) }
        return result
    }

    private func wrapAngle(_ a: CGFloat) -> CGFloat {
        var d = a
        while d > .pi { d -= .pi * 2 }
        while d < -.pi { d += .pi * 2 }
        return d
    }

    /// Caller holds the lock.
    private func step(_ dt: CGFloat, _ events: inout Events) -> Transforms {
        // Watching a screen: an eased straight zoom to the screen, then perfectly still (no bob, sway or roll).
        if locked, var z = zoom {
            z.t = min(1, z.t + dt / Self.zoomDuration)
            zoom = z
            let k = z.t * z.t * (3 - 2 * z.t)
            px = z.sx + (z.tx - z.sx) * k
            pz = z.sz + (z.tz - z.sz) * k
            yaw = z.syaw + (z.tyaw - z.syaw) * k
            eye = z.seye + (z.teye - z.seye) * k
            vx = 0; vz = 0; ax = 0; az = 0
            yawRate = 0; yawRateDot = 0
            bobAmp = 0; lean = 0
            return Transforms(x: px, z: pz, yaw: yaw, bobX: 0, bobY: 0, lean: 0, eye: eye)
        }
        let pad = samplePad()
        if let pad {
            if pad.a && !padA { events.play = true }
            if pad.y && !padY { events.info = true }
            padA = pad.a
            padY = pad.y
        } else {
            padA = false
            padY = false
        }

        // Keyboard intent.
        var turnKeys: CGFloat = 0
        if keys.contains(Key.left) || keys.contains(Key.q) { turnKeys += 1 }
        if keys.contains(Key.right) || keys.contains(Key.e) { turnKeys -= 1 }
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
        if locked {
            turnKeys = 0
            forward = 0
            strafe = 0
        }
        let mag = (forward * forward + strafe * strafe).squareRoot()
        if mag > 1 {
            forward /= mag
            strafe /= mag
        }

        // Drag: queued radians become a smoothed rate (with a little inertia after release).
        let instant = locked ? 0 : dragAccum / dt
        dragAccum = 0
        let tau = dragging ? Tuning.dragTauHeld : Tuning.dragTauReleased
        dragRate += (instant - dragRate) * (1 - exp(-dt / tau))
        if instant == 0 && abs(dragRate) < 0.002 { dragRate = 0 }
        let padLook = locked ? 0 : (pad?.lookX ?? 0)
        let userYaw = turnKeys != 0 || padLook != 0 || abs(dragRate) > 0.05

        // Glide steering (minimap click / aisle menu).
        var gliding = false
        var glideVX: CGFloat = 0, glideVZ: CGFloat = 0
        var assistRate: CGFloat = 0
        let planar = (vx * vx + vz * vz).squareRoot()
        if glideIndex < glidePath.count {
            var safety = 0
            var dx: CGFloat = 0, dz: CGFloat = 0, dist: CGFloat = 0
            while glideIndex < glidePath.count && safety < 4 {
                safety += 1
                let tgt = glidePath[glideIndex]
                dx = tgt.x - px
                dz = tgt.y - pz
                dist = (dx * dx + dz * dz).squareRoot()
                let last = glideIndex == glidePath.count - 1
                let reached = last && glideExact ? dist < 0.03 : (dist < (last ? 0.14 : 0.6) || (last && dist < 0.4 && planar < 0.3))
                if reached { glideIndex += 1; glideStuck = 0 } else { break }
            }
            if glideIndex >= glidePath.count {
                glidePath.removeAll(keepingCapacity: true)
                glideIndex = 0
            } else if dist > 0.0001 {
                gliding = true
                // Remaining path length drives the arrive behaviour.
                var remaining = dist
                var i = glideIndex
                while i + 1 < glidePath.count {
                    let a = glidePath[i], b = glidePath[i + 1]
                    remaining += ((b.x - a.x) * (b.x - a.x) + (b.y - a.y) * (b.y - a.y)).squareRoot()
                    i += 1
                }
                var want = min(Tuning.speed, max(0.3, (2 * Tuning.glideArriveDecel * max(0, remaining - 0.05)).squareRoot()))
                if glideIndex + 1 < glidePath.count && dist < 1.4 {
                    let a = glidePath[glideIndex], b = glidePath[glideIndex + 1]
                    let nx = b.x - a.x, nz = b.y - a.y
                    let nl = max(0.001, (nx * nx + nz * nz).squareRoot())
                    let cosA = (dx / dist) * (nx / nl) + (dz / dist) * (nz / nl)
                    want *= 0.55 + 0.45 * max(0, cosA)
                }
                glideVX = dx / dist * want
                glideVZ = dz / dist * want
                if !userYaw {
                    let diff = wrapAngle(atan2(-dx, -dz) - yaw)
                    assistRate = max(-3, min(3, diff * 4.5))
                }
                glideStuck = planar < 0.15 ? glideStuck + dt : 0
                if glideStuck > 0.8 {
                    glidePath.removeAll(keepingCapacity: true)
                    glideIndex = 0
                    gliding = false
                }
            }
        } else if let fy = pendingYaw {
            if userYaw {
                pendingYaw = nil
            } else {
                let diff = wrapAngle(fy - yaw)
                assistRate = max(-3, min(3, diff * 4.5))
                if abs(diff) < 0.01 && abs(yawRate) < 0.05 { pendingYaw = nil }
            }
        }

        // Yaw: target rate from keys, stick, drag and assist; a critically damped spring follows it.
        let targetRate = turnKeys * Tuning.keyTurnRate - padLook * Tuning.padTurnRate + dragRate + assistRate
        let omega = Tuning.yawOmega
        let e = exp(-omega * dt)
        let c = yawRate - targetRate
        let b = yawRateDot + omega * c
        let oldRate = yawRate
        yawRate = targetRate + (c + b * dt) * e
        yawRateDot = (yawRateDot - omega * b * dt) * e
        yaw += (oldRate + yawRate) * 0.5 * dt
        if yaw > .pi { yaw -= .pi * 2 } else if yaw < -.pi { yaw += .pi * 2 }

        // Desired velocity in world space.
        let fx = -sin(yaw), fz = -cos(yaw)
        let rx = cos(yaw), rz = -sin(yaw)
        var desX = (fx * forward + rx * strafe) * Tuning.speed
        var desZ = (fz * forward + rz * strafe) * Tuning.speed
        if gliding {
            desX = glideVX
            desZ = glideVZ
        }

        // Velocity follows its target through a critically damped spring (exact, frame-rate independent):
        // quick to reach speed, a hair quicker to stop. Collisions below zero the matching state.
        let wantSpeed = (desX * desX + desZ * desZ).squareRoot()
        let curSpeed = (vx * vx + vz * vz).squareRoot()
        let omegaV = (wantSpeed < 0.01 || wantSpeed < curSpeed - 0.05) ? Tuning.velOmegaDown : Tuning.velOmegaUp
        let ev = exp(-omegaV * dt)
        do {
            let cx = vx - desX
            let bx = ax + omegaV * cx
            vx = desX + (cx + bx * dt) * ev
            ax = (ax - omegaV * bx * dt) * ev
            let cz = vz - desZ
            let bz = az + omegaV * cz
            vz = desZ + (cz + bz * dt) * ev
            az = (az - omegaV * bz * dt) * ev
        }
        if wantSpeed < 0.01 && curSpeed < 0.02 {
            vx = 0
            vz = 0
            ax = 0
            az = 0
        }

        // Integrate and collide (slide along walls and cabinets).
        let ox = px, oz = pz
        px += vx * dt
        pz += vz * dt
        resolveCollisions(previousX: ox, previousZ: oz)
        let moved = ((px - ox) * (px - ox) + (pz - oz) * (pz - oz)).squareRoot()
        let speedNow = moved / dt

        // Bounce gait tied to distance travelled (one bob per 0.75 m step); fades with speed and eases out on stop.
        // Vertical motion is a soft-bottomed |sin|: quick push-off, gentle landing. Never any pitch.
        let targetAmp: CGFloat = min(1, speedNow / Tuning.speed)
        bobAmp += (targetAmp - bobAmp) * (1 - exp(-(targetAmp > bobAmp ? 14 : 10) * dt))
        if speedNow > 0.05 { stepPhase += moved / Tuning.stepLength }
        let stepIndex = Int(stepPhase)
        if stepIndex != lastStepIndex {
            lastStepIndex = stepIndex
            if speedNow > 0.4 {
                events.stepFoot = stepIndex & 1
                events.stepSpeed = speedNow
            }
        }
        let s = sin(stepPhase * .pi)
        let soft = ((s * s + 0.05).squareRoot() - 0.2236) / (1.0247 - 0.2236)     // 0 at footfall, 1 mid-step
        let bobY = (soft - 0.55) * Tuning.bobVertical * bobAmp
        let bobX = sin(stepPhase * .pi + 0.6) * Tuning.bobLateral * bobAmp
        let gaitLean = -sin(stepPhase * .pi + 0.6) * Tuning.gaitRoll * bobAmp

        // Camera lean into strafes and turns, eased; the gait roll is added on top and the total is capped.
        let strafeVel = vx * rx + vz * rz
        let leanTarget = -max(-1, min(1, strafeVel / Tuning.speed)) * 0.0075
            + max(-1, min(1, yawRate / 2.2)) * 0.0055
        let clampedLean = max(-Tuning.maxLean, min(Tuning.maxLean, leanTarget))
        lean += (clampedLean - lean) * (1 - exp(-6 * dt))

        // Eye height eases toward its target (lowered while watching a screen).
        eye += (eyeTarget - eye) * (1 - exp(-Tuning.eyeEase * dt))

        return Transforms(x: px, z: pz, yaw: yaw, bobX: bobX, bobY: bobY, lean: max(-Tuning.maxLean, min(Tuning.maxLean, lean + gaitLean)), eye: eye)
    }

    // MARK: Collision

    private func blocked(_ x: CGFloat, _ z: CGFloat) -> Bool {
        if x < worldMinX || x > worldMaxX || z < worldMinZ || z > worldMaxZ { return true }
        for b in boxes where x > b.minX && x < b.maxX && z > b.minZ && z < b.maxZ { return true }
        return false
    }

    /// Pushes the player out of the nearest face and removes only the velocity component into that face,
    /// so the tangential part survives and the player slides instead of stopping dead.
    private func resolveCollisions(previousX: CGFloat, previousZ: CGFloat) {
        let eps: CGFloat = 0.0005
        for _ in 0..<3 {
            var touched = false
            if px < worldMinX { px = worldMinX; if vx < 0 { vx = 0; ax = 0 }; touched = true }
            if px > worldMaxX { px = worldMaxX; if vx > 0 { vx = 0; ax = 0 }; touched = true }
            if pz < worldMinZ { pz = worldMinZ; if vz < 0 { vz = 0; az = 0 }; touched = true }
            if pz > worldMaxZ { pz = worldMaxZ; if vz > 0 { vz = 0; az = 0 }; touched = true }
            for b in boxes where px > b.minX && px < b.maxX && pz > b.minZ && pz < b.maxZ {
                let dl = px - b.minX, dr = b.maxX - px, dt = pz - b.minZ, db = b.maxZ - pz
                let m = min(min(dl, dr), min(dt, db))
                if m == dl {
                    px = b.minX - eps
                    if vx > 0 { vx = 0; ax = 0 }
                } else if m == dr {
                    px = b.maxX + eps
                    if vx < 0 { vx = 0; ax = 0 }
                } else if m == dt {
                    pz = b.minZ - eps
                    if vz > 0 { vz = 0; az = 0 }
                } else {
                    pz = b.maxZ + eps
                    if vz < 0 { vz = 0; az = 0 }
                }
                touched = true
            }
            if !touched { return }
        }
        if blocked(px, pz) {
            px = previousX
            pz = previousZ
            vx = 0
            vz = 0
            ax = 0
            az = 0
        }
    }

    // MARK: Scene

    private func applyTransforms(_ t: Transforms) {
        playerNode.position = SCNVector3(t.x, 0, t.z)
        yawNode.eulerAngles = SCNVector3(0, t.yaw, 0)
        cameraNode.position = SCNVector3(t.bobX, t.eye + t.bobY, 0)
        cameraNode.eulerAngles = SCNVector3(pitch, 0, t.lean)
    }

    // MARK: Focus detection (main thread)

    /// Picks the cabinet the player is standing near and looking at.
    @MainActor
    func focusCandidate(in cabinets: [CabinetNode], current: Int?) -> Int? {
        let p = pose
        let fx = -sin(p.yaw) * cos(pitch)
        let fy = sin(pitch)
        let fz = -cos(p.yaw) * cos(pitch)
        let eyeY = Self.eyeHeight
        var best: Int?
        var bestScore = CGFloat.greatestFiniteMagnitude
        for (i, c) in cabinets.enumerated() {
            let dx = c.focusX - p.x
            let dz = c.focusZ - p.z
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
