import AppKit
import SceneKit

// MARK: - Waypoint graph

/// A small walkable graph (concourse spine plus bay centre lines). The graph is a tree, so BFS routes are unique.
struct ArcadeNav {
    private(set) var nodes: [CGPoint] = []
    private(set) var adjacency: [[Int]] = []

    @discardableResult
    mutating func addNode(_ p: CGPoint) -> Int {
        nodes.append(p)
        adjacency.append([])
        return nodes.count - 1
    }

    mutating func link(_ a: Int, _ b: Int) {
        guard a != b, a < nodes.count, b < nodes.count else { return }
        if !adjacency[a].contains(b) { adjacency[a].append(b) }
        if !adjacency[b].contains(a) { adjacency[b].append(a) }
    }

    func nearest(_ p: CGPoint) -> Int? {
        var best: Int?
        var bestD = CGFloat.greatestFiniteMagnitude
        for (i, n) in nodes.enumerated() {
            let d = (n.x - p.x) * (n.x - p.x) + (n.y - p.y) * (n.y - p.y)
            if d < bestD { bestD = d; best = i }
        }
        return best
    }

    /// Waypoints from `from` to `to` (the start itself is not included).
    func route(from: CGPoint, to: CGPoint) -> [CGPoint] {
        guard let s = nearest(from), let t = nearest(to) else { return [to] }
        var prev = [Int](repeating: -1, count: nodes.count)
        var seen = [Bool](repeating: false, count: nodes.count)
        var queue = [s]
        seen[s] = true
        var head = 0
        while head < queue.count {
            let u = queue[head]
            head += 1
            if u == t { break }
            for v in adjacency[u] where !seen[v] {
                seen[v] = true
                prev[v] = u
                queue.append(v)
            }
        }
        var chain: [Int] = []
        var cur = t
        while cur != -1 {
            chain.append(cur)
            if cur == s { break }
            cur = prev[cur]
        }
        chain.reverse()
        var out = chain.map { nodes[$0] }
        out.append(to)
        return out
    }
}

// MARK: - A single patron

/// A hand-built humanoid: lofted torso, limbs with elbows and knees, textured face, hair, jacket and accessories.
/// Every patron owns its own geometry and textures, so each reads as an individual.
final class Patron {
    enum State {
        case walking
        case playing(until: CGFloat)
        case watching(until: CGFloat)
        case idle(until: CGFloat)
    }
    enum Intent { case none, play, watch }
    enum Outcome { case none, needGoal, finishedActivity }
    enum Role { case player, wanderer }

    let root = SCNNode()
    let look: PatronLook
    let role: Role
    private let rig = SCNNode()
    private let upper = SCNNode()
    private let headHolder = SCNNode()
    private let armL = SCNNode(), armR = SCNNode()
    private let elbowL = SCNNode(), elbowR = SCNNode()
    private let legL = SCNNode(), legR = SCNNode()
    private let kneeL = SCNNode(), kneeR = SCNNode()
    private let phone = SCNNode()
    private let smokeAnchor = SCNNode()

    // Materials that receive textures once they are generated.
    private let jacketMat: SCNMaterial
    private let sleeveMat: SCNMaterial
    private let jeansMat: SCNMaterial
    private let faceMat: SCNMaterial
    private let hairMat: SCNMaterial
    private let capMat: SCNMaterial?

    var pos: CGPoint
    var heading: CGFloat = 0
    var path: [CGPoint] = []
    var state: State = .walking
    var intent: Intent = .none
    var facingX: CGFloat = 0
    var facingZ: CGFloat = 1
    var approachingSpot = false
    var avoid = CGPoint.zero
    private(set) var baseSpeed: CGFloat

    private var rng: ArcadeRNG
    private let swing: CGFloat
    private let bounce: CGFloat
    private let limp: Bool
    private var phase: CGFloat
    private var playClock: CGFloat = 0
    private var speedNow: CGFloat = 0
    private var walkBlend: CGFloat = 0
    private var isHidden = false
    private var headYaw: CGFloat = 0
    private var headYawTarget: CGFloat = 0
    private var glanceClock: CGFloat = 0
    private var idleKind = 0
    private var idleLean: CGFloat = 0

    var isBusy: Bool {
        if case .walking = state { return false }
        return true
    }

