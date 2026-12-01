import AppKit
import AVFoundation
import SceneKit
import DaphtZingsCore

// MARK: - Dimensions (metres, cabinet local space: +Y up, +Z toward the player)

enum CabinetDim {
    static let innerWidth: CGFloat = 0.64
    static let halfWidth: CGFloat = 0.36
    static let backZ: CGFloat = -0.42
    static let frontZ: CGFloat = 0.46
    static let height: CGFloat = 1.88

    // Tilted CRT assembly.
    static let screenCenterY: CGFloat = 1.26
    static let screenCenterZ: CGFloat = 0.22
    static let screenTilt: CGFloat = 0.165
    static let screenW: CGFloat = 0.50
    static let screenH: CGFloat = 0.375

    // Angled control panel.
    static let panelCenterY: CGFloat = 0.975
    static let panelCenterZ: CGFloat = 0.36
    static let panelTilt: CGFloat = 0.4228

    // Marquee.
    static let marqueeY: CGFloat = 1.71
    static let marqueeFaceZ: CGFloat = 0.30

    /// Side silhouette as (z, y) pairs. Original profile with a cantilevered marquee box.
    static let profile: [(CGFloat, CGFloat)] = [
        (-0.42, 0.00), (0.28, 0.00), (0.28, 0.80), (0.46, 0.88), (0.46, 0.93), (0.26, 1.02),
        (0.18, 1.50), (0.30, 1.54), (0.30, 1.88), (-0.30, 1.88), (-0.42, 1.55)
    ]
}

// MARK: - Factory: shared geometry, materials and per-style prototypes

@MainActor
enum CabinetFactory {
    enum ControlKind: Hashable { case joystick, lightgun }

    struct StyleKey: Hashable {
        let category: GameCategory
        let controls: ControlKind
        let silhouette: Int     // 0 classic upright, 1 wide deluxe, 2 squat cabaret
    }

    struct CategoryMaterials {
        let side: SCNMaterial
        let edge: SCNMaterial
        let tmold: SCNMaterial
        let door: SCNMaterial
    }

    private static var prototypeCache: [StyleKey: SCNNode] = [:]
    private static var categoryCache: [GameCategory: CategoryMaterials] = [:]

    // MARK: Shared materials

