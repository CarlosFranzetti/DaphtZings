import AppKit
import SceneKit
import simd
import DaphtZingsCore

// MARK: - Style selection

/// Generic cabinet silhouettes. The real look comes from the downloaded artwork, never from the shape.
enum CabinetStyle: String, CaseIterable, Hashable, Sendable {
    case classicUpright
    case gunDeluxe
    case hologram
    case motorcycleSitDown
    case cockpitSitDown

    private static func normalised(_ s: String) -> String {
        s.lowercased().replacingOccurrences(of: "-", with: "").replacingOccurrences(of: "_", with: "")
            .replacingOccurrences(of: " ", with: "")
    }

    /// `cabinet:<style>` tags win; otherwise controls and ids decide.
    static func style(for game: Game) -> CabinetStyle {
        for tag in game.tags {
            let t = tag.lowercased()
            guard t.hasPrefix("cabinet:") else { continue }
            let name = normalised(String(t.dropFirst("cabinet:".count)))
            if let s = CabinetStyle.allCases.first(where: { normalised($0.rawValue) == name }) { return s }
        }
        if game.controls == "lightgun" { return .gunDeluxe }
        let id = game.id.lowercased()
        let gt = normalised(game.launch?.gameType ?? "")
        if id == "timetraveler" || gt == "timetraveler" { return .hologram }
        if id == "star-rider" || gt == "starrider" { return .motorcycleSitDown }
        if id == "firefox" || id == "gpworld" || gt == "firefox" || gt == "gpworld" { return .cockpitSitDown }
        return .classicUpright
    }
}

/// Material / element slots of the merged cabinet body. The order is the element order of the geometry.
/// Marquee and screen come first so the 12 m level of detail (dark, marquee, screen) lines up by index.
enum CabinetSlot: Int, CaseIterable {
    case dark = 0, marquee, screen, trim, panel, kick, side, tmold, frame, coin, backlight
}

/// Where the dynamic pieces (screen glass, bezel, panel decals, side decals) attach, in cabinet space.
struct CabinetAnchors {
    var halfWidth: CGFloat = 0.36
    var backZ: CGFloat = -0.42
    var frontZ: CGFloat = 0.46
    var height: CGFloat = 1.88

    var screenCenter = SCNVector3(0, 1.26, 0.22)
    var screenTilt: CGFloat = -0.165          // eulerAngles.x of the screen holder
    var screenW: CGFloat = 0.50
    var screenH: CGFloat = 0.375
    var hasFrame = true

    var marqueeCenter = SCNVector3(0, 1.745, 0.3015)
    var marqueeW: CGFloat = 0.62
    var marqueeH: CGFloat = 0.25

    var hasPanel = true
    var panelCenter = SCNVector3(0, 0.975, 0.36)
    var panelTilt: CGFloat = 0.4228
    var panelW: CGFloat = 0.64
    var panelD: CGFloat = 0.23

    var sideX: CGFloat = 0.36
    var sideWearCenter = CGPoint(x: -0.115, y: 0.775)     // (z, y)
    var sideWearSize = CGSize(width: 0.57, height: 1.45)  // (z extent, height)

    var frontWearCenter = SCNVector3(0, 0.40, 0.2815)
    var frontWearSize = CGSize(width: 0.64, height: 0.80)
    var stickerPos = SCNVector3(0, 0.45, 0.2893)

    /// Panel-local (x, z) of the first buttons, used for the rare missing button.
    var buttonSpots: [CGPoint] = []
}

// MARK: - Mesh builder: merges many SceneKit primitives into one multi-element geometry

@MainActor
struct CabinetMeshBuilder {
    struct Part {
        let geometry: SCNGeometry
        let transform: simd_float4x4
        let slots: [CabinetSlot]
    }

    private(set) var parts: [Part] = []
    private var base = matrix_identity_float4x4

    static func translation(_ x: CGFloat, _ y: CGFloat, _ z: CGFloat) -> simd_float4x4 {
        var m = matrix_identity_float4x4
        m.columns.3 = SIMD4<Float>(Float(x), Float(y), Float(z), 1)
        return m
    }

    static func rotation(x: CGFloat = 0, y: CGFloat = 0, z: CGFloat = 0) -> simd_float4x4 {
        let qy = simd_quatf(angle: Float(y), axis: SIMD3<Float>(0, 1, 0))
        let qx = simd_quatf(angle: Float(x), axis: SIMD3<Float>(1, 0, 0))
        let qz = simd_quatf(angle: Float(z), axis: SIMD3<Float>(0, 0, 1))
        return simd_matrix4x4(qy * qx * qz)
    }

    mutating func group(_ m: simd_float4x4, _ body: (inout CabinetMeshBuilder) -> Void) {
        let saved = base
        base = saved * m
        body(&self)
        base = saved
    }

    mutating func add(_ g: SCNGeometry, _ local: simd_float4x4, _ slots: [CabinetSlot]) {
        parts.append(Part(geometry: g, transform: base * local, slots: slots))
    }

    mutating func box(_ w: CGFloat, _ h: CGFloat, _ d: CGFloat, _ x: CGFloat, _ y: CGFloat, _ z: CGFloat,
                      rx: CGFloat = 0, rz: CGFloat = 0, slot: CabinetSlot, bevel: CGFloat = 0.008) {
        let smallest = min(w, min(h, d))
        let r: CGFloat = smallest < 0.03 ? 0 : max(0, min(bevel, smallest / 2 - 0.001))
        let g = SCNBox(width: w, height: h, length: d, chamferRadius: r)
        g.chamferSegmentCount = 1
        add(g, Self.translation(x, y, z) * Self.rotation(x: rx, z: rz), [slot])
    }