    @MainActor
    init(position: CGPoint, look: PatronLook, role: Role, shadow: SCNGeometry) {
        var lr = ArcadeRNG(seed: look.seed &+ 321)
        var speed0 = lr.range(0.55, 0.85)
        let swing0 = lr.range(0.5, 0.62)
        let bounce0 = lr.range(0.012, 0.03)
        let limp0 = lr.unit() < 0.12
        let phase0 = lr.range(0, 6)
        let heading0 = lr.range(0, .pi * 2)
        if limp0 { speed0 *= 0.8 }
        func m(_ c: NSColor, _ r: CGFloat, metal: CGFloat = 0) -> SCNMaterial { EnvMat.pbr(c, rough: r, metal: metal) }
        let skin = look.skin.ns
        self.look = look
        self.role = role
        self.pos = position
        self.rng = lr
        self.baseSpeed = speed0
        self.swing = swing0
        self.bounce = bounce0
        self.limp = limp0
        self.phase = phase0
        self.heading = heading0
        self.jacketMat = m(look.body.ns, 0.8)
        self.sleeveMat = m(look.style == .varsity ? look.accent.ns : look.body.ns, 0.8)
        self.jeansMat = m([NSColor(srgbRed: 0.10, green: 0.15, blue: 0.30, alpha: 1), NSColor(srgbRed: 0.05, green: 0.05, blue: 0.05, alpha: 1),
                           NSColor(srgbRed: 0.3, green: 0.42, blue: 0.58, alpha: 1), NSColor(srgbRed: 0.22, green: 0.22, blue: 0.24, alpha: 1)][look.jeans % 4], 0.85)
        self.faceMat = m(skin, 0.55)
        self.hairMat = m(look.hairColor.ns, 0.5)
        self.capMat = look.hair == .cap ? m(look.accent.scaled(0.9).ns, 0.8) : nil

        root.scale = SCNVector3(look.build, look.height / 1.75, look.build * 0.96)
        root.addChildNode(rig)
        rig.addChildNode(upper)
        upper.position = SCNVector3(0, 0.9, 0)
        let skinMat = m(skin, 0.55)
        let shoeMat = m(look.shoe.ns, 0.5)
        let soleMat = m(NSColor(srgbRed: 0.85, green: 0.85, blue: 0.82, alpha: 1), 0.8)

        func node(_ g: SCNGeometry, _ mat: SCNMaterial, at p: SCNVector3, parent: SCNNode) -> SCNNode {
            g.firstMaterial = mat
            let n = SCNNode(geometry: g)
            n.position = p
            n.castsShadow = false
            parent.addChildNode(n)
            return n
        }

        // Torso (hips at y = 0 of `upper`), neck, head.
        let torsoRings: [EnvRing] = [
            EnvRing(y: -0.06, rx: 0.165, rz: 0.105), EnvRing(y: 0.06, rx: 0.152, rz: 0.098),
            EnvRing(y: 0.22, rx: 0.162, rz: 0.106, cz: 0.004), EnvRing(y: 0.38, rx: 0.186, rz: 0.114, cz: 0.01),
            EnvRing(y: 0.50, rx: 0.205, rz: 0.104), EnvRing(y: 0.55, rx: 0.15, rz: 0.085), EnvRing(y: 0.58, rx: 0.07, rz: 0.06)
        ]
        _ = node(EnvMesh.loft(torsoRings, segments: 16, capBottom: true), jacketMat, at: SCNVector3(0, 0, 0), parent: upper)
        let neck = SCNCylinder(radius: 0.048, height: 0.12)
        _ = node(neck, skinMat, at: SCNVector3(0, 0.6, 0.004), parent: upper)
        upper.addChildNode(headHolder)
        headHolder.position = SCNVector3(0, 0.6, 0.006)
        let headRings: [EnvRing] = [
            EnvRing(y: 0.0, rx: 0.036, rz: 0.04, cz: 0.02), EnvRing(y: 0.04, rx: 0.062, rz: 0.07, cz: 0.012),
            EnvRing(y: 0.10, rx: 0.082, rz: 0.092, cz: 0.006), EnvRing(y: 0.16, rx: 0.09, rz: 0.10),
            EnvRing(y: 0.21, rx: 0.078, rz: 0.088), EnvRing(y: 0.245, rx: 0.045, rz: 0.055), EnvRing(y: 0.255, rx: 0.015, rz: 0.02)
        ]
        _ = node(EnvMesh.loft(headRings, segments: 20, capTop: true), faceMat, at: SCNVector3(0, 0, 0), parent: headHolder)
        _ = node(SCNSphere(radius: 0.017), skinMat, at: SCNVector3(0, 0.105, 0.098), parent: headHolder)            // nose
        for sx in [-1.0, 1.0] {
            let ear = node(SCNSphere(radius: 0.02), skinMat, at: SCNVector3(CGFloat(sx) * 0.088, 0.115, -0.005), parent: headHolder)
            ear.scale = SCNVector3(0.5, 1, 0.8)
        }

        // Hair and headwear.
        func capRings(from y0: CGFloat, grow: CGFloat) -> [EnvRing] {
            headRings.filter { $0.y >= y0 }.map { EnvRing(y: $0.y + (grow > 0.01 ? 0.004 : 0.001), rx: $0.rx + grow, rz: $0.rz + grow, cx: $0.cx, cz: $0.cz - 0.002) }
        }
        switch look.hair {
        case .pompadour:
            _ = node(EnvMesh.loft(capRings(from: 0.13, grow: 0.007), segments: 20, capTop: true), hairMat, at: SCNVector3(0, 0, 0), parent: headHolder)
            let q = node(SCNSphere(radius: 0.06), hairMat, at: SCNVector3(0, 0.255, 0.05), parent: headHolder)
            q.scale = SCNVector3(1.1, 0.65, 1.5)
        case .buzz:
            _ = node(EnvMesh.loft(capRings(from: 0.15, grow: 0.003), segments: 20, capTop: true), hairMat, at: SCNVector3(0, 0, 0), parent: headHolder)
        case .ponytail:
            _ = node(EnvMesh.loft(capRings(from: 0.12, grow: 0.008), segments: 20, capTop: true), hairMat, at: SCNVector3(0, 0, 0), parent: headHolder)
            let tail = node(SCNCapsule(capRadius: 0.026, height: 0.22), hairMat, at: SCNVector3(0, 0.12, -0.12), parent: headHolder)
            tail.eulerAngles = SCNVector3(-0.5, 0, 0)
        case .cap:
            let cm = capMat ?? hairMat
            _ = node(EnvMesh.loft(capRings(from: 0.14, grow: 0.011), segments: 20, capTop: true), cm, at: SCNVector3(0, 0, 0), parent: headHolder)
            let brim = node(SCNBox(width: 0.16, height: 0.008, length: 0.1, chamferRadius: 0.004), cm, at: SCNVector3(0, 0.15, 0.13), parent: headHolder)
            brim.eulerAngles = SCNVector3(0.12, 0, 0)
        case .beanie:
            let cm = m(look.accent.scaled(0.8).ns, 0.9)
            _ = node(EnvMesh.loft(capRings(from: 0.115, grow: 0.014), segments: 20, capTop: true), cm, at: SCNVector3(0, 0, 0), parent: headHolder)
            let band = node(SCNTube(innerRadius: 0.085, outerRadius: 0.1, height: 0.035), cm, at: SCNVector3(0, 0.135, 0), parent: headHolder)
            band.scale = SCNVector3(1, 1, 1.1)
        }

        // Accessories.
        if look.glasses {
            let frame = m(NSColor(srgbRed: 0.05, green: 0.05, blue: 0.06, alpha: 1), 0.3)
            for sx in [-1.0, 1.0] {
                let ring = node(SCNTorus(ringRadius: 0.024, pipeRadius: 0.003), frame, at: SCNVector3(CGFloat(sx) * 0.037, 0.148, 0.094), parent: headHolder)
                ring.eulerAngles = SCNVector3(CGFloat.pi / 2, 0, 0)
            }
            _ = node(SCNBox(width: 0.02, height: 0.004, length: 0.004, chamferRadius: 0), frame, at: SCNVector3(0, 0.152, 0.096), parent: headHolder)
        }
        if look.headphones {
            let cup = m(NSColor(srgbRed: 0.08, green: 0.08, blue: 0.09, alpha: 1), 0.4)
            for sx in [-1.0, 1.0] {
                let c = node(SCNCylinder(radius: 0.038, height: 0.03), cup, at: SCNVector3(CGFloat(sx) * 0.098, 0.115, 0), parent: headHolder)
                c.eulerAngles = SCNVector3(0, 0, CGFloat.pi / 2)
            }
            let band = node(SCNTorus(ringRadius: 0.1, pipeRadius: 0.005), cup, at: SCNVector3(0, 0.13, 0), parent: headHolder)
            band.eulerAngles = SCNVector3(CGFloat.pi / 2, 0, 0)
            band.scale = SCNVector3(1, 1, 1.0)
        }
        if look.chain {
            let gold = m(NSColor(srgbRed: 0.95, green: 0.75, blue: 0.25, alpha: 1), 0.25, metal: 1)
            let ch = node(SCNTorus(ringRadius: 0.085, pipeRadius: 0.004), gold, at: SCNVector3(0, 0.5, 0.045), parent: upper)
            ch.eulerAngles = SCNVector3(0.5, 0, 0)
        }
        if look.cigarette {
            let ci = node(SCNBox(width: 0.006, height: 0.006, length: 0.07, chamferRadius: 0), m(NSColor(srgbRed: 0.95, green: 0.93, blue: 0.88, alpha: 1), 0.9),
                          at: SCNVector3(0.016, 0.066, 0.11), parent: headHolder)
            ci.eulerAngles = SCNVector3(0.1, -0.15, 0)
            let tip = EnvMat.emissive(NSColor(srgbRed: 1.0, green: 0.45, blue: 0.1, alpha: 1), intensity: 1.6)
            _ = node(SCNBox(width: 0.007, height: 0.007, length: 0.006, chamferRadius: 0), tip, at: SCNVector3(0.0185, 0.0675, 0.147), parent: headHolder)
            headHolder.addChildNode(smokeAnchor)
            smokeAnchor.position = SCNVector3(0.02, 0.07, 0.15)
        }

        // Arms: shoulder holder > upper arm > elbow holder > forearm + hand.
        func buildArm(_ holder: SCNNode, _ elbow: SCNNode, x: CGFloat) {
            holder.position = SCNVector3(x, 0.50, 0)
            upper.addChildNode(holder)
            let sleeveMaterial = look.style == .hawaiian ? jacketMat : sleeveMat
            let up = EnvMesh.loft([EnvRing(y: 0, rx: 0.056, rz: 0.054), EnvRing(y: -0.14, rx: 0.052, rz: 0.05), EnvRing(y: -0.29, rx: 0.042, rz: 0.042)],
                                  segments: 10, capTop: true, v0: 0, v1: 0.55)
            _ = node(up, sleeveMaterial, at: SCNVector3(0, 0, 0), parent: holder)
            holder.addChildNode(elbow)
            elbow.position = SCNVector3(0, -0.29, 0)
            let fore = EnvMesh.loft([EnvRing(y: 0, rx: 0.042, rz: 0.042), EnvRing(y: -0.15, rx: 0.036, rz: 0.036), EnvRing(y: -0.27, rx: 0.03, rz: 0.03)],
                                    segments: 10, v0: 0.55, v1: 1)
            let foreMat = look.style == .hawaiian ? skinMat : sleeveMaterial
            _ = node(fore, foreMat, at: SCNVector3(0, 0, 0), parent: elbow)
            let hand = node(SCNSphere(radius: 0.034), skinMat, at: SCNVector3(0, -0.3, 0.004), parent: elbow)
            hand.scale = SCNVector3(0.8, 1.15, 0.7)
        }
        buildArm(armL, elbowL, x: -0.225)
        buildArm(armR, elbowR, x: 0.225)
        // Phone for the idle "check your phone" pose.
        let phoneMat = EnvMat.emissive(NSColor(srgbRed: 0.55, green: 0.75, blue: 1.0, alpha: 1), intensity: 1.2)
        let body = SCNBox(width: 0.07, height: 0.005, length: 0.14, chamferRadius: 0.004)
        body.materials = [m(NSColor(srgbRed: 0.03, green: 0.03, blue: 0.035, alpha: 1), 0.3), phoneMat, m(NSColor(white: 0.1, alpha: 1), 0.4),
                          m(NSColor(white: 0.1, alpha: 1), 0.4), phoneMat, m(NSColor(white: 0.1, alpha: 1), 0.4)]
        phone.geometry = body
        phone.position = SCNVector3(0, -0.29, 0.045)
        phone.eulerAngles = SCNVector3(0.2, 0, 0)
        phone.isHidden = true
        elbowR.addChildNode(phone)

        // Legs: hip holder > thigh > knee holder > shin + shoe.
        func buildLeg(_ hip: SCNNode, _ knee: SCNNode, x: CGFloat) {
            hip.position = SCNVector3(x, 0.9, 0)
            rig.addChildNode(hip)
            let thigh = EnvMesh.loft([EnvRing(y: -0.44, rx: 0.06, rz: 0.062), EnvRing(y: -0.22, rx: 0.076, rz: 0.078), EnvRing(y: 0, rx: 0.088, rz: 0.09)],
                                     segments: 10, v0: 0.5, v1: 1)
            _ = node(thigh, jeansMat, at: SCNVector3(0, 0, 0), parent: hip)
            hip.addChildNode(knee)
            knee.position = SCNVector3(0, -0.44, 0)
            let shin = EnvMesh.loft([EnvRing(y: -0.41, rx: 0.04, rz: 0.042), EnvRing(y: -0.2, rx: 0.05, rz: 0.054), EnvRing(y: 0, rx: 0.059, rz: 0.061)],
                                    segments: 10, v0: 0, v1: 0.5)
            _ = node(shin, jeansMat, at: SCNVector3(0, 0, 0), parent: knee)
            let shoe = node(SCNBox(width: 0.1, height: 0.065, length: 0.25, chamferRadius: 0.025), shoeMat, at: SCNVector3(0, -0.43, 0.05), parent: knee)
            _ = shoe
            _ = node(SCNBox(width: 0.104, height: 0.02, length: 0.255, chamferRadius: 0.008), soleMat, at: SCNVector3(0, -0.457, 0.05), parent: knee)
        }
        buildLeg(legL, kneeL, x: -0.088)
        buildLeg(legR, kneeR, x: 0.088)

        let shadowNode = SCNNode(geometry: shadow)
        shadowNode.eulerAngles.x = -CGFloat.pi / 2
        shadowNode.position = SCNVector3(0, 0.025, 0)
        shadowNode.scale = SCNVector3(0.6, 0.5, 1)
        shadowNode.castsShadow = false
        root.addChildNode(shadowNode)

        path.reserveCapacity(24)
        apply()
        pose(walk: 0, phase: 0, t: 0)
    }

