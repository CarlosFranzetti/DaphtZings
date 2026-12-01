import AppKit
import SceneKit

struct EnvBay {
    var side: CGFloat
    var row: Int
    var length: CGFloat
    var zk: CGFloat
}

/// Everything the dressing code needs to know about the hall. Built by `ArcadeScene` during `buildWorld`.
@MainActor
struct EnvContext {
    let staticRoot: SCNNode
    let decalRoot: SCNNode
    let neonRoot: SCNNode
    let concourseHalf: CGFloat
    let plazaHalf: CGFloat
    let plazaDepth: CGFloat
    let hallHalf: CGFloat
    let zEnd: CGFloat
    let ceilingHeight: CGFloat
    let wallThickness: CGFloat
    let bays: [EnvBay]
    let boundaryZ: (Int) -> CGFloat
    let onTextures: (@escaping (ArcadeTextureSet) -> Void) -> Void
}

/// Seeded set dressing: layered posters, stickers and tags, ducts and missing ceiling tiles, floor clutter,
/// plaza props (vending machine, ATM, change machine, trash, mop bucket), and cabinet-top litter.
/// Placement, rotation and selection all derive from the launch seed.
@MainActor
final class EnvProps {
    private let ctx: EnvContext
    private var colliders: [CGRect] = []
    private var matCache: [String: SCNMaterial] = [:]

    init(_ ctx: EnvContext) { self.ctx = ctx }

    // MARK: Shared pieces

    private func mat(_ key: String, _ make: () -> SCNMaterial) -> SCNMaterial {
        if let m = matCache[key] { return m }
        let m = make()
        matCache[key] = m
        return m
    }

    private func solid(_ key: String, _ r: CGFloat, _ g: CGFloat, _ b: CGFloat, rough: CGFloat, metal: CGFloat = 0) -> SCNMaterial {
        mat(key) { EnvMat.pbr(NSColor(srgbRed: r, green: g, blue: b, alpha: 1), rough: rough, metal: metal) }
    }

    private func steel() -> SCNMaterial {
        mat("steel") {
            let m = EnvMat.pbr(NSColor(white: 0.45, alpha: 1), rough: 0.45, metal: 0.8)
            ctx.onTextures { set in EnvMat.apply(m, set.galvanized, scaleX: 3, scaleY: 1) }
            return m
        }
    }

    @discardableResult
    private func box(_ parent: SCNNode, _ w: CGFloat, _ h: CGFloat, _ d: CGFloat, _ m: SCNMaterial,
                     _ x: CGFloat, _ y: CGFloat, _ z: CGFloat, yaw: CGFloat = 0, pitch: CGFloat = 0, roll: CGFloat = 0) -> SCNNode {
        let g = SCNBox(width: w, height: h, length: d, chamferRadius: 0)
        g.firstMaterial = m
        let n = SCNNode(geometry: g)
        n.position = SCNVector3(x, y, z)
        n.eulerAngles = SCNVector3(pitch, yaw, roll)
        n.castsShadow = false
        parent.addChildNode(n)
        return n
    }

    @discardableResult
    private func cyl(_ parent: SCNNode, r: CGFloat, h: CGFloat, _ m: SCNMaterial, _ x: CGFloat, _ y: CGFloat, _ z: CGFloat,
                     pitch: CGFloat = 0, roll: CGFloat = 0) -> SCNNode {
        let g = SCNCylinder(radius: r, height: h)
        g.radialSegmentCount = 14
        g.firstMaterial = m
        let n = SCNNode(geometry: g)
        n.position = SCNVector3(x, y, z)
        n.eulerAngles = SCNVector3(pitch, 0, roll)
        n.castsShadow = false
        parent.addChildNode(n)
        return n
    }

    private func collider(_ x: CGFloat, _ z: CGFloat, _ w: CGFloat, _ d: CGFloat) {
        colliders.append(CGRect(x: x - w / 2, y: z - d / 2, width: w, height: d))
    }

    /// Colliders created by the dressing (props the player and patrons must not walk through).
    var addedColliders: [CGRect] { colliders }

    // MARK: Wall decals: layered posters, stickers, graffiti