    static func makeMaterial(_ color: NSColor, specular: CGFloat = 0.3, shininess: CGFloat = 0.3) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = color
        m.roughness.contents = max(0.12, 1 - shininess * 0.9)
        m.metalness.contents = specular > 0.8 ? 0.85 : 0.1
        return m
    }

    static func glowMaterial(_ color: NSColor, intensity: CGFloat = 1.6) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = color
        m.emission.contents = color
        m.emission.intensity = intensity
        return m
    }

    static let bodyDark = makeMaterial(NSColor(srgbRed: 0.055, green: 0.055, blue: 0.075, alpha: 1), specular: 0.25, shininess: 0.35)
    static let panelMat: SCNMaterial = {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = ArcadeArt.brushedMetal()
        m.metalness.contents = 0.85
        m.roughness.contents = 0.42
        m.diffuse.wrapS = .repeat
        m.diffuse.wrapT = .repeat
        return m
    }()
    static let chrome = makeMaterial(NSColor(white: 0.62, alpha: 1), specular: 0.95, shininess: 0.9)
    static let bezelMat: SCNMaterial = {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = NSColor(srgbRed: 0.02, green: 0.02, blue: 0.025, alpha: 1)
        m.metalness.contents = 0.15
        m.roughness.contents = 0.12      // glossy black
        return m
    }()
    static let gunMat = makeMaterial(NSColor(srgbRed: 0.16, green: 0.17, blue: 0.20, alpha: 1), specular: 0.6, shininess: 0.6)
    static let redGloss = makeMaterial(NSColor(srgbRed: 0.85, green: 0.05, blue: 0.08, alpha: 1), specular: 0.9, shininess: 0.9)
    static let marqueeBack = glowMaterial(NSColor(srgbRed: 1.0, green: 0.94, blue: 0.82, alpha: 1), intensity: 0.7)
    static let coinGlow = glowMaterial(NSColor(srgbRed: 1.0, green: 0.12, blue: 0.10, alpha: 1), intensity: 1.2)
    static let muzzleGlow = glowMaterial(NSColor(srgbRed: 1.0, green: 0.5, blue: 0.1, alpha: 1), intensity: 1.2)

    static let buttonMats: [SCNMaterial] = [
        NSColor(srgbRed: 1.0, green: 0.85, blue: 0.1, alpha: 1),
        NSColor(srgbRed: 0.15, green: 0.5, blue: 1.0, alpha: 1),
        NSColor(srgbRed: 1.0, green: 0.15, blue: 0.2, alpha: 1),
        NSColor(srgbRed: 0.2, green: 0.9, blue: 0.4, alpha: 1),
        NSColor(srgbRed: 0.95, green: 0.95, blue: 1.0, alpha: 1)
    ].map { CabinetFactory.glowMaterial($0, intensity: 0.9) }

    static let sideRoughness: CGImage? = ArcadeArt.roughnessMap(size: 128, base: 0.5, variation: 0.15, seed: 0x51DE)

    // Floor light pool and baked contact shadow decals (shared geometry, no real lights).
    static let contactShadowGeometry: SCNGeometry = {
        let g = SCNPlane(width: 1.15, height: 1.35)
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = ArcadeArt.contactShadow()
        m.blendMode = .alpha
        m.writesToDepthBuffer = false
        g.firstMaterial = m
        return g
    }()

    private static var poolCache: [GameCategory: SCNGeometry] = [:]
    static func poolGeometry(for category: GameCategory) -> SCNGeometry {
        if let g = poolCache[category] { return g }
        let g = SCNPlane(width: 1.9, height: 1.6)
        let m = SCNMaterial()
        m.lightingModel = .constant
        let tint = ArcadePalette.nsColor(for: category).arcadeMixed(with: NSColor(srgbRed: 0.7, green: 0.8, blue: 1, alpha: 1), 0.55)
        m.diffuse.contents = ArcadeArt.radialGlow(color: tint)
        m.diffuse.intensity = 0.32
        m.blendMode = .add
        m.writesToDepthBuffer = false
        g.firstMaterial = m
        poolCache[category] = g
        return g
    }

    static func materials(for category: GameCategory) -> CategoryMaterials {
        if let m = categoryCache[category] { return m }
        let accent = ArcadePalette.nsColor(for: category)
        let side = makeMaterial(accent.arcadeScaled(0.35), specular: 0.2, shininess: 0.25)
        side.diffuse.contents = ArcadeArt.sidePattern(accent: accent)
        side.roughness.contents = sideRoughness
        side.isDoubleSided = true
        let edge = makeMaterial(accent.arcadeScaled(0.22), specular: 0.2, shininess: 0.25)
        edge.isDoubleSided = true
        let m = CategoryMaterials(
            side: side,
            edge: edge,
            tmold: glowMaterial(accent, intensity: 1.7),
            door: makeMaterial(accent.arcadeScaled(0.14), specular: 0.35, shininess: 0.45)
        )
        categoryCache[category] = m
        return m
    }

    // MARK: Shared geometry

    /// Screen glass template (slightly curved CRT). Each cabinet copies it to own a unique material.
    static let screenTemplate: SCNGeometry = curvedPlane(width: CabinetDim.screenW, height: CabinetDim.screenH, bulge: 0.012)

    /// Scanline + vignette + glare overlay; geometry and material are shared by every cabinet.
    /// Shared scanline overlay material; the scene crawls its texture to give a CRT shimmer.
    static var overlayMaterial: SCNMaterial? { overlayGeometry.firstMaterial }

    static let overlayGeometry: SCNGeometry = {
        let g = curvedPlane(width: CabinetDim.screenW, height: CabinetDim.screenH, bulge: 0.012)
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = ArcadeArt.screenOverlay()
        m.isDoubleSided = false
        m.blendMode = .alpha
        m.writesToDepthBuffer = false
        m.diffuse.wrapT = .repeat
        g.firstMaterial = m
        return g
    }()

    static let brassBlank: SCNMaterial = {
        let m = makeMaterial(NSColor(srgbRed: 0.72, green: 0.54, blue: 0.22, alpha: 1), specular: 0.9, shininess: 0.8)
        return m
    }()

    static let platePlane: SCNGeometry = {
        let g = SCNPlane(width: 0.20, height: 0.045)
        g.firstMaterial = brassBlank
        return g
    }()

    static let outOfOrderGeometry: SCNGeometry = {
        let g = SCNPlane(width: 0.30, height: 0.122)
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = ArcadeArt.outOfOrderSign()
        m.isDoubleSided = false
        g.firstMaterial = m
        return g
    }()

    /// Builds a subdivided plane whose vertices are pushed forward into a gentle dome, reusing the
    /// plane's own texture-coordinate source so image orientation always matches `SCNPlane`.
    static func curvedPlane(width: CGFloat, height: CGFloat, bulge: CGFloat) -> SCNGeometry {
        let plane = SCNPlane(width: width, height: height)
        plane.widthSegmentCount = 14
        plane.heightSegmentCount = 10
        guard let vsrc = plane.sources(for: .vertex).first,
              let tsrc = plane.sources(for: .texcoord).first,
              vsrc.usesFloatComponents, vsrc.bytesPerComponent == 4, vsrc.componentsPerVector >= 3 else {
            return plane
        }
        let count = vsrc.vectorCount
        var verts: [SCNVector3] = []
        var norms: [SCNVector3] = []
        verts.reserveCapacity(count)
        norms.reserveCapacity(count)
        let data = vsrc.data
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            for i in 0..<count {
                let base = vsrc.dataOffset + i * vsrc.dataStride
                let x = CGFloat(raw.loadUnaligned(fromByteOffset: base, as: Float.self))
                let y = CGFloat(raw.loadUnaligned(fromByteOffset: base + 4, as: Float.self))
                let ex = x / (width / 2)
                let ey = y / (height / 2)
                let z = bulge * (1 - 0.5 * (ex * ex + ey * ey))
                verts.append(SCNVector3(x, y, z))
                let nx = bulge * ex * (2 / width)
                let ny = bulge * ey * (2 / height)
                let len = (nx * nx + ny * ny + 1).squareRoot()
                norms.append(SCNVector3(nx / len, ny / len, 1 / len))
            }
        }
        guard verts.count == count else { return plane }
        let geo = SCNGeometry(sources: [SCNGeometrySource(vertices: verts), SCNGeometrySource(normals: norms), tsrc],
                              elements: plane.elements)
        return geo
    }

    // MARK: Prototype body

    static func instanceBody(for game: Game, silhouette: Int) -> SCNNode {
        let key = StyleKey(category: game.category, controls: game.controls == "lightgun" ? .lightgun : .joystick,
                           silhouette: silhouette)
        if let proto = prototypeCache[key] { return proto.clone() }
        let proto = buildPrototype(key)
        prototypeCache[key] = proto
        return proto.clone()
    }

    private static func box(_ w: CGFloat, _ h: CGFloat, _ d: CGFloat, _ m: SCNMaterial,
                            at p: SCNVector3, rotX: CGFloat = 0) -> SCNNode {
        let g = SCNBox(width: w, height: h, length: d, chamferRadius: 0)
        g.firstMaterial = m
        let n = SCNNode(geometry: g)
        n.position = p
        if rotX != 0 { n.eulerAngles.x = rotX }
        return n
    }

    private static func buildPrototype(_ key: StyleKey) -> SCNNode {
        let mats = materials(for: key.category)
        let root = SCNNode()

        // Side panels: extruded profile shared by both sides.
        let path = NSBezierPath()
        for (i, pt) in CabinetDim.profile.enumerated() {
            let p = CGPoint(x: pt.0, y: pt.1)
            if i == 0 { path.move(to: p) } else { path.line(to: p) }
        }
        path.close()
        let shape = SCNShape(path: path, extrusionDepth: 0.04)
        shape.chamferRadius = 0
        shape.materials = [mats.side, mats.side, mats.edge, mats.edge]
        let bb = shape.boundingBox
        let centerZ = (bb.min.z + bb.max.z) / 2
        for sx: CGFloat in [-1, 1] {
            let n = SCNNode(geometry: shape)
            n.pivot = SCNMatrix4MakeTranslation(0, 0, centerZ)
            n.eulerAngles.y = -CGFloat.pi / 2          // shape +x -> cabinet +z
            n.position = SCNVector3(sx * 0.34, 0, 0)
            root.addChildNode(n)
        }

        // Back and top closure.
        root.addChildNode(box(0.64, 1.55, 0.02, bodyDark, at: SCNVector3(0, 0.775, -0.41)))
        root.addChildNode(box(0.64, 0.352, 0.02, bodyDark, at: SCNVector3(0, 1.715, -0.36), rotX: 0.349))
        root.addChildNode(box(0.64, 0.02, 0.60, bodyDark, at: SCNVector3(0, 1.87, 0)))

        // Lower front: door, coin slots, kick stripe.
        root.addChildNode(box(0.64, 0.80, 0.02, mats.door, at: SCNVector3(0, 0.40, 0.27)))
        root.addChildNode(box(0.20, 0.27, 0.012, chrome, at: SCNVector3(0, 0.47, 0.282)))
        root.addChildNode(box(0.022, 0.07, 0.006, coinGlow, at: SCNVector3(-0.045, 0.52, 0.29)))
        root.addChildNode(box(0.022, 0.07, 0.006, coinGlow, at: SCNVector3(0.045, 0.52, 0.29)))
        root.addChildNode(box(0.64, 0.04, 0.012, mats.tmold, at: SCNVector3(0, 0.07, 0.282)))
        // Apron beneath the control panel and its lip.
        root.addChildNode(box(0.64, 0.02, 0.197, bodyDark, at: SCNVector3(0, 0.84, 0.37), rotX: -0.418))
        root.addChildNode(box(0.64, 0.05, 0.02, panelMat, at: SCNVector3(0, 0.905, 0.46)))

        // T-molding glow.
        for sx: CGFloat in [-1, 1] {
            root.addChildNode(box(0.014, 0.80, 0.014, mats.tmold, at: SCNVector3(sx * 0.358, 0.40, 0.286)))
            root.addChildNode(box(0.014, 0.34, 0.014, mats.tmold, at: SCNVector3(sx * 0.358, CabinetDim.marqueeY, 0.304)))
        }
        root.addChildNode(box(0.64, 0.012, 0.014, mats.tmold, at: SCNVector3(0, 0.934, 0.47)))

        // Backlit marquee box.
        root.addChildNode(box(0.64, 0.34, 0.02, marqueeBack, at: SCNVector3(0, CabinetDim.marqueeY, 0.29)))
        root.addChildNode(box(0.64, 0.02, 0.05, mats.tmold, at: SCNVector3(0, 1.545, 0.285)))
        root.addChildNode(box(0.64, 0.02, 0.05, mats.tmold, at: SCNVector3(0, 1.875, 0.285)))

        // Tilted screen board and bezel frame.
        let screen = SCNNode()
        screen.position = SCNVector3(0, CabinetDim.screenCenterY, CabinetDim.screenCenterZ)
        screen.eulerAngles.x = -CabinetDim.screenTilt
        screen.addChildNode(box(0.64, 0.49, 0.02, bodyDark, at: SCNVector3(0, 0, 0)))
        screen.addChildNode(box(0.64, 0.0675, 0.03, bezelMat, at: SCNVector3(0, 0.2175, 0.014)))
        screen.addChildNode(box(0.64, 0.0675, 0.03, bezelMat, at: SCNVector3(0, -0.2175, 0.014)))
        screen.addChildNode(box(0.07, 0.40, 0.03, bezelMat, at: SCNVector3(0.285, 0, 0.014)))
        screen.addChildNode(box(0.07, 0.40, 0.03, bezelMat, at: SCNVector3(-0.285, 0, 0.014)))
        root.addChildNode(screen)

        // Control panel with controls.
        let panel = SCNNode()
        panel.position = SCNVector3(0, CabinetDim.panelCenterY, CabinetDim.panelCenterZ)
        panel.eulerAngles.x = CabinetDim.panelTilt
        panel.addChildNode(box(0.64, 0.025, 0.23, panelMat, at: SCNVector3(0, 0, 0)))
        let top: CGFloat = 0.0125
        switch key.controls {
        case .joystick:
            let plate = SCNCylinder(radius: 0.032, height: 0.006)
            plate.radialSegmentCount = 16
            plate.firstMaterial = chrome
            let pn = SCNNode(geometry: plate); pn.position = SCNVector3(-0.17, top + 0.003, -0.03)
            panel.addChildNode(pn)
            let shaft = SCNCylinder(radius: 0.005, height: 0.07)
            shaft.radialSegmentCount = 8
            shaft.firstMaterial = chrome
            let sn = SCNNode(geometry: shaft); sn.position = SCNVector3(-0.17, top + 0.04, -0.03)
            panel.addChildNode(sn)
            let ball = SCNSphere(radius: 0.021)
            ball.segmentCount = 14
            ball.firstMaterial = redGloss
            let bn = SCNNode(geometry: ball); bn.position = SCNVector3(-0.17, top + 0.085, -0.03)
            panel.addChildNode(bn)
            let spots: [(CGFloat, CGFloat)] = [(-0.03, -0.05), (0.03, -0.05), (0.09, -0.05),
                                               (-0.0, 0.012), (0.06, 0.012), (0.12, 0.012)]
            for (i, s) in spots.enumerated() {
                let cyl = SCNCylinder(radius: 0.016, height: 0.012)
                cyl.radialSegmentCount = 14
                cyl.firstMaterial = buttonMats[i % buttonMats.count]
                let n = SCNNode(geometry: cyl)
                n.position = SCNVector3(s.0, top + 0.006, s.1)
                panel.addChildNode(n)
            }
        case .lightgun:
            panel.addChildNode(box(0.13, 0.03, 0.15, bodyDark, at: SCNVector3(-0.1, top + 0.015, -0.02)))
            panel.addChildNode(box(0.036, 0.04, 0.15, gunMat, at: SCNVector3(-0.1, top + 0.05, -0.03)))
            let grip = box(0.032, 0.085, 0.04, gunMat, at: SCNVector3(-0.1, top + 0.04, 0.03), rotX: 0.35)
            panel.addChildNode(grip)
            panel.addChildNode(box(0.03, 0.032, 0.014, muzzleGlow, at: SCNVector3(-0.1, top + 0.05, -0.11)))
            let spots: [(CGFloat, CGFloat)] = [(0.08, -0.04), (0.15, -0.04), (0.22, -0.04)]
            for (i, s) in spots.enumerated() {
                let cyl = SCNCylinder(radius: 0.018, height: 0.012)
                cyl.radialSegmentCount = 14
                cyl.firstMaterial = buttonMats[(i + 2) % buttonMats.count]
                let n = SCNNode(geometry: cyl)
                n.position = SCNVector3(s.0, top + 0.006, s.1)
                panel.addChildNode(n)
            }
        }
        root.addChildNode(panel)

        switch key.silhouette {
        case 1:   // wide deluxe: glowing side rails and a lit kick plate
            for sx: CGFloat in [-1, 1] {
                root.addChildNode(box(0.02, 0.02, 0.5, mats.tmold, at: SCNVector3(sx * 0.37, 1.0, 0.0)))
            }
            root.addChildNode(box(0.66, 0.025, 0.03, mats.tmold, at: SCNVector3(0, 1.525, 0.2)))
        case 2:   // squat cabaret: heavy top cap
            root.addChildNode(box(0.74, 0.035, 0.70, bodyDark, at: SCNVector3(0, 1.9, -0.02)))
        default:
            break
        }

        let flat = root.flattenedClone()
        return flat
    }
}

