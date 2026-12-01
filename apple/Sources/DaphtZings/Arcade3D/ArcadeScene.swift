import AppKit
import SceneKit
import DaphtZingsCore

/// Builds and owns the procedural, slightly grimy arcade hall.
@MainActor
final class ArcadeScene {
    // Layout constants (metres).
    private let aislePitch: CGFloat = 8.0
    private let laneHalfWidth: CGFloat = 2.0          // 4 m of clear aisle between facing cabinets
    private let firstRowZ: CGFloat = 3.2
    private let maxPerAisle = 24
    private let ceilingHeight: CGFloat = 3.8
    private let lobbyDepth: CGFloat = 10

    let scene = SCNScene()
    let playerNode = SCNNode()
    let yawNode = SCNNode()
    let cameraNode = SCNNode()
    private let camera = SCNCamera()
    private let worldRoot = SCNNode()
    private let ambientNode = SCNNode()
    private var omniNodes: [SCNNode] = []
    private var omniAisle: [Int] = [-1, -1, -1]
    private let smokeNode = SCNNode()
    private let audio = ArcadeAudio()

    private struct AisleRuntime {
        var centerX: CGFloat
        var accent: NSColor
        var tube: SCNMaterial
        var seed: CGFloat
    }
    private var aisles: [AisleRuntime] = []
    private var clock: CGFloat = 0

    private(set) var cabinets: [CabinetNode] = []
    private(set) var layout = ArcadeLayout.empty
    private(set) var quality: ArcadeQuality
    private var focusedIndex: Int?
    private var signImages: [String: CGImage] = [:]

    private let fogColor = NSColor(srgbRed: 0.075, green: 0.03, blue: 0.12, alpha: 1)

    init(games: [Game], quality: ArcadeQuality) {
        self.quality = quality

        scene.rootNode.addChildNode(worldRoot)
        scene.rootNode.addChildNode(playerNode)
        playerNode.addChildNode(yawNode)
        yawNode.addChildNode(cameraNode)
        cameraNode.camera = camera
        cameraNode.name = "arcadeCamera"

        // Haze: deep-purple fog.
        scene.background.contents = fogColor
        scene.fogColor = fogColor
        scene.fogStartDistance = 4
        scene.fogEndDistance = 28
        scene.fogDensityExponent = 2

        // Camera look.
        camera.wantsHDR = true
        camera.fieldOfView = 68
        camera.zNear = 0.05
        camera.wantsExposureAdaptation = false
        camera.vignettingIntensity = 0.55
        camera.vignettingPower = 1.1
        camera.bloomThreshold = 0.8

        // Lighting: warm, low ambient plus three moving flickering tube lights (4 real lights total).
        let amb = SCNLight()
        amb.type = .ambient
        amb.color = NSColor(srgbRed: 1.0, green: 0.76, blue: 0.58, alpha: 1)
        amb.intensity = 230
        ambientNode.light = amb
        scene.rootNode.addChildNode(ambientNode)
        for _ in 0..<3 {
            let l = SCNLight()
            l.type = .omni
            l.color = NSColor(srgbRed: 1.0, green: 0.88, blue: 0.75, alpha: 1)
            l.intensity = 800
            l.attenuationStartDistance = 1
            l.attenuationEndDistance = 11
            l.castsShadow = false
            let n = SCNNode()
            n.light = l
            n.position = SCNVector3(0, 3.0, 0)
            scene.rootNode.addChildNode(n)
            omniNodes.append(n)
        }

        scene.rootNode.addChildNode(smokeNode)
        buildWorld(games: games)
        applyQuality(quality)
        audio.attach(to: scene.rootNode)
    }

    var audioListener: SCNNode { cameraNode }

    // MARK: Quality

    func applyQuality(_ q: ArcadeQuality) {
        quality = q
        camera.bloomIntensity = q.bloomIntensity
        camera.bloomBlurRadius = q.bloomBlurRadius
        camera.bloomIterationCount = q.bloomIterations
        camera.grainIntensity = q == .low ? 0 : 0.22
        camera.colorFringeStrength = q == .low ? 0 : 0.2
        camera.colorFringeIntensity = q == .low ? 0 : 0.2
        camera.zFar = q.drawDistance
        smokeNode.isHidden = (q == .low)
    }

    // MARK: Building

    func rebuild(games: [Game]) {
        for c in cabinets { c.teardown() }
        cabinets.removeAll()
        focusedIndex = nil
        for n in worldRoot.childNodes { n.removeFromParentNode() }
        smokeNode.removeAllParticleSystems()
        aisles.removeAll()
        omniAisle = [-1, -1, -1]
        buildWorld(games: games)
    }

