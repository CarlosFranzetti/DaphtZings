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

// MARK: - Shared patron parts (one geometry per part and colour, one material per colour)

@MainActor
enum PatronFactory {
    static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: 1) }

    static let skinColors: [NSColor] = [
        rgb(0.96, 0.80, 0.67), rgb(0.88, 0.68, 0.52), rgb(0.78, 0.56, 0.40),
        rgb(0.62, 0.42, 0.30), rgb(0.46, 0.30, 0.21), rgb(0.33, 0.21, 0.15)
    ]
    static let teeColors: [NSColor] = [
        rgb(0.90, 0.25, 0.30), rgb(0.20, 0.55, 0.95), rgb(0.98, 0.78, 0.20), rgb(0.30, 0.80, 0.45),
        rgb(0.72, 0.38, 0.92), rgb(0.95, 0.55, 0.20), rgb(0.92, 0.92, 0.95), rgb(0.15, 0.18, 0.25)
    ]
    static let hoodieColors: [NSColor] = [
        rgb(0.30, 0.31, 0.35), rgb(0.08, 0.08, 0.10), rgb(0.45, 0.12, 0.16), rgb(0.12, 0.20, 0.38),
        rgb(0.20, 0.38, 0.28), rgb(0.60, 0.40, 0.18)
    ]
    static let jacketColors: [NSColor] = [
        rgb(0.07, 0.07, 0.08), rgb(0.22, 0.34, 0.52), rgb(0.30, 0.34, 0.20), rgb(0.62, 0.15, 0.14), rgb(0.55, 0.42, 0.28)
    ]
    /// Varsity jackets: (body, sleeves).
    static let varsityColors: [(NSColor, NSColor)] = [
        (rgb(0.55, 0.08, 0.12), rgb(0.93, 0.90, 0.80)),
        (rgb(0.10, 0.18, 0.45), rgb(0.92, 0.92, 0.95)),
        (rgb(0.10, 0.38, 0.22), rgb(0.95, 0.78, 0.22)),
        (rgb(0.08, 0.08, 0.10), rgb(0.80, 0.18, 0.18))
    ]
    static let pantsColors: [NSColor] = [
        rgb(0.14, 0.20, 0.36), rgb(0.22, 0.30, 0.46), rgb(0.10, 0.10, 0.12), rgb(0.50, 0.42, 0.30),
        rgb(0.28, 0.28, 0.30), rgb(0.26, 0.30, 0.20)
    ]
    static let shoeColors: [NSColor] = [
        rgb(0.92, 0.92, 0.94), rgb(0.08, 0.08, 0.09), rgb(0.80, 0.14, 0.16), rgb(0.50, 0.52, 0.56), rgb(0.95, 0.80, 0.20)
    ]
    static let hairColors: [NSColor] = [
        rgb(0.05, 0.04, 0.04), rgb(0.20, 0.12, 0.08), rgb(0.36, 0.22, 0.12), rgb(0.80, 0.64, 0.30),
        rgb(0.50, 0.20, 0.12), rgb(0.70, 0.70, 0.72), rgb(0.85, 0.25, 0.55), rgb(0.20, 0.55, 0.85)
    ]
    static let capColors: [NSColor] = [
        rgb(0.80, 0.14, 0.16), rgb(0.10, 0.16, 0.38), rgb(0.08, 0.08, 0.09), rgb(0.12, 0.40, 0.24), rgb(0.92, 0.92, 0.92)
    ]
    static let beanieColors: [NSColor] = [
        rgb(0.50, 0.52, 0.56), rgb(0.85, 0.65, 0.15), rgb(0.08, 0.08, 0.09), rgb(0.14, 0.52, 0.52), rgb(0.70, 0.20, 0.25)
    ]
    static let packColors: [NSColor] = [
        rgb(0.10, 0.10, 0.12), rgb(0.70, 0.16, 0.18), rgb(0.16, 0.30, 0.55), rgb(0.85, 0.55, 0.15)
    ]

    private static var materials: [String: SCNMaterial] = [:]
    private static var geometries: [String: SCNGeometry] = [:]

    static func material(_ key: String, _ c: NSColor) -> SCNMaterial {
        if let m = materials[key] { return m }
        let m = SCNMaterial()
        m.lightingModel = .lambert
        m.diffuse.contents = c
        materials[key] = m
        return m
    }

    /// One geometry per (part, colour key); every patron wearing that colour shares it.
    static func geometry(_ key: String, colour: NSColor, make: () -> SCNGeometry) -> SCNGeometry {
        if let g = geometries[key] { return g }
        let g = make()
        g.firstMaterial = material(key, colour)
        geometries[key] = g
        return g
    }

    static func torso(_ key: String, _ c: NSColor) -> SCNGeometry {
        geometry("torso|" + key, colour: c) {
            let g = SCNCapsule(capRadius: 0.16, height: 0.62)
            g.radialSegmentCount = 12
            g.capSegmentCount = 4
            return g
        }
    }

    static func sleeve(_ key: String, _ c: NSColor, length: CGFloat) -> SCNGeometry {
        geometry("sleeve\(Int(length * 100))|" + key, colour: c) {
            let g = SCNCylinder(radius: 0.05, height: length)
            g.radialSegmentCount = 8
            return g
        }
    }

    static func head(_ key: String, _ c: NSColor) -> SCNGeometry {
        geometry("head|" + key, colour: c) {
            let g = SCNSphere(radius: 0.11)
            g.segmentCount = 12
            return g
        }
    }

    static func sphere(_ part: String, _ key: String, _ c: NSColor, r: CGFloat) -> SCNGeometry {
        geometry("\(part)|" + key, colour: c) {
            let g = SCNSphere(radius: r)
            g.segmentCount = 10
            return g
        }
    }

    static func cylinder(_ part: String, _ key: String, _ c: NSColor, r: CGFloat, h: CGFloat) -> SCNGeometry {
        geometry("\(part)|" + key, colour: c) {
            let g = SCNCylinder(radius: r, height: h)
            g.radialSegmentCount = 10
            return g
        }
    }

    static func box(_ part: String, _ key: String, _ c: NSColor, w: CGFloat, h: CGFloat, l: CGFloat) -> SCNGeometry {
        geometry("\(part)|" + key, colour: c) { SCNBox(width: w, height: h, length: l, chamferRadius: 0.01) }
    }

    static func capsule(_ part: String, _ key: String, _ c: NSColor, r: CGFloat, h: CGFloat) -> SCNGeometry {
        geometry("\(part)|" + key, colour: c) {
            let g = SCNCapsule(capRadius: r, height: h)
            g.radialSegmentCount = 8
            g.capSegmentCount = 3
            return g
        }
    }
}