    mutating func plane(_ w: CGFloat, _ h: CGFloat, _ x: CGFloat, _ y: CGFloat, _ z: CGFloat,
                        rx: CGFloat = 0, slot: CabinetSlot) {
        let g = SCNPlane(width: w, height: h)
        add(g, Self.translation(x, y, z) * Self.rotation(x: rx), [slot])
    }

    mutating func cylinder(_ radius: CGFloat, _ height: CGFloat, _ x: CGFloat, _ y: CGFloat, _ z: CGFloat,
                           rx: CGFloat = 0, rz: CGFloat = 0, slot: CabinetSlot) {
        let g = SCNCylinder(radius: radius, height: height)
        g.radialSegmentCount = 14
        add(g, Self.translation(x, y, z) * Self.rotation(x: rx, z: rz), [slot])
    }

    mutating func torus(_ ring: CGFloat, _ pipe: CGFloat, _ x: CGFloat, _ y: CGFloat, _ z: CGFloat, slot: CabinetSlot) {
        let g = SCNTorus(ringRadius: ring, pipeRadius: pipe)
        g.ringSegmentCount = 28
        g.pipeSegmentCount = 8
        add(g, Self.translation(x, y, z), [slot])
    }

    mutating func cone(_ top: CGFloat, _ bottom: CGFloat, _ height: CGFloat, _ x: CGFloat, _ y: CGFloat, _ z: CGFloat,
                       slot: CabinetSlot) {
        let g = SCNCone(topRadius: top, bottomRadius: bottom, height: height)
        g.radialSegmentCount = 24
        add(g, Self.translation(x, y, z), [slot])
    }

    /// Two mirrored side panels from a (z, y) profile, extruded across x, with 0.01 bevels.
    mutating func sides(_ profile: [(CGFloat, CGFloat)], x: CGFloat, depth: CGFloat,
                        slots: [CabinetSlot] = [.side, .side, .dark, .dark, .dark]) {
        let path = NSBezierPath()
        for (i, pt) in profile.enumerated() {
            let p = CGPoint(x: pt.0, y: pt.1)
            if i == 0 { path.move(to: p) } else { path.line(to: p) }
        }
        path.close()
        let shape = SCNShape(path: path, extrusionDepth: depth)
        shape.chamferRadius = 0.01
        let bb = shape.boundingBox
        let cz = (bb.min.z + bb.max.z) / 2
        let signs: [CGFloat] = x == 0 ? [1] : [-1, 1]
        for sx in signs {
            add(shape,
                Self.translation(sx * x, 0, 0) * Self.rotation(y: -CGFloat.pi / 2) * Self.translation(0, 0, -cz),
                slots)
        }
    }

    // MARK: Merge

    private struct Mesh {
        var pos: [Float]
        var nrm: [Float]
        var uv: [Float]
        var count: Int
        var elements: [[UInt32]]
    }