    /// Fills the generated textures into the materials (main actor, once they exist).
    @MainActor
    func applyTextures(_ t: PatronTextureSet, smoke: CGImage?, showSmoke: Bool) {
        EnvMat.apply(jacketMat, t.jacket, scaleX: 1, scaleY: 1)
        EnvMat.apply(sleeveMat, t.sleeve, scaleX: 1, scaleY: 1)
        EnvMat.apply(jeansMat, t.jeans, scaleX: 1, scaleY: 1)
        if t.jacket.emission != nil { jacketMat.emission.intensity = 1.5 }
        if t.sleeve.emission != nil { sleeveMat.emission.intensity = 1.5 }
        if look.style == .varsity { jacketMat.roughness.intensity = 1 }
        faceMat.diffuse.contents = t.face
        EnvMat.configure(faceMat.diffuse, repeating: false)
        hairMat.diffuse.contents = t.hair
        EnvMat.configure(hairMat.diffuse, repeating: true)
        if let capMat, let cap = t.cap {
            capMat.diffuse.contents = cap
            EnvMat.configure(capMat.diffuse, repeating: true)
        }
        if look.cigarette, let smoke, showSmoke {
            let ps = SCNParticleSystem()
            ps.particleImage = smoke
            ps.birthRate = 7
            ps.particleLifeSpan = 2.6
            ps.particleLifeSpanVariation = 0.8
            ps.particleSize = 0.05
            ps.particleSizeVariation = 0.02
            ps.particleColor = NSColor(srgbRed: 0.8, green: 0.8, blue: 0.85, alpha: 0.10)
            ps.particleVelocity = 0.12
            ps.particleVelocityVariation = 0.05
            ps.emittingDirection = SCNVector3(0, 1, 0.1)
            ps.spreadingAngle = 25
            ps.blendMode = .alpha
            ps.isLightingEnabled = false
            ps.isLocal = false
            smokeAnchor.addParticleSystem(ps)
        }
    }