    private lazy var posterMat: SCNMaterial = {
        let m = SCNMaterial()
        m.lightingModel = .lambert
        EnvMat.configure(m.diffuse, repeating: false)
        EnvMat.configure(m.emission, repeating: false)
        m.emission.intensity = 0.07
        m.blendMode = .alpha
        m.writesToDepthBuffer = false
        ctx.onTextures { set in
            m.diffuse.contents = set.posterAtlas
            m.emission.contents = set.posterAtlas
        }
        return m
    }()

    private lazy var decalMat: SCNMaterial = {
        let m = SCNMaterial()
        m.lightingModel = .lambert
        EnvMat.configure(m.diffuse, repeating: false)
        EnvMat.configure(m.emission, repeating: false)
        m.emission.intensity = 0.10
        m.blendMode = .alpha
        m.writesToDepthBuffer = false
        ctx.onTextures { set in
            m.diffuse.contents = set.decalAtlas
            m.emission.contents = set.decalAtlas
        }
        return m
    }()

    private func place(_ g: SCNGeometry, mat: SCNMaterial, x: CGFloat, y: CGFloat, z: CGFloat, yaw: CGFloat, roll: CGFloat, lift: CGFloat) {
        g.firstMaterial = mat
        let holder = SCNNode()
        let nx = sin(yaw), nz = cos(yaw)
        holder.position = SCNVector3(x + nx * lift, y, z + nz * lift)
        holder.eulerAngles = SCNVector3(0, yaw, 0)
        let n = SCNNode(geometry: g)
        n.eulerAngles = SCNVector3(0, 0, roll)
        n.castsShadow = false
        holder.addChildNode(n)
        ctx.decalRoot.addChildNode(holder)
    }

    /// One spot on a wall: an old torn poster, maybe a newer one pasted over it, sometimes stickers and a tag.
    private func dressWall(x: CGFloat, y: CGFloat, z: CGFloat, yaw: CGFloat, rng: inout ArcadeRNG, density: CGFloat = 1) {
        let r = rng.unit()
        let along = CGPoint(x: cos(yaw), y: -sin(yaw))        // wall-parallel direction in x/z
        if r < 0.62 * density + 0.2 {
            let design = Int(rng.unit() * CGFloat(ArcadeDecor.posterCount)) % ArcadeDecor.posterCount
            let w = rng.range(0.78, 1.15)
            let layers = rng.unit() < 0.42 ? 2 : 1
            for k in 0..<layers {
                let variant = layers == 2 ? (k == 0 ? 2 : Int(rng.unit() * 2)) : Int(rng.unit() * 3) % 3
                let d = k == 0 ? design : (design + 1 + Int(rng.unit() * 5)) % ArcadeDecor.posterCount
                let g = EnvMesh.quad(width: w, height: w * 1.5, uv: EnvAtlas.posterUV(design: d, variant: variant))
                let off = k == 0 ? CGFloat(0) : rng.range(-0.28, 0.28)
                place(g, mat: posterMat, x: x + along.x * off, y: y + (k == 0 ? 0 : rng.range(-0.2, 0.2)), z: z + along.y * off,
                      yaw: yaw, roll: rng.range(-0.07, 0.07), lift: 0.012 + CGFloat(k) * 0.004)
            }
        }
        if rng.unit() < 0.35 * density {
            let n = 1 + Int(rng.unit() * 3)
            for _ in 0..<n {
                let s = rng.range(0.14, 0.28)
                let off = rng.range(-0.7, 0.7)
                let g = EnvMesh.quad(width: s, height: s, uv: EnvAtlas.decalUV(Int(rng.unit() * CGFloat(EnvAtlas.stickerCount)) % EnvAtlas.stickerCount))
                place(g, mat: decalMat, x: x + along.x * off, y: y + rng.range(-0.9, 0.5), z: z + along.y * off,
                      yaw: yaw, roll: rng.range(-0.5, 0.5), lift: 0.02)
            }
        }
        if rng.unit() < 0.16 * density {
            let s = rng.range(0.5, 0.9)
            let g = EnvMesh.quad(width: s, height: s, uv: EnvAtlas.decalUV(EnvAtlas.stickerCount + Int(rng.unit() * CGFloat(EnvAtlas.tagCount)) % EnvAtlas.tagCount))
            let off = rng.range(-0.9, 0.9)
            place(g, mat: decalMat, x: x + along.x * off, y: y + rng.range(-1.0, -0.2), z: z + along.y * off,
                  yaw: yaw, roll: rng.range(-0.25, 0.25), lift: 0.024)
        }
    }

