import AppKit
import AVFoundation
import QuartzCore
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

    /// Side silhouette as (z, y) pairs, counter-clockwise: recessed toe-kick, door, angled control panel
    /// overhang, monitor recess and a cantilevered marquee header.
    static let profile: [(CGFloat, CGFloat)] = [
        (-0.42, 0.00), (0.22, 0.00), (0.22, 0.10), (0.28, 0.10), (0.28, 0.80), (0.46, 0.88), (0.46, 0.93),
        (0.26, 1.02), (0.18, 1.50), (0.30, 1.54), (0.30, 1.88), (-0.30, 1.88), (-0.42, 1.55)
    ]
}

// MARK: - Factory: shared geometry and materials

@MainActor
enum CabinetFactory {
    struct CategoryMaterials {
        let side: SCNMaterial
        let paint: SCNMaterial
        let edge: SCNMaterial
        let tmold: SCNMaterial
        let door: SCNMaterial
    }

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

    /// Mip-mapped, anisotropic sampling for any texture slot.
    static func configureTexture(_ p: SCNMaterialProperty) {
        p.mipFilter = .linear
        p.minificationFilter = .linear
        p.magnificationFilter = .linear
        p.maxAnisotropy = 8
        p.wrapS = .clamp
        p.wrapT = .clamp
    }

    /// Plastic T-moulding: coloured, glossy, with only a faint self-glow (no flat neon slab).
    private static var tmoldMats: [Int: SCNMaterial] = [:]
    static func tmoldMaterial(_ color: NSColor) -> SCNMaterial {
        let key = CabinetRGB(color).key
        if let m = tmoldMats[key] { return m }
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = color.arcadeScaled(0.85)
        m.emission.contents = color
        m.emission.intensity = 0.6
        m.roughness.contents = 0.28
        m.metalness.contents = 0.0
        tmoldMats[key] = m
        return m
    }