    func setHidden(_ h: Bool) {
        if h != isHidden {
            isHidden = h
            root.isHidden = h
            if !h { apply() }
        }
    }

    private func apply() {
        root.position = SCNVector3(pos.x, 0, pos.y)
        root.eulerAngles = SCNVector3(0, heading, 0)
    }

    private func turn(toward target: CGFloat, dt: CGFloat, rate: CGFloat) {
        var diff = target - heading
        while diff > .pi { diff -= .pi * 2 }
        while diff < -.pi { diff += .pi * 2 }
        heading += diff * min(1, dt * rate)
    }

    func beginIdle(until: CGFloat) {
        state = .idle(until: until)
        idleKind = Int(rng.unit() * 3) % 3
        idleLean = rng.range(-1, 1)
        playClock = 0
        path.removeAll(keepingCapacity: true)
    }

    // MARK: Pose

    /// Sets every joint. `walk` blends the walk cycle (0 standing ... 1 full stride).
    private func pose(walk: CGFloat, phase ph: CGFloat, t: CGFloat) {
        let s = sin(ph), cph = cos(ph)
        let breathe = sin(t * 1.6) * 0.012
        let legA = swing * walk
        legL.eulerAngles = SCNVector3(-legA * s * (limp ? 0.5 : 1), 0, 0.02)
        legR.eulerAngles = SCNVector3(legA * s, 0, -0.02)
        kneeL.eulerAngles = SCNVector3(0.95 * walk * max(0, cph) * (limp ? 0.5 : 1), 0, 0)
        kneeR.eulerAngles = SCNVector3(0.95 * walk * max(0, -cph), 0, 0)
        let armA = 0.55 * walk
        armL.eulerAngles = SCNVector3(armA * s, 0, 0.07 + breathe)
        armR.eulerAngles = SCNVector3(-armA * s, 0, -0.07 - breathe)
        elbowL.eulerAngles = SCNVector3(-(0.18 + 0.55 * walk * max(0, -s)), 0, 0)
        elbowR.eulerAngles = SCNVector3(-(0.18 + 0.55 * walk * max(0, s)), 0, 0)
        rig.position = SCNVector3(0, abs(s) * bounce * walk, 0)
        upper.eulerAngles = SCNVector3(0.04 * walk + breathe, s * 0.09 * walk, 0)
        rig.eulerAngles = SCNVector3(0, 0, limp ? s * 0.04 * walk : 0)
        headHolder.eulerAngles = SCNVector3(-0.03 * cos(ph * 2) * walk, headYaw, 0)
        phone.isHidden = true
    }