    private struct Chunk {
        let kind: AisleKind
        let part: Int
        let parts: Int
        let games: [Game]
    }

    private func makeChunks(_ games: [Game]) -> [Chunk] {
        var out: [Chunk] = []
        for kind in AisleKind.allCases {
            let gs = games.filter { kind.categories.contains($0.category) }.sorted { l, r in
                let li = kind.categories.firstIndex(of: l.category) ?? 0
                let ri = kind.categories.firstIndex(of: r.category) ?? 0
                if li != ri { return li < ri }
                return l.sortTitle.localizedCaseInsensitiveCompare(r.sortTitle) == .orderedAscending
            }
            if gs.isEmpty { continue }
            let parts = Int((Double(gs.count) / Double(maxPerAisle)).rounded(.up))
            let per = Int((Double(gs.count) / Double(parts)).rounded(.up))
            for p in 0..<parts {
                let start = p * per
                let end = min(gs.count, start + per)
                if start < end { out.append(Chunk(kind: kind, part: p, parts: parts, games: Array(gs[start..<end]))) }
            }
        }
        return out
    }

    private func buildWorld(games: [Game]) {
        let chunks = makeChunks(games)
        let n = max(1, chunks.count)
        let minX: CGFloat = -4.6
        let maxX: CGFloat = CGFloat(n - 1) * aislePitch + 4.6
        let zFront: CGFloat = -lobbyDepth

        var colliders: [CGRect] = []
        var aisleInfos: [ArcadeLayout.Aisle] = []
        var dots: [ArcadeLayout.Dot] = []
        var maxEnd: CGFloat = firstRowZ + 4
        var globalIndex = 0
        var pendingSigns: [(cx: CGFloat, title: String, accent: NSColor)] = []
        var aisleEnds: [CGFloat] = []

        for (a, chunk) in chunks.enumerated() {
            let cx = CGFloat(a) * aislePitch
            var rng = ArcadeRNG(seed: 0xA15E &+ UInt64(a) &* 7919)
            var cursor: [CGFloat] = [firstRowZ + rng.range(0, 1.2), firstRowZ + rng.range(0.5, 1.8)]
            for (i, game) in chunk.games.enumerated() {
                let side = i % 2
                let c = CabinetNode(game: game, index: globalIndex)
                globalIndex += 1
                let jitter = rng.range(-4, 4) * .pi / 180
                let depthOff = abs(rng.range(0, 0.14))
                let yaw = (side == 0 ? CGFloat.pi / 2 : -CGFloat.pi / 2) + jitter
                let off = laneHalfWidth + c.frontDepth + depthOff
                let x = side == 0 ? cx - off : cx + off
                let z = cursor[side]
                cursor[side] += rng.range(1.6, 2.8)
                c.place(x: x, z: z, yaw: yaw)
                worldRoot.addChildNode(c.root)
                cabinets.append(c)
                colliders.append(c.collisionRect)
                dots.append(ArcadeLayout.Dot(point: CGPoint(x: x, y: z), accent: c.accent))
            }
            let end = max(cursor[0], cursor[1])
            aisleEnds.append(end)
            maxEnd = max(maxEnd, end)
            var title = chunk.kind.title
            if chunk.parts > 1 { title += chunk.part == 0 ? " I" : (chunk.part == 1 ? " II" : " III") }
            pendingSigns.append((cx, title, chunk.kind.accent))
            aisleInfos.append(ArcadeLayout.Aisle(rect: CGRect(x: cx - 3.4, y: 1, width: 6.8, height: end - 1),
                                                 title: title, accent: chunk.kind.accent))
        }

        let zBack = maxEnd + 3.5
        let width = maxX - minX
        let depth = zBack - zFront
        let midX = (minX + maxX) / 2
        let midZ = (zBack + zFront) / 2

        buildShell(minX: minX, maxX: maxX, zFront: zFront, zBack: zBack)

        // Per-aisle flickering tubes and neon signs.
        for (a, s) in pendingSigns.enumerated() {
            let tubeMat = SCNMaterial()
            tubeMat.lightingModel = .constant
            let tubeColor = s.accent.arcadeMixed(with: .white, 0.55)
            tubeMat.diffuse.contents = tubeColor
            tubeMat.emission.contents = tubeColor
            tubeMat.emission.intensity = 1.4
            let len = aisleEnds[a] + 1.5
            let tube = SCNNode(geometry: Self.tubeGeometry(material: tubeMat))
            tube.scale = SCNVector3(1, 1, len)
            tube.position = SCNVector3(s.cx, ceilingHeight - 0.18, len / 2 + 0.5)
            tube.castsShadow = false
            worldRoot.addChildNode(tube)
            aisles.append(AisleRuntime(centerX: s.cx, accent: s.accent, tube: tubeMat, seed: CGFloat(a) * 3.7 + 1))

            let hang = makeSign(text: s.title, color: s.accent, width: 3.6)
            hang.position = SCNVector3(s.cx, 2.95, 0.5)
            hang.eulerAngles.y = .pi
            worldRoot.addChildNode(hang)
            let far = makeSign(text: s.title, color: s.accent, width: 5.0)
            far.position = SCNVector3(s.cx, 2.4, zBack - 0.2)
            far.eulerAngles.y = .pi
            worldRoot.addChildNode(far)
        }
        let lobby = makeSign(text: "DaphtZings", color: NSColor(srgbRed: 1.0, green: 0.2, blue: 0.7, alpha: 1), width: 9)
        lobby.position = SCNVector3(midX, 2.4, zFront + 0.15)
        worldRoot.addChildNode(lobby)

        // Smoke drifting near the ceiling.
        let ps = SCNParticleSystem()
        ps.particleImage = ArcadeArt.smokeSprite()
        ps.birthRate = 4
        ps.particleLifeSpan = 20
        ps.particleLifeSpanVariation = 6
        ps.particleSize = 4.5
        ps.particleSizeVariation = 2
        ps.particleColor = NSColor(srgbRed: 0.85, green: 0.7, blue: 0.95, alpha: 0.06)
        ps.particleColorVariation = SCNVector4(0.05, 0.05, 0.05, 0.02)
        ps.particleVelocity = 0.3
        ps.particleVelocityVariation = 0.2
        ps.emittingDirection = SCNVector3(1, 0, 0.35)
        ps.spreadingAngle = 180
        ps.emitterShape = SCNBox(width: width, height: 1.0, length: depth, chamferRadius: 0)
        ps.birthLocation = .volume
        ps.blendMode = .alpha
        ps.isLightingEnabled = false
        ps.sortingMode = .distance
        ps.isLocal = false
        ps.loops = true
        ps.warmupDuration = 20
        smokeNode.removeAllParticleSystems()
        smokeNode.position = SCNVector3(midX, ceilingHeight - 0.9, midZ)
        smokeNode.addParticleSystem(ps)

        layout = ArcadeLayout(
            bounds: CGRect(x: minX, y: zFront, width: width, height: depth),
            aisles: aisleInfos,
            dots: dots,
            colliders: colliders,
            spawn: CGPoint(x: midX, y: -5),
            spawnYaw: .pi
        )
    }

