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

// MARK: - Shared patron geometry

@MainActor
enum PatronFactory {
    static let shirtColors: [NSColor] = [
        NSColor(srgbRed: 0.90, green: 0.25, blue: 0.30, alpha: 1),
        NSColor(srgbRed: 0.20, green: 0.55, blue: 0.95, alpha: 1),
        NSColor(srgbRed: 0.98, green: 0.78, blue: 0.20, alpha: 1),
        NSColor(srgbRed: 0.30, green: 0.80, blue: 0.45, alpha: 1),
        NSColor(srgbRed: 0.72, green: 0.38, blue: 0.92, alpha: 1),
        NSColor(srgbRed: 0.95, green: 0.55, blue: 0.20, alpha: 1),
        NSColor(srgbRed: 0.92, green: 0.92, blue: 0.95, alpha: 1),
        NSColor(srgbRed: 0.15, green: 0.18, blue: 0.25, alpha: 1)
    ]
    static let skinColors: [NSColor] = [
        NSColor(srgbRed: 0.96, green: 0.80, blue: 0.67, alpha: 1),
        NSColor(srgbRed: 0.84, green: 0.62, blue: 0.46, alpha: 1),
        NSColor(srgbRed: 0.62, green: 0.42, blue: 0.30, alpha: 1),
        NSColor(srgbRed: 0.40, green: 0.27, blue: 0.20, alpha: 1)
    ]
    static let pantsColors: [NSColor] = [
        NSColor(srgbRed: 0.12, green: 0.16, blue: 0.30, alpha: 1),
        NSColor(srgbRed: 0.20, green: 0.20, blue: 0.22, alpha: 1),
        NSColor(srgbRed: 0.35, green: 0.28, blue: 0.20, alpha: 1)
    ]

    fileprivate static func mat(_ c: NSColor) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = c
        m.roughness.contents = 0.8
        m.metalness.contents = 0.0
        return m
    }

    static let torsos: [SCNGeometry] = shirtColors.map { c in
        let g = SCNCapsule(capRadius: 0.17, height: 0.62)
        g.radialSegmentCount = 12
        g.capSegmentCount = 4
        g.firstMaterial = PatronFactory.mat(c)
        return g
    }

    static let sleeves: [SCNGeometry] = shirtColors.map { c in
        let g = SCNCylinder(radius: 0.05, height: 0.5)
        g.radialSegmentCount = 8
        g.firstMaterial = PatronFactory.mat(c)
        return g
    }

    static let heads: [SCNGeometry] = skinColors.map { c in
        let g = SCNSphere(radius: 0.11)
        g.segmentCount = 12
        g.firstMaterial = PatronFactory.mat(c)
        return g
    }

    static let legs: [SCNGeometry] = pantsColors.map { c in
        let g = SCNCylinder(radius: 0.065, height: 0.78)
        g.radialSegmentCount = 8
        g.firstMaterial = PatronFactory.mat(c)
        return g
    }
}

// MARK: - A single patron

@MainActor
final class Patron {
    enum State {
        case walking
        case playing(until: CGFloat)
    }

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
    var targetCabinet: CabinetNode?
    var approachingSpot = false

    private let baseSpeed: CGFloat
    private var phase: CGFloat
    private var playClock: CGFloat = 0
    private var speedNow: CGFloat = 0
    private var isHidden = false

    init(position: CGPoint, rng: inout ArcadeRNG) {
        pos = position
        let shirt = Int(rng.unit() * CGFloat(PatronFactory.shirtColors.count)) % PatronFactory.shirtColors.count
        let skin = Int(rng.unit() * CGFloat(PatronFactory.skinColors.count)) % PatronFactory.skinColors.count
        let pants = Int(rng.unit() * CGFloat(PatronFactory.pantsColors.count)) % PatronFactory.pantsColors.count
        let scale = rng.range(0.9, 1.1)
        baseSpeed = rng.range(0.95, 1.4)
        phase = rng.range(0, 6)
        heading = rng.range(0, .pi * 2)

        root.scale = SCNVector3(scale * rng.range(0.94, 1.06), scale, scale * rng.range(0.94, 1.06))
        root.addChildNode(rig)

        let body = SCNNode(geometry: PatronFactory.torsos[shirt])
        body.position = SCNVector3(0, 1.09, 0)
        rig.addChildNode(body)
        let head = SCNNode(geometry: PatronFactory.heads[skin])
        head.position = SCNVector3(0, 1.52, 0)
        rig.addChildNode(head)

        func limb(_ node: SCNNode, geo: SCNGeometry, halfLength: CGFloat, at p: SCNVector3) {
            node.geometry = geo
            node.pivot = SCNMatrix4MakeTranslation(0, halfLength, 0)
            node.position = p
            rig.addChildNode(node)
        }
        limb(legL, geo: PatronFactory.legs[pants], halfLength: 0.39, at: SCNVector3(-0.09, 0.78, 0))
        limb(legR, geo: PatronFactory.legs[pants], halfLength: 0.39, at: SCNVector3(0.09, 0.78, 0))
        limb(armL, geo: PatronFactory.sleeves[shirt], halfLength: 0.25, at: SCNVector3(-0.23, 1.32, 0))
        limb(armR, geo: PatronFactory.sleeves[shirt], halfLength: 0.25, at: SCNVector3(0.23, 1.32, 0))

        // Soft shadow decal (shared geometry).
        let shadow = SCNNode(geometry: CabinetFactory.contactShadowGeometry)
        shadow.eulerAngles.x = -CGFloat.pi / 2
        shadow.position = SCNVector3(0, 0.025, 0)
        shadow.scale = SCNVector3(0.6, 0.5, 1)
        shadow.castsShadow = false
        root.addChildNode(shadow)

        apply()
    }