    // MARK: Update

    /// Advances one frame. `animate` is false when far from the player (no limb animation).
    func update(dt: CGFloat, clock: CGFloat, player: CGPoint, colliders: [CGRect], animate: Bool, visible: Bool) -> Outcome {
        var outcome = Outcome.none
        playClock += dt
        // Head glances: pick a new look target every couple of seconds.
        glanceClock -= dt
        if glanceClock <= 0 {
            glanceClock = rng.range(1.2, 3.8)
            headYawTarget = rng.unit() < 0.5 ? 0 : rng.range(-0.9, 0.9)
        }
        switch state {
        case .playing(let until):
            turn(toward: atan2(-facingX, -facingZ), dt: dt, rate: 6)
            headYaw += (rng.unit() < 0.0 ? 0 : (sin(playClock * 0.9) * 0.08 - headYaw)) * min(1, dt * 4)
            if animate {
                pose(walk: 0, phase: 0, t: playClock)
                // Hands on the controls: left works the stick, right hammers buttons; body leans in and shifts weight.
                let stick = sin(playClock * 3.1) * 0.06, mash = abs(sin(playClock * 9.7)) * 0.10 * (sin(playClock * 0.8) > -0.3 ? 1 : 0.2)
                armL.eulerAngles = SCNVector3(-0.95 + stick, 0, 0.14)
                armR.eulerAngles = SCNVector3(-1.0, 0, -0.14)
                elbowL.eulerAngles = SCNVector3(-1.0 + stick * 0.8, 0, 0)
                elbowR.eulerAngles = SCNVector3(-0.95 - mash, 0, 0)
                upper.eulerAngles = SCNVector3(0.13 + sin(playClock * 2.2) * 0.012, sin(playClock * 0.6) * 0.05, 0)
                headHolder.eulerAngles = SCNVector3(-0.1 + sin(playClock * 1.4) * 0.03, headYaw, 0)
                rig.eulerAngles = SCNVector3(0, 0, sin(playClock * 0.7) * 0.025)
                rig.position = SCNVector3(0, 0, 0)
            }
            if clock >= until { state = .walking; intent = .none; outcome = .finishedActivity }
        case .watching(let until):
            turn(toward: atan2(-facingX, -facingZ), dt: dt, rate: 4)
            if animate {
                pose(walk: 0, phase: 0, t: playClock)
                armL.eulerAngles = SCNVector3(-0.35, 0, 0.12)
                elbowL.eulerAngles = SCNVector3(-1.3, 0, 0)       // arms folded
                armR.eulerAngles = SCNVector3(-0.35, 0, -0.12)
                elbowR.eulerAngles = SCNVector3(-1.3, 0, 0)
                headHolder.eulerAngles = SCNVector3(-0.05, sin(playClock * 0.5) * 0.12, 0)
                rig.eulerAngles = SCNVector3(0, 0, sin(playClock * 0.9) * 0.025)
            }
            if clock >= until { state = .walking; intent = .none; outcome = .finishedActivity }
        case .idle(let until):
            headYaw += (headYawTarget - headYaw) * min(1, dt * 3)
            if animate {
                pose(walk: 0, phase: 0, t: playClock)
                rig.eulerAngles = SCNVector3(0, 0, idleLean * 0.03 + sin(playClock * 0.6) * 0.01)      // leaning on a foot
                if idleKind == 1 {                                                                       // checking a phone
                    armR.eulerAngles = SCNVector3(-0.75, 0, -0.1)
                    elbowR.eulerAngles = SCNVector3(-1.85, 0, 0)
                    headHolder.eulerAngles = SCNVector3(0.35, headYaw * 0.3, 0)
                    phone.isHidden = false
                } else if idleKind == 2 {                                                                // hand in pocket
                    armL.eulerAngles = SCNVector3(0.1, 0, 0.35)
                    elbowL.eulerAngles = SCNVector3(-0.55, 0, 0)
                }
            }
            if clock >= until { state = .walking; outcome = .needGoal }
        case .walking:
            guard let next = path.first else {
                speedNow = 0
                walkBlend += (0 - walkBlend) * min(1, dt * 8)
                outcome = .needGoal
                if animate { pose(walk: walkBlend, phase: phase, t: clock) }
                break
            }
            let dx = next.x - pos.x, dz = next.y - pos.y
            let dist = (dx * dx + dz * dz).squareRoot()
            if dist < 0.14 {
                path.removeFirst()
                if path.isEmpty {
                    switch intent {
                    case .play:
                        let long: CGFloat = role == .player ? rng.range(18, 45) : rng.range(6, 14)
                        state = .playing(until: clock + long)
                        playClock = 0
                    case .watch:
                        state = .watching(until: clock + rng.range(5, 14))
                        playClock = 0
                    case .none:
                        break
                    }
                    approachingSpot = false
                }
                break
            }
            var vx = dx / dist, vz = dz / dist
            var speed = baseSpeed

            // Keep clear of the player: slow down when they are close ahead and drift away.
            let px = pos.x - player.x, pz = pos.y - player.y
            let pd = (px * px + pz * pz).squareRoot()
            if pd < 2.0, pd > 0.001 {
                let ahead = (-px * vx - pz * vz) / pd
                if ahead > 0.25 { speed *= max(0.0, min(1, (pd - 0.75) / 1.1)) }
                if !approachingSpot {
                    let push = (2.0 - pd) * 0.7
                    vx += px / pd * push
                    vz += pz / pd * push
                }
            }
            vx += avoid.x
            vz += avoid.y
            speedNow += (speed - speedNow) * min(1, dt * 6)
            let vl = max(0.001, (vx * vx + vz * vz).squareRoot())
            pos.x += vx / vl * speedNow * dt
            pos.y += vz / vl * speedNow * dt
            turn(toward: atan2(vx, vz), dt: dt, rate: 8)
            walkBlend += (min(1, speedNow / 0.7) - walkBlend) * min(1, dt * 8)
            phase += speedNow * dt * 5.6
            headYaw += (headYawTarget * 0.25 - headYaw) * min(1, dt * 2)
            if animate { pose(walk: walkBlend, phase: phase, t: clock) }
        }
        // Slide out of props and cabinets (axis-aligned boxes grown by the body radius).
        let r: CGFloat = 0.24
        for b in colliders where pos.x > b.minX - r && pos.x < b.maxX + r && pos.y > b.minY - r && pos.y < b.maxY + r {
            let dl = pos.x - (b.minX - r), dr = (b.maxX + r) - pos.x, dd = pos.y - (b.minY - r), du = (b.maxY + r) - pos.y
            let m = min(min(dl, dr), min(dd, du))
            if m == dl { pos.x = b.minX - r } else if m == dr { pos.x = b.maxX + r } else if m == dd { pos.y = b.minY - r } else { pos.y = b.maxY + r }
        }
        if visible { apply() }
        return outcome
    }
}