    private static func tubeGeometry(material: SCNMaterial) -> SCNGeometry {
        let g = SCNBox(width: 0.16, height: 0.06, length: 1, chamferRadius: 0)
        g.firstMaterial = material
        return g
    }

    private func buildShell(minX: CGFloat, maxX: CGFloat, zFront: CGFloat, zBack: CGFloat) {
        let width = maxX - minX
        let depth = zBack - zFront
        let midX = (minX + maxX) / 2
        let midZ = (zBack + zFront) / 2

        // Worn carpet with an original neon-confetti pattern, plus a roughness map.
        let carpet = SCNMaterial()
        carpet.lightingModel = .physicallyBased
        carpet.diffuse.contents = Self.carpetImage
        carpet.roughness.contents = Self.carpetRoughness
        carpet.metalness.contents = 0.0
        let ct = SCNMatrix4MakeScale(width / 2.5, depth / 2.5, 1)
        for p in [carpet.diffuse, carpet.roughness] {
            p.wrapS = .repeat
            p.wrapT = .repeat
            p.contentsTransform = ct
            p.mipFilter = .linear
            p.maxAnisotropy = 8
        }
        let floorGeo = SCNPlane(width: width, height: depth)
        floorGeo.firstMaterial = carpet
        let floor = SCNNode(geometry: floorGeo)
        floor.position = SCNVector3(midX, 0, midZ)
        floor.eulerAngles.x = -CGFloat.pi / 2
        floor.castsShadow = false
        worldRoot.addChildNode(floor)

        // Ceiling.
        let ceilMat = SCNMaterial()
        ceilMat.lightingModel = .physicallyBased
        ceilMat.diffuse.contents = NSColor(srgbRed: 0.05, green: 0.04, blue: 0.07, alpha: 1)
        ceilMat.roughness.contents = 0.95
        ceilMat.metalness.contents = 0.0
        let ceilGeo = SCNPlane(width: width, height: depth)
        ceilGeo.firstMaterial = ceilMat
        let ceil = SCNNode(geometry: ceilGeo)
        ceil.position = SCNVector3(midX, ceilingHeight, midZ)
        ceil.eulerAngles.x = CGFloat.pi / 2
        ceil.castsShadow = false
        worldRoot.addChildNode(ceil)

        // Dirty walls.
        func wall(length: CGFloat, at p: SCNVector3, rotY: CGFloat) {
            let m = SCNMaterial()
            m.lightingModel = .physicallyBased
            m.diffuse.contents = Self.wallImage
            m.roughness.contents = Self.wallRoughness
            m.metalness.contents = 0.0
            let t = SCNMatrix4MakeScale(length / 4, 1, 1)
            for prop in [m.diffuse, m.roughness] {
                prop.wrapS = .repeat
                prop.wrapT = .clamp
                prop.contentsTransform = t
                prop.mipFilter = .linear
            }
            let g = SCNPlane(width: length, height: ceilingHeight)
            g.firstMaterial = m
            let n = SCNNode(geometry: g)
            n.position = p
            n.eulerAngles.y = rotY
            n.castsShadow = false
            worldRoot.addChildNode(n)
        }
        wall(length: depth, at: SCNVector3(minX, ceilingHeight / 2, midZ), rotY: CGFloat.pi / 2)
        wall(length: depth, at: SCNVector3(maxX, ceilingHeight / 2, midZ), rotY: -CGFloat.pi / 2)
        wall(length: width, at: SCNVector3(midX, ceilingHeight / 2, zBack), rotY: CGFloat.pi)
        wall(length: width, at: SCNVector3(midX, ceilingHeight / 2, zFront), rotY: 0)

        // Neon trim along the walls (shared geometry and materials).
        let trimCyan = CabinetFactory.glowMaterial(NSColor(srgbRed: 0.1, green: 0.85, blue: 1, alpha: 1), intensity: 1.2)
        let trimPink = CabinetFactory.glowMaterial(NSColor(srgbRed: 1, green: 0.15, blue: 0.6, alpha: 1), intensity: 1.2)
        func trim(_ w: CGFloat, _ d: CGFloat, _ y: CGFloat, _ x: CGFloat, _ z: CGFloat, _ m: SCNMaterial) {
            let g = SCNBox(width: w, height: 0.05, length: d, chamferRadius: 0)
            g.firstMaterial = m
            let n = SCNNode(geometry: g)
            n.position = SCNVector3(x, y, z)
            n.castsShadow = false
            worldRoot.addChildNode(n)
        }
        for (y, m) in [(CGFloat(3.35), trimCyan), (CGFloat(0.14), trimPink)] {
            trim(0.05, depth, y, minX + 0.03, midZ, m)
            trim(0.05, depth, y, maxX - 0.03, midZ, m)
            trim(width, 0.05, y, midX, zBack - 0.03, m)
            trim(width, 0.05, y, midX, zFront + 0.03, m)
        }
    }