// MARK: - Screen video

@MainActor
final class ScreenVideo {
    let player: AVQueuePlayer
    private let looper: AVPlayerLooper
    private var targetVolume: Float = 0

    init(url: URL) {
        let item = AVPlayerItem(url: url)
        let p = AVQueuePlayer()
        p.isMuted = true
        p.volume = 0
        p.preventsDisplaySleepDuringVideoPlayback = false
        let l = AVPlayerLooper(player: p, templateItem: item)
        player = p
        looper = l
        p.play()
    }

    var isShowingFrames: Bool {
        player.timeControlStatus == .playing && player.currentTime().seconds > 0.12
    }

    func setAudible(_ audible: Bool) {
        targetVolume = audible ? 0.85 : 0
        if audible { player.isMuted = false }
    }

    func tick(dt: CGFloat) {
        let v = player.volume
        let nv = v + (targetVolume - v) * Float(min(1, dt * 4))
        player.volume = nv
        if targetVolume == 0 && nv < 0.01 { player.isMuted = true }
    }

    func stop() {
        player.pause()
        looper.disableLooping()
        player.removeAllItems()
    }
}

// MARK: - Cabinet instance

@MainActor
final class CabinetNode {
    enum Detail: Int, Comparable {
        case far = 0, mid, near
        static func < (a: Detail, b: Detail) -> Bool { a.rawValue < b.rawValue }
    }