// MARK: - Patron system

/// Simulated on SceneKit's render thread (`update`) with real dt. All state is guarded by `lock`;
/// SceneKit tree edits from the main thread (`rebuild`) happen outside the lock.
final class PatronSystem: @unchecked Sendable {
    struct Spot {
        var point: CGPoint
        var facingX: CGFloat
        var facingZ: CGFloat
    }

    struct PoseInfo {
        var pos: CGPoint
        var heading: CGFloat
        var busy: Bool
    }

    let root = SCNNode()
    private let lock = NSLock()
    private var patrons: [Patron] = []
    private var nav = ArcadeNav()
    private var spots: [Spot] = []
    private var colliders: [CGRect] = []
    private var rng = ArcadeRNG(seed: 0xFA7)
    private var clock: CGFloat = 0
    private var activeCount = 6
    private var positionsBuf: [CGPoint] = []

    @MainActor
    func rebuild(nav newNav: ArcadeNav, cabinets: [CabinetNode], colliders newColliders: [CGRect], count: Int,
                 onTextures: (@escaping (ArcadeTextureSet) -> Void) -> Void) {
        lock.lock()
        let old = patrons
        patrons = []
        lock.unlock()
        for p in old { p.root.removeFromParentNode() }
        guard !newNav.nodes.isEmpty else { return }

        var newSpots: [Spot] = []
        newSpots.reserveCapacity(cabinets.count)
        for c in cabinets {
            let d = c.frontDepth + 0.55
            newSpots.append(Spot(point: CGPoint(x: c.worldX + c.facingX * d, y: c.worldZ + c.facingZ * d),
                                 facingX: c.facingX, facingZ: c.facingZ))
        }

        var localRng = ArcadeSeed.rng(0xFA7)
        let shadow = CabinetFactory.contactShadowGeometry
        let looks = PatronLook.plan(count: ArcadeTextureSet.patronPlanCount, seed: ArcadeSeed.value)
        var made: [Patron] = []
        for i in 0..<min(count, looks.count) {
            let start = newNav.nodes[Int(localRng.unit() * CGFloat(newNav.nodes.count)) % newNav.nodes.count]
            let p = Patron(position: start, look: looks[i], role: i < 2 ? .player : .wanderer, shadow: shadow)
            root.addChildNode(p.root)
            made.append(p)
            onTextures { set in
                if i < set.patrons.count { p.applyTextures(set.patrons[i], smoke: set.smoke, showSmoke: true) }
            }
        }

        lock.lock()
        nav = newNav
        spots = newSpots
        colliders = newColliders
        rng = localRng
        patrons = made
        positionsBuf.reserveCapacity(count)
        lock.unlock()
    }