    private static func floats(_ src: SCNGeometrySource, comps: Int) -> [Float]? {
        guard src.usesFloatComponents, src.bytesPerComponent == 4 || src.bytesPerComponent == 8,
              src.componentsPerVector >= comps else { return nil }
        let n = src.vectorCount
        guard n > 0 else { return [] }
        let size = src.bytesPerComponent
        var out = [Float](repeating: 0, count: n * comps)
        let data = src.data
        let offset = src.dataOffset, stride = src.dataStride
        guard data.count >= offset + (n - 1) * stride + comps * size else { return nil }
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            for i in 0..<n {
                let b = offset + i * stride
                for c in 0..<comps {
                    if size == 4 {
                        out[i * comps + c] = raw.loadUnaligned(fromByteOffset: b + c * 4, as: Float.self)
                    } else {
                        out[i * comps + c] = Float(raw.loadUnaligned(fromByteOffset: b + c * 8, as: Double.self))
                    }
                }
            }
        }
        return out
    }

    private static func indices(_ e: SCNGeometryElement) -> [UInt32]? {
        let bpi = e.bytesPerIndex
        guard bpi == 1 || bpi == 2 || bpi == 4 else { return nil }
        let count: Int
        switch e.primitiveType {
        case .triangles: count = e.primitiveCount * 3
        case .triangleStrip: count = e.primitiveCount + 2
        default: return nil
        }
        guard count > 0, e.data.count >= count * bpi else { return nil }
        var raw = [UInt32](repeating: 0, count: count)
        e.data.withUnsafeBytes { (buf: UnsafeRawBufferPointer) in
            for i in 0..<count {
                switch bpi {
                case 1: raw[i] = UInt32(buf.loadUnaligned(fromByteOffset: i, as: UInt8.self))
                case 2: raw[i] = UInt32(buf.loadUnaligned(fromByteOffset: i * 2, as: UInt16.self))
                default: raw[i] = buf.loadUnaligned(fromByteOffset: i * 4, as: UInt32.self)
                }
            }
        }
        if e.primitiveType == .triangleStrip {
            var tris: [UInt32] = []
            tris.reserveCapacity(e.primitiveCount * 3)
            for i in 0..<e.primitiveCount {
                if i % 2 == 0 { tris.append(contentsOf: [raw[i], raw[i + 1], raw[i + 2]]) }
                else { tris.append(contentsOf: [raw[i + 1], raw[i], raw[i + 2]]) }
            }
            return tris
        }
        return raw
    }

    private static func extract(_ g: SCNGeometry) -> Mesh? {
        guard let vs = g.sources(for: .vertex).first, let pos = floats(vs, comps: 3) else { return nil }
        let count = vs.vectorCount
        var nrm: [Float] = []
        if let ns = g.sources(for: .normal).first, ns.vectorCount == count, let n = floats(ns, comps: 3) { nrm = n }
        if nrm.count != count * 3 {
            nrm = [Float](repeating: 0, count: count * 3)
            for i in 0..<count { nrm[i * 3 + 1] = 1 }
        }
        var uv: [Float] = []
        if let ts = g.sources(for: .texcoord).first, ts.vectorCount == count, let t = floats(ts, comps: 2) { uv = t }
        if uv.count != count * 2 { uv = [Float](repeating: 0, count: count * 2) }
        var els: [[UInt32]] = []
        for e in g.elements { els.append(indices(e) ?? []) }
        return Mesh(pos: pos, nrm: nrm, uv: uv, count: count, elements: els)
    }

    /// Builds one geometry with exactly one element per entry of `order` (empty slots get a degenerate triangle).
    func makeGeometry(order: [CabinetSlot]) -> SCNGeometry? {
        var pos: [Float] = [], nrm: [Float] = [], uv: [Float] = []
        var idx = [[UInt32]](repeating: [], count: order.count)
        for part in parts {
            guard let mesh = Self.extract(part.geometry), !part.slots.isEmpty else { continue }
            let baseIndex = UInt32(pos.count / 3)
            let m = part.transform
            let c0 = SIMD3<Float>(m.columns.0.x, m.columns.0.y, m.columns.0.z)
            let c1 = SIMD3<Float>(m.columns.1.x, m.columns.1.y, m.columns.1.z)
            let c2 = SIMD3<Float>(m.columns.2.x, m.columns.2.y, m.columns.2.z)
            for i in 0..<mesh.count {
                let p = SIMD4<Float>(mesh.pos[i * 3], mesh.pos[i * 3 + 1], mesh.pos[i * 3 + 2], 1)
                let q = m * p
                pos.append(contentsOf: [q.x, q.y, q.z])
                var n = c0 * mesh.nrm[i * 3] + c1 * mesh.nrm[i * 3 + 1] + c2 * mesh.nrm[i * 3 + 2]
                let len = simd_length(n)
                n = len > 1e-6 ? n / len : SIMD3<Float>(0, 1, 0)
                nrm.append(contentsOf: [n.x, n.y, n.z])
                uv.append(contentsOf: [mesh.uv[i * 2], mesh.uv[i * 2 + 1]])
            }
            for (ei, el) in mesh.elements.enumerated() {
                let slot = part.slots[ei % part.slots.count]
                guard let li = order.firstIndex(of: slot) else { continue }
                idx[li].append(contentsOf: el.map { $0 + baseIndex })
            }
        }
        guard !pos.isEmpty else { return nil }
        let n = pos.count / 3
        let vs = SCNGeometrySource(data: pos.withUnsafeBufferPointer { Data(buffer: $0) }, semantic: .vertex,
                                   vectorCount: n, usesFloatComponents: true, componentsPerVector: 3,
                                   bytesPerComponent: 4, dataOffset: 0, dataStride: 12)
        let ns = SCNGeometrySource(data: nrm.withUnsafeBufferPointer { Data(buffer: $0) }, semantic: .normal,
                                   vectorCount: n, usesFloatComponents: true, componentsPerVector: 3,
                                   bytesPerComponent: 4, dataOffset: 0, dataStride: 12)
        let ts = SCNGeometrySource(data: uv.withUnsafeBufferPointer { Data(buffer: $0) }, semantic: .texcoord,
                                   vectorCount: n, usesFloatComponents: true, componentsPerVector: 2,
                                   bytesPerComponent: 4, dataOffset: 0, dataStride: 8)
        var elements: [SCNGeometryElement] = []
        for list in idx {
            let l: [UInt32] = list.isEmpty ? [0, 0, 0] : list
            elements.append(SCNGeometryElement(data: l.withUnsafeBufferPointer { Data(buffer: $0) },
                                               primitiveType: .triangles, primitiveCount: l.count / 3, bytesPerIndex: 4))
        }
        return SCNGeometry(sources: [vs, ns, ts], elements: elements)
    }
}

// MARK: - Per-style builders

@MainActor
enum CabinetStyleBuilder {
    struct HullBox {
        let x0: CGFloat, y0: CGFloat, z0: CGFloat, x1: CGFloat, y1: CGFloat, z1: CGFloat
        init(_ x0: CGFloat, _ y0: CGFloat, _ z0: CGFloat, _ x1: CGFloat, _ y1: CGFloat, _ z1: CGFloat) {
            self.x0 = x0; self.y0 = y0; self.z0 = z0; self.x1 = x1; self.y1 = y1; self.z1 = z1
        }
    }

    struct Output {
        var builder: CabinetMeshBuilder
        var anchors: CabinetAnchors
        var controls: SCNNode?
        var hull: [HullBox]
    }

    static func build(_ style: CabinetStyle) -> Output {
        switch style {
        case .classicUpright: return classic()
        case .gunDeluxe: return gunDeluxe()
        case .hologram: return hologram()
        case .motorcycleSitDown: return motorcycle()
        case .cockpitSitDown: return cockpit()
        }
    }

    // MARK: Shared upright body (classic, deluxe and the monitor housing of the sit-down styles)