    let game: Game
    let index: Int
    let isOff: Bool
    let accent: NSColor
    let root = SCNNode()
    /// Per-game seeded proportions (applied as a non-uniform scale of the unit model).
    let scaleX: CGFloat
    let scaleY: CGFloat
    let scaleZ: CGFloat
    let silhouette: Int

    private(set) var detail: Detail = .far
    private(set) var assets: GameAssets?
    private(set) var assetsResolved = false

    // World placement.
    private(set) var worldX: CGFloat = 0
    private(set) var worldZ: CGFloat = 0
    private(set) var facingX: CGFloat = 0
    private(set) var facingZ: CGFloat = 1
    private(set) var collisionRect: CGRect = .zero
    var focusX: CGFloat { worldX + facingX * 0.2 * scaleZ }
    var focusZ: CGFloat { worldZ + facingZ * 0.2 * scaleZ }
    /// Distance from the cabinet origin to its front edge.
    var frontDepth: CGFloat { CabinetDim.frontZ * scaleZ }

    // Nodes and materials.
    private let marqueeMat = SCNMaterial()
    private let screenMat = SCNMaterial()
    private let screenNode: SCNNode
    private let plateNode: SCNNode
    private var decalNodes: [SCNNode] = []

    // State.
    private var marqueeLoaded = false
    private var nearLoaded = false
    private var marqueeToken = 0
    private var screenToken = 0
    private var decalToken = 0
    private var focused = false
    private var video: ScreenVideo?
    private var videoPending = false
    private var currentScreenContents: Any?