    func setCount(_ n: Int) {
        lock.lock()
        activeCount = n
        lock.unlock()
    }

    func positions() -> [CGPoint] {
        lock.lock()
        defer { lock.unlock() }
        positionsBuf.removeAll(keepingCapacity: true)
        let n = min(activeCount, patrons.count)
        for i in 0..<n { positionsBuf.append(patrons[i].pos) }
        return positionsBuf
    }

    func poses() -> [PoseInfo] {
        lock.lock()
        defer { lock.unlock() }
        let n = min(activeCount, patrons.count)
        return (0..<n).map { PoseInfo(pos: patrons[$0].pos, heading: patrons[$0].heading, busy: patrons[$0].isBusy) }
    }

    func update(dt: CGFloat, player: CGPoint) {
        lock.lock()
        defer { lock.unlock() }
        clock += dt
        let n = patrons.count
        for i in 0..<n {
            let p = patrons[i]
            let dx = p.pos.x - player.x, dz = p.pos.y - player.y
            let d2 = dx * dx + dz * dz
            let hidden = i >= activeCount || d2 > 40 * 40
            p.setHidden(hidden)
            if i >= activeCount { continue }
            // Separation from other patrons.
            var ax: CGFloat = 0, az: CGFloat = 0
            for j in 0..<n where j != i && j < activeCount {
                let ox = p.pos.x - patrons[j].pos.x, oz = p.pos.y - patrons[j].pos.y
                let od = (ox * ox + oz * oz).squareRoot()
                if od < 1.1, od > 0.001 {
                    ax += ox / od * (1.1 - od)
                    az += oz / od * (1.1 - od)
                }
            }
            p.avoid = CGPoint(x: ax, y: az)
            switch p.update(dt: dt, clock: clock, player: player, colliders: colliders, animate: d2 < 400, visible: !hidden) {
            case .needGoal: chooseGoal(p)
            case .finishedActivity: leaveCabinet(p)
            case .none: break
            }
        }
    }