    private static func uprightBody(_ b: inout CabinetMeshBuilder, hw: CGFloat, screenW: CGFloat, screenH: CGFloat,
                                    screenY: CGFloat, panel: Bool, rails: Bool) {
        let iw = hw - 0.04
        let W = iw * 2
        let sx = hw - 0.02
        typealias B = CabinetMeshBuilder

        b.sides(CabinetDim.profile, x: sx, depth: 0.04)

        // Back and top closure.
        b.box(W, 1.55, 0.02, 0, 0.775, -0.41, slot: .dark)
        b.box(W, 0.352, 0.02, 0, 1.715, -0.36, rx: 0.349, slot: .dark)
        b.box(W, 0.02, 0.60, 0, 1.87, 0, slot: .dark)

        // Lower front: door, kick plate, coin door with two lit slots.
        b.box(W, 0.80, 0.02, 0, 0.40, 0.27, slot: .dark)
        b.box(W, 0.10, 0.012, 0, 0.06, 0.282, slot: .kick)
        b.box(W, 0.014, 0.014, 0, 0.125, 0.286, slot: .tmold)
        b.box(0.23, 0.30, 0.008, 0, 0.47, 0.279, slot: .frame)
        b.box(0.20, 0.27, 0.012, 0, 0.47, 0.282, slot: .trim)
        b.box(0.022, 0.07, 0.006, -0.045, 0.52, 0.29, slot: .coin)
        b.box(0.022, 0.07, 0.006, 0.045, 0.52, 0.29, slot: .coin)
        b.box(0.06, 0.03, 0.006, 0, 0.385, 0.289, slot: .frame)

        if panel {
            // Apron under the control panel, its lip and the panel board.
            b.box(W, 0.02, 0.197, 0, 0.84, 0.37, rx: -0.418, slot: .dark)
            b.box(W, 0.05, 0.02, 0, 0.905, 0.46, slot: .panel)
            b.box(W, 0.012, 0.014, 0, 0.934, 0.47, slot: .tmold)
            b.group(B.translation(0, 0.975, 0.36) * B.rotation(x: 0.4228)) { (g: inout CabinetMeshBuilder) in
                g.box(W, 0.025, 0.23, 0, 0, 0, slot: .panel)
            }
        }

        // T-moulding glow.
        for s: CGFloat in [-1, 1] {
            b.box(0.014, 0.80, 0.014, s * (hw - 0.002), 0.40, 0.286, slot: .tmold)
            b.box(0.014, 0.34, 0.014, s * (hw - 0.002), 1.71, 0.304, slot: .tmold)
        }

        // Backlit marquee box with the marquee quad, frame bars and a speaker grille below it.
        b.box(W, 0.34, 0.02, 0, 1.71, 0.29, slot: .backlight)
        b.plane(W - 0.02, 0.25, 0, 1.745, 0.3015, slot: .marquee)
        b.box(W, 0.02, 0.05, 0, 1.545, 0.285, slot: .tmold)
        b.box(W, 0.02, 0.05, 0, 1.875, 0.285, slot: .tmold)
        b.box(W - 0.14, 0.06, 0.010, 0, 1.585, 0.303, slot: .panel)
        let slitSpan = W - 0.2
        for i in 0..<9 {
            let x = -slitSpan / 2 + slitSpan * CGFloat(i) / 8
            b.box(0.012, 0.04, 0.004, x, 1.585, 0.3105, slot: .frame)
        }

        // Tilted CRT: board, recessed bezel frame and the curved screen quad.
        b.group(B.translation(0, screenY, 0.22) * B.rotation(x: -0.165)) { (g: inout CabinetMeshBuilder) in
            let frameH = screenH + 0.115
            g.box(W, frameH, 0.02, 0, 0, 0, slot: .dark)
            let tb = frameH / 2 - (screenH / 2 - 0.002)
            let ty = (frameH / 2 + screenH / 2 - 0.002) / 2
            g.box(W, tb, 0.03, 0, ty, 0.014, slot: .frame)
            g.box(W, tb, 0.03, 0, -ty, 0.014, slot: .frame)
            let lw = W / 2 - (screenW / 2 - 0.002)
            let lx = (W / 2 + screenW / 2 - 0.002) / 2
            g.box(lw, screenH, 0.03, lx, 0, 0.014, slot: .frame)
            g.box(lw, screenH, 0.03, -lx, 0, 0.014, slot: .frame)
            g.add(CabinetFactory.curvedPlane(width: screenW, height: screenH, bulge: 0.012),
                  B.translation(0, 0, 0.014), [.screen])
        }

        if rails {
            for s: CGFloat in [-1, 1] {
                b.box(0.02, 0.02, 0.5, s * (hw + 0.01), 1.0, 0, slot: .tmold)
            }
            b.box(W + 0.02, 0.025, 0.03, 0, 1.525, 0.2, slot: .tmold)
        }
    }

    private static func uprightHull(hw: CGFloat, zs: CGFloat) -> [HullBox] {
        [HullBox(-hw, 0, -0.42 + zs, hw, 0.80, 0.28 + zs),
         HullBox(-hw, 0.80, -0.42 + zs, hw, 1.54, 0.18 + zs),
         HullBox(-hw, 1.54, -0.42 + zs, hw, 1.88, 0.30 + zs)]
    }

    private static func uprightAnchors(hw: CGFloat, zs: CGFloat, screenW: CGFloat, screenH: CGFloat,
                                       screenY: CGFloat, panel: Bool) -> CabinetAnchors {
        var a = CabinetAnchors()
        let W = (hw - 0.04) * 2
        a.halfWidth = hw
        a.backZ = -0.42 + zs
        a.frontZ = 0.46 + zs
        a.sideX = hw
        a.screenCenter = SCNVector3(0, screenY, 0.22 + zs)
        a.screenW = screenW
        a.screenH = screenH
        a.marqueeCenter = SCNVector3(0, 1.745, 0.3015 + zs)
        a.marqueeW = W - 0.02
        a.marqueeH = 0.25
        a.hasPanel = panel
        a.panelCenter = SCNVector3(0, 0.975, 0.36 + zs)
        a.panelW = W
        a.sideWearCenter = CGPoint(x: -0.115 + zs, y: 0.775)
        a.frontWearCenter = SCNVector3(0, 0.40, 0.2815 + zs)
        a.frontWearSize = CGSize(width: W, height: 0.80)
        a.stickerPos = SCNVector3(0, 0.45, 0.2893 + zs)
        return a
    }