// MARK: - Look and gait

enum PatronTop: Int { case tee, hoodie, jacket, varsity }
enum PatronHair: Int { case short, long, bald, cap, beanie }
enum PatronGait: Int { case normal, limp, bounce, shuffle }

// MARK: - A single patron

final class Patron {
    enum State {
        case walking
        case playing(until: CGFloat)
        case watching(until: CGFloat)
    }
    enum Intent { case none, play, watch }
    enum Outcome { case none, needGoal, finishedActivity }

    let root = SCNNode()
    private let rig = SCNNode()
    private let armL = SCNNode()
    private let armR = SCNNode()
    private let legL = SCNNode()
    private let legR = SCNNode()

    var pos: CGPoint
    var heading: CGFloat = 0
    var path: [CGPoint] = []
    var state: State = .walking
    var intent: Intent = .none
    var facingX: CGFloat = 0
    var facingZ: CGFloat = 1
    var approachingSpot = false

    /// Pair walking: the follower mirrors the leader's goals.
    var buddy: Patron?
    var isFollower = false
    var speedScale: CGFloat = 1

    private(set) var baseSpeed: CGFloat
    private let gait: PatronGait
    private let legSwing: CGFloat
    private let cadence: CGFloat
    private let bounce: CGFloat
    private var phase: CGFloat
    private var playClock: CGFloat = 0
    private var speedNow: CGFloat = 0
    private var isHidden = false

    func setBaseSpeed(_ s: CGFloat) { baseSpeed = s }