    func setHidden(_ h: Bool) {
        if h != isHidden {
            isHidden = h
            root.isHidden = h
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

    /// Advances one frame. `onNeedGoal` is called when the patron has nothing to do.
    func update(dt: CGFloat, clock: CGFloat, player: CGPoint,
                onNeedGoal: (Patron) -> Void, onFinishedPlaying: (Patron) -> Void) {
        switch state {
        case .playing(let until):
            playClock += dt
            if let c = targetCabinet {
                turn(toward: atan2(-c.facingX, -c.facingZ), dt: dt, rate: 6)
            }
            armL.eulerAngles = SCNVector3(-1.2 + sin(playClock * 7.0) * 0.10, 0, 0.12)
            armR.eulerAngles = SCNVector3(-1.2 + sin(playClock * 9.3 + 1) * 0.12, 0, -0.12)
            legL.eulerAngles = SCNVector3(0, 0, 0)
            legR.eulerAngles = SCNVector3(0, 0, 0)
            rig.position = SCNVector3(0, sin(playClock * 5.5) * 0.012, 0)
            if clock >= until {
                state = .walking
                onFinishedPlaying(self)
            }
        case .walking:
            guard let next = path.first else {
                speedNow = 0
                onNeedGoal(self)
                animateIdle()
                apply()
                return
            }
            let dx = next.x - pos.x, dz = next.y - pos.y
            let dist = (dx * dx + dz * dz).squareRoot()
            if dist < 0.12 {
                path.removeFirst()
                if path.isEmpty, targetCabinet != nil {
                    state = .playing(until: clock + CGFloat.random(in: 4...12))
                    playClock = 0
                    approachingSpot = false
                }
                apply()
                return
            }
            var vx = dx / dist, vz = dz / dist
            var speed = baseSpeed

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
            phase += speedNow * dt * 5.5
            let s = sin(phase)
            legL.eulerAngles = SCNVector3(s * 0.65, 0, 0)
            legR.eulerAngles = SCNVector3(-s * 0.65, 0, 0)
            armL.eulerAngles = SCNVector3(-s * 0.5, 0, 0.05)
            armR.eulerAngles = SCNVector3(s * 0.5, 0, -0.05)
            rig.position = SCNVector3(0, abs(s) * 0.03, 0)
        }
        apply()
    }

    private func animateIdle() {
        legL.eulerAngles = SCNVector3(0, 0, 0)
        legR.eulerAngles = SCNVector3(0, 0, 0)
        armL.eulerAngles = SCNVector3(0, 0, 0.05)
        armR.eulerAngles = SCNVector3(0, 0, -0.05)
    }
}

// MARK: - Patron system

@MainActor
final class PatronSystem {
    let root = SCNNode()
    private var patrons: [Patron] = []
    private var nav = ArcadeNav()
    private var cabinets: [CabinetNode] = []
    private var rng = ArcadeRNG(seed: 0xFA7)
    private var clock: CGFloat = 0
    private var activeCount = 14

    func rebuild(nav: ArcadeNav, cabinets: [CabinetNode], count: Int) {
        for p in patrons { p.root.removeFromParentNode() }
        patrons.removeAll()
        self.nav = nav
        self.cabinets = cabinets
        guard !nav.nodes.isEmpty else { return }
        for _ in 0..<count {
            let start = nav.nodes[Int(rng.unit() * CGFloat(nav.nodes.count)) % nav.nodes.count]
            let p = Patron(position: start, rng: &rng)
            root.addChildNode(p.root)
            patrons.append(p)
        }
    }

    func setCount(_ n: Int) {
        activeCount = n
    }

    func positions() -> [CGPoint] {
        patrons.prefix(activeCount).map { $0.pos }
    }

    func update(dt: CGFloat, player: CGPoint) {
        clock += dt
        for (i, p) in patrons.enumerated() {
            let dx = p.pos.x - player.x, dz = p.pos.y - player.y
            let far = dx * dx + dz * dz > 34 * 34
            p.setHidden(far || i >= activeCount)
            if i >= activeCount { continue }
            p.update(dt: dt, clock: clock, player: player,
                     onNeedGoal: { [weak self] pt in self?.chooseGoal(pt) },
                     onFinishedPlaying: { [weak self] pt in self?.leaveCabinet(pt) })
        }
    }

    private func spot(for c: CabinetNode) -> CGPoint {
        let d = c.frontDepth + 0.55
        return CGPoint(x: c.worldX + c.facingX * d, y: c.worldZ + c.facingZ * d)
    }

    private func chooseGoal(_ p: Patron) {
        p.targetCabinet = nil
        p.approachingSpot = false
        if !cabinets.isEmpty, rng.unit() < 0.7 {
            let c = cabinets[Int(rng.unit() * CGFloat(cabinets.count)) % cabinets.count]
            let s = spot(for: c)
            p.path = nav.route(from: p.pos, to: s)
            p.targetCabinet = c
            p.approachingSpot = true
        } else if !nav.nodes.isEmpty {
            let target = nav.nodes[Int(rng.unit() * CGFloat(nav.nodes.count)) % nav.nodes.count]
            p.path = nav.route(from: p.pos, to: target)
        }
    }

    private func leaveCabinet(_ p: Patron) {
        p.targetCabinet = nil
        if let n = nav.nearest(p.pos) { p.path = [nav.nodes[n]] }
    }
}