    // MARK: Controls (shared, flattened per style)

    private static func holderWithPanel(_ a: CabinetAnchors) -> (SCNNode, SCNNode) {
        let holder = SCNNode()
        let panel = SCNNode()
        panel.position = a.panelCenter
        panel.eulerAngles.x = a.panelTilt
        holder.addChildNode(panel)
        return (holder, panel)
    }

    private static func flatten(_ holder: SCNNode) -> SCNNode {
        holder.flattenedClone()
    }

    private static func joystickControls(_ a: CabinetAnchors) -> SCNNode {
        let (holder, panel) = holderWithPanel(a)
        let top: CGFloat = 0.0125
        let plate = SCNCylinder(radius: 0.032, height: 0.006)
        plate.radialSegmentCount = 16
        plate.firstMaterial = CabinetFactory.chrome
        let pn = SCNNode(geometry: plate); pn.position = SCNVector3(-0.17, top + 0.003, -0.03)
        panel.addChildNode(pn)
        let shaft = SCNCylinder(radius: 0.005, height: 0.07)
        shaft.radialSegmentCount = 8
        shaft.firstMaterial = CabinetFactory.chrome
        let sn = SCNNode(geometry: shaft); sn.position = SCNVector3(-0.17, top + 0.04, -0.03)
        panel.addChildNode(sn)
        let ball = SCNSphere(radius: 0.021)
        ball.segmentCount = 14
        ball.firstMaterial = CabinetFactory.redGloss
        let bn = SCNNode(geometry: ball); bn.position = SCNVector3(-0.17, top + 0.085, -0.03)
        panel.addChildNode(bn)
        for (i, s) in joystickSpots.enumerated() {
            let cyl = SCNCylinder(radius: 0.016, height: 0.012)
            cyl.radialSegmentCount = 14
            cyl.firstMaterial = CabinetFactory.buttonMats[i % CabinetFactory.buttonMats.count]
            let n = SCNNode(geometry: cyl)
            n.position = SCNVector3(s.x, top + 0.006, s.y)
            panel.addChildNode(n)
        }
        return flatten(holder)
    }

    /// Panel-local (x, z) of the six joystick-panel buttons.
    static let joystickSpots: [CGPoint] = [
        CGPoint(x: -0.03, y: -0.05), CGPoint(x: 0.03, y: -0.05), CGPoint(x: 0.09, y: -0.05),
        CGPoint(x: 0.0, y: 0.012), CGPoint(x: 0.06, y: 0.012), CGPoint(x: 0.12, y: 0.012)
    ]

    private static func cableSegment(from a: SIMD3<Float>, to b: SIMD3<Float>, material: SCNMaterial) -> SCNNode {
        let d = b - a
        let len = simd_length(d)
        let cyl = SCNCylinder(radius: 0.0045, height: CGFloat(max(len, 0.001)))
        cyl.radialSegmentCount = 6
        cyl.firstMaterial = material
        let n = SCNNode(geometry: cyl)
        n.simdPosition = (a + b) / 2
        if len > 1e-5 {
            n.simdOrientation = simd_quatf(from: SIMD3<Float>(0, 1, 0), to: d / len)
        }
        return n
    }

    private static func lightgunControls(_ a: CabinetAnchors) -> SCNNode {
        let (holder, panel) = holderWithPanel(a)
        let top: CGFloat = 0.0125
        let half = a.panelW / 2
        for s: CGFloat in [-1, 1] {
            let x = s * (half - 0.11)
            // Holster, holstered gun, muzzle glow and grip.
            let holster = SCNBox(width: 0.07, height: 0.09, length: 0.10, chamferRadius: 0.008)
            holster.chamferSegmentCount = 1
            holster.firstMaterial = CabinetFactory.bodyDark
            let hn = SCNNode(geometry: holster); hn.position = SCNVector3(x, top + 0.045, -0.02)
            panel.addChildNode(hn)
            let body = SCNBox(width: 0.034, height: 0.045, length: 0.16, chamferRadius: 0.008)
            body.chamferSegmentCount = 1
            body.firstMaterial = CabinetFactory.gunMat
            let bn = SCNNode(geometry: body); bn.position = SCNVector3(x, top + 0.11, -0.025)
            panel.addChildNode(bn)
            let grip = SCNBox(width: 0.03, height: 0.085, length: 0.04, chamferRadius: 0.006)
            grip.chamferSegmentCount = 1
            grip.firstMaterial = CabinetFactory.gunMat
            let gn = SCNNode(geometry: grip); gn.position = SCNVector3(x, top + 0.07, 0.04); gn.eulerAngles.x = 0.35
            panel.addChildNode(gn)
            let muzzle = SCNBox(width: 0.03, height: 0.032, length: 0.012, chamferRadius: 0)
            muzzle.firstMaterial = CabinetFactory.muzzleGlow
            let mn = SCNNode(geometry: muzzle); mn.position = SCNVector3(x, top + 0.11, -0.108)
            panel.addChildNode(mn)
            // Cable sagging over the front of the panel.
            let pts: [SIMD3<Float>] = [
                SIMD3(Float(x), Float(top + 0.07), 0.07), SIMD3(Float(x), Float(top + 0.045), 0.12),
                SIMD3(Float(x), Float(top + 0.0), 0.16), SIMD3(Float(x), -0.07, 0.19),
                SIMD3(Float(x), -0.16, 0.18), SIMD3(Float(x), -0.23, 0.14)
            ]
            for i in 0..<(pts.count - 1) {
                panel.addChildNode(cableSegment(from: pts[i], to: pts[i + 1], material: CabinetFactory.bodyDark))
            }
        }
        for (i, sx) in [CGFloat(-0.09), 0, 0.09].enumerated() {
            let cyl = SCNCylinder(radius: 0.018, height: 0.012)
            cyl.radialSegmentCount = 14
            cyl.firstMaterial = CabinetFactory.buttonMats[(i + 2) % CabinetFactory.buttonMats.count]
            let n = SCNNode(geometry: cyl)
            n.position = SCNVector3(sx, top + 0.006, -0.02)
            panel.addChildNode(n)
        }
        return flatten(holder)
    }