    private var baseEmission: CGFloat { isOff ? 0.04 : 0.9 }
    private var focusEmission: CGFloat { 1.6 }
    private(set) var needsTick = false

    var hasPreviewVideo: Bool { !isOff && assets?.previewVideo != nil }
    var isPlayingVideo: Bool { video != nil }

    init(game: Game, index: Int) {
        self.game = game
        self.index = index
        self.isOff = game.category == .historyOnly
        self.accent = ArcadePalette.nsColor(for: game.category)

        // Seeded by game id (FNV-1a), so every launch gives the same cabinet.
        var h: UInt64 = 0xcbf29ce484222325
        for b in game.id.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        var rng = ArcadeRNG(seed: h)
        let sil = Int(rng.unit() * 3) % 3
        let w: CGFloat, ht: CGFloat, d: CGFloat
        switch sil {
        case 1:  w = rng.range(0.82, 0.90); ht = rng.range(1.85, 2.10); d = rng.range(0.88, 0.95)
        case 2:  w = rng.range(0.62, 0.70); ht = rng.range(1.65, 1.75); d = rng.range(0.70, 0.80)
        default: w = rng.range(0.66, 0.76); ht = rng.range(1.80, 2.10); d = rng.range(0.80, 0.90)
        }
        self.silhouette = sil
        self.scaleX = w / 0.72
        self.scaleY = ht / 1.88
        self.scaleZ = d / 0.88

        root.name = game.id
        root.scale = SCNVector3(w / 0.72, ht / 1.88, d / 0.88)
        root.addChildNode(CabinetFactory.instanceBody(for: game, silhouette: sil))

        // Baked contact shadow and floor light pool (shared geometry; the pool only for lit cabinets).
        let contact = SCNNode(geometry: CabinetFactory.contactShadowGeometry)
        contact.eulerAngles.x = -CGFloat.pi / 2
        contact.position = SCNVector3(0, 0.012, 0.02)
        contact.castsShadow = false
        root.addChildNode(contact)
        if game.category != .historyOnly {
            let pool = SCNNode(geometry: CabinetFactory.poolGeometry(for: game.category))
            pool.eulerAngles.x = -CGFloat.pi / 2
            pool.position = SCNVector3(0, 0.018, 1.0)
            pool.castsShadow = false
            root.addChildNode(pool)
        }

        // Marquee (unique material).
        marqueeMat.lightingModel = .constant
        marqueeMat.diffuse.contents = accent.arcadeScaled(isOff ? 0.2 : 0.45)
        marqueeMat.emission.contents = accent.arcadeScaled(isOff ? 0.2 : 0.45)
        marqueeMat.diffuse.intensity = isOff ? 0.2 : 0.9
        marqueeMat.emission.intensity = isOff ? 0.04 : 0.9
        let mqGeo = SCNPlane(width: 0.62, height: 0.25)
        mqGeo.firstMaterial = marqueeMat
        let mq = SCNNode(geometry: mqGeo)
        mq.position = SCNVector3(0, CabinetDim.marqueeY, CabinetDim.marqueeFaceZ + 0.0015)
        mq.castsShadow = false
        root.addChildNode(mq)

        // Screen assembly (tilted).
        let holder = SCNNode()
        holder.position = SCNVector3(0, CabinetDim.screenCenterY, CabinetDim.screenCenterZ)
        holder.eulerAngles.x = -CabinetDim.screenTilt
        screenMat.lightingModel = .constant
        screenMat.diffuse.contents = NSColor(srgbRed: 0.02, green: 0.025, blue: 0.03, alpha: 1)
        let screenGeo = (CabinetFactory.screenTemplate.copy() as? SCNGeometry) ?? CabinetFactory.screenTemplate
        screenGeo.firstMaterial = screenMat
        let sn = SCNNode(geometry: screenGeo)
        sn.position = SCNVector3(0, 0, 0.014)
        sn.castsShadow = false
        screenNode = sn
        holder.addChildNode(sn)
        let glass = SCNNode(geometry: CabinetFactory.overlayGeometry)
        glass.position = SCNVector3(0, 0, 0.0175)
        glass.renderingOrder = 10
        glass.castsShadow = false
        holder.addChildNode(glass)
        if isOff {
            let sign = SCNNode(geometry: CabinetFactory.outOfOrderGeometry)
            sign.position = SCNVector3(0, 0, 0.032)
            sign.eulerAngles.z = 0.09
            sign.castsShadow = false
            holder.addChildNode(sign)
        }
        root.addChildNode(holder)

        // Title plate holder (same transform as the control panel).
        let plateHolder = SCNNode()
        plateHolder.position = SCNVector3(0, CabinetDim.panelCenterY, CabinetDim.panelCenterZ)
        plateHolder.eulerAngles.x = CabinetDim.panelTilt
        let pn = SCNNode(geometry: CabinetFactory.platePlane)
        pn.position = SCNVector3(0, 0.0135, 0.075)
        pn.eulerAngles.x = -CGFloat.pi / 2
        pn.castsShadow = false
        plateNode = pn
        plateHolder.addChildNode(pn)
        root.addChildNode(plateHolder)

        configure(marqueeMat.diffuse)
        configure(marqueeMat.emission)
        configure(screenMat.diffuse)
    }