    func wallDecals(rng: inout ArcadeRNG) {
        let t = ctx.wallThickness
        let ch = ctx.concourseHalf
        for bay in ctx.bays {
            let ex = ch + bay.length
            let count = 2 + Int(rng.unit() * 2.5)
            for k in 0..<count {
                let zz = bay.zk + (CGFloat(k) - CGFloat(count - 1) / 2) * 2.0 + rng.range(-0.4, 0.4)
                dressWall(x: bay.side * ex - bay.side * 0.012, y: rng.range(1.5, 2.8), z: zz,
                          yaw: bay.side < 0 ? CGFloat.pi / 2 : -CGFloat.pi / 2, rng: &rng)
            }
            let zLow = ctx.boundaryZ(bay.row), zHigh = ctx.boundaryZ(bay.row + 1)
            var xx = ch + 1.6 + rng.range(0, 1.4)
            while xx < ex - 1.2 {
                if rng.unit() < 0.55 { dressWall(x: bay.side * xx, y: rng.range(2.55, 3.1), z: zLow + t / 2 + 0.012, yaw: 0, rng: &rng, density: 0.8) }
                if rng.unit() < 0.55 { dressWall(x: bay.side * (xx + rng.range(0.4, 1.4)), y: rng.range(2.55, 3.1), z: zHigh - t / 2 - 0.012, yaw: CGFloat.pi, rng: &rng, density: 0.8) }
                xx += rng.range(2.6, 4.6)
            }
        }
        var zz: CGFloat = 1.6
        while zz < ctx.plazaDepth - 1 {
            if rng.unit() < 0.8 { dressWall(x: -ctx.plazaHalf + 0.012, y: rng.range(1.6, 2.5), z: zz, yaw: CGFloat.pi / 2, rng: &rng) }
            if rng.unit() < 0.8 { dressWall(x: ctx.plazaHalf - 0.012, y: rng.range(1.6, 2.5), z: zz, yaw: -CGFloat.pi / 2, rng: &rng) }
            zz += 2.3
        }
        for xx in [CGFloat(-7.6), -6.4, 3.6, 7.4] { dressWall(x: xx + rng.range(-0.25, 0.25), y: rng.range(1.7, 2.3), z: 0.012, yaw: 0, rng: &rng) }
        for xx in [CGFloat(-2.2), 2.2] { dressWall(x: xx, y: rng.range(1.8, 2.4), z: ctx.zEnd - 0.012, yaw: CGFloat.pi, rng: &rng) }
    }

    // MARK: Ceiling: missing tiles, ducts, conduit

    func ceiling(rng: inout ArcadeRNG) {
        let y = ctx.ceilingHeight
        // Missing tiles (aligned to the 0.6 m grid, so they sit in the T-bar frame).
        let hole = solid("hole", 0.008, 0.008, 0.01, rough: 1)
        let holeCount = 4 + Int(rng.unit() * 5)
        for _ in 0..<holeCount {
            let i = Int(rng.unit() * (ctx.hallHalf * 2 / 0.6)), j = Int(rng.unit() * (ctx.zEnd / 0.6))
            let g = SCNPlane(width: 0.57, height: 0.57)
            g.firstMaterial = hole
            let n = SCNNode(geometry: g)
            n.position = SCNVector3(-ctx.hallHalf + (CGFloat(i) + 0.5) * 0.6, y - 0.012, (CGFloat(j) + 0.5) * 0.6)
            n.eulerAngles.x = CGFloat.pi / 2
            n.castsShadow = false
            ctx.staticRoot.addChildNode(n)
        }
        // Rectangular ducts along the concourse with flanges and hangers; gaps between runs.
        let duct = steel()
        let flange = solid("flange", 0.2, 0.2, 0.22, rough: 0.6, metal: 0.6)
        var z = ctx.plazaDepth + rng.range(1, 4)
        while z < ctx.zEnd - 3 {
            let len = rng.range(4, 9)
            let zEndRun = min(ctx.zEnd - 2, z + len)
            let L = zEndRun - z
            let x = (rng.unit() < 0.5 ? -1 : 1) * rng.range(1.0, 1.5)
            box(ctx.staticRoot, 0.85, 0.46, L, duct, x, y - 0.3, z + L / 2)
            var f = z
            while f <= zEndRun {
                box(ctx.staticRoot, 0.9, 0.5, 0.05, flange, x, y - 0.3, f)
                box(ctx.staticRoot, 0.03, 0.12, 0.03, flange, x - 0.38, y - 0.07, f)
                box(ctx.staticRoot, 0.03, 0.12, 0.03, flange, x + 0.38, y - 0.07, f)
                f += 2.4
            }
            z = zEndRun + rng.range(3, 12)
        }
        // Round supply ducts crossing into some bays.
        for bay in ctx.bays where rng.unit() < 0.6 {
            let len = max(3, bay.length - 1.5)
            let zc = bay.zk + rng.range(-1.6, 1.6)
            let n = cyl(ctx.staticRoot, r: 0.2, h: len, duct, bay.side * (ctx.concourseHalf + len / 2), y - 0.24, zc, roll: CGFloat.pi / 2)
            n.castsShadow = false
            var k: CGFloat = 0.6
            while k < len {
                cyl(ctx.staticRoot, r: 0.215, h: 0.05, flange, bay.side * (ctx.concourseHalf + k), y - 0.24, zc, roll: CGFloat.pi / 2)
                k += 2.2
            }
        }
        // Conduit and a junction box along the top of the plaza walls.
        for sx in [CGFloat(-1), 1] {
            let wallX = sx * (ctx.plazaHalf - 0.05)
            cyl(ctx.staticRoot, r: 0.018, h: ctx.plazaDepth - 0.5, flange, wallX, y - 0.35, ctx.plazaDepth / 2, pitch: CGFloat.pi / 2)
            box(ctx.staticRoot, 0.18, 0.22, 0.1, flange, wallX, y - 0.35, rng.range(2, ctx.plazaDepth - 2), yaw: sx > 0 ? CGFloat.pi / 2 : -CGFloat.pi / 2)
        }
    }