    // MARK: Classic upright

    private static func classic() -> Output {
        var b = CabinetMeshBuilder()
        let hw: CGFloat = 0.36
        uprightBody(&b, hw: hw, screenW: 0.50, screenH: 0.375, screenY: 1.26, panel: true, rails: false)
        var a = uprightAnchors(hw: hw, zs: 0, screenW: 0.50, screenH: 0.375, screenY: 1.26, panel: true)
        a.buttonSpots = joystickSpots
        return Output(builder: b, anchors: a, controls: joystickControls(a), hull: uprightHull(hw: hw, zs: 0))
    }

    // MARK: Gun deluxe: wide upright, big screen, two holstered guns on cables

    private static func gunDeluxe() -> Output {
        var b = CabinetMeshBuilder()
        let hw: CGFloat = 0.46
        uprightBody(&b, hw: hw, screenW: 0.62, screenH: 0.465, screenY: 1.265, panel: true, rails: true)
        let a = uprightAnchors(hw: hw, zs: 0, screenW: 0.62, screenH: 0.465, screenY: 1.265, panel: true)
        return Output(builder: b, anchors: a, controls: lightgunControls(a), hull: uprightHull(hw: hw, zs: 0))
    }

    // MARK: Hologram: dark pedestal, concave mirror bowl, screen floating inside

    private static func hologram() -> Output {
        typealias B = CabinetMeshBuilder
        var b = CabinetMeshBuilder()
        let hw: CGFloat = 0.40
        let iw = hw - 0.04
        let W = iw * 2
        let profile: [(CGFloat, CGFloat)] = [
            (-0.42, 0), (0.40, 0), (0.40, 0.72), (0.52, 0.84), (0.52, 0.90), (0.16, 0.98),
            (0.0, 1.30), (0.0, 1.88), (-0.42, 1.88)
        ]
        b.sides(profile, x: hw - 0.02, depth: 0.04)
        b.box(W, 1.88, 0.02, 0, 0.94, -0.41, slot: .dark)
        b.box(W, 0.02, 0.44, 0, 1.87, -0.20, slot: .dark)
        // Pedestal front.
        b.box(W, 0.72, 0.02, 0, 0.36, 0.39, slot: .dark)
        b.box(W, 0.10, 0.012, 0, 0.06, 0.402, slot: .kick)
        b.box(W, 0.014, 0.014, 0, 0.125, 0.406, slot: .tmold)
        b.box(0.23, 0.30, 0.008, 0, 0.45, 0.399, slot: .frame)
        b.box(0.20, 0.27, 0.012, 0, 0.45, 0.402, slot: .trim)
        b.box(0.022, 0.07, 0.006, -0.045, 0.50, 0.41, slot: .coin)
        b.box(0.022, 0.07, 0.006, 0.045, 0.50, 0.41, slot: .coin)
        b.box(0.06, 0.03, 0.006, 0, 0.365, 0.409, slot: .frame)
        // Slope between the pedestal top and the column, and the small control deck.
        b.box(W, 0.02, 0.358, 0, 1.14, 0.08, rx: 1.107, slot: .dark)
        b.box(W, 0.05, 0.02, 0, 0.87, 0.52, slot: .panel)
        b.group(B.translation(0, 0.945, 0.34) * B.rotation(x: 0.22)) { (g: inout CabinetMeshBuilder) in
            g.box(W, 0.025, 0.38, 0, 0, 0, slot: .panel)
        }
        // Mirror bowl: rim, silvered disc, dark cone beneath.
        b.torus(0.27, 0.02, 0, 1.07, 0.24, slot: .trim)
        b.cylinder(0.265, 0.012, 0, 1.05, 0.24, slot: .trim)
        b.cone(0.26, 0.10, 0.12, 0, 0.99, 0.24, slot: .dark)
        // T-moulding.
        for s: CGFloat in [-1, 1] {
            b.box(0.014, 0.72, 0.014, s * (hw - 0.002), 0.36, 0.396, slot: .tmold)
            b.box(0.014, 0.34, 0.014, s * (hw - 0.002), 1.71, 0.014, slot: .tmold)
        }
        // Marquee on the column face, with grille.
        b.box(W, 0.34, 0.02, 0, 1.71, -0.01, slot: .backlight)
        b.plane(W - 0.02, 0.25, 0, 1.745, 0.0015, slot: .marquee)
        b.box(W, 0.02, 0.05, 0, 1.545, -0.015, slot: .tmold)
        b.box(W, 0.02, 0.05, 0, 1.875, -0.015, slot: .tmold)
        b.box(W - 0.14, 0.06, 0.010, 0, 1.585, 0.003, slot: .panel)
        let span = W - 0.2
        for i in 0..<9 {
            b.box(0.012, 0.04, 0.004, -span / 2 + span * CGFloat(i) / 8, 1.585, 0.0105, slot: .frame)
        }
        // Floating screen (no solid frame): just the curved quad.
        let screenW: CGFloat = 0.44, screenH: CGFloat = 0.33
        b.group(B.translation(0, 1.30, 0.22) * B.rotation(x: -0.25)) { (g: inout CabinetMeshBuilder) in
            g.add(CabinetFactory.curvedPlane(width: screenW, height: screenH, bulge: 0.012),
                  B.translation(0, 0, 0.014), [.screen])
        }

        var a = CabinetAnchors()
        a.halfWidth = hw
        a.backZ = -0.42
        a.frontZ = 0.52
        a.sideX = hw
        a.screenCenter = SCNVector3(0, 1.30, 0.22)
        a.screenTilt = -0.25
        a.screenW = screenW
        a.screenH = screenH
        a.hasFrame = false
        a.marqueeCenter = SCNVector3(0, 1.745, 0.0015)
        a.marqueeW = W - 0.02
        a.panelCenter = SCNVector3(0, 0.945, 0.34)
        a.panelTilt = 0.22
        a.panelW = W
        a.panelD = 0.38
        a.sideWearCenter = CGPoint(x: -0.20, y: 0.75)
        a.sideWearSize = CGSize(width: 0.55, height: 1.35)
        a.frontWearCenter = SCNVector3(0, 0.36, 0.3995)
        a.frontWearSize = CGSize(width: W, height: 0.72)
        a.stickerPos = SCNVector3(0, 0.425, 0.4093)
        let hull = [HullBox(-hw, 0, -0.42, hw, 0.90, 0.40), HullBox(-hw, 0.90, -0.42, hw, 1.88, 0.0)]
        return Output(builder: b, anchors: a, controls: joystickControls(a), hull: hull)
    }