    private func configure(_ p: SCNMaterialProperty) {
        p.mipFilter = .linear
        p.minificationFilter = .linear
        p.magnificationFilter = .linear
        p.maxAnisotropy = 8
        p.wrapS = .clamp
        p.wrapT = .clamp
    }

    // MARK: Placement

    func place(x: CGFloat, z: CGFloat, yaw: CGFloat) {
        worldX = x
        worldZ = z
        facingX = sin(yaw)
        facingZ = cos(yaw)
        root.position = SCNVector3(x, 0, z)
        root.eulerAngles.y = yaw
        // Rotated AABB of the local footprint.
        let corners: [(CGFloat, CGFloat)] = [
            (-CabinetDim.halfWidth * scaleX, CabinetDim.backZ * scaleZ), (CabinetDim.halfWidth * scaleX, CabinetDim.backZ * scaleZ),
            (-CabinetDim.halfWidth * scaleX, CabinetDim.frontZ * scaleZ), (CabinetDim.halfWidth * scaleX, CabinetDim.frontZ * scaleZ)
        ]
        var minX = CGFloat.greatestFiniteMagnitude, maxX = -CGFloat.greatestFiniteMagnitude
        var minZ = CGFloat.greatestFiniteMagnitude, maxZ = -CGFloat.greatestFiniteMagnitude
        for c in corners {
            let wx = x + c.0 * cos(yaw) + c.1 * sin(yaw)
            let wz = z - c.0 * sin(yaw) + c.1 * cos(yaw)
            minX = min(minX, wx); maxX = max(maxX, wx)
            minZ = min(minZ, wz); maxZ = max(maxZ, wz)
        }
        collisionRect = CGRect(x: minX, y: minZ, width: maxX - minX, height: maxZ - minZ)
    }