    /// Printed or painted cabinet side: PBR with varnish roughness and an orange-peel normal map.
    static func sideMaterial(diffuse: Any?) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = diffuse
        m.roughness.contents = sideRoughness
        m.metalness.contents = 0.0
        m.normal.contents = CabinetTextures.paintNormal
        m.normal.intensity = 0.8
        m.isDoubleSided = true
        configureTexture(m.diffuse)
        configureTexture(m.roughness)
        configureTexture(m.normal)
        return m
    }

    private static var paintedMats: [Int: SCNMaterial] = [:]
    static func paintedMaterial(primary: CabinetRGB, secondary: CabinetRGB) -> SCNMaterial {
        let key = primary.key << 12 | secondary.key
        if let m = paintedMats[key] { return m }
        let m = sideMaterial(diffuse: CabinetTextures.paintedSide(primary: primary, secondary: secondary))
        paintedMats[key] = m
        return m
    }

    private static var kickMats: [Int: SCNMaterial] = [:]
    static func kickMaterial(_ color: NSColor) -> SCNMaterial {
        let key = CabinetRGB(color).key
        if let m = kickMats[key] { return m }
        let m = makeMaterial(color.arcadeScaled(0.30), specular: 0.35, shininess: 0.45)
        m.normal.contents = CabinetTextures.bodyNormal
        m.normal.intensity = 0.4
        kickMats[key] = m
        return m
    }

    /// Per-cabinet kick plate with the logo and scuffs baked in.
    static func texturedKick(_ image: CGImage) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = image
        m.roughness.contents = 0.5
        m.metalness.contents = 0.2
        m.normal.contents = CabinetTextures.bodyNormal
        m.normal.intensity = 0.5
        configureTexture(m.diffuse)
        return m
    }

    static let bodyDark: SCNMaterial = {
        let m = makeMaterial(NSColor(srgbRed: 0.055, green: 0.055, blue: 0.075, alpha: 1), specular: 0.25, shininess: 0.35)
        m.roughness.contents = CabinetTextures.bodyRoughness
        m.normal.contents = CabinetTextures.bodyNormal
        m.normal.intensity = 0.45
        return m
    }()
    static let panelMat: SCNMaterial = {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = ArcadeArt.brushedMetal()
        m.metalness.contents = 0.55
        m.roughness.contents = 0.5
        m.normal.contents = CabinetTextures.brushedNormal
        m.normal.intensity = 0.5
        m.diffuse.wrapS = .repeat
        m.diffuse.wrapT = .repeat
        return m
    }()
    static let chrome: SCNMaterial = {
        let m = makeMaterial(NSColor(white: 0.62, alpha: 1), specular: 0.95, shininess: 0.9)
        m.metalness.contents = 0.6
        m.roughness.contents = CabinetTextures.metalRoughness
        m.normal.contents = CabinetTextures.brushedNormal
        m.normal.intensity = 0.5
        return m
    }()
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
    static let marqueeBack = glowMaterial(NSColor(srgbRed: 1.0, green: 0.94, blue: 0.82, alpha: 1), intensity: 0.8)
    static let coinGlow = glowMaterial(NSColor(srgbRed: 1.0, green: 0.12, blue: 0.10, alpha: 1), intensity: 1.4)
    static let muzzleGlow = glowMaterial(NSColor(srgbRed: 1.0, green: 0.5, blue: 0.1, alpha: 1), intensity: 1.2)

    static let buttonMats: [SCNMaterial] = [
        NSColor(srgbRed: 1.0, green: 0.85, blue: 0.1, alpha: 1),
        NSColor(srgbRed: 0.15, green: 0.5, blue: 1.0, alpha: 1),
        NSColor(srgbRed: 1.0, green: 0.15, blue: 0.2, alpha: 1),
        NSColor(srgbRed: 0.2, green: 0.9, blue: 0.4, alpha: 1),
        NSColor(srgbRed: 0.95, green: 0.95, blue: 1.0, alpha: 1)
    ].map { CabinetFactory.glowMaterial($0, intensity: 0.9) }

    static let sideRoughness: CGImage? = ArcadeArt.roughnessMap(size: 128, base: 0.5, variation: 0.15, seed: 0x51DE)

    // MARK: Texture orientation

    /// True when texture coordinate v = 0 is the top row of an image on this SceneKit version.
    /// Measured from SCNPlane, which always shows images upright.
    static let flipV: Bool = {
        let plane = SCNPlane(width: 1, height: 1)
        guard let vs = plane.sources(for: .vertex).first, let ts = plane.sources(for: .texcoord).first,
              let pos = CabinetFactory.readFloats(vs, comps: 3), let uvs = CabinetFactory.readFloats(ts, comps: 2),
              vs.vectorCount == ts.vectorCount else { return false }
        var topY = -Float.greatestFiniteMagnitude
        var topV: Float = 1
        for i in 0..<vs.vectorCount where pos[i * 3 + 1] > topY {
            topY = pos[i * 3 + 1]
            topV = uvs[i * 2 + 1]
        }
        return topV < 0.5
    }()

    private static func readFloats(_ src: SCNGeometrySource, comps: Int) -> [Float]? {
        guard src.usesFloatComponents, src.bytesPerComponent == 4, src.componentsPerVector >= comps else { return nil }
        let n = src.vectorCount
        guard n > 0 else { return nil }
        let data = src.data
        let offset = src.dataOffset, stride = src.dataStride
        guard data.count >= offset + (n - 1) * stride + comps * 4 else { return nil }
        var out = [Float](repeating: 0, count: n * comps)
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            for i in 0..<n {
                for c in 0..<comps {
                    out[i * comps + c] = raw.loadUnaligned(fromByteOffset: offset + i * stride + c * 4, as: Float.self)
                }
            }
        }
        return out
    }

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
        let side = sideMaterial(diffuse: ArcadeArt.sidePattern(accent: accent))
        let edge = makeMaterial(accent.arcadeScaled(0.22), specular: 0.2, shininess: 0.25)
        edge.isDoubleSided = true
        let m = CategoryMaterials(
            side: side,
            paint: side,
            edge: edge,
            tmold: tmoldMaterial(accent),
            door: kickMaterial(accent)
        )
        categoryCache[category] = m
        return m
    }

    // MARK: Level-of-detail helpers

    /// A 1 mm plane used as the far level of detail for small decorative geometry.
    static let hideGeometry: SCNGeometry = {
        let g = SCNPlane(width: 0.001, height: 0.001)
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = NSColor.black
        g.firstMaterial = m
        return g
    }()

    static func hideLOD(_ g: SCNGeometry?, distance: CGFloat = 12) {
        guard let g else { return }
        g.levelsOfDetail = [SCNLevelOfDetail(geometry: hideGeometry, worldSpaceDistance: distance)]
    }

    static func applyHideLOD(to node: SCNNode) {
        hideLOD(node.geometry)
        for c in node.childNodes { applyHideLOD(to: c) }
    }

    // MARK: Shared geometry

    /// Screen glass template (slightly curved CRT). Each cabinet copies it to own a unique material.
    static let screenTemplate: SCNGeometry = curvedPlane(width: CabinetDim.screenW, height: CabinetDim.screenH, bulge: 0.012)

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
        hideLOD(g)
        return g
    }()

    private static var sizedCache: [String: SCNGeometry] = [:]

    private static func sizeKey(_ prefix: String, _ w: CGFloat, _ h: CGFloat) -> String {
        "\(prefix)-\(Int((w * 1000).rounded()))x\(Int((h * 1000).rounded()))"
    }

    /// Scanline overlay in any screen size, sharing the one crawling material.
    static func overlay(width: CGFloat, height: CGFloat) -> SCNGeometry {
        if abs(width - CabinetDim.screenW) < 0.0005, abs(height - CabinetDim.screenH) < 0.0005 { return overlayGeometry }
        let key = sizeKey("overlay", width, height)
        if let g = sizedCache[key] { return g }
        let g = curvedPlane(width: width, height: height, bulge: 0.012)
        g.firstMaterial = overlayGeometry.firstMaterial
        hideLOD(g)
        sizedCache[key] = g
        return g
    }

    /// Glass over the screen and marquee: additive fresnel reflection, high specular, no darkening.
    static let glassMaterial: SCNMaterial = {
        let m = SCNMaterial()
        m.lightingModel = .blinn
        m.diffuse.contents = NSColor(white: 0, alpha: 1)
        m.specular.contents = NSColor(white: 1, alpha: 1)
        m.shininess = 140
        m.reflective.contents = CabinetTextures.glassReflection
        m.fresnelExponent = 2.5
        m.blendMode = .add
        m.writesToDepthBuffer = false
        m.isDoubleSided = false
        return m
    }()

    static func glass(width: CGFloat, height: CGFloat) -> SCNGeometry {
        let key = sizeKey("glass", width, height)
        if let g = sizedCache[key] { return g }
        let g = curvedPlane(width: width + 0.004, height: height + 0.004, bulge: 0.012)
        g.firstMaterial = glassMaterial
        hideLOD(g)
        sizedCache[key] = g
        return g
    }

    /// Shared flat decal plane with a shared material, cached per key.
    static func sharedPlane(key: String, width: CGFloat, height: CGFloat, material: SCNMaterial) -> SCNGeometry {
        let k = sizeKey(key, width, height)
        if let g = sizedCache[k] { return g }
        let g = SCNPlane(width: width, height: height)
        g.firstMaterial = material
        hideLOD(g)
        sizedCache[k] = g
        return g
    }

    /// Alpha decal. `lit` decals (scuffs, stickers, cracks) take part in the lighting; shadows and glows stay constant.
    private static func decalMaterial(_ image: CGImage?, blend: SCNBlendMode = .alpha, intensity: CGFloat = 1,
                                      lit: Bool = false) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = lit ? .lambert : .constant
        m.diffuse.contents = image
        m.diffuse.intensity = intensity
        m.diffuse.mipFilter = .linear
        m.diffuse.minificationFilter = .linear
        m.diffuse.magnificationFilter = .linear
        m.blendMode = blend
        m.isDoubleSided = false
        m.writesToDepthBuffer = false
        return m
    }

    static let innerShadowMaterial: SCNMaterial = decalMaterial(CabinetTextures.innerShadow)

    private static var stickerMats: [Int: SCNMaterial] = [:]
    private static var noticeMats: [Int: SCNMaterial] = [:]

    static func stickerMaterial(variant: Int) -> SCNMaterial {
        if let m = stickerMats[variant] { return m }
        let m = decalMaterial(CabinetTextures.sticker(variant), lit: true)
        m.writesToDepthBuffer = true
        stickerMats[variant] = m
        return m
    }

    static func noticeMaterial(variant: Int) -> SCNMaterial {
        if let m = noticeMats[variant] { return m }
        let m = decalMaterial(CabinetTextures.notice(variant), lit: true)
        m.writesToDepthBuffer = true
        noticeMats[variant] = m
        return m
    }

    private static var sideWearMats: [Int: SCNMaterial] = [:]
    private static var panelWearMats: [Int: SCNMaterial] = [:]
    private static var grimeMats: [Int: SCNMaterial] = [:]
    private static var crackMats: [Int: SCNMaterial] = [:]
    private static var glowMats: [Int: SCNMaterial] = [:]

    static func sideWearMaterial(_ variant: Int) -> SCNMaterial {
        if let m = sideWearMats[variant] { return m }
        let m = decalMaterial(CabinetTextures.sideWear(variant), intensity: 0.9, lit: true)
        sideWearMats[variant] = m
        return m
    }

    static func panelWearMaterial(_ variant: Int) -> SCNMaterial {
        if let m = panelWearMats[variant] { return m }
        let m = decalMaterial(CabinetTextures.panelWear(variant), lit: true)
        panelWearMats[variant] = m
        return m
    }

    static func grimeMaterial(_ variant: Int) -> SCNMaterial {
        if let m = grimeMats[variant] { return m }
        let m = decalMaterial(CabinetTextures.grime(variant))
        grimeMats[variant] = m
        return m
    }

    static func crackMaterial(_ variant: Int) -> SCNMaterial {
        if let m = crackMats[variant] { return m }
        let m = decalMaterial(CabinetTextures.crack(variant), lit: true)
        crackMats[variant] = m
        return m
    }

    /// Additive screen-glow decal for the control panel, cached per quantised colour.
    static func panelGlowMaterial(_ color: NSColor) -> SCNMaterial {
        let key = CabinetRGB(color).key
        if let m = glowMats[key] { return m }
        let m = decalMaterial(ArcadeArt.radialGlow(color: color), blend: .add, intensity: 0.55)
        glowMats[key] = m
        return m
    }

    static let missingButtonGeometry: SCNGeometry = {
        let g = SCNCylinder(radius: 0.019, height: 0.016)
        g.radialSegmentCount = 12
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = NSColor(white: 0.015, alpha: 1)
        g.firstMaterial = m
        hideLOD(g)
        return g
    }()

    static let brassBlank: SCNMaterial = {
        let m = makeMaterial(NSColor(srgbRed: 0.72, green: 0.54, blue: 0.22, alpha: 1), specular: 0.9, shininess: 0.8)
        return m
    }()

    static let platePlane: SCNGeometry = {
        let g = SCNPlane(width: 0.20, height: 0.045)
        g.firstMaterial = brassBlank
        hideLOD(g)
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
        // SCNPlane's vertex source can hold template-size positions, so fit them to the requested size.
        var minX = CGFloat.greatestFiniteMagnitude, maxX = -CGFloat.greatestFiniteMagnitude
        var minY = CGFloat.greatestFiniteMagnitude, maxY = -CGFloat.greatestFiniteMagnitude
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            for i in 0..<count {
                let base = vsrc.dataOffset + i * vsrc.dataStride
                let x = CGFloat(raw.loadUnaligned(fromByteOffset: base, as: Float.self))
                let y = CGFloat(raw.loadUnaligned(fromByteOffset: base + 4, as: Float.self))
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        let sx = maxX - minX > 1e-6 ? width / (maxX - minX) : 1
        let sy = maxY - minY > 1e-6 ? height / (maxY - minY) : 1
        let cx = (minX + maxX) / 2, cy = (minY + maxY) / 2
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            for i in 0..<count {
                let base = vsrc.dataOffset + i * vsrc.dataStride
                let x = (CGFloat(raw.loadUnaligned(fromByteOffset: base, as: Float.self)) - cx) * sx
                let y = (CGFloat(raw.loadUnaligned(fromByteOffset: base + 4, as: Float.self)) - cy) * sy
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

    // MARK: Compatibility

    /// Plain prototype body node (kept for source compatibility; cabinets now copy the merged geometry directly).
    static func instanceBody(for game: Game, silhouette: Int) -> SCNNode {
        let proto = CabinetPrototype.shared(CabinetStyle.style(for: game))
        let node = SCNNode(geometry: proto.body)
        return node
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

    /// Per-cabinet weathering and variation, seeded from the game id so every launch matches.
    private struct Weathering {
        var wearVariant: Int
        var burnIn: Bool
        var marqueeFade: CGFloat
        var crackCorner: Int?
        var missingButton: Bool
        var flicker: Bool
        var marqueeBoost: CGFloat
        var flickerSeed: Double
        var stickerSet: Int
        var noticeOn: Bool
        var noticeSet: Int
        var noticeTilt: CGFloat
        var sideFade: CGFloat
        var kickWear: CGFloat
        var wearLevel: CGFloat

        init(rng: inout ArcadeRNG, isOff: Bool) {
            wearVariant = Int(rng.unit() * 4) % 4
            let burn = rng.unit()
            burnIn = !isOff && burn < 0.35
            let fadeRoll = rng.unit()
            let fadeAmount = rng.range(0.18, 0.50)
            marqueeFade = fadeRoll < 0.30 ? fadeAmount : 0
            let crackRoll = rng.unit()
            let corner = Int(rng.unit() * 4) % 4
            crackCorner = crackRoll < 0.12 ? corner : nil
            missingButton = rng.unit() < 0.05
            let flickerRoll = rng.unit()
            flicker = !isOff && flickerRoll < 0.12
            marqueeBoost = rng.range(0.82, 1.2)
            flickerSeed = Double(rng.unit())
            // Later additions: drawn after the original rolls so existing variation stays the same.
            stickerSet = Int(rng.unit() * 5) % 5
            noticeOn = rng.unit() < 0.55
            noticeSet = Int(rng.unit() * 4) % 4
            noticeTilt = rng.range(-0.09, 0.09)
            let sideFadeRoll = rng.unit()
            let sideFadeAmount = rng.range(0.12, 0.5)
            sideFade = sideFadeRoll < 0.35 ? sideFadeAmount : 0.04
            kickWear = rng.range(0.3, 1.0)
            wearLevel = rng.range(0.55, 1.0)
        }
    }

    let game: Game
    let index: Int
    let isOff: Bool
    let accent: NSColor
    let root = SCNNode()
    /// Footprint factors used by the layout: `scaleX` is the machine width relative to `CabinetDim.halfWidth * 2`,
    /// `scaleY` / `scaleZ` scale height and depth of the model (the node scale in y and z).
    let scaleX: CGFloat
    let scaleY: CGFloat
    let scaleZ: CGFloat
    /// Seeded 0...2 variant (cosmetic: wear and trim choices).
    let silhouette: Int
    let style: CabinetStyle
    /// Real-world data for this machine (nil when data/cabinets.json is missing).
    let plan: CabinetPlan
    var spec: ResolvedCabinetSpec? { plan.spec }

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
    var frontDepth: CGFloat { anchors.frontZ * scaleZ }

    // Style, geometry and materials.
    private let seed: UInt64
    private let anchors: CabinetAnchors
    private let proto: CabinetPrototype
    private let weather: Weathering
    private let bodyGeo: SCNGeometry
    private let lod12Geo: SCNGeometry
    private let lod25Geo: SCNGeometry
    private var slotMaterials: [SCNMaterial] = []
    private let marqueeMat = SCNMaterial()
    private let screenMat = SCNMaterial()
    private var sideL: SCNMaterial
    private var sideR: SCNMaterial
    private var paintMat: SCNMaterial
    private var kickMat: SCNMaterial
    private var tmoldMat: SCNMaterial

    // Nodes.
    private let bodyNode = SCNNode()
    private let screenHolder = SCNNode()
    private let panelHolder = SCNNode()
    private var plateNode: SCNNode?
    private var nearNodes: [SCNNode] = []
    private var bezelNode: SCNNode?
    private var burnNode: SCNNode?

    // State.
    private var marqueeLoaded = false
    private var nearLoaded = false
    private var marqueeToken = 0
    private var screenToken = 0
    private var logoToken = 0
    private var bezelToken = 0
    private var paletteToken = 0
    private var panelArtToken = 0
    private var sideArtToken = 0
    private var sideArtRequested = 0      // 0 none, 1 low resolution, 2 high resolution
    private var kickToken = 0
    private var kickRequested = false
    private var focused = false
    private var video: ScreenVideo?
    private var videoPending = false
    private var currentScreenContents: Any?
    private var palette: CabinetColors?

    private var marqueeDiffuse: CGFloat { isOff ? 0.12 : 0.72 * weather.marqueeBoost }
    private var baseEmission: CGFloat { isOff ? 0.02 : 0.42 * weather.marqueeBoost }
    private var focusEmission: CGFloat { 1.0 * weather.marqueeBoost }
    private(set) var needsTick = false

    var hasPreviewVideo: Bool { !isOff && assets?.previewVideo != nil }
    var isPlayingVideo: Bool { video != nil }

    private var screenOffColor: NSColor { NSColor(srgbRed: 0.02, green: 0.025, blue: 0.03, alpha: 1) }

    init(game: Game, index: Int) {
        self.game = game
        self.index = index
        let off = game.category == .historyOnly
        self.isOff = off
        self.accent = ArcadePalette.nsColor(for: game.category)

        // Seeded by game id (FNV-1a), so every launch gives the same cabinet.
        var h: UInt64 = 0xcbf29ce484222325
        for b in game.id.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        var rng = ArcadeRNG(seed: h)
        self.seed = h

        self.silhouette = Int(rng.unit() * 3) % 3
        let u1 = rng.unit(), u2 = rng.unit(), u3 = rng.unit()
        let plan = CabinetPlan.make(game: game, u1: u1, u2: u2, u3: u3)
        self.plan = plan
        self.style = plan.style
        let p = CabinetPrototype.shared(plan.variant)
        self.proto = p
        self.anchors = p.anchors
        self.scaleX = plan.layoutX
        self.scaleY = plan.rootY
        self.scaleZ = plan.rootZ
        self.weather = Weathering(rng: &rng, isOff: off)

        // Each cabinet copies the shared geometry (vertex data is shared) so it can own unique materials.
        self.bodyGeo = (p.body.copy() as? SCNGeometry) ?? p.body
        self.lod12Geo = (p.lod12.copy() as? SCNGeometry) ?? p.lod12
        self.lod25Geo = (p.lod25.copy() as? SCNGeometry) ?? p.lod25

        let mats = CabinetFactory.materials(for: game.category)
        self.sideL = mats.side
        self.sideR = mats.side
        self.paintMat = mats.paint
        self.kickMat = mats.door
        self.tmoldMat = mats.tmold

        setupMaterials()
        buildTree()
    }

    private func configure(_ p: SCNMaterialProperty) {
        CabinetFactory.configureTexture(p)
    }

    private func setupMaterials() {
        marqueeMat.lightingModel = .constant
        marqueeMat.diffuse.contents = accent.arcadeScaled(isOff ? 0.2 : 0.45)
        marqueeMat.emission.contents = accent.arcadeScaled(isOff ? 0.2 : 0.45)
        marqueeMat.diffuse.intensity = marqueeDiffuse
        marqueeMat.emission.intensity = baseEmission
        screenMat.lightingModel = .constant
        screenMat.diffuse.contents = screenOffColor
        screenMat.diffuse.intensity = isOff ? 1 : 1.2        // screens are the main light sources
        configure(marqueeMat.diffuse)
        configure(marqueeMat.emission)
        configure(screenMat.diffuse)

        rebuildSlotMaterials()
        // Beyond 12 m: the real side profile as a solid prism + marquee + screen + side art.
        // Beyond 25 m: the same prism in one dark element plus the marquee.
        bodyGeo.levelsOfDetail = [
            SCNLevelOfDetail(geometry: lod12Geo, worldSpaceDistance: 12),
            SCNLevelOfDetail(geometry: lod25Geo, worldSpaceDistance: 25)
        ]
    }

    /// Maps every body slot (and the level-of-detail elements) to this cabinet's current materials.
    private func rebuildSlotMaterials() {
        slotMaterials = CabinetSlot.allCases.map { slot -> SCNMaterial in
            switch slot {
            case .dark: return CabinetFactory.bodyDark
            case .marquee: return marqueeMat
            case .screen: return screenMat
            case .trim: return CabinetFactory.chrome
            case .panel: return CabinetFactory.panelMat
            case .kick: return kickMat
            case .side: return sideL
            case .sideR: return sideR
            case .tmold: return tmoldMat
            case .frame: return CabinetFactory.bezelMat
            case .coin: return CabinetFactory.coinGlow
            case .backlight: return CabinetFactory.marqueeBack
            case .paint: return paintMat
            }
        }
        bodyGeo.materials = slotMaterials
        lod12Geo.materials = [CabinetFactory.bodyDark, marqueeMat, screenMat, sideL, sideR]
        lod25Geo.materials = [CabinetFactory.bodyDark, marqueeMat]
    }

    /// Diagnostic: paints every body element a distinct flat colour (see ArcadeSnapshot legend).
    static let debugSlotColors: [NSColor] = [
        .black, .systemPink, .white, .systemGray, .systemBlue, .systemBrown, .systemGreen,
        .systemOrange, .systemPurple, .systemRed, .systemTeal, .systemYellow, .systemIndigo
    ]
    func debugColorSlots() {
        guard let g = bodyNode.geometry else { return }
        g.materials = (0..<g.elements.count).map { i in
            let m = SCNMaterial()
            m.lightingModel = .constant
            m.diffuse.contents = Self.debugSlotColors[i % Self.debugSlotColors.count]
            return m
        }
        g.levelsOfDetail = nil
    }

    /// Diagnostic text for snapshot mode: body elements and the material each one renders with.
    func debugReport() -> String {
        func desc(_ m: SCNMaterial) -> String {
            func c(_ p: SCNMaterialProperty) -> String {
                guard let v = p.contents else { return "nil" }
                if let col = v as? NSColor, let r = col.usingColorSpace(.sRGB) {
                    return String(format: "rgb(%.2f,%.2f,%.2f)", r.redComponent, r.greenComponent, r.blueComponent)
                }
                if v is CGImage || v is NSImage { return "image" }
                if let n = v as? NSNumber { return "num(\(n))" }
                return String(describing: type(of: v))
            }
            return "lm=\(m.lightingModel.rawValue) diff=\(c(m.diffuse))x\(m.diffuse.intensity) emis=\(c(m.emission))x\(m.emission.intensity) blend=\(m.blendMode.rawValue) dbl=\(m.isDoubleSided)"
        }
        var out = "cabinet \(game.id) style=\(style) detail=\(detail) scale=(\(root.scale.x),\(root.scale.y),\(root.scale.z))\n"
        if let g = bodyNode.geometry {
            out += "  body elements=\(g.elements.count) materials=\(g.materials.count) lods=\(g.levelsOfDetail?.count ?? 0)\n"
            for (i, e) in g.elements.enumerated() {
                let m = i < g.materials.count ? g.materials[i] : g.materials[i % max(1, g.materials.count)]
                let slot = CabinetSlot(rawValue: i).map { "\($0)" } ?? "?"
                out += "  [\(i) \(slot)] tris=\(e.primitiveCount) \(desc(m))\n"
            }
            for src in g.sources(for: .texcoord) { out += "  texcoord vectors=\(src.vectorCount)\n" }
        }
        out += "  screenMat: \(desc(screenMat)) video=\(video != nil) pending=\(videoPending)\n"
        screenHolder.enumerateChildNodes { n, _ in
            if let m = n.geometry?.firstMaterial {
                out += "  screenLayer z=\(String(format: "%.4f", n.position.z)) order=\(n.renderingOrder) hidden=\(n.isHidden) \(desc(m)) transp=\(m.transparency) reflective=\(m.reflective.contents != nil)\n"
            }
        }
        root.enumerateChildNodes { n, _ in
            if let g = n.geometry, let m = g.firstMaterial, m.emission.intensity > 0.3 || m.lightingModel == .constant {
                let b = n.boundingBox
                let size = (b.max.x - b.min.x) * (b.max.y - b.min.y)
                if size > 0.05 { out += "  child '\(n.name ?? "-")' area=\(String(format: "%.2f", size)) \(desc(m))\n" }
            }
        }
        return out
    }

    private func buildTree() {
        let a = anchors
        root.name = game.id
        root.scale = SCNVector3(plan.rootX, plan.rootY, plan.rootZ)

        bodyNode.geometry = bodyGeo
        root.addChildNode(bodyNode)

        // Baked contact shadow and floor light pool (shared geometry; the pool only for lit cabinets).
        let contact = SCNNode(geometry: CabinetFactory.contactShadowGeometry)
        contact.eulerAngles.x = -CGFloat.pi / 2
        contact.scale = SCNVector3((a.halfWidth * 2 + 0.43) / 1.15, (a.frontZ - a.backZ + 0.47) / 1.35, 1)
        contact.position = SCNVector3(0, 0.012, (a.frontZ + a.backZ) / 2 + 0.02)
        contact.castsShadow = false
        root.addChildNode(contact)
        if !isOff {
            let pool = SCNNode(geometry: CabinetFactory.poolGeometry(for: game.category))
            pool.eulerAngles.x = -CGFloat.pi / 2
            pool.position = SCNVector3(0, 0.018, a.frontZ + 0.54)
            pool.castsShadow = false
            root.addChildNode(pool)
        }

        // Shared controls (joystick, buttons, holstered guns, handlebars, yoke, wheel...).
        if let controls = proto.controls {
            let c = controls.clone()
            c.castsShadow = false
            root.addChildNode(c)
        }

        // Coin door price sticker, plus an optional notice stuck to the door.
        let sv = weather.stickerSet
        let sticker = SCNNode(geometry: CabinetFactory.sharedPlane(key: "sticker\(sv)", width: 0.09, height: 0.05,
                                                                   material: CabinetFactory.stickerMaterial(variant: sv)))
        sticker.position = a.stickerPos
        sticker.eulerAngles.z = weather.noticeTilt * 0.4
        sticker.castsShadow = false
        root.addChildNode(sticker)
        if weather.noticeOn {
            let nv = weather.noticeSet
            let notice = SCNNode(geometry: CabinetFactory.sharedPlane(key: "notice\(nv)", width: 0.075, height: 0.042,
                                                                      material: CabinetFactory.noticeMaterial(variant: nv)))
            let nx = -min(0.22, a.frontWearSize.width / 2 - 0.06)
            notice.position = SCNVector3(nx, a.frontWearCenter.y + 0.17, a.frontWearCenter.z + 0.0014)
            notice.eulerAngles.z = weather.noticeTilt
            notice.castsShadow = false
            root.addChildNode(notice)
        }

        // Marquee glass: a faint fresnel reflection over the lit art.
        let mglass = SCNNode(geometry: CabinetFactory.sharedPlane(key: "mglass", width: a.marqueeW, height: a.marqueeH,
                                                                  material: CabinetFactory.glassMaterial))
        mglass.position = SCNVector3(a.marqueeCenter.x, a.marqueeCenter.y, a.marqueeCenter.z + 0.0035)
        mglass.renderingOrder = 14
        mglass.castsShadow = false
        root.addChildNode(mglass)

        // Screen stack: scanline overlay, inner-bezel shadow, glass.
        screenHolder.position = a.screenCenter
        screenHolder.eulerAngles.x = a.screenTilt
        let scan = SCNNode(geometry: CabinetFactory.overlay(width: a.screenW, height: a.screenH))
        scan.position = SCNVector3(0, 0, 0.0175)
        scan.renderingOrder = 10
        scan.castsShadow = false
        screenHolder.addChildNode(scan)
        if a.hasFrame {
            let shadow = SCNNode(geometry: CabinetFactory.sharedPlane(key: "inshadow", width: a.screenW * 1.02,
                                                                      height: a.screenH * 1.02,
                                                                      material: CabinetFactory.innerShadowMaterial))
            shadow.position = SCNVector3(0, 0, 0.0275)
            shadow.renderingOrder = 11
            shadow.castsShadow = false
            screenHolder.addChildNode(shadow)
        }
        let glass = SCNNode(geometry: CabinetFactory.glass(width: a.screenW, height: a.screenH))
        glass.name = "screenGlass"
        glass.position = SCNVector3(0, 0, 0.0325)
        glass.renderingOrder = 14
        glass.castsShadow = false
        screenHolder.addChildNode(glass)
        if isOff {
            let sign = SCNNode(geometry: CabinetFactory.outOfOrderGeometry)
            sign.position = SCNVector3(0, 0, 0.034)
            sign.eulerAngles.z = 0.09
            sign.castsShadow = false
            screenHolder.addChildNode(sign)
        }
        root.addChildNode(screenHolder)

        // Control panel stack (title plate; decals arrive at near detail).
        if a.hasPanel {
            panelHolder.position = a.panelCenter
            panelHolder.eulerAngles.x = a.panelTilt
            let pn = SCNNode(geometry: CabinetFactory.platePlane)
            pn.position = SCNVector3(0, 0.0141, a.panelD / 2 - 0.04)
            pn.eulerAngles.x = -CGFloat.pi / 2
            pn.castsShadow = false
            plateNode = pn
            panelHolder.addChildNode(pn)
            root.addChildNode(panelHolder)
        }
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
        let hw = anchors.halfWidth * plan.rootX
        let bz = anchors.backZ * scaleZ
        let fz = anchors.frontZ * scaleZ
        let corners: [(CGFloat, CGFloat)] = [(-hw, bz), (hw, bz), (-hw, fz), (hw, fz)]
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
        palette = nil
        paletteToken += 1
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

    // MARK: Marquee and palette

    private func setMarquee(_ contents: Any) {
        marqueeMat.diffuse.contents = contents
        marqueeMat.emission.contents = contents
    }

    private func loadMarquee() {
        marqueeLoaded = true
        marqueeToken += 1
        let token = marqueeToken
        let title = game.title, category = game.category
        let canvasW = 1024
        let canvasH = max(64, Int((1024 * anchors.marqueeH / anchors.marqueeW).rounded()))
        if let url = assets?.marquee ?? assets?.banner ?? assets?.logo {
            let fade = Double(weather.marqueeFade)
            Task { [weak self] in
                let img = await CabinetImageOps.fitted(url: url, canvasW: canvasW, canvasH: canvasH,
                                                       background: [0.03, 0.03, 0.04, 1], wash: fade, tolerance: 0.07)
                guard let self, token == self.marqueeToken, self.marqueeLoaded else { return }
                if let img {
                    self.setMarquee(img.image)
                } else {
                    self.setMarquee(PlaceholderArt.render(title: title, category: category,
                                                          size: CGSize(width: canvasW, height: canvasH)))
                }
            }
        } else {
            setMarquee(PlaceholderArt.render(title: title, category: category, size: CGSize(width: canvasW, height: canvasH)))
        }
        startFlicker()
        loadPalette()
        loadKickArt()
    }

    private func unloadMarquee() {
        marqueeLoaded = false
        marqueeToken += 1
        sideArtToken += 1
        sideArtRequested = 0
        kickToken += 1
        kickRequested = false
        marqueeMat.removeAnimation(forKey: "flicker")
        let c = accent.arcadeScaled(isOff ? 0.2 : 0.45)
        setMarquee(c)
        // Drop the per-cabinet art textures; the cached painted look stays.
        if let colors = palette {
            sideL = CabinetFactory.paintedMaterial(primary: colors.primary, secondary: colors.secondary)
            sideR = sideL
            kickMat = CabinetFactory.kickMaterial(colors.secondary.nsColor)
        } else {
            let mats = CabinetFactory.materials(for: game.category)
            sideL = mats.side
            sideR = mats.side
            kickMat = mats.door
        }
        rebuildSlotMaterials()
    }

    /// A slow, occasional flicker on a few marquees; runs inside SceneKit, no per-frame code here.
    private func startFlicker() {
        guard weather.flicker, !isOff, !marqueeMat.animationKeys.contains("flicker") else { return }
        let base = Double(marqueeDiffuse)
        let a = CAKeyframeAnimation(keyPath: "diffuse.intensity")
        a.values = [1.0, 1.0, 0.45, 1.0, 0.8, 1.0, 1.0].map { NSNumber(value: $0 * base) }
        a.keyTimes = [0.0, 0.55, 0.57, 0.60, 0.63, 0.66, 1.0].map { NSNumber(value: $0) }
        a.duration = 6 + weather.flickerSeed * 5
        a.repeatCount = .infinity
        a.isRemovedOnCompletion = false
        marqueeMat.addAnimationPlayer(SCNAnimationPlayer(animation: SCNAnimation(caAnimation: a)), forKey: "flicker")
    }

    private func loadPalette() {
        guard let url = assets?.dzCabinet ?? assets?.boxart ?? assets?.marquee else { return }
        let id = game.id
        if let hit = CabinetPaletteStore.shared.cached(id: id, source: url.path) {
            applyPalette(hit)
            return
        }
        paletteToken += 1
        let token = paletteToken
        Task { [weak self] in
            let colors = await CabinetImageOps.colors(id: id, url: url)
            guard let self, token == self.paletteToken, let colors else { return }
            self.applyPalette(colors)
        }
    }

    /// Caps palette brightness so pale artwork (white or pastel cabinets) can't blow out under the room lights.
    private static func tamed(_ c: CabinetColors) -> CabinetColors {
        func cap(_ rgb: CabinetRGB, _ limit: Double) -> CabinetRGB {
            let luma = 0.2126 * rgb.r + 0.7152 * rgb.g + 0.0722 * rgb.b
            return luma > limit ? rgb.scaled(limit / luma) : rgb
        }
        var out = c
        out.primary = cap(c.primary, 0.55)
        out.secondary = cap(c.secondary, 0.5)
        return out
    }

    /// The downloaded art printed on the side panels (aspect-filled into the side zone).
    private var sideArtURL: URL? {
        assets?.boxart ?? assets?.fanart ?? assets?.flyerBack ?? assets?.banner ?? assets?.background
    }

    /// Paints the side panels, T-moulding and kick plate with the original machine's colour scheme.
    private func applyPalette(_ raw: CabinetColors) {
        let colors = Self.tamed(raw)
        palette = colors
        paintMat = CabinetFactory.paintedMaterial(primary: colors.primary, secondary: colors.secondary)
        if sideArtRequested == 0 {
            sideL = paintMat
            sideR = paintMat
        }

        // Normalise the glow colour so the T-moulding stays vivid whatever the artwork's brightness.
        let peak = max(colors.primary.r, max(colors.primary.g, colors.primary.b), 0.01)
        let mx = max(colors.primary.r, max(colors.primary.g, colors.primary.b))
        let mn = min(colors.primary.r, min(colors.primary.g, colors.primary.b))
        let saturated = (mx - mn) / max(mx, 0.01) > 0.25
        // Washed-out palettes (white/grey cabinets) keep the category accent for the trim.
        let vivid = saturated ? colors.primary.scaled(1 / peak).nsColor : accent
        tmoldMat = CabinetFactory.tmoldMaterial(vivid)
        if !kickRequested {
            kickMat = CabinetFactory.kickMaterial(colors.secondary.nsColor)
        }
        rebuildSlotMaterials()

        loadSideArt(hi: nearLoaded)
        loadKickArt()

        // Re-tint the panel glow decal and procedural bezel if they are already up.
        if nearLoaded { refreshPalettedNearDecals() }
    }

    private func loadSideArt(hi: Bool) {
        guard marqueeLoaded, let colors = palette, let url = sideArtURL else { return }
        let want = hi ? 2 : 1
        guard sideArtRequested < want else { return }
        sideArtRequested = want
        sideArtToken += 1
        let token = sideArtToken
        let w = hi ? 512 : 256, h = hi ? 1024 : 512
        let fade = Double(weather.sideFade), wear = Double(weather.wearLevel)
        let seed = self.seed
        Task { [weak self] in
            let result = await CabinetImageOps.sideArt(artURL: url, primary: colors.primary, secondary: colors.secondary,
                                                       seed: seed, fade: fade, wear: wear, width: w, height: h)
            guard let self, token == self.sideArtToken, self.marqueeLoaded, let result else { return }
            self.sideL = CabinetFactory.sideMaterial(diffuse: result.left)
            self.sideR = CabinetFactory.sideMaterial(diffuse: result.right)
            self.rebuildSlotMaterials()
        }
    }

    /// Kick plate with the logo (or the title) and scuffs baked in. Works with or without a palette.
    private func loadKickArt() {
        guard marqueeLoaded, !kickRequested else { return }
        let colors = palette ?? CabinetColors(primary: CabinetRGB(accent.arcadeScaled(0.8)),
                                              secondary: CabinetRGB(accent.arcadeScaled(0.5)), source: "")
        kickRequested = true
        kickToken += 1
        let token = kickToken
        let logo = assets?.logo
        let title = game.title
        let wear = Double(weather.kickWear)
        let seed = self.seed
        Task { [weak self] in
            let img = await CabinetImageOps.kickTexture(logoURL: logo, title: title, primary: colors.primary,
                                                        secondary: colors.secondary, seed: seed, wear: wear,
                                                        width: 1024, height: 176)
            guard let self, token == self.kickToken, self.marqueeLoaded, let img else { return }
            self.kickMat = CabinetFactory.texturedKick(img.image)
            self.rebuildSlotMaterials()
        }
    }

    // MARK: Near detail

    private func setScreen(_ contents: Any) {
        currentScreenContents = contents
        if video == nil || videoPending {
            screenMat.diffuse.contents = contents
        }
    }

    private func loadNear() {
        nearLoaded = true

        // Screen image: preview video (via setVideo), else snap, else title, else placeholder.
        if !isOff {
            screenToken += 1
            let token = screenToken
            let title = game.title, category = game.category
            if let url = assets?.snap ?? assets?.title {
                Task { [weak self] in
                    let img = await CabinetImageOps.fitted(url: url, canvasW: 1024, canvasH: 768,
                                                           background: [0, 0, 0, 1], wash: 0, tolerance: 0.12)
                    guard let self, token == self.screenToken, self.nearLoaded else { return }
                    if let img {
                        self.setScreen(img.image)
                        self.addBurnIn(image: img.image)
                    } else {
                        self.setScreen(PlaceholderArt.render(title: title, category: category, size: CGSize(width: 1024, height: 768)))
                    }
                }
            } else {
                setScreen(PlaceholderArt.render(title: title, category: category, size: CGSize(width: 1024, height: 768)))
            }
            loadBezel()
        }

        // Brass title plate.
        if let plate = plateNode, let geo = CabinetFactory.platePlane.copy() as? SCNGeometry {
            let m = SCNMaterial()
            m.lightingModel = .physicallyBased
            m.diffuse.contents = ArcadeArt.brassPlate(title: game.title)
            m.roughness.contents = 0.35
            m.metalness.contents = 0.8
            configure(m.diffuse)
            geo.firstMaterial = m
            CabinetFactory.hideLOD(geo)
            plate.geometry = geo
        }

        addWeathering()
        loadControlPanelArt()
        loadDoorLogo()
        loadSideArt(hi: true)
    }

    private func addNear(_ node: SCNNode, to parent: SCNNode) {
        node.castsShadow = false
        parent.addChildNode(node)
        nearNodes.append(node)
    }

    /// Seeded wear: bare wood edges and peeling art on the sides, coin door grime, panel scratches and burns,
    /// cracked bezel corner, the rare missing button and the screen glow cast onto the panel.
    private func addWeathering() {
        let a = anchors
        let variant = weather.wearVariant

        for sx: CGFloat in [-1, 1] {
            let geo = CabinetFactory.sharedPlane(key: "sidewear\(variant)", width: a.sideWearSize.width,
                                                 height: a.sideWearSize.height,
                                                 material: CabinetFactory.sideWearMaterial(variant))
            let n = SCNNode(geometry: geo)
            n.position = SCNVector3(sx * (a.sideX + 0.0016), a.sideWearCenter.y, a.sideWearCenter.x)
            n.eulerAngles.y = sx > 0 ? CGFloat.pi / 2 : -CGFloat.pi / 2
            n.renderingOrder = 3
            n.opacity = weather.wearLevel
            addNear(n, to: root)
        }

        let grime = SCNNode(geometry: CabinetFactory.sharedPlane(key: "grime\(variant)", width: a.frontWearSize.width,
                                                                 height: a.frontWearSize.height,
                                                                 material: CabinetFactory.grimeMaterial(variant)))
        grime.position = a.frontWearCenter
        grime.renderingOrder = 2
        addNear(grime, to: root)

        if a.hasPanel {
            let top: CGFloat = 0.0125
            let wear = SCNNode(geometry: CabinetFactory.sharedPlane(key: "panelwear\(variant)", width: a.panelW,
                                                                    height: a.panelD,
                                                                    material: CabinetFactory.panelWearMaterial(variant)))
            wear.position = SCNVector3(0, top + 0.0007, 0)
            wear.eulerAngles.x = -CGFloat.pi / 2
            wear.renderingOrder = 4
            wear.opacity = weather.wearLevel
            addNear(wear, to: panelHolder)

            if !isOff {
                let tint = (palette?.primary.nsColor ?? accent).arcadeMixed(with: .white, 0.25)
                let glow = SCNNode(geometry: CabinetFactory.sharedPlane(key: "panelglow", width: a.panelW * 0.8,
                                                                        height: a.panelD * 0.55,
                                                                        material: CabinetFactory.panelGlowMaterial(tint)))
                glow.position = SCNVector3(0, top + 0.0011, -a.panelD * 0.2)
                glow.eulerAngles.x = -CGFloat.pi / 2
                glow.renderingOrder = 5
                glow.name = "panelglow"
                addNear(glow, to: panelHolder)
            }

            if weather.missingButton, plan.variant.controls == .joystick, let spot = a.buttonSpots.first {
                let hole = SCNNode(geometry: CabinetFactory.missingButtonGeometry)
                hole.position = SCNVector3(spot.x, top + 0.008, spot.y)
                addNear(hole, to: panelHolder)
            }
        }

        if !isOff, let corner = weather.crackCorner {
            let sxn: CGFloat = (corner == 0 || corner == 3) ? 1 : -1
            let syn: CGFloat = corner < 2 ? 1 : -1
            let rot: CGFloat
            switch corner {
            case 0: rot = 0
            case 1: rot = CGFloat.pi / 2
            case 2: rot = CGFloat.pi
            default: rot = -CGFloat.pi / 2
            }
            let cx = sxn * (a.screenW / 2 - 0.02) + (-sxn) * 0.09
            let cy = syn * (a.screenH / 2 - 0.02) + (-syn) * 0.09
            let crack = SCNNode(geometry: CabinetFactory.sharedPlane(key: "crack\(variant % 2)", width: 0.22, height: 0.22,
                                                                     material: CabinetFactory.crackMaterial(variant % 2)))
            crack.position = SCNVector3(cx, cy, 0.0318)
            crack.eulerAngles.z = rot
            crack.renderingOrder = 13
            addNear(crack, to: screenHolder)
        }
    }

    private func refreshPalettedNearDecals() {
        guard let colors = palette, anchors.hasPanel, !isOff else { return }
        let tint = colors.primary.nsColor.arcadeMixed(with: .white, 0.25)
        if let glow = nearNodes.first(where: { $0.name == "panelglow" }) {
            glow.geometry = CabinetFactory.sharedPlane(key: "panelglow\(CabinetRGB(tint).key)", width: anchors.panelW * 0.8,
                                                       height: anchors.panelD * 0.55,
                                                       material: CabinetFactory.panelGlowMaterial(tint))
        }
    }

    // MARK: Burn-in ghosting

    private func addBurnIn(image: CGImage) {
        guard weather.burnIn, !isOff, nearLoaded else { return }
        burnNode?.removeFromParentNode()
        let a = anchors
        let geo = CabinetFactory.curvedPlane(width: a.screenW, height: a.screenH, bulge: 0.012)
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = image
        m.diffuse.intensity = 0.55
        m.transparency = 0.10
        m.blendMode = .alpha
        m.writesToDepthBuffer = false
        m.isDoubleSided = false
        configure(m.diffuse)
        geo.firstMaterial = m
        CabinetFactory.hideLOD(geo)
        let n = SCNNode(geometry: geo)
        n.position = SCNVector3(0, 0, 0.0165)
        n.renderingOrder = 9
        n.castsShadow = false
        screenHolder.addChildNode(n)
        burnNode = n
    }

    // MARK: Bezel

    private func loadBezel() {
        bezelToken += 1
        let token = bezelToken
        if let url = assets?.bezel {
            Task { [weak self] in
                let result = await CabinetImageOps.bezel(url: url)
                guard let self, token == self.bezelToken, self.nearLoaded else { return }
                if let result {
                    self.applyBezel(image: result.image, hole: result.hole)
                } else {
                    self.applyProceduralBezel()
                }
            }
        } else {
            applyProceduralBezel()
        }
    }

    private func applyProceduralBezel() {
        let primary = palette?.primary.nsColor ?? accent
        let secondary = palette?.secondary.nsColor ?? accent.arcadeScaled(0.5)
        guard let img = ArcadeArt.proceduralBezel(title: game.title, primary: primary, secondary: secondary) else { return }
        applyBezel(image: img, hole: ArcadeArt.proceduralBezelHole)
    }

    /// Alpha overlay plane just in front of the CRT. The art is cropped to the bezel area of the cabinet
    /// (around the screen hole) so it never spills over the cabinet sides.
    private func applyBezel(image: CGImage, hole: CGRect) {
        bezelNode?.removeFromParentNode()
        let a = anchors
        let hw = max(0.6, hole.width), hh = max(0.6, hole.height)
        let pw = a.screenW / hw, ph = a.screenH / hh               // plane size that would show the whole image
        let cx = hole.midX, cy = hole.midY
        let ex = min(0.5, a.frameW / 2 / pw), ey = min(0.5, a.frameH / 2 / ph)
        let x0 = max(0, cx - ex), x1 = min(1, cx + ex)
        let y0 = max(0, cy - ey), y1 = min(1, cy + ey)
        guard x1 - x0 > 0.2, y1 - y0 > 0.2 else { return }
        let iw = CGFloat(image.width), ih = CGFloat(image.height)
        let cropRect = CGRect(x: (x0 * iw).rounded(.down), y: ((1 - y1) * ih).rounded(.down),
                              width: ((x1 - x0) * iw).rounded(.up), height: ((y1 - y0) * ih).rounded(.up))
        let shown = image.cropping(to: cropRect) ?? image
        let usedWindow = shown !== image
        let wx = usedWindow ? (x0 + x1) / 2 : 0.5
        let wy = usedWindow ? (y0 + y1) / 2 : 0.5
        let planeW = usedWindow ? (x1 - x0) * pw : pw
        let planeH = usedWindow ? (y1 - y0) * ph : ph

        let geo = SCNPlane(width: planeW, height: planeH)
        let m = SCNMaterial()
        m.lightingModel = .lambert
        m.diffuse.contents = shown
        m.emission.contents = shown
        m.emission.intensity = 0.10
        m.transparencyMode = .aOne
        m.blendMode = .alpha
        m.writesToDepthBuffer = false
        m.isDoubleSided = false
        configure(m.diffuse)
        geo.firstMaterial = m
        CabinetFactory.hideLOD(geo)
        let n = SCNNode(geometry: geo)
        n.position = SCNVector3((wx - cx) * pw, (wy - cy) * ph, 0.0305)
        n.renderingOrder = 12
        n.castsShadow = false
        screenHolder.addChildNode(n)
        bezelNode = n
    }

    // MARK: Control panel art

    private func loadControlPanelArt() {
        guard anchors.hasPanel, let url = assets?.dzControlPanel else { return }
        panelArtToken += 1
        let token = panelArtToken
        let a = anchors
        let w = a.panelW * 0.96, d = a.panelD * 0.92
        let canvasH = max(64, Int((1024 * d / w).rounded()))
        Task { [weak self] in
            let img = await CabinetImageOps.fitted(url: url, canvasW: 1024, canvasH: canvasH,
                                                   background: [0, 0, 0, 0], wash: 0, tolerance: 0.05)
            guard let self, token == self.panelArtToken, self.nearLoaded, let img else { return }
            let geo = SCNPlane(width: w, height: d)
            let m = SCNMaterial()
            m.lightingModel = .lambert
            m.diffuse.contents = img.image
            m.emission.contents = img.image
            m.emission.intensity = 0.06
            m.transparencyMode = .aOne
            m.blendMode = .alpha
            m.writesToDepthBuffer = false
            m.isDoubleSided = false
            self.configure(m.diffuse)
            geo.firstMaterial = m
            CabinetFactory.hideLOD(geo)
            let n = SCNNode(geometry: geo)
            n.position = SCNVector3(0, 0.0125 + 0.0004, 0)
            n.eulerAngles.x = -CGFloat.pi / 2
            n.renderingOrder = 1
            self.addNear(n, to: self.panelHolder)
        }
    }

    // MARK: Door logo decal

    /// The game logo as a vinyl decal on the free area of the lower door, above the coin door.
    private func loadDoorLogo() {
        guard let url = assets?.logo else { return }
        logoToken += 1
        let token = logoToken
        let a = anchors
        let w = a.logoDecalSize.width, h = a.logoDecalSize.height
        let canvasH = max(48, Int((512 * h / w).rounded()))
        Task { [weak self] in
            let img = await CabinetImageOps.fitted(url: url, canvasW: 512, canvasH: canvasH,
                                                   background: [0, 0, 0, 0], wash: 0, tolerance: 0.05)
            guard let self, token == self.logoToken, self.nearLoaded, let img else { return }
            let geo = SCNPlane(width: w, height: h)
            let m = SCNMaterial()
            m.lightingModel = .lambert
            m.diffuse.contents = img.image
            m.transparencyMode = .aOne
            m.blendMode = .alpha
            m.writesToDepthBuffer = false
            m.isDoubleSided = false
            self.configure(m.diffuse)
            geo.firstMaterial = m
            CabinetFactory.hideLOD(geo)
            let n = SCNNode(geometry: geo)
            n.position = SCNVector3(a.logoDecalPos.x, a.logoDecalPos.y, a.logoDecalPos.z + 0.0012)
            n.renderingOrder = 3
            n.opacity = 0.55 + 0.4 * self.weather.wearLevel
            self.addNear(n, to: self.root)
        }
    }

    private func unloadNear() {
        nearLoaded = false
        screenToken += 1
        logoToken += 1
        bezelToken += 1
        panelArtToken += 1
        stopVideo()
        for n in nearNodes { n.removeFromParentNode() }
        nearNodes.removeAll()
        bezelNode?.removeFromParentNode()
        bezelNode = nil
        burnNode?.removeFromParentNode()
        burnNode = nil
        plateNode?.geometry = CabinetFactory.platePlane
        currentScreenContents = nil
        screenMat.diffuse.contents = screenOffColor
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
            screenMat.diffuse.contents = screenOffColor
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
        logoToken += 1
        bezelToken += 1
        paletteToken += 1
        panelArtToken += 1
        sideArtToken += 1
        kickToken += 1
        marqueeMat.removeAnimation(forKey: "flicker")
        stopVideo()
    }
}