    // MARK: Plaza props

    func plaza(rng: inout ArcadeRNG) {
        let st = ctx.staticRoot
        let body = solid("vendBody", 0.55, 0.06, 0.08, rough: 0.35, metal: 0.2)
        let black = solid("black", 0.02, 0.02, 0.025, rough: 0.5)

        // Vending machine on the west wall.
        let vz: CGFloat = 6.4 + rng.range(-0.3, 0.3)
        box(st, 0.8, 1.85, 1.0, body, -ctx.plazaHalf + 0.4, 0.925, vz)
        let front = SCNMaterial()
        front.lightingModel = .constant
        EnvMat.configure(front.diffuse, repeating: false)
        EnvMat.configure(front.emission, repeating: false)
        front.emission.intensity = 1.1
        ctx.onTextures { set in
            front.diffuse.contents = set.vending
            front.emission.contents = set.vending
        }
        let vg = SCNPlane(width: 0.92, height: 1.75)
        vg.firstMaterial = front
        let vn = SCNNode(geometry: vg)
        vn.position = SCNVector3(-ctx.plazaHalf + 0.805, 0.97, vz)
        vn.eulerAngles = SCNVector3(0, CGFloat.pi / 2, 0)
        vn.castsShadow = false
        st.addChildNode(vn)
        collider(-ctx.plazaHalf + 0.42, vz, 0.84, 1.04)

        // ATM-style kiosk with a glowing sign on the east wall.
        let atmZ: CGFloat = 3.1 + rng.range(-0.4, 0.4)
        let kiosk = solid("kiosk", 0.16, 0.17, 0.2, rough: 0.4, metal: 0.4)
        box(st, 0.45, 1.5, 0.7, kiosk, ctx.plazaHalf - 0.25, 0.75, atmZ)
        box(st, 0.46, 0.35, 0.72, kiosk, ctx.plazaHalf - 0.25, 1.62, atmZ)
        let screen = EnvMat.emissive(NSColor(srgbRed: 0.35, green: 0.9, blue: 0.5, alpha: 1), intensity: 1.2)
        box(st, 0.02, 0.22, 0.34, screen, ctx.plazaHalf - 0.49, 1.22, atmZ)
        box(st, 0.02, 0.05, 0.22, black, ctx.plazaHalf - 0.49, 0.95, atmZ)
        let atmMat = SCNMaterial()
        atmMat.lightingModel = .constant
        EnvMat.configure(atmMat.diffuse, repeating: false)
        EnvMat.configure(atmMat.emission, repeating: false)
        atmMat.emission.intensity = 1.4
        ctx.onTextures { set in
            atmMat.diffuse.contents = set.atm
            atmMat.emission.contents = set.atm
        }
        let ag = SCNPlane(width: 0.9, height: 0.45)
        ag.firstMaterial = atmMat
        let an = SCNNode(geometry: ag)
        an.position = SCNVector3(ctx.plazaHalf - 0.28, 2.15, atmZ)
        an.eulerAngles = SCNVector3(0, -CGFloat.pi / 2, 0)
        an.castsShadow = false
        st.addChildNode(an)
        collider(ctx.plazaHalf - 0.25, atmZ, 0.5, 0.74)

        // Change machine against the entrance wall.
        let changeBody = solid("change", 0.18, 0.26, 0.40, rough: 0.5, metal: 0.3)
        let changeGlow = CabinetFactory.glowMaterial(NSColor(srgbRed: 0.35, green: 1.0, blue: 0.55, alpha: 1), intensity: 1.2)
        let cmX: CGFloat = 6.4, cmZ: CGFloat = 0.62
        box(st, 0.9, 1.75, 0.6, changeBody, cmX, 0.875, cmZ)
        box(st, 0.56, 0.2, 0.02, changeGlow, cmX, 1.45, cmZ + 0.31)
        box(st, 0.5, 0.05, 0.03, black, cmX, 1.1, cmZ + 0.31)
        box(st, 0.4, 0.14, 0.12, black, cmX, 0.62, cmZ + 0.34)
        box(st, 0.9, 0.04, 0.04, solid("dent", 0.1, 0.14, 0.26, rough: 0.6), cmX + 0.02, 1.7, cmZ + 0.31, roll: 0.03)
        collider(cmX, cmZ, 0.9, 0.62)

        // Fire extinguishers.
        let red = solid("extRed", 0.7, 0.05, 0.05, rough: 0.35, metal: 0.3)
        for (x, z, yaw) in [(-ctx.plazaHalf + 0.12, 2.6, CGFloat.pi / 2), (ctx.plazaHalf - 0.12, ctx.plazaDepth - 1.8, -CGFloat.pi / 2)] {
            cyl(st, r: 0.075, h: 0.42, red, x, 1.0, z)
            cyl(st, r: 0.03, h: 0.1, black, x, 1.26, z)
            box(st, 0.02, 0.3, 0.3, solid("extSign", 0.9, 0.1, 0.1, rough: 0.8), x, 1.7, z, yaw: yaw)
        }

        // Mop bucket with a mop and a wet-floor sign near the trash in the north-west corner.
        let bx: CGFloat = -7.55 + rng.range(-0.3, 0.3), bz: CGFloat = 1.9 + rng.range(-0.2, 0.3)
        let yellow = solid("bucket", 0.95, 0.78, 0.08, rough: 0.5)
        let bucket = SCNCone(topRadius: 0.22, bottomRadius: 0.17, height: 0.3)
        bucket.firstMaterial = yellow
        let bn = SCNNode(geometry: bucket)
        bn.position = SCNVector3(bx, 0.15, bz)
        bn.castsShadow = false
        st.addChildNode(bn)
        box(st, 0.34, 0.06, 0.2, solid("wringer", 0.12, 0.12, 0.13, rough: 0.5), bx, 0.33, bz - 0.2)
        let stick = cyl(st, r: 0.012, h: 1.3, solid("wood", 0.45, 0.32, 0.18, rough: 0.7), bx + 0.1, 0.78, bz + 0.1, pitch: 0.22, roll: -0.16)
        stick.castsShadow = false
        box(st, 0.18, 0.06, 0.1, solid("mopHead", 0.7, 0.68, 0.62, rough: 0.95), bx + 0.19, 0.08, bz + 0.38, yaw: 0.5)
        collider(bx, bz, 0.5, 0.5)
        // A-frame wet floor sign.
        let wet = SCNMaterial()
        wet.lightingModel = .lambert
        EnvMat.configure(wet.diffuse, repeating: false)
        wet.emission.intensity = 0.12
        wet.isDoubleSided = true
        ctx.onTextures { set in
            wet.diffuse.contents = set.wetFloor
            wet.emission.contents = set.wetFloor
        }
        let wx = bx + 0.9 + rng.range(0, 0.5), wz = bz + 0.6 + rng.range(-0.2, 0.2)
        let wy = rng.range(-0.5, 0.5)
        for s in [CGFloat(-1), 1] {
            let g = SCNPlane(width: 0.32, height: 0.62)
            g.firstMaterial = wet
            let n = SCNNode(geometry: g)
            n.position = SCNVector3(wx, 0.31, wz + s * 0.07)
            n.eulerAngles = SCNVector3(-s * 0.2, wy, 0)
            n.castsShadow = false
            st.addChildNode(n)
        }
        collider(wx, wz, 0.4, 0.3)

        // A glossy spill on the tile near the vending machine and another by the bucket.
        let puddle = solid("puddle", 0.01, 0.012, 0.015, rough: 0.04)
        for (px, pz, r) in [(-ctx.plazaHalf + 1.6, vz - 0.3, rng.range(0.3, 0.55)), (bx + 0.6, bz + 0.9, rng.range(0.4, 0.7))] {
            let g = SCNCylinder(radius: r, height: 0.002)
            g.radialSegmentCount = 20
            g.firstMaterial = puddle
            let n = SCNNode(geometry: g)
            n.position = SCNVector3(px, 0.0215, pz)
            n.scale = SCNVector3(1, 1, rng.range(0.55, 0.9))
            n.eulerAngles.y = rng.range(0, 3)
            n.castsShadow = false
            ctx.decalRoot.addChildNode(n)
        }
    }