    // MARK: Sit-down: motorcycle

    private static func motorcycle() -> Output {
        typealias B = CabinetMeshBuilder
        var b = CabinetMeshBuilder()
        let hw: CGFloat = 0.36
        let zs: CGFloat = -0.30
        let screenW: CGFloat = 0.56, screenH: CGFloat = 0.42, screenY: CGFloat = 1.28
        b.group(B.translation(0, 0, zs)) { (g: inout CabinetMeshBuilder) in
            uprightBody(&g, hw: hw, screenW: screenW, screenH: screenH, screenY: screenY, panel: false, rails: false)
        }
        // Platform, bike body (palette painted), seat, handlebar, fairing screen, headlight.
        b.box(0.70, 0.08, 1.05, 0, 0.04, 0.62, slot: .dark)
        let body: [(CGFloat, CGFloat)] = [
            (0.22, 0.08), (1.0, 0.08), (1.04, 0.30), (0.98, 0.52), (0.88, 0.58), (0.62, 0.56),
            (0.55, 0.72), (0.40, 0.78), (0.28, 0.70), (0.20, 0.50), (0.18, 0.30)
        ]
        b.sides(body, x: 0.0, depth: 0.30, slots: [.side, .side, .side, .side, .side])
        b.box(0.30, 0.07, 0.42, 0, 0.60, 0.78, slot: .dark, bevel: 0.02)
        b.cylinder(0.012, 0.62, 0, 0.98, 0.34, rz: CGFloat.pi / 2, slot: .trim)
        b.cylinder(0.015, 0.22, 0, 0.87, 0.34, slot: .trim)
        b.box(0.40, 0.30, 0.012, 0, 1.02, 0.18, rx: -0.4, slot: .frame)
        b.cylinder(0.05, 0.04, 0, 0.52, 0.18, rx: CGFloat.pi / 2, slot: .coin)
        b.box(0.12, 0.02, 0.5, 0.20, 0.10, 0.60, slot: .tmold)
        b.box(0.12, 0.02, 0.5, -0.20, 0.10, 0.60, slot: .tmold)

        var a = uprightAnchors(hw: hw, zs: zs, screenW: screenW, screenH: screenH, screenY: screenY, panel: false)
        a.frontZ = 1.12
        let holder = SCNNode()
        for s: CGFloat in [-1, 1] {
            let grip = SCNCylinder(radius: 0.016, height: 0.12)
            grip.radialSegmentCount = 10
            grip.firstMaterial = CabinetFactory.gunMat
            let gn = SCNNode(geometry: grip)
            gn.position = SCNVector3(s * 0.27, 0.98, 0.34)
            gn.eulerAngles.z = CGFloat.pi / 2
            holder.addChildNode(gn)
            let btn = SCNSphere(radius: 0.02)
            btn.segmentCount = 10
            btn.firstMaterial = CabinetFactory.buttonMats[s > 0 ? 2 : 1]
            let bn = SCNNode(geometry: btn)
            bn.position = SCNVector3(s * 0.20, 1.02, 0.30)
            holder.addChildNode(bn)
        }
        let hull = uprightHull(hw: hw, zs: zs) + [HullBox(-0.35, 0, 0.07, 0.35, 0.60, 1.12)]
        return Output(builder: b, anchors: a, controls: flatten(holder), hull: hull)
    }

    // MARK: Sit-down: cockpit