    // MARK: Level of detail

    func resetAssets() {
        apply(detail: .far, assets: nil)
        assets = nil
        assetsResolved = false
    }

    /// Moves the cabinet to the requested detail level, loading or releasing textures as needed.
    func apply(detail target: Detail, assets newAssets: GameAssets?) {
        if !assetsResolved, target > .far {
            assets = newAssets
            assetsResolved = true
        }
        if target >= .mid, !marqueeLoaded { loadMarquee() }
        if target >= .near, !nearLoaded { loadNear() }
        if target < .near, nearLoaded { unloadNear() }
        if target < .mid, marqueeLoaded { unloadMarquee() }
        detail = target
    }

    private func setMarquee(_ contents: Any) {
        marqueeMat.diffuse.contents = contents
        marqueeMat.emission.contents = contents
    }

    private func loadMarquee() {
        marqueeLoaded = true
        marqueeToken += 1
        let token = marqueeToken
        if let url = assets?.marquee ?? assets?.logo {
            let title = game.title, category = game.category
            Task { [weak self] in
                let img = await ArcadeImageLoader.thumbnail(url: url, maxPixel: 1024)
                guard let self, token == self.marqueeToken, self.marqueeLoaded else { return }
                if let img {
                    self.setMarquee(img.image)
                } else {
                    self.setMarquee(PlaceholderArt.render(title: title, category: category, size: CGSize(width: 1024, height: 256)))
                }
            }
        } else {
            setMarquee(PlaceholderArt.render(title: game.title, category: game.category, size: CGSize(width: 1024, height: 256)))
        }
    }

    private func unloadMarquee() {
        marqueeLoaded = false
        marqueeToken += 1
        let c = accent.arcadeScaled(isOff ? 0.2 : 0.45)
        setMarquee(c)
    }