    // MARK: Trash cans with overflow, stools

    func trashCans(positions: [CGPoint], rng: inout ArcadeRNG) {
        let st = ctx.staticRoot
        let canMat = solid("can", 0.16, 0.17, 0.19, rough: 0.5, metal: 0.5)
        let rim = solid("canRim", 0.08, 0.08, 0.09, rough: 0.5, metal: 0.4)
        let paper = solid("paper", 0.82, 0.8, 0.74, rough: 0.95)
        let cup = solid("cupRed", 0.85, 0.12, 0.12, rough: 0.5)
        let card = solid("cardboard", 0.45, 0.32, 0.18, rough: 0.9)
        let bagMat = solid("bag", 0.04, 0.04, 0.05, rough: 0.3)
        for p in positions {
            cyl(st, r: 0.24, h: 0.85, canMat, p.x, 0.425, p.y)
            cyl(st, r: 0.265, h: 0.05, rim, p.x, 0.86, p.y)
            let over = rng.unit() < 0.75
            if over {
                let bag = SCNSphere(radius: 0.2)
                bag.firstMaterial = bagMat
                let bn = SCNNode(geometry: bag)
                bn.position = SCNVector3(p.x, 0.9, p.y)
                bn.scale = SCNVector3(1, 0.7, 1)
                bn.castsShadow = false
                st.addChildNode(bn)
                for _ in 0..<(4 + Int(rng.unit() * 5)) {
                    let a = rng.range(0, .pi * 2), rr = rng.range(0.0, 0.19)
                    let kind = rng.unit()
                    let x = p.x + cos(a) * rr, z = p.y + sin(a) * rr
                    if kind < 0.45 {
                        let g = SCNSphere(radius: rng.range(0.035, 0.06))
                        g.firstMaterial = paper
                        let n = SCNNode(geometry: g)
                        n.position = SCNVector3(x, rng.range(0.98, 1.06), z)
                        n.castsShadow = false
                        st.addChildNode(n)
                    } else if kind < 0.75 {
                        let g = SCNCone(topRadius: 0.04, bottomRadius: 0.028, height: 0.11)
                        g.firstMaterial = cup
                        let n = SCNNode(geometry: g)
                        n.position = SCNVector3(x, 1.0, z)
                        n.eulerAngles = SCNVector3(rng.range(-1.2, 1.2), 0, rng.range(-1.2, 1.2))
                        n.castsShadow = false
                        st.addChildNode(n)
                    } else {
                        box(st, rng.range(0.1, 0.2), 0.012, rng.range(0.1, 0.2), card, x, rng.range(0.97, 1.05), z,
                            yaw: rng.range(0, 3), pitch: rng.range(-0.4, 0.4), roll: rng.range(-0.4, 0.4))
                    }
                }
                // Litter that missed.
                for _ in 0..<Int(rng.unit() * 4) {
                    box(ctx.decalRoot, rng.range(0.05, 0.12), 0.004, rng.range(0.05, 0.1), paper, p.x + rng.range(-0.6, 0.6), 0.024, p.y + rng.range(-0.6, 0.6),
                        yaw: rng.range(0, 3))
                }
            }
            collider(p.x, p.y, 0.5, 0.5)
        }
    }