    private func randomIndex(_ n: Int) -> Int { Int(rng.unit() * CGFloat(n)) % max(1, n) }

    private func chooseGoal(_ p: Patron) {
        p.intent = .none
        p.approachingSpot = false
        let r = rng.unit()
        let playChance: CGFloat = p.role == .player ? 0.70 : 0.10
        let watchChance: CGFloat = p.role == .player ? 0.12 : 0.15
        let idleChance: CGFloat = p.role == .player ? 0.04 : 0.22
        if r < idleChance {
            p.beginIdle(until: clock + rng.range(2.5, 7))
            return
        }
        var dest: CGPoint?
        if !spots.isEmpty, r < idleChance + playChance + watchChance {
            let s = spots[randomIndex(spots.count)]
            p.facingX = s.facingX
            p.facingZ = s.facingZ
            if r < idleChance + playChance {
                dest = s.point
                p.intent = .play
            } else {
                let perpX = -s.facingZ, perpZ = s.facingX
                let lateral: CGFloat = rng.unit() < 0.5 ? -0.6 : 0.6
                dest = CGPoint(x: s.point.x + s.facingX * 0.85 + perpX * lateral, y: s.point.y + s.facingZ * 0.85 + perpZ * lateral)
                p.intent = .watch
            }
            p.approachingSpot = true
        } else if !nav.nodes.isEmpty {
            dest = nav.nodes[randomIndex(nav.nodes.count)]
        }
        guard let goal = dest else { return }
        p.path = nav.route(from: p.pos, to: goal)
    }

    private func leaveCabinet(_ p: Patron) {
        p.intent = .none
        p.approachingSpot = false
        if let n = nav.nearest(p.pos) { p.path = [nav.nodes[n]] }
    }
}