    private func setScreen(_ contents: Any) {
        currentScreenContents = contents
        if video == nil || videoPending {
            screenMat.diffuse.contents = contents
        }
    }

    private func loadNear() {
        nearLoaded = true

        // Screen image (not for switched-off cabinets).
        if !isOff {
            screenToken += 1
            let token = screenToken
            if let url = assets?.snap ?? assets?.title {
                let title = game.title, category = game.category
                Task { [weak self] in
                    let img = await ArcadeImageLoader.thumbnail(url: url, maxPixel: 1024)
                    guard let self, token == self.screenToken, self.nearLoaded else { return }
                    if let img {
                        self.setScreen(img.image)
                    } else {
                        self.setScreen(PlaceholderArt.render(title: title, category: category, size: CGSize(width: 1024, height: 768)))
                    }
                }
            } else {
                setScreen(PlaceholderArt.render(title: game.title, category: game.category, size: CGSize(width: 1024, height: 768)))
            }
        }

        // Brass title plate.
        if let geo = CabinetFactory.platePlane.copy() as? SCNGeometry {
            let m = SCNMaterial()
            m.lightingModel = .physicallyBased
            m.diffuse.contents = ArcadeArt.brassPlate(title: game.title)
            m.roughness.contents = 0.35
            m.metalness.contents = 0.8
            configure(m.diffuse)
            geo.firstMaterial = m
            plateNode.geometry = geo
        }

        // Side decals from fan art / box art.
        if let url = assets?.fanart ?? assets?.boxart {
            decalToken += 1
            let token = decalToken
            Task { [weak self] in
                guard let img = await ArcadeImageLoader.thumbnail(url: url, maxPixel: 512) else { return }
                guard let self, token == self.decalToken, self.nearLoaded else { return }
                self.addDecals(image: img.image)
            }
        }
    }

    private func addDecals(image: CGImage) {
        removeDecals()
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = image
        m.diffuse.intensity = isOff ? 0.25 : 1
        configure(m.diffuse)
        for sx: CGFloat in [-1, 1] {
            let g = SCNPlane(width: 0.36, height: 0.50)
            g.firstMaterial = m
            let n = SCNNode(geometry: g)
            n.position = SCNVector3(sx * 0.3625, 0.46, -0.07)
            n.eulerAngles.y = sx > 0 ? CGFloat.pi / 2 : -CGFloat.pi / 2
            n.castsShadow = false
            root.addChildNode(n)
            decalNodes.append(n)
        }
    }

    private func removeDecals() {
        for n in decalNodes { n.removeFromParentNode() }
        decalNodes.removeAll()
    }

    private func unloadNear() {
        nearLoaded = false
        screenToken += 1
        decalToken += 1
        stopVideo()
        removeDecals()
        plateNode.geometry = CabinetFactory.platePlane
        currentScreenContents = nil
        screenMat.diffuse.contents = NSColor(srgbRed: 0.02, green: 0.025, blue: 0.03, alpha: 1)
    }

    // MARK: Video and focus

    func setVideo(active: Bool) {
        if active {
            guard video == nil, nearLoaded, !isOff, let url = assets?.previewVideo else { return }
            video = ScreenVideo(url: url)
            videoPending = true
            video?.setAudible(focused)
            needsTick = true
        } else {
            stopVideo()
        }
    }

    private func stopVideo() {
        guard let v = video else { return }
        v.stop()
        video = nil
        videoPending = false
        if let c = currentScreenContents {
            screenMat.diffuse.contents = c
        } else {
            screenMat.diffuse.contents = NSColor(srgbRed: 0.02, green: 0.025, blue: 0.03, alpha: 1)
        }
        updateNeedsTick()
    }

    func setFocused(_ f: Bool) {
        focused = f
        video?.setAudible(f)
        needsTick = true
    }

    private func updateNeedsTick() {
        let target = focused ? focusEmission : baseEmission
        needsTick = video != nil || abs(marqueeMat.emission.intensity - target) > 0.01
    }

    func tick(dt: CGFloat) {
        let target = focused ? focusEmission : baseEmission
        let cur = marqueeMat.emission.intensity
        let next = cur + (target - cur) * min(1, dt * 8)
        marqueeMat.emission.intensity = abs(next - target) < 0.01 ? target : next

        if let v = video {
            if videoPending && v.isShowingFrames {
                screenMat.diffuse.contents = v.player
                videoPending = false
            }
            v.tick(dt: dt)
        }
        updateNeedsTick()
    }

    func teardown() {
        marqueeToken += 1
        screenToken += 1
        decalToken += 1
        stopVideo()
    }
}