    func stools(positions: [CGPoint], rng: inout ArcadeRNG) {
        let st = ctx.staticRoot
        let seat = solid("seat", 0.5, 0.08, 0.12, rough: 0.55)
        let metal = solid("stoolMetal", 0.45, 0.45, 0.47, rough: 0.35, metal: 0.9)
        for p in positions {
            let ax = rng.range(-0.05, 0.05)
            cyl(st, r: 0.17, h: 0.06, seat, p.x, 0.62, p.y, pitch: ax, roll: ax)
            cyl(st, r: 0.025, h: 0.6, metal, p.x, 0.3, p.y)
            cyl(st, r: 0.15, h: 0.02, metal, p.x, 0.01, p.y)
            collider(p.x, p.y, 0.36, 0.36)
        }
    }

    // MARK: Floor clutter

    func floorClutter(cabinets: [CabinetNode], rng: inout ArcadeRNG) {
        let tapeMat = solid("tape", 0.62, 0.64, 0.66, rough: 0.35, metal: 0.5)
        let cableMat = solid("cable", 0.025, 0.025, 0.03, rough: 0.5)
        let cableGrey = solid("cableGrey", 0.28, 0.28, 0.3, rough: 0.6)
        let ticket = solid("ticket", 0.95, 0.35, 0.45, rough: 0.8)
        let tokens = solid("floorToken", 0.85, 0.65, 0.15, rough: 0.3, metal: 0.9)
        guard !cabinets.isEmpty else { return }
        for _ in 0..<18 {
            let c = cabinets[Int(rng.unit() * CGFloat(cabinets.count)) % cabinets.count]
            let rx = c.facingZ, rz = -c.facingX
            let sgn: CGFloat = rng.unit() < 0.5 ? -1 : 1
            let off = CabinetDim.halfWidth * c.scaleX + 0.05
            let ox = c.worldX + c.facingX * (c.frontDepth + 0.12) + rx * sgn * off
            let oz = c.worldZ + c.facingZ * (c.frontDepth + 0.12) + rz * sgn * off
            let phase = rng.range(0, 6)
            let cm = rng.unit() < 0.7 ? cableMat : cableGrey
            var prev = CGPoint(x: ox, y: oz)
            for k in 1...7 {
                let tt = CGFloat(k)
                let wob = sin(tt * 0.8 + phase) * 0.14
                let next = CGPoint(x: ox + rx * sgn * tt * 0.35 + c.facingX * wob, y: oz + rz * sgn * tt * 0.35 + c.facingZ * wob)
                let dx = next.x - prev.x, dz = next.y - prev.y
                let len = (dx * dx + dz * dz).squareRoot()
                box(ctx.staticRoot, len + 0.02, 0.022, 0.03, cm, (prev.x + next.x) / 2, 0.03, (prev.y + next.y) / 2, yaw: -atan2(dz, dx))
                if k % 3 == 0 {      // gaffer tape holding it down
                    box(ctx.staticRoot, 0.05, 0.004, 0.16, tapeMat, (prev.x + next.x) / 2, 0.043, (prev.y + next.y) / 2, yaw: -atan2(dz, dx))
                }
                prev = next
            }
        }
        // Dropped tickets and tokens in front of random cabinets.
        for _ in 0..<26 {
            let c = cabinets[Int(rng.unit() * CGFloat(cabinets.count)) % cabinets.count]
            let d = c.frontDepth + rng.range(0.2, 1.4), lat = rng.range(-0.6, 0.6)
            let x = c.worldX + c.facingX * d + c.facingZ * lat, z = c.worldZ + c.facingZ * d - c.facingX * lat
            if rng.unit() < 0.6 {
                box(ctx.staticRoot, 0.045, 0.002, rng.range(0.1, 0.22), ticket, x, 0.012, z, yaw: rng.range(0, 3))
            } else {
                let g = SCNCylinder(radius: 0.012, height: 0.003)
                g.firstMaterial = tokens
                let n = SCNNode(geometry: g)
                n.position = SCNVector3(x, 0.012, z)
                n.castsShadow = false
                ctx.staticRoot.addChildNode(n)
            }
        }
    }