    // MARK: Procedural shared textures

    private static let carpetImage: CGImage? = ArcadeArt.carpet()
    private static let carpetRoughness: CGImage? = ArcadeArt.roughnessMap(size: 256, base: 0.88, variation: 0.25, seed: 0xCA9)
    private static let wallImage: CGImage? = ArcadeArt.wallTexture()
    private static let wallRoughness: CGImage? = ArcadeArt.roughnessMap(size: 128, base: 0.8, variation: 0.2, seed: 0x3A11)

    private func makeSign(text: String, color: NSColor, width: CGFloat) -> SCNNode {
        let key = "\(text)|\(color.hashValue)"
        let image: CGImage?
        if let cached = signImages[key] {
            image = cached
        } else {
            image = ArcadeArt.neonSign(text: text, color: color)
            if let image { signImages[key] = image }
        }
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = image
        m.emission.contents = image
        m.emission.intensity = 1.2
        m.blendMode = .alpha
        m.writesToDepthBuffer = false
        let g = SCNPlane(width: width, height: width / 4)
        g.firstMaterial = m
        let plane = SCNNode(geometry: g)
        plane.castsShadow = false
        plane.renderingOrder = 5

        let back = SCNBox(width: width * 0.97, height: width / 4 * 0.9, length: 0.05, chamferRadius: 0.02)
        back.firstMaterial = CabinetFactory.makeMaterial(NSColor(srgbRed: 0.03, green: 0.025, blue: 0.045, alpha: 1))
        let backNode = SCNNode(geometry: back)
        backNode.position = SCNVector3(0, 0, -0.04)
        backNode.castsShadow = false

        let root = SCNNode()
        root.addChildNode(backNode)
        root.addChildNode(plane)
        return root
    }