    @MainActor
    init(position: CGPoint, rng: inout ArcadeRNG, shadow: SCNGeometry) {
        pos = position
        let F = PatronFactory.self
        func pick(_ n: Int) -> Int { Int(rng.unit() * CGFloat(n)) % n }

        // Body type: height 1.55-1.95 m, build thin to heavy.
        let height = rng.range(1.55, 1.95)
        let build = rng.range(0.82, 1.42)
        let sy = height / 1.66
        let depthScale = build * rng.range(0.92, 1.08)

        // Gait.
        let g = rng.unit()
        let gaitKind: PatronGait = g < 0.68 ? .normal : (g < 0.78 ? .limp : (g < 0.89 ? .bounce : .shuffle))
        gait = gaitKind
        var speed = rng.range(0.85, 1.65)
        switch gaitKind {
        case .normal: legSwing = 0.65; cadence = rng.range(0.9, 1.15); bounce = 0.03
        case .limp: legSwing = 0.5; cadence = 0.85; bounce = 0.02; speed *= 0.7
        case .bounce: legSwing = 0.75; cadence = 1.15; bounce = 0.07
        case .shuffle: legSwing = 0.3; cadence = 1.3; bounce = 0.012; speed *= 0.8
        }
        baseSpeed = speed
        phase = rng.range(0, 6)
        heading = rng.range(0, .pi * 2)

        root.scale = SCNVector3(build, sy, depthScale)
        root.addChildNode(rig)

        let skinI = pick(F.skinColors.count)
        let skinKey = "skin\(skinI)"
        let skin = F.skinColors[skinI]

        // Top.
        let top = PatronTop(rawValue: pick(4)) ?? .tee
        var torsoColor = F.teeColors[pick(F.teeColors.count)]
        var torsoKey = "tee"
        var sleeveColor = torsoColor
        var sleeveKey = ""
        switch top {
        case .tee:
            let i = pick(F.teeColors.count); torsoColor = F.teeColors[i]; torsoKey = "tee\(i)"; sleeveColor = torsoColor; sleeveKey = torsoKey
        case .hoodie:
            let i = pick(F.hoodieColors.count); torsoColor = F.hoodieColors[i]; torsoKey = "hood\(i)"; sleeveColor = torsoColor; sleeveKey = torsoKey
        case .jacket:
            let i = pick(F.jacketColors.count); torsoColor = F.jacketColors[i]; torsoKey = "jack\(i)"; sleeveColor = torsoColor; sleeveKey = torsoKey
        case .varsity:
            let i = pick(F.varsityColors.count)
            torsoColor = F.varsityColors[i].0; torsoKey = "var\(i)"
            sleeveColor = F.varsityColors[i].1; sleeveKey = "varS\(i)"
        }

        let body = SCNNode(geometry: F.torso(torsoKey, torsoColor))
        body.position = SCNVector3(0, 1.09, 0)
        rig.addChildNode(body)
        let headNode = SCNNode(geometry: F.head(skinKey, skin))
        headNode.position = SCNVector3(0, 1.52, 0)
        rig.addChildNode(headNode)

        if top == .hoodie {
            let hood = SCNNode(geometry: F.sphere("hood", torsoKey, torsoColor, r: 0.115))
            hood.position = SCNVector3(0, 1.42, -0.085)
            hood.scale = SCNVector3(1.15, 0.8, 0.9)
            rig.addChildNode(hood)
        } else if top == .jacket {
            let collar = SCNNode(geometry: F.cylinder("collar", torsoKey, torsoColor.arcadeScaled(0.7), r: 0.12, h: 0.05))
            collar.position = SCNVector3(0, 1.4, 0)
            rig.addChildNode(collar)
        } else if top == .varsity {
            let hem = SCNNode(geometry: F.cylinder("hem", torsoKey, sleeveColor, r: 0.165, h: 0.05))
            hem.position = SCNVector3(0, 0.82, 0)
            rig.addChildNode(hem)
        }

        // Hair.
        let hair = PatronHair(rawValue: pick(5)) ?? .short
        let hairI = pick(F.hairColors.count)
        switch hair {
        case .short:
            let n = SCNNode(geometry: F.sphere("hairS", "h\(hairI)", F.hairColors[hairI], r: 0.118))
            n.position = SCNVector3(0, 1.555, -0.008)
            n.scale = SCNVector3(1, 0.68, 1.02)
            rig.addChildNode(n)
        case .long:
            let n = SCNNode(geometry: F.sphere("hairS", "h\(hairI)", F.hairColors[hairI], r: 0.118))
            n.position = SCNVector3(0, 1.555, -0.008)
            n.scale = SCNVector3(1, 0.68, 1.02)
            rig.addChildNode(n)
            let back = SCNNode(geometry: F.capsule("hairL", "h\(hairI)", F.hairColors[hairI], r: 0.065, h: 0.34))
            back.position = SCNVector3(0, 1.42, -0.07)
            back.scale = SCNVector3(1.3, 1, 0.8)
            rig.addChildNode(back)
        case .bald:
            break
        case .cap:
            let ci = pick(F.capColors.count)
            let n = SCNNode(geometry: F.sphere("cap", "c\(ci)", F.capColors[ci], r: 0.12))
            n.position = SCNVector3(0, 1.56, -0.005)
            n.scale = SCNVector3(1, 0.58, 1.02)
            rig.addChildNode(n)
            let brim = SCNNode(geometry: F.box("brim", "c\(ci)", F.capColors[ci], w: 0.15, h: 0.014, l: 0.09))
            brim.position = SCNVector3(0, 1.553, 0.115)
            rig.addChildNode(brim)
        case .beanie:
            let bi = pick(F.beanieColors.count)
            let n = SCNNode(geometry: F.sphere("bean", "b\(bi)", F.beanieColors[bi], r: 0.126))
            n.position = SCNVector3(0, 1.56, -0.005)
            n.scale = SCNVector3(1, 0.78, 1.02)
            rig.addChildNode(n)
        }

        // Arms: holder at the shoulder, parts hang below.
        func arm(_ holder: SCNNode, x: CGFloat) {
            holder.position = SCNVector3(x, 1.34, 0)
            if top == .tee {
                let s = SCNNode(geometry: F.sleeve(sleeveKey, sleeveColor, length: 0.24))
                s.position = SCNVector3(0, -0.12, 0)
                holder.addChildNode(s)
                let f = SCNNode(geometry: F.sleeve(skinKey, skin, length: 0.27))
                f.position = SCNVector3(0, -0.375, 0)
                f.scale = SCNVector3(0.85, 1, 0.85)
                holder.addChildNode(f)
            } else {
                let s = SCNNode(geometry: F.sleeve(sleeveKey, sleeveColor, length: 0.5))
                s.position = SCNVector3(0, -0.25, 0)
                holder.addChildNode(s)
            }
            rig.addChildNode(holder)
        }
        arm(armL, x: -0.22)
        arm(armR, x: 0.22)

        // Legs with sneakers.
        let pantsI = pick(F.pantsColors.count)
        let shoeI = pick(F.shoeColors.count)
        func leg(_ holder: SCNNode, x: CGFloat) {
            holder.position = SCNVector3(x, 0.8, 0)
            let l = SCNNode(geometry: F.cylinder("leg", "p\(pantsI)", F.pantsColors[pantsI], r: 0.066, h: 0.76))
            l.position = SCNVector3(0, -0.38, 0)
            holder.addChildNode(l)
            let shoe = SCNNode(geometry: F.box("shoe", "s\(shoeI)", F.shoeColors[shoeI], w: 0.105, h: 0.06, l: 0.21))
            shoe.position = SCNVector3(0, -0.77, 0.045)
            holder.addChildNode(shoe)
            rig.addChildNode(holder)
        }
        leg(legL, x: -0.09)
        leg(legR, x: 0.09)

        // Backpack on some.
        if rng.unit() < 0.3 {
            let pi = pick(F.packColors.count)
            let pack = SCNNode(geometry: F.box("pack", "k\(pi)", F.packColors[pi], w: 0.26, h: 0.36, l: 0.13))
            pack.position = SCNVector3(0, 1.14, -0.175)
            rig.addChildNode(pack)
        }

        // Soft shadow decal (shared geometry).
        let shadowNode = SCNNode(geometry: shadow)
        shadowNode.eulerAngles.x = -CGFloat.pi / 2
        shadowNode.position = SCNVector3(0, 0.025, 0)
        shadowNode.scale = SCNVector3(0.6, 0.5, 1)
        shadowNode.castsShadow = false
        root.addChildNode(shadowNode)

        path.reserveCapacity(24)
        apply()
        animateIdle(sway: 0)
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

    /// Advances one frame. `animate` is false when far from the player (no limb animation, no node writes for limbs).
    func update(dt: CGFloat, clock: CGFloat, player: CGPoint, animate: Bool, visible: Bool) -> Outcome {
        var outcome = Outcome.none
        switch state {
        case .playing(let until):
            playClock += dt
            turn(toward: atan2(-facingX, -facingZ), dt: dt, rate: 6)
            if animate {
                armL.eulerAngles = SCNVector3(-1.2 + sin(playClock * 7.0) * 0.10, 0, 0.12)
                armR.eulerAngles = SCNVector3(-1.2 + sin(playClock * 9.3 + 1) * 0.12, 0, -0.12)
                legL.eulerAngles = SCNVector3(0, 0, 0)
                legR.eulerAngles = SCNVector3(0, 0, 0)
                rig.position = SCNVector3(0, sin(playClock * 5.5) * 0.012, 0)
            }
            if clock >= until {
                state = .walking
                intent = .none
                outcome = .finishedActivity
            }
        case .watching(let until):
            playClock += dt
            turn(toward: atan2(-facingX, -facingZ), dt: dt, rate: 4)
            if animate {
                armL.eulerAngles = SCNVector3(-0.55, 0, -0.32)
                armR.eulerAngles = SCNVector3(-0.55, 0, 0.32)
                legL.eulerAngles = SCNVector3(0, 0, 0)
                legR.eulerAngles = SCNVector3(0, 0, 0)
                rig.position = SCNVector3(0, 0, 0)
                rig.eulerAngles = SCNVector3(0, 0, sin(playClock * 0.9) * 0.02)
            }
            if clock >= until {
                state = .walking
                intent = .none
                outcome = .finishedActivity
            }
        case .walking:
            guard let next = path.first else {
                speedNow = 0
                outcome = .needGoal
                if animate { animateIdle(sway: clock) }
                break
            }
            let dx = next.x - pos.x, dz = next.y - pos.y
            let dist = (dx * dx + dz * dz).squareRoot()
            if dist < 0.12 {
                path.removeFirst()
                if path.isEmpty {
                    switch intent {
                    case .play:
                        state = .playing(until: clock + CGFloat.random(in: 4...12))
                        playClock = 0
                    case .watch:
                        state = .watching(until: clock + CGFloat.random(in: 5...14))
                        playClock = 0
                    case .none:
                        break
                    }
                    approachingSpot = false
                }
                break
            }
            var vx = dx / dist, vz = dz / dist
            var speed = baseSpeed * speedScale

            // Keep clear of the player: slow down when they are close ahead, and drift sideways away.
            let px = pos.x - player.x, pz = pos.y - player.y
            let pd = (px * px + pz * pz).squareRoot()
            if pd < 1.8, pd > 0.001 {
                let ahead = (-px * vx - pz * vz) / pd
                if ahead > 0.3 { speed *= max(0.0, min(1, (pd - 0.8) / 1.0)) }
                if !approachingSpot {
                    let push = (1.8 - pd) * 0.6
                    vx += px / pd * push
                    vz += pz / pd * push
                }
            }
            speedNow += (speed - speedNow) * min(1, dt * 6)
            let vl = max(0.001, (vx * vx + vz * vz).squareRoot())
            pos.x += vx / vl * speedNow * dt
            pos.y += vz / vl * speedNow * dt
            turn(toward: atan2(vx, vz), dt: dt, rate: 8)

            // Walk cycle.
            phase += speedNow * dt * 5.0 * cadence
            if animate {
                let s = sin(phase)
                var swingL = s * legSwing, swingR = -s * legSwing
                if gait == .limp { swingL *= 0.45 }
                legL.eulerAngles = SCNVector3(swingL, 0, 0)
                legR.eulerAngles = SCNVector3(swingR, 0, 0)
                armL.eulerAngles = SCNVector3(-s * 0.5, 0, 0.05)
                armR.eulerAngles = SCNVector3(s * 0.5, 0, -0.05)
                rig.position = SCNVector3(0, abs(s) * bounce, 0)
                rig.eulerAngles = SCNVector3(0, 0, gait == .limp ? s * 0.05 : 0)
            }
        }
        if visible { apply() }
        return outcome
    }

    private func animateIdle(sway: CGFloat) {
        legL.eulerAngles = SCNVector3(0, 0, 0)
        legR.eulerAngles = SCNVector3(0, 0, 0)
        armL.eulerAngles = SCNVector3(0, 0, 0.05)
        armR.eulerAngles = SCNVector3(0, 0, -0.05)
        rig.position = SCNVector3(0, 0, 0)
        rig.eulerAngles = SCNVector3(0, 0, sin(sway * 0.8) * 0.015)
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

    let root = SCNNode()
    private let lock = NSLock()
    private var patrons: [Patron] = []
    private var nav = ArcadeNav()
    private var spots: [Spot] = []
    private var rng = ArcadeRNG(seed: 0xFA7)
    private var clock: CGFloat = 0
    private var activeCount = 14
    private var positionsBuf: [CGPoint] = []

    @MainActor
    func rebuild(nav newNav: ArcadeNav, cabinets: [CabinetNode], count: Int) {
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

        var localRng = ArcadeRNG(seed: 0xFA7)
        let shadow = CabinetFactory.contactShadowGeometry
        var made: [Patron] = []
        made.reserveCapacity(count)
        for _ in 0..<count {
            let start = newNav.nodes[Int(localRng.unit() * CGFloat(newNav.nodes.count)) % newNav.nodes.count]
            let p = Patron(position: start, rng: &localRng, shadow: shadow)
            root.addChildNode(p.root)
            made.append(p)
        }
        // One pair walks together: patron 1 follows patron 0.
        if made.count >= 2 {
            let leader = made[0], follower = made[1]
            follower.pos = CGPoint(x: leader.pos.x + 0.6, y: leader.pos.y)
            follower.isFollower = true
            leader.buddy = follower
            follower.setBaseSpeed(leader.baseSpeed)
        }

        lock.lock()
        nav = newNav
        spots = newSpots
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

    func update(dt: CGFloat, player: CGPoint) {
        lock.lock()
        defer { lock.unlock() }
        clock += dt
        let n = patrons.count
        var i = 0
        while i < n {
            let p = patrons[i]
            i += 1
            let dx = p.pos.x - player.x, dz = p.pos.y - player.y
            let d2 = dx * dx + dz * dz
            let hidden = (i - 1) >= activeCount || d2 > 34 * 34
            p.setHidden(hidden)
            if (i - 1) >= activeCount { continue }
            if p.isFollower, let lead = findLeader(of: p) {
                let lx = lead.pos.x - p.pos.x, lz = lead.pos.y - p.pos.y
                p.speedScale = (lx * lx + lz * lz) > 2.6 ? 1.3 : 1
            } else {
                p.speedScale = 1
            }
            switch p.update(dt: dt, clock: clock, player: player, animate: d2 < 400, visible: !hidden) {
            case .needGoal:
                if !p.isFollower { chooseGoal(p) }
            case .finishedActivity:
                leaveCabinet(p)
            case .none:
                break
            }
        }
    }

    private func findLeader(of f: Patron) -> Patron? {
        for p in patrons where p.buddy === f { return p }
        return nil
    }

    private func randomIndex(_ n: Int) -> Int { Int(rng.unit() * CGFloat(n)) % max(1, n) }

    private func chooseGoal(_ p: Patron) {
        p.intent = .none
        p.approachingSpot = false
        var dest: CGPoint?
        var followerDest: CGPoint?
        var followerIntent = Patron.Intent.none
        let r = rng.unit()
        if !spots.isEmpty, r < 0.78 {
            let s = spots[randomIndex(spots.count)]
            p.facingX = s.facingX
            p.facingZ = s.facingZ
            let perpX = -s.facingZ, perpZ = s.facingX
            let lateral: CGFloat = rng.unit() < 0.5 ? -0.5 : 0.5
            let watch = CGPoint(x: s.point.x + s.facingX * 0.85 + perpX * lateral, y: s.point.y + s.facingZ * 0.85 + perpZ * lateral)
            if r < 0.58 {
                dest = s.point
                p.intent = .play
                followerDest = watch
                followerIntent = .watch
            } else {
                dest = watch
                p.intent = .watch
                followerDest = CGPoint(x: watch.x + perpX * 0.7, y: watch.y + perpZ * 0.7)
                followerIntent = .watch
            }
            p.approachingSpot = true
        } else if !nav.nodes.isEmpty {
            let target = nav.nodes[randomIndex(nav.nodes.count)]
            dest = target
            let ox = target.x - p.pos.x, oz = target.y - p.pos.y
            let l = max(0.001, (ox * ox + oz * oz).squareRoot())
            followerDest = CGPoint(x: target.x - oz / l * 0.7, y: target.y + ox / l * 0.7)
        }
        guard let goal = dest else { return }
        p.path = nav.route(from: p.pos, to: goal)

        if let f = p.buddy, let fd = followerDest {
            f.path = nav.route(from: f.pos, to: fd)
            f.state = .walking
            f.intent = followerIntent
            f.facingX = p.facingX
            f.facingZ = p.facingZ
            f.approachingSpot = followerIntent != .none
            f.setBaseSpeed(p.baseSpeed)
        }
    }

    private func leaveCabinet(_ p: Patron) {
        p.intent = .none
        p.approachingSpot = false
        if let n = nav.nearest(p.pos) { p.path = [nav.nodes[n]] }
    }
}