    // MARK: Cabinet-top litter and out-of-order machines

    func cabinetDressing(cabinets: [CabinetNode], rng: inout ArcadeRNG) {
        guard !cabinets.isEmpty else { return }
        let st = ctx.staticRoot
        let sodaMat = solid("soda", 0.85, 0.10, 0.12, rough: 0.5)
        let lidMat = solid("lid", 0.92, 0.92, 0.9, rough: 0.6)
        let tokenMat = solid("tokenCup", 0.85, 0.65, 0.15, rough: 0.3, metal: 0.9)
        let strawMat = solid("straw", 0.9, 0.9, 0.2, rough: 0.5)
        let sodaGeo = SCNCone(topRadius: 0.042, bottomRadius: 0.03, height: 0.12)
        sodaGeo.firstMaterial = sodaMat
        let lidGeo = SCNCylinder(radius: 0.044, height: 0.012)
        lidGeo.firstMaterial = lidMat
        let tokenGeo = SCNCylinder(radius: 0.032, height: 0.05)
        tokenGeo.firstMaterial = tokenMat
        for c in cabinets where rng.unit() < 0.3 {
            let panelY = CabinetDim.panelCenterY * c.scaleY
            let panelZ = CabinetDim.panelCenterZ * c.scaleZ
            let latSign: CGFloat = rng.unit() < 0.5 ? -1 : 1
            let lat = latSign * CabinetDim.halfWidth * c.scaleX * rng.range(0.45, 0.8)
            let wx = c.worldX + c.facingX * panelZ + c.facingZ * lat
            let wz = c.worldZ + c.facingZ * panelZ - c.facingX * lat
            if rng.unit() < 0.6 {
                let n = SCNNode(geometry: sodaGeo)
                n.position = SCNVector3(wx, panelY + 0.08, wz)
                n.castsShadow = false
                st.addChildNode(n)
                let l = SCNNode(geometry: lidGeo)
                l.position = SCNVector3(wx, panelY + 0.146, wz)
                l.castsShadow = false
                st.addChildNode(l)
                box(st, 0.006, 0.07, 0.006, strawMat, wx, panelY + 0.18, wz, pitch: 0.2, roll: 0.15)
            } else {
                let n = SCNNode(geometry: tokenGeo)
                n.position = SCNVector3(wx, panelY + 0.05, wz)
                n.castsShadow = false
                st.addChildNode(n)
            }
        }
        // One or two broken machines: a sign, a cross of caution tape over the screen and a drink cup on top.
        let noteMat = SCNMaterial()
        noteMat.lightingModel = .lambert
        EnvMat.configure(noteMat.diffuse, repeating: false)
        EnvMat.configure(noteMat.emission, repeating: false)
        noteMat.emission.intensity = 0.2
        noteMat.blendMode = .alpha
        noteMat.writesToDepthBuffer = false
        ctx.onTextures { set in
            noteMat.diffuse.contents = set.outOfOrder
            noteMat.emission.contents = set.outOfOrder
        }
        let caution = solid("caution", 0.95, 0.8, 0.05, rough: 0.6)
        if cabinets.count > 3 {
            for _ in 0..<2 {
                let c = cabinets[Int(rng.unit() * CGFloat(cabinets.count)) % cabinets.count]
                let yaw = atan2(c.facingX, c.facingZ)
                let zOff = 0.36 * c.scaleZ
                let holder = SCNNode()
                holder.position = SCNVector3(c.worldX + c.facingX * zOff, 1.16 * c.scaleY, c.worldZ + c.facingZ * zOff)
                holder.eulerAngles = SCNVector3(0, yaw, 0)
                let g = SCNPlane(width: 0.3, height: 0.22)
                g.firstMaterial = noteMat
                let n = SCNNode(geometry: g)
                n.eulerAngles = SCNVector3(-0.17, 0, rng.range(-0.1, 0.1))
                n.position = SCNVector3(0, 0, 0.02)
                n.castsShadow = false
                holder.addChildNode(n)
                ctx.decalRoot.addChildNode(holder)
                for s in [CGFloat(-1), 1] {
                    let tape = SCNNode(geometry: SCNBox(width: 0.62, height: 0.035, length: 0.004, chamferRadius: 0))
                    tape.geometry?.firstMaterial = caution
                    tape.position = SCNVector3(0, 0, 0.032)
                    tape.eulerAngles = SCNVector3(-0.17, 0, s * 0.62)
                    tape.castsShadow = false
                    holder.addChildNode(tape)
                }
            }
        }
    }
}