    // MARK: Streaming (level of detail, video, per-frame animation)

    func updateStreaming(playerX: CGFloat, playerZ: CGFloat, assets: (Game) -> GameAssets?, budget: Int = 4) {
        struct Change { let index: Int; let target: CabinetNode.Detail; let dist: CGFloat }
        var changes: [Change] = []
        var videoCandidates: [(Int, CGFloat)] = []

        for (i, c) in cabinets.enumerated() {
            let dx = c.worldX - playerX, dz = c.worldZ - playerZ
            let d = (dx * dx + dz * dz).squareRoot()
            let cur = c.detail
            let target: CabinetNode.Detail
            if d < 7 || (d < 11 && cur == .near) {
                target = .near
            } else if d < 16 || (d < 21 && cur >= .mid) {
                target = .mid
            } else {
                target = .far
            }
            if target != cur { changes.append(Change(index: i, target: target, dist: d)) }
            if d < 6.5, c.hasPreviewVideo { videoCandidates.append((i, d)) }
        }

        var upgrades = 0
        for ch in changes.sorted(by: { $0.dist < $1.dist }) {
            let c = cabinets[ch.index]
            if ch.target > c.detail {
                if upgrades >= budget { continue }
                upgrades += 1
                c.apply(detail: ch.target, assets: c.assetsResolved ? c.assets : assets(c.game))
            } else {
                c.apply(detail: ch.target, assets: c.assets)
            }
        }

        // Preview video only for the nearest cabinets.
        let allowed = Set(videoCandidates.sorted { $0.1 < $1.1 }.prefix(quality.maxVideos).map { $0.0 })
        for (i, c) in cabinets.enumerated() {
            if allowed.contains(i) { c.setVideo(active: true) } else if c.isPlayingVideo { c.setVideo(active: false) }
        }
    }

    /// Drops cached artwork so new downloads under artwork/<id>/ show up.
    func invalidateAssets() {
        for c in cabinets { c.resetAssets() }
    }

    func setFocus(_ idx: Int?) {
        if let old = focusedIndex, old != idx, old < cabinets.count { cabinets[old].setFocused(false) }
        focusedIndex = idx
        if let i = idx, i < cabinets.count { cabinets[i].setFocused(true) }
    }

    func focusedCabinet() -> CabinetNode? {
        guard let i = focusedIndex, i < cabinets.count else { return nil }
        return cabinets[i]
    }

    private func flicker(_ t: CGFloat, seed: CGFloat) -> CGFloat {
        let a = sin(t * 41.3 + seed * 7.1) * sin(t * 17.9 + seed * 3.3)
        var f = 1 - 0.03 * sin(t * 95 + seed)
        if a > 0.9 { f *= 0.5 }
        return f
    }

    func tick(dt: CGFloat, playerX: CGFloat, playerZ: CGFloat) {
        clock += dt
        for c in cabinets where c.needsTick { c.tick(dt: dt) }

        guard !aisles.isEmpty else { return }
        // Tube emissives flicker per aisle.
        var f: [CGFloat] = []
        for a in aisles {
            let v = flicker(clock, seed: a.seed)
            f.append(v)
            a.tube.emission.intensity = 1.4 * v
        }
        // The three real lights hover over the nearest aisles.
        let order = aisles.indices.sorted { abs(aisles[$0].centerX - playerX) < abs(aisles[$1].centerX - playerX) }
        for (slot, node) in omniNodes.enumerated() {
            guard slot < order.count else {
                node.light?.intensity = 0
                continue
            }
            let ai = order[slot]
            if omniAisle[slot] != ai {
                omniAisle[slot] = ai
                node.light?.color = aisles[ai].accent.arcadeMixed(with: NSColor(srgbRed: 1, green: 0.9, blue: 0.8, alpha: 1), 0.7)
            }
            let k = min(1, dt * 3)
            let tx = aisles[ai].centerX, tz = playerZ + 1.5
            let p = node.position
            node.position = SCNVector3(p.x + (tx - p.x) * k, 3.0, p.z + (tz - p.z) * k)
            node.light?.intensity = 800 * f[ai]
        }
    }

    func teardown() {
        for c in cabinets { c.teardown() }
        audio.detach(from: scene.rootNode)
    }
}