    private static func cockpit() -> Output {
        typealias B = CabinetMeshBuilder
        var b = CabinetMeshBuilder()
        let hw: CGFloat = 0.36
        let zs: CGFloat = -0.30
        let screenW: CGFloat = 0.62, screenH: CGFloat = 0.465, screenY: CGFloat = 1.265
        b.group(B.translation(0, 0, zs)) { (g: inout CabinetMeshBuilder) in
            uprightBody(&g, hw: hw, screenW: screenW, screenH: screenH, screenY: screenY, panel: false, rails: false)
        }
        // Cockpit tub: wings, floor, dash, seat and backrest.
        let wing: [(CGFloat, CGFloat)] = [
            (0.20, 0.0), (1.05, 0.0), (1.05, 0.55), (0.95, 0.85), (0.70, 0.90), (0.50, 0.82), (0.30, 0.80), (0.20, 0.70)
        ]
        b.sides(wing, x: 0.40, depth: 0.05, slots: [.side, .side, .dark, .dark, .dark])
        b.box(0.90, 0.08, 0.85, 0, 0.04, 0.62, slot: .dark)
        b.group(B.translation(0, 0.86, 0.30) * B.rotation(x: 0.35)) { (g: inout CabinetMeshBuilder) in
            g.box(0.64, 0.025, 0.30, 0, 0, 0, slot: .panel)
        }
        b.box(0.64, 0.30, 0.02, 0, 0.62, 0.40, slot: .dark)
        b.box(0.42, 0.08, 0.40, 0, 0.46, 0.85, slot: .dark, bevel: 0.02)
        b.box(0.42, 0.50, 0.07, 0, 0.74, 1.02, rx: -0.15, slot: .dark, bevel: 0.02)
        b.cylinder(0.02, 0.45, 0, 0.78, 0.42, rx: 0.5, slot: .trim)
        b.cylinder(0.012, 0.44, 0, 0.98, 0.36, rz: CGFloat.pi / 2, slot: .trim)
        b.box(0.14, 0.016, 0.014, 0.22, 0.98, 0.37, slot: .tmold)
        b.box(0.14, 0.016, 0.014, -0.22, 0.98, 0.37, slot: .tmold)

        var a = uprightAnchors(hw: hw, zs: zs, screenW: screenW, screenH: screenH, screenY: screenY, panel: true)
        a.frontZ = 1.10
        a.panelCenter = SCNVector3(0, 0.86, 0.30)
        a.panelTilt = 0.35
        a.panelW = 0.64
        a.panelD = 0.30

        let holder = SCNNode()
        for s: CGFloat in [-1, 1] {
            let grip = SCNCylinder(radius: 0.018, height: 0.10)
            grip.radialSegmentCount = 10
            grip.firstMaterial = CabinetFactory.gunMat
            let gn = SCNNode(geometry: grip)
            gn.position = SCNVector3(s * 0.22, 0.98, 0.36)
            holder.addChildNode(gn)
            let btn = SCNSphere(radius: 0.018)
            btn.segmentCount = 10
            btn.firstMaterial = CabinetFactory.redGloss
            let bn = SCNNode(geometry: btn)
            bn.position = SCNVector3(s * 0.22, 1.05, 0.36)
            holder.addChildNode(bn)
        }
        let hull = uprightHull(hw: hw, zs: zs) + [HullBox(-0.40, 0, 0.20, 0.40, 0.90, 1.10)]
        return Output(builder: b, anchors: a, controls: flatten(holder), hull: hull)
    }
}

// MARK: - Shared per-style prototype

/// One per style: merged body geometry (with levels of detail) and shared controls. Cabinets copy the geometry
/// to own unique materials, but share all vertex data.
@MainActor
final class CabinetPrototype {
    let style: CabinetStyle
    let anchors: CabinetAnchors
    let body: SCNGeometry
    /// Beyond 12 m: dark box + marquee + screen (elements line up with slots dark, marquee, screen).
    let lod12: SCNGeometry
    /// Beyond 25 m: a single box, one material.
    let lod25: SCNGeometry
    let controls: SCNNode?

    private static var cache: [CabinetStyle: CabinetPrototype] = [:]

    static func shared(_ style: CabinetStyle) -> CabinetPrototype {
        if let hit = cache[style] { return hit }
        let p = CabinetPrototype(style: style)
        cache[style] = p
        return p
    }

    private init(style: CabinetStyle) {
        typealias B = CabinetMeshBuilder
        self.style = style
        let out = CabinetStyleBuilder.build(style)
        let a = out.anchors
        anchors = a

        let fallback = SCNBox(width: a.halfWidth * 2, height: a.height, length: a.frontZ - a.backZ, chamferRadius: 0.01)
        body = out.builder.makeGeometry(order: CabinetSlot.allCases) ?? fallback

        // 12 m level: hull boxes plus flat marquee and screen quads.
        var l1 = CabinetMeshBuilder()
        var l2 = CabinetMeshBuilder()
        for h in out.hull {
            let w = h.x1 - h.x0, ht = h.y1 - h.y0, d = h.z1 - h.z0
            l1.box(w, ht, d, (h.x0 + h.x1) / 2, (h.y0 + h.y1) / 2, (h.z0 + h.z1) / 2, slot: .dark, bevel: 0)
            l2.box(w, ht, d, (h.x0 + h.x1) / 2, (h.y0 + h.y1) / 2, (h.z0 + h.z1) / 2, slot: .dark, bevel: 0)
        }
        l1.plane(a.marqueeW, a.marqueeH, a.marqueeCenter.x, a.marqueeCenter.y, a.marqueeCenter.z + 0.003, slot: .marquee)
        l1.group(B.translation(a.screenCenter.x, a.screenCenter.y, a.screenCenter.z) * B.rotation(x: a.screenTilt)) {
            (g: inout CabinetMeshBuilder) in
            g.plane(a.screenW, a.screenH, 0, 0, 0.03, slot: .screen)
        }
        lod12 = l1.makeGeometry(order: [.dark, .marquee, .screen]) ?? SCNBox(width: 0.7, height: 1.8, length: 0.7, chamferRadius: 0)
        lod25 = l2.makeGeometry(order: [.dark]) ?? SCNBox(width: 0.7, height: 1.8, length: 0.7, chamferRadius: 0)

        if let c = out.controls {
            CabinetFactory.applyHideLOD(to: c)
            controls = c
        } else {
            controls = nil
        }
    }
}
