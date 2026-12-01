import AppKit
import SceneKit
import DaphtZingsCore

/// Builds and owns the procedural arcade hall: an entrance plaza with a prize counter, a wide tiled
/// concourse running front to back, and short carpeted bays (aisles) branching off it.
///
/// Performance notes: static geometry (walls, floors, ceiling, sign frames, props) is flattened into a few
/// nodes once its textures are ready; textures are generated once off the main thread; the dust emitter rides
/// on the player rig; patrons are simulated in the render loop (see `ArcadeRenderDriver`).
@MainActor
final class ArcadeScene {
    // Layout constants (metres).
    private let concourseHalf: CGFloat = 3.0          // 6 m wide concourse
    private let laneHalf: CGFloat = 2.1               // 4.2 m clear lane in each bay (wider than before)
    private let rowPitch: CGFloat = 7.2
    private let firstBayZ: CGFloat = 11.0
    private let plazaHalf: CGFloat = 9.0
    private let ceilingHeight: CGFloat = 4.2
    private let maxPerAisle = 18
    private let wallThickness: CGFloat = 0.2

    let scene = SCNScene()
    let playerNode = SCNNode()
    let yawNode = SCNNode()
    let cameraNode = SCNNode()
    private let camera = SCNCamera()
    private let worldRoot = SCNNode()
    private let smokeNode = SCNNode()
    private let dustNode = SCNNode()
    private var omniNodes: [SCNNode] = []
    private var omniAisle: [Int] = [-1, -1, -1]
    private var omniOrder: [Int] = []
    private var omniClock: CGFloat = 1
    private let audio = ArcadeAudio()
    /// Simulated on the render thread by `ArcadeRenderDriver`.
    let patrons = PatronSystem()

    private struct TubeRuntime {
        var mat: SCNMaterial
        var base: CGFloat
        var seed: CGFloat
        var mode: Int          // 0 steady with light flicker, 1 flaky, 2 dead (rare blips)
    }
    private struct AisleRuntime {
        var center: CGPoint
        var accent: NSColor
        var tube: Int          // index into `tubes`
    }
    private var aisles: [AisleRuntime] = []
    private var tubes: [TubeRuntime] = []
    private var tubeLevels: [CGFloat] = []
    private var clock: CGFloat = 0

    private(set) var cabinets: [CabinetNode] = []
    private(set) var layout = ArcadeLayout.empty
    private(set) var quality: ArcadeQuality
    private var focusedIndex: Int?
    private var signImages: [String: CGImage] = [:]
    private var signMaterials: [String: SCNMaterial] = [:]
    private var pendingSigns: [String: (String, NSColor)] = [:]
    private var nav = ArcadeNav()

    // Static build groups (flattened once textures are ready).
    private var staticRoot = SCNNode()
    private var neonRoot = SCNNode()
    private var decalRoot = SCNNode()
    private var buildGeneration = 0
    private var textures: ArcadeTextureSet?
    private var textureWaiters: [(ArcadeTextureSet) -> Void] = []
    private var pendingParticles: (CGFloat, CGFloat)?
    private var pocketNodes: [SCNNode] = []

    private let fogColor = NSColor(srgbRed: 0.11, green: 0.07, blue: 0.17, alpha: 1)

    init(games: [Game], quality: ArcadeQuality) {
        self.quality = quality
        _ = ArcadeTextureStore.task          // start generating textures off the main thread

        scene.rootNode.addChildNode(worldRoot)
        scene.rootNode.addChildNode(playerNode)
        playerNode.addChildNode(yawNode)
        yawNode.addChildNode(cameraNode)
        cameraNode.camera = camera
        cameraNode.name = "arcadeCamera"

        scene.background.contents = fogColor
        scene.fogColor = fogColor
        scene.fogStartDistance = 4
        scene.fogEndDistance = 30
        scene.fogDensityExponent = 2

        camera.wantsHDR = true
        camera.fieldOfView = 70
        camera.zNear = 0.05
        camera.wantsExposureAdaptation = false
        camera.exposureOffset = -0.35
        camera.vignettingIntensity = 0.4
        camera.vignettingPower = 1.0
        camera.bloomThreshold = 1.15   // only bright emissives (marquees, screens, neon) bloom

        // Lights (5 in total, no shadows): dim ambient and key so screens, marquees and neon carry the scene.
        let amb = SCNLight()
        amb.type = .ambient
        amb.color = NSColor(srgbRed: 1.0, green: 0.93, blue: 0.86, alpha: 1)
        amb.intensity = 95
        let ambNode = SCNNode()
        ambNode.light = amb
        scene.rootNode.addChildNode(ambNode)

        let sun = SCNLight()
        sun.type = .directional
        sun.color = NSColor(srgbRed: 1.0, green: 0.96, blue: 0.9, alpha: 1)
        sun.intensity = 70
        sun.castsShadow = false
        let sunNode = SCNNode()
        sunNode.light = sun
        sunNode.eulerAngles = SCNVector3(-1.15, 0.5, 0)
        scene.rootNode.addChildNode(sunNode)

        for _ in 0..<3 {
            let l = SCNLight()
            l.type = .omni
            l.color = NSColor(srgbRed: 1.0, green: 0.88, blue: 0.75, alpha: 1)
            l.intensity = 420
            l.attenuationStartDistance = 0.5
            l.attenuationEndDistance = 10
            l.attenuationFalloffExponent = 2
            l.castsShadow = false
            let n = SCNNode()
            n.light = l
            n.position = SCNVector3(0, 3.4, 8)
            scene.rootNode.addChildNode(n)
            omniNodes.append(n)
        }

        scene.rootNode.addChildNode(smokeNode)
        // The dust emitter rides on the player rig (not the yaw), so it only exists around the player.
        dustNode.position = SCNVector3(0, 1.6, 0)
        playerNode.addChildNode(dustNode)
        scene.rootNode.addChildNode(patrons.root)
        buildWorld(games: games)
        applyQuality(quality)
        audio.attach(to: scene.rootNode)
    }

    // MARK: Quality

    func applyQuality(_ q: ArcadeQuality) {
        quality = q
        camera.bloomIntensity = q.bloomIntensity
        camera.bloomBlurRadius = q.bloomBlurRadius
        camera.bloomIterationCount = q.bloomIterations
        camera.grainIntensity = q == .low ? 0 : 0.16
        camera.colorFringeStrength = q == .low ? 0 : 0.2
        camera.colorFringeIntensity = q == .low ? 0 : 0.2
        camera.zFar = q.drawDistance
        smokeNode.isHidden = (q == .low)
        dustNode.isHidden = (q == .low)
        patrons.setCount(patronCount)
        applyPockets()
    }

    private var patronCount: Int { quality == .low ? 10 : (quality == .medium ? 12 : 14) }

    private func applyPockets() {
        let n = quality == .low ? 0 : (quality == .medium ? 3 : 6)
        for (i, node) in pocketNodes.enumerated() { node.isHidden = i >= n }
    }

    // MARK: Building

    func rebuild(games: [Game]) {
        for c in cabinets { c.teardown() }
        cabinets.removeAll()
        focusedIndex = nil
        for n in worldRoot.childNodes { n.removeFromParentNode() }
        smokeNode.removeAllParticleSystems()
        dustNode.removeAllParticleSystems()
        aisles.removeAll()
        omniAisle = [-1, -1, -1]
        omniOrder.removeAll()
        buildWorld(games: games)
        applyQuality(quality)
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

    private func boundaryZ(_ j: Int) -> CGFloat { firstBayZ - rowPitch / 2 + CGFloat(j) * rowPitch }

    private struct Bay {
        var side: CGFloat      // -1 left, +1 right
        var row: Int
        var length: CGFloat    // distance from the concourse edge to the end wall
        var zk: CGFloat
        var title: String
        var accent: NSColor
        var kind: Int
    }

    // MARK: Texture plumbing

    /// Runs `f` as soon as the shared textures exist (immediately if they already do).
    private func onTextures(_ f: @escaping (ArcadeTextureSet) -> Void) {
        if let t = textures { f(t) } else { textureWaiters.append(f) }
    }

    private func adoptTextures(_ set: ArcadeTextureSet) {
        guard textures == nil else { return }
        textures = set
        let waiters = textureWaiters
        textureWaiters.removeAll()
        for f in waiters { f(set) }
        if let p = pendingParticles {
            pendingParticles = nil
            addParticles(hallHalf: p.0, zEnd: p.1)
        }
    }

    private static func configure(_ p: SCNMaterialProperty, repeating: Bool, scale: SCNMatrix4? = nil) {
        p.mipFilter = .linear
        p.minificationFilter = .linear
        p.magnificationFilter = .linear
        if repeating {
            p.wrapS = .repeat
            p.wrapT = .repeat
            p.maxAnisotropy = 8
        }
        if let s = scale { p.contentsTransform = s }
    }

    private struct SignJob: @unchecked Sendable {
        let key: String
        let text: String
        let color: NSColor
    }
    private struct SignResult: @unchecked Sendable {
        let key: String
        let image: CGImage
    }

    /// After a build: wait for textures, generate missing neon sign images off the main thread, then flatten.
    private func scheduleFinish() {
        let gen = buildGeneration
        var jobs: [SignJob] = []
        for (key, v) in pendingSigns where signImages[key] == nil {
            jobs.append(SignJob(key: key, text: v.0, color: v.1))
        }
        pendingSigns.removeAll()
        let work = jobs
        Task { @MainActor [weak self] in
            let set = await ArcadeTextureStore.task.value
            guard let self else { return }
            self.adoptTextures(set)
            if !work.isEmpty {
                let made: [SignResult] = await Task.detached(priority: .userInitiated) {
                    var out: [SignResult] = []
                    for j in work {
                        if let img = ArcadeArt.neonSign(text: j.text, color: j.color) { out.append(SignResult(key: j.key, image: img)) }
                    }
                    return out
                }.value
                for r in made {
                    self.signImages[r.key] = r.image
                    for suffix in ["|0", "|1"] {
                        if let m = self.signMaterials[r.key + suffix] {
                            m.diffuse.contents = r.image
                            m.emission.contents = r.image
                        }
                    }
                }
            }
            guard gen == self.buildGeneration else { return }
            self.flattenStatics()
        }
    }

    private func flattenStatics() {
        flatten(staticRoot, order: nil)
        flatten(decalRoot, order: 2)
        flatten(neonRoot, order: 5)
    }

    private func flatten(_ node: SCNNode, order: Int?) {
        guard node.parent != nil, !node.childNodes.isEmpty else { return }
        let flat = node.flattenedClone()
        if let o = order { flat.renderingOrder = o }
        flat.castsShadow = false
        node.removeFromParentNode()
        worldRoot.addChildNode(flat)
    }

    private func signKey(_ text: String, _ color: NSColor) -> String {
        let c = color.usingColorSpace(.sRGB) ?? color
        return "\(text)|\(Int(c.redComponent * 255))-\(Int(c.greenComponent * 255))-\(Int(c.blueComponent * 255))"
    }

    private func signMaterial(text: String, color: NSColor, doubleSided: Bool) -> SCNMaterial {
        let key = signKey(text, color)
        let full = key + (doubleSided ? "|1" : "|0")
        if let m = signMaterials[full] { return m }
        let m = SCNMaterial()
        m.lightingModel = .constant
        if let img = signImages[key] {
            m.diffuse.contents = img
            m.emission.contents = img
        } else {
            pendingSigns[key] = (text, color)
        }
        Self.configure(m.diffuse, repeating: false)
        Self.configure(m.emission, repeating: false)
        m.emission.intensity = 1.3
        m.blendMode = .alpha
        m.writesToDepthBuffer = false
        m.isDoubleSided = doubleSided
        signMaterials[full] = m
        return m
    }

    /// A neon sign: the opaque dark frame goes to the static group, the glowing plane to the neon group.
    private func addSign(text: String, color: NSColor, width: CGFloat, doubleSided: Bool,
                         position: SCNVector3, yaw: CGFloat, frameMaterial: SCNMaterial) {
        let holderBack = SCNNode()
        holderBack.position = position
        holderBack.eulerAngles = SCNVector3(0, yaw, 0)
        let back = SCNBox(width: width * 0.97, height: width / 4 * 0.9, length: 0.05, chamferRadius: 0.02)
        back.firstMaterial = frameMaterial
        let backNode = SCNNode(geometry: back)
        backNode.position = SCNVector3(0, 0, -0.04)
        holderBack.addChildNode(backNode)
        staticRoot.addChildNode(holderBack)

        let holderNeon = SCNNode()
        holderNeon.position = position
        holderNeon.eulerAngles = SCNVector3(0, yaw, 0)
        let g = SCNPlane(width: width, height: width / 4)
        g.firstMaterial = signMaterial(text: text, color: color, doubleSided: doubleSided)
        let plane = SCNNode(geometry: g)
        plane.renderingOrder = 5
        holderNeon.addChildNode(plane)
        neonRoot.addChildNode(holderNeon)
    }

    private func makeTube(color: NSColor, base: CGFloat, seed: CGFloat, rng: inout ArcadeRNG) -> Int {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = color
        m.emission.contents = color
        m.emission.intensity = base
        let r = rng.unit()
        let mode = r < 0.68 ? 0 : (r < 0.86 ? 1 : 2)
        tubes.append(TubeRuntime(mat: m, base: base, seed: seed, mode: mode))
        return tubes.count - 1
    }

    private func buildWorld(games: [Game]) {
        buildGeneration += 1
        textureWaiters.removeAll()
        pendingSigns.removeAll()
        tubes.removeAll()
        pocketNodes.removeAll()
        pendingParticles = nil
        staticRoot = SCNNode()
        neonRoot = SCNNode()
        decalRoot = SCNNode()
        worldRoot.addChildNode(staticRoot)
        worldRoot.addChildNode(decalRoot)
        worldRoot.addChildNode(neonRoot)
        var decorRng = ArcadeRNG(seed: 0xDEC0)

        let chunks = makeChunks(games)
        let rows = max(1, (chunks.count + 1) / 2)
        var bays: [Bay] = []
        var colliders: [CGRect] = []
        var dots: [ArcadeLayout.Dot] = []
        var globalIndex = 0

        // 1. Cabinets lining both walls of each bay, facing the lane. Tight, irregular spacing.
        for (a, chunk) in chunks.enumerated() {
            let side: CGFloat = a % 2 == 0 ? -1 : 1
            let row = a / 2
            let zk = firstBayZ + CGFloat(row) * rowPitch
            var rng = ArcadeRNG(seed: 0xA15E &+ UInt64(a) &* 7919)
            var cursor: [CGFloat] = [concourseHalf + 1.5 + rng.range(0, 0.6), concourseHalf + 1.8 + rng.range(0, 0.6)]
            for (i, game) in chunk.games.enumerated() {
                let r = i % 2                                   // 0: row on -z wall, 1: row on +z wall
                let rowSign: CGFloat = r == 0 ? -1 : 1
                let c = CabinetNode(game: game, index: globalIndex)
                globalIndex += 1
                let width = CabinetDim.halfWidth * 2 * c.scaleX
                let gap = rng.range(0.25, 0.7)
                // Slight yaw (3-6 degrees either way), small depth offsets, a few pushed out of line.
                let sign: CGFloat = rng.unit() < 0.5 ? -1 : 1
                var jitter = sign * rng.range(3, 6) * .pi / 180
                var depthOff = rng.range(0, 0.1)
                if rng.unit() < 0.14 {
                    depthOff = -rng.range(0.1, 0.28)
                    jitter += rng.range(-0.05, 0.05)
                }
                let yaw = (r == 0 ? 0 : CGFloat.pi) + jitter
                let x = side * (cursor[r] + width / 2)
                let z = zk + rowSign * (laneHalf + c.frontDepth + depthOff)
                cursor[r] += width + gap
                c.place(x: x, z: z, yaw: yaw)
                worldRoot.addChildNode(c.root)
                cabinets.append(c)
                colliders.append(c.collisionRect)
                dots.append(ArcadeLayout.Dot(point: CGPoint(x: x, y: z), accent: c.accent))
            }
            var title = chunk.kind.title
            if chunk.parts > 1 { title += chunk.part == 0 ? " I" : (chunk.part == 1 ? " II" : " III") }
            let length = max(9, max(cursor[0], cursor[1]) - concourseHalf + 0.6)
            bays.append(Bay(side: side, row: row, length: length, zk: zk, title: title, accent: chunk.kind.accent,
                            kind: chunk.kind.rawValue))
        }

        let maxLen = max(9, bays.map(\.length).max() ?? 9)
        let hallHalf = concourseHalf + maxLen
        let zEnd = boundaryZ(rows)                 // far end of the concourse
        let plazaDepth = boundaryZ(0)
        let bounds = CGRect(x: -hallHalf, y: 0, width: hallHalf * 2, height: zEnd + wallThickness)

        func bayLength(side: CGFloat, row: Int) -> CGFloat {
            bays.first(where: { $0.side == side && $0.row == row })?.length ?? 0
        }

        // 2. Walls and partitions (each adds a collider). Face materials are shared per (rounded) length.
        let endMat = CabinetFactory.makeMaterial(NSColor(srgbRed: 0.24, green: 0.16, blue: 0.29, alpha: 1))
        var wallFaceMats: [Int: SCNMaterial] = [:]
        func faceMaterial(longSide: CGFloat) -> SCNMaterial {
            let key = max(2, Int((longSide * 2).rounded()))
            if let m = wallFaceMats[key] { return m }
            let m = SCNMaterial()
            m.lightingModel = .physicallyBased
            m.diffuse.contents = NSColor(srgbRed: 0.22, green: 0.15, blue: 0.26, alpha: 1)
            m.roughness.contents = 0.85
            m.metalness.contents = 0.0
            Self.configure(m.diffuse, repeating: false, scale: SCNMatrix4MakeScale(CGFloat(key) / 8, 1, 1))
            m.diffuse.wrapS = .repeat
            wallFaceMats[key] = m
            onTextures { set in m.diffuse.contents = set.wall }
            return m
        }
        func addWall(_ x0: CGFloat, _ x1: CGFloat, _ z0: CGFloat, _ z1: CGFloat) {
            let w = x1 - x0, d = z1 - z0
            guard w > 0.01, d > 0.01 else { return }
            let box = SCNBox(width: w, height: ceilingHeight, length: d, chamferRadius: 0)
            let face = faceMaterial(longSide: max(w, d))
            // SCNBox materials: front, right, back, left, top, bottom.
            box.materials = w >= d ? [face, endMat, face, endMat, endMat, endMat] : [endMat, face, endMat, face, endMat, endMat]
            let n = SCNNode(geometry: box)
            n.position = SCNVector3((x0 + x1) / 2, ceilingHeight / 2, (z0 + z1) / 2)
            n.castsShadow = false
            staticRoot.addChildNode(n)
            colliders.append(CGRect(x: x0, y: z0, width: w, height: d))
        }
        let t = wallThickness
        addWall(-plazaHalf, plazaHalf, -t, 0)                                  // entrance wall
        addWall(-plazaHalf - t, -plazaHalf, 0, plazaDepth)                     // plaza sides
        addWall(plazaHalf, plazaHalf + t, 0, plazaDepth)
        addWall(-concourseHalf, concourseHalf, zEnd, zEnd + t)                 // far end
        for side in [CGFloat(-1), CGFloat(1)] {
            for j in 0...rows {
                let zb = boundaryZ(j)
                var len = max(bayLength(side: side, row: j - 1), bayLength(side: side, row: j))
                if j == 0 { len = max(len, plazaHalf - concourseHalf + t) }
                if j == rows { len = max(len, 0.3) }
                len = max(len, 0.3)
                let near = concourseHalf, far = concourseHalf + len
                if side < 0 { addWall(-far, -near, zb - t / 2, zb + t / 2) } else { addWall(near, far, zb - t / 2, zb + t / 2) }
            }
            for row in 0..<rows {
                let z0 = boundaryZ(row), z1 = boundaryZ(row + 1)
                let len = bayLength(side: side, row: row)
                if len == 0 {
                    // No aisle on this side of the concourse: close it off.
                    if side < 0 { addWall(-concourseHalf - t, -concourseHalf, z0, z1) } else { addWall(concourseHalf, concourseHalf + t, z0, z1) }
                } else {
                    let ex = concourseHalf + len
                    if side < 0 { addWall(-ex - t, -ex, z0, z1) } else { addWall(ex, ex + t, z0, z1) }
                }
            }
        }

        // 3. Floors, ceiling.
        buildFloorsAndCeiling(hallHalf: hallHalf, zEnd: zEnd, plazaDepth: plazaDepth)

        // 4. Lighting tubes, signs, floor arrows.
        let signFrame = CabinetFactory.makeMaterial(NSColor(srgbRed: 0.06, green: 0.045, blue: 0.08, alpha: 1))
        var aisleInfos: [ArcadeLayout.Aisle] = []
        for bay in bays {
            let tubeColor = bay.accent.arcadeMixed(with: .white, 0.55)
            let ti = makeTube(color: tubeColor, base: 1.4, seed: CGFloat(aisles.count) * 3.7 + 1, rng: &decorRng)
            let tube = SCNNode(geometry: Self.tubeGeometry(material: tubes[ti].mat))
            tube.scale = SCNVector3(bay.length, 1, 1)
            tube.position = SCNVector3(bay.side * (concourseHalf + bay.length / 2), ceilingHeight - 0.2, bay.zk)
            tube.castsShadow = false
            worldRoot.addChildNode(tube)

            let cx = bay.side * (concourseHalf + bay.length / 2)
            aisles.append(AisleRuntime(center: CGPoint(x: cx, y: bay.zk), accent: bay.accent, tube: ti))

            // Big overhead sign facing the concourse, plus an angled blade sign readable from along it.
            addSign(text: bay.title, color: bay.accent, width: 5.6, doubleSided: false,
                    position: SCNVector3(bay.side * (concourseHalf + 0.5), 3.3, bay.zk),
                    yaw: bay.side < 0 ? CGFloat.pi / 2 : -CGFloat.pi / 2, frameMaterial: signFrame)
            addSign(text: bay.title, color: bay.accent, width: 3.4, doubleSided: true,
                    position: SCNVector3(bay.side * (concourseHalf - 0.9), 3.05, bay.zk - 1.8),
                    yaw: CGFloat.pi + bay.side * 0.35, frameMaterial: signFrame)

            // Floor arrows in the category colour, from the concourse into the aisle.
            let x0 = bay.side * 0.9
            let x1 = bay.side * (concourseHalf + min(bay.length - 1.5, 6.0))
            let len = abs(x1 - x0)
            let arrowMat = SCNMaterial()
            arrowMat.lightingModel = .constant
            arrowMat.blendMode = .alpha
            arrowMat.writesToDepthBuffer = false
            Self.configure(arrowMat.diffuse, repeating: true,
                           scale: SCNMatrix4MakeScale((bay.side < 0 ? -1 : 1) * len / 1.2, 1, 1))
            let kindIndex = bay.kind
            onTextures { set in
                if kindIndex < set.chevrons.count { arrowMat.diffuse.contents = set.chevrons[kindIndex] }
            }
            let arrowGeo = SCNPlane(width: len, height: 0.6)
            arrowGeo.firstMaterial = arrowMat
            let arrow = SCNNode(geometry: arrowGeo)
            arrow.eulerAngles.x = -CGFloat.pi / 2
            arrow.position = SCNVector3((x0 + x1) / 2, 0.035, bay.zk)
            decalRoot.addChildNode(arrow)

            let entry = CGPoint(x: bay.side * (concourseHalf + 2.6), y: bay.zk)
            let rect = bay.side < 0
                ? CGRect(x: -(concourseHalf + bay.length), y: bay.zk - rowPitch / 2, width: bay.length, height: rowPitch)
                : CGRect(x: concourseHalf, y: bay.zk - rowPitch / 2, width: bay.length, height: rowPitch)
            aisleInfos.append(ArcadeLayout.Aisle(rect: rect, title: bay.title, accent: bay.accent, entry: entry,
                                                  yaw: bay.side < 0 ? CGFloat.pi / 2 : -CGFloat.pi / 2))
        }
        // Concourse tubes: segments, each with its own (sometimes flaky or dead) behaviour.
        let warm = NSColor(srgbRed: 1.0, green: 0.95, blue: 0.85, alpha: 1)
        let conLen = zEnd - plazaDepth
        let segCount = max(1, Int((conLen / 6.5).rounded(.up)))
        let segLen = conLen / CGFloat(segCount)
        for s in 0..<segCount {
            let ti = makeTube(color: warm, base: 1.2, seed: 40 + CGFloat(s) * 2.9, rng: &decorRng)
            let ct = SCNNode(geometry: Self.tubeGeometry(material: tubes[ti].mat))
            ct.eulerAngles.y = CGFloat.pi / 2
            ct.scale = SCNVector3(segLen - 0.3, 1, 1)
            ct.position = SCNVector3(0, ceilingHeight - 0.2, plazaDepth + segLen * (CGFloat(s) + 0.5))
            ct.castsShadow = false
            worldRoot.addChildNode(ct)
        }
        for (k, z) in [CGFloat(2.5), CGFloat(5.5)].enumerated() {
            let ti = makeTube(color: warm, base: 1.2, seed: 80 + CGFloat(k) * 5.1, rng: &decorRng)
            let pt = SCNNode(geometry: Self.tubeGeometry(material: tubes[ti].mat))
            pt.scale = SCNVector3(10, 1, 1)
            pt.position = SCNVector3(0, ceilingHeight - 0.2, z)
            pt.castsShadow = false
            worldRoot.addChildNode(pt)
        }
        tubeLevels = [CGFloat](repeating: 1, count: tubes.count)

        // 5. Entrance: door frame, title sign, prize counter.
        buildEntrance(colliders: &colliders, signFrame: signFrame)

        // 6. Dressing: posters, props, vents, exit signs, cables, notes.
        buildDecor(bays: bays, hallHalf: hallHalf, zEnd: zEnd, plazaDepth: plazaDepth,
                   colliders: &colliders, rng: &decorRng)

        // 7. Waypoint graph for patrons and minimap travel.
        var graph = ArcadeNav()
        var spineZ: [CGFloat] = [2.0, 5.0]
        for r in 0..<rows { spineZ.append(firstBayZ + CGFloat(r) * rowPitch) }
        spineZ.append(zEnd - 2.5)
        spineZ.sort()
        var spineIdx: [CGFloat: Int] = [:]
        var prev: Int?
        for z in spineZ {
            let id = graph.addNode(CGPoint(x: 0, y: z))
            spineIdx[z] = id
            if let p = prev { graph.link(p, id) }
            prev = id
        }
        for bay in bays {
            var last = spineIdx[bay.zk]
            var u = concourseHalf + 0.6
            while u <= concourseHalf + bay.length - 1.0 {
                let id = graph.addNode(CGPoint(x: bay.side * u, y: bay.zk))
                if let l = last { graph.link(l, id) }
                last = id
                u += 2.4
            }
        }
        nav = graph

        layout = ArcadeLayout(
            bounds: bounds,
            concourse: CGRect(x: -concourseHalf, y: plazaDepth, width: concourseHalf * 2, height: zEnd - plazaDepth),
            aisles: aisleInfos,
            dots: dots,
            colliders: colliders,
            spawn: CGPoint(x: 0, y: 1.8),
            spawnYaw: .pi
        )

        // 8. Ambient particles (once textures exist), patrons, then flatten the static groups.
        addParticles(hallHalf: hallHalf, zEnd: zEnd)
        patrons.rebuild(nav: nav, cabinets: cabinets, count: 14)
        scheduleFinish()
    }

    private static func tubeGeometry(material: SCNMaterial) -> SCNGeometry {
        let g = SCNBox(width: 1, height: 0.07, length: 0.16, chamferRadius: 0)
        g.firstMaterial = material
        return g
    }

    private func buildFloorsAndCeiling(hallHalf: CGFloat, zEnd: CGFloat, plazaDepth: CGFloat) {
        func plane(_ w: CGFloat, _ d: CGFloat, center: CGPoint, y: CGFloat, material: SCNMaterial, up: Bool) {
            let g = SCNPlane(width: w, height: d)
            g.firstMaterial = material
            let n = SCNNode(geometry: g)
            n.position = SCNVector3(center.x, y, center.y)
            n.eulerAngles.x = up ? -CGFloat.pi / 2 : CGFloat.pi / 2
            n.castsShadow = false
            staticRoot.addChildNode(n)
        }
        func texturedMaterial(placeholder: NSColor, roughness: CGFloat, scaleX: CGFloat, scaleY: CGFloat,
                              apply: @escaping (SCNMaterial, ArcadeTextureSet) -> Void) -> SCNMaterial {
            let m = SCNMaterial()
            m.lightingModel = .physicallyBased
            m.diffuse.contents = placeholder
            m.roughness.contents = roughness
            m.metalness.contents = 0
            let t = SCNMatrix4MakeScale(scaleX, scaleY, 1)
            Self.configure(m.diffuse, repeating: true, scale: t)
            Self.configure(m.roughness, repeating: true, scale: t)
            onTextures { set in apply(m, set) }
            return m
        }

        let totalW = hallHalf * 2
        // Carpet under everything; the tile planes sit just above it.
        let carpet = texturedMaterial(placeholder: NSColor(srgbRed: 0.05, green: 0.04, blue: 0.07, alpha: 1), roughness: 0.9,
                                      scaleX: totalW / 2.5, scaleY: zEnd / 2.5) { m, set in
            m.diffuse.contents = set.carpet
            m.roughness.contents = set.carpetRoughness
        }
        plane(totalW, zEnd, center: CGPoint(x: 0, y: zEnd / 2), y: 0, material: carpet, up: true)

        let conLen = zEnd - plazaDepth
        let tileC = texturedMaterial(placeholder: NSColor(srgbRed: 0.35, green: 0.35, blue: 0.33, alpha: 1), roughness: 0.62,
                                     scaleX: (concourseHalf * 2) / 2, scaleY: conLen / 2) { m, set in
            m.diffuse.contents = set.tile
            m.roughness.contents = set.tileRoughness
        }
        plane(concourseHalf * 2, conLen, center: CGPoint(x: 0, y: plazaDepth + conLen / 2), y: 0.02, material: tileC, up: true)
        let tileP = texturedMaterial(placeholder: NSColor(srgbRed: 0.35, green: 0.35, blue: 0.33, alpha: 1), roughness: 0.62,
                                     scaleX: (plazaHalf * 2) / 2, scaleY: plazaDepth / 2) { m, set in
            m.diffuse.contents = set.tile
            m.roughness.contents = set.tileRoughness
        }
        plane(plazaHalf * 2, plazaDepth, center: CGPoint(x: 0, y: plazaDepth / 2), y: 0.02, material: tileP, up: true)

        let ceil = SCNMaterial()
        ceil.lightingModel = .physicallyBased
        ceil.diffuse.contents = NSColor(srgbRed: 0.12, green: 0.09, blue: 0.15, alpha: 1)
        ceil.roughness.contents = 0.95
        ceil.metalness.contents = 0.0
        plane(totalW, zEnd, center: CGPoint(x: 0, y: zEnd / 2), y: ceilingHeight, material: ceil, up: false)
    }

    private func buildEntrance(colliders: inout [CGRect], signFrame: SCNMaterial) {
        // Glowing door frame on the entrance wall.
        let frameMat = CabinetFactory.glowMaterial(NSColor(srgbRed: 1.0, green: 0.25, blue: 0.7, alpha: 1), intensity: 1.4)
        func frameBox(_ w: CGFloat, _ h: CGFloat, _ x: CGFloat, _ y: CGFloat) {
            let g = SCNBox(width: w, height: h, length: 0.12, chamferRadius: 0)
            g.firstMaterial = frameMat
            let n = SCNNode(geometry: g)
            n.position = SCNVector3(x, y, 0.08)
            n.castsShadow = false
            staticRoot.addChildNode(n)
        }
        frameBox(0.12, 2.7, -1.3, 1.35)
        frameBox(0.12, 2.7, 1.3, 1.35)
        frameBox(2.72, 0.12, 0, 2.7)
        let door = SCNBox(width: 2.48, height: 2.6, length: 0.05, chamferRadius: 0)
        door.firstMaterial = CabinetFactory.glowMaterial(NSColor(srgbRed: 0.35, green: 0.55, blue: 0.95, alpha: 1), intensity: 0.8)
        let doorNode = SCNNode(geometry: door)
        doorNode.position = SCNVector3(0, 1.3, 0.03)
        doorNode.castsShadow = false
        staticRoot.addChildNode(doorNode)

        addSign(text: "DaphtZings", color: NSColor(srgbRed: 1.0, green: 0.25, blue: 0.7, alpha: 1), width: 7, doubleSided: false,
                position: SCNVector3(0, 3.3, 0.14), yaw: 0, frameMaterial: signFrame)

        // Prize and change counter: a clear landmark just inside the entrance.
        let wood = CabinetFactory.makeMaterial(NSColor(srgbRed: 0.28, green: 0.14, blue: 0.07, alpha: 1), specular: 0.3, shininess: 0.4)
        let top = CabinetFactory.makeMaterial(NSColor(srgbRed: 0.08, green: 0.08, blue: 0.1, alpha: 1), specular: 0.5, shininess: 0.85)
        let trim = CabinetFactory.glowMaterial(NSColor(srgbRed: 1.0, green: 0.8, blue: 0.2, alpha: 1), intensity: 1.2)
        func block(_ w: CGFloat, _ h: CGFloat, _ d: CGFloat, _ m: SCNMaterial, _ x: CGFloat, _ y: CGFloat, _ z: CGFloat) {
            let g = SCNBox(width: w, height: h, length: d, chamferRadius: 0)
            g.firstMaterial = m
            let n = SCNNode(geometry: g)
            n.position = SCNVector3(x, y, z)
            staticRoot.addChildNode(n)
        }
        let cx: CGFloat = -4.5, cz: CGFloat = 3.6
        block(4.0, 1.0, 0.9, wood, cx, 0.5, cz)
        block(4.1, 0.06, 1.0, top, cx, 1.03, cz)
        block(4.0, 0.04, 0.04, trim, cx, 0.9, cz - 0.46)
        let glass = SCNBox(width: 3.0, height: 0.35, length: 0.7, chamferRadius: 0)
        let gm = SCNMaterial()
        gm.lightingModel = .physicallyBased
        gm.diffuse.contents = NSColor(srgbRed: 0.7, green: 0.9, blue: 1.0, alpha: 1)
        gm.roughness.contents = 0.05
        gm.metalness.contents = 0.0
        gm.transparency = 0.25
        gm.writesToDepthBuffer = false
        glass.firstMaterial = gm
        let glassNode = SCNNode(geometry: glass)
        glassNode.position = SCNVector3(cx, 1.24, cz)
        glassNode.renderingOrder = 3
        worldRoot.addChildNode(glassNode)
        // Back shelving with colourful prize boxes.
        block(4.0, 2.2, 0.35, wood, cx, 1.1, cz + 0.9)
        let prizeColors: [NSColor] = [
            NSColor(srgbRed: 1, green: 0.3, blue: 0.4, alpha: 1), NSColor(srgbRed: 0.3, green: 0.7, blue: 1, alpha: 1),
            NSColor(srgbRed: 1, green: 0.85, blue: 0.2, alpha: 1), NSColor(srgbRed: 0.5, green: 1, blue: 0.4, alpha: 1),
            NSColor(srgbRed: 0.8, green: 0.5, blue: 1, alpha: 1)
        ]
        let prizeMats = prizeColors.map { CabinetFactory.glowMaterial($0, intensity: 0.7) }
        var rng = ArcadeRNG(seed: 0x9A12E)
        for shelf in 0..<4 {
            for i in 0..<7 {
                let w = rng.range(0.28, 0.42), h = rng.range(0.22, 0.36)
                let m = prizeMats[Int(rng.unit() * 5) % 5]
                block(w, h, 0.2, m, cx - 1.7 + CGFloat(i) * 0.56, 0.7 + CGFloat(shelf) * 0.38 + h / 2, cz + 0.68)
            }
        }
        addSign(text: "Prizes · Change", color: NSColor(srgbRed: 1.0, green: 0.8, blue: 0.2, alpha: 1), width: 4.4, doubleSided: false,
                position: SCNVector3(cx, 3.1, cz + 0.2), yaw: CGFloat.pi, frameMaterial: signFrame)
        colliders.append(CGRect(x: cx - 2.1, y: cz - 0.55, width: 4.2, height: 1.9))
    }

    // MARK: Dressing

    private func buildDecor(bays: [Bay], hallHalf: CGFloat, zEnd: CGFloat, plazaDepth: CGFloat,
                            colliders: inout [CGRect], rng: inout ArcadeRNG) {
        let t = wallThickness
        func box(_ parent: SCNNode, _ w: CGFloat, _ h: CGFloat, _ d: CGFloat, _ m: SCNMaterial,
                 _ x: CGFloat, _ y: CGFloat, _ z: CGFloat, yaw: CGFloat = 0) {
            let g = SCNBox(width: w, height: h, length: d, chamferRadius: 0)
            g.firstMaterial = m
            let n = SCNNode(geometry: g)
            n.position = SCNVector3(x, y, z)
            n.eulerAngles.y = yaw
            n.castsShadow = false
            parent.addChildNode(n)
        }
        var extraColliders: [CGRect] = []
        func collider(_ x: CGFloat, _ z: CGFloat, _ w: CGFloat, _ d: CGFloat) {
            extraColliders.append(CGRect(x: x - w / 2, y: z - d / 2, width: w, height: d))
        }

        // Shared materials.
        let canMat = CabinetFactory.makeMaterial(NSColor(srgbRed: 0.20, green: 0.21, blue: 0.23, alpha: 1), specular: 0.5, shininess: 0.4)
        let canRim = CabinetFactory.makeMaterial(NSColor(srgbRed: 0.10, green: 0.10, blue: 0.11, alpha: 1))
        let seatMat = CabinetFactory.makeMaterial(NSColor(srgbRed: 0.55, green: 0.10, blue: 0.14, alpha: 1), specular: 0.3, shininess: 0.6)
        let metalMat = CabinetFactory.makeMaterial(NSColor(white: 0.45, alpha: 1), specular: 0.9, shininess: 0.7)
        let cableMat = CabinetFactory.makeMaterial(NSColor(srgbRed: 0.03, green: 0.03, blue: 0.035, alpha: 1))
        let sodaMat = CabinetFactory.makeMaterial(NSColor(srgbRed: 0.85, green: 0.10, blue: 0.12, alpha: 1), specular: 0.3, shininess: 0.6)
        let lidMat = CabinetFactory.makeMaterial(NSColor(srgbRed: 0.92, green: 0.92, blue: 0.9, alpha: 1))
        let tokenMat = CabinetFactory.makeMaterial(NSColor(srgbRed: 0.85, green: 0.65, blue: 0.15, alpha: 1), specular: 0.9, shininess: 0.7)

        // Posters (shared materials, one per design).
        var posterMats: [Int: SCNMaterial] = [:]
        func posterMaterial(_ i: Int) -> SCNMaterial {
            if let m = posterMats[i] { return m }
            let m = SCNMaterial()
            m.lightingModel = .lambert
            Self.configure(m.diffuse, repeating: false)
            Self.configure(m.emission, repeating: false)
            m.emission.intensity = 0.32
            m.blendMode = .alpha
            m.writesToDepthBuffer = false
            posterMats[i] = m
            onTextures { set in
                if i < set.posters.count {
                    m.diffuse.contents = set.posters[i]
                    m.emission.contents = set.posters[i]
                }
            }
            return m
        }
        func addPoster(_ x: CGFloat, _ y: CGFloat, _ z: CGFloat, yaw: CGFloat) {
            let idx = Int(rng.unit() * CGFloat(ArcadeDecor.posterCount)) % ArcadeDecor.posterCount
            let w = rng.range(0.8, 1.15)
            let g = SCNPlane(width: w, height: w * 1.5)
            g.firstMaterial = posterMaterial(idx)
            let holder = SCNNode()
            holder.position = SCNVector3(x, y, z)
            holder.eulerAngles = SCNVector3(0, yaw, 0)
            let n = SCNNode(geometry: g)
            n.eulerAngles = SCNVector3(0, 0, rng.range(-0.07, 0.07))
            holder.addChildNode(n)
            decalRoot.addChildNode(holder)
        }

        // Posters on every wall: bay end walls and partitions, plaza sides, entrance wall, far wall.
        for bay in bays {
            let ex = concourseHalf + bay.length
            let count = 2 + Int(rng.unit() * 2.5)
            for k in 0..<count {
                let zz = bay.zk + (CGFloat(k) - CGFloat(count - 1) / 2) * 2.0 + rng.range(-0.3, 0.3)
                addPoster(bay.side * ex - bay.side * 0.012, rng.range(1.7, 2.8), zz, yaw: bay.side < 0 ? CGFloat.pi / 2 : -CGFloat.pi / 2)
            }
            let zLow = boundaryZ(bay.row), zHigh = boundaryZ(bay.row + 1)
            var xx = concourseHalf + 1.6 + rng.range(0, 1.4)
            while xx < ex - 1.2 {
                if rng.unit() < 0.6 { addPoster(bay.side * xx, rng.range(2.55, 3.1), zLow + t / 2 + 0.012, yaw: 0) }
                if rng.unit() < 0.6 { addPoster(bay.side * (xx + rng.range(0.4, 1.4)), rng.range(2.55, 3.1), zHigh - t / 2 - 0.012, yaw: CGFloat.pi) }
                xx += rng.range(2.6, 4.6)
            }
        }
        for zz in stride(from: CGFloat(1.6), to: plazaDepth - 1, by: 2.3) {
            if rng.unit() < 0.8 { addPoster(-plazaHalf + 0.012, rng.range(1.7, 2.6), zz, yaw: CGFloat.pi / 2) }
            if rng.unit() < 0.8 { addPoster(plazaHalf - 0.012, rng.range(1.7, 2.6), zz, yaw: -CGFloat.pi / 2) }
        }
        for xx in [CGFloat(-7.6), -6.0, 3.6, 7.4] { addPoster(xx, rng.range(1.7, 2.3), 0.012, yaw: 0) }
        for xx in [CGFloat(-2.2), 2.2] { addPoster(xx, rng.range(1.8, 2.4), zEnd - 0.012, yaw: CGFloat.pi) }

        // Exit signs (glowing): on the entrance wall and on the far wall.
        let exitMat = SCNMaterial()
        exitMat.lightingModel = .constant
        Self.configure(exitMat.diffuse, repeating: false)
        Self.configure(exitMat.emission, repeating: false)
        exitMat.emission.intensity = 1.5
        exitMat.blendMode = .alpha
        exitMat.writesToDepthBuffer = false
        onTextures { set in
            exitMat.diffuse.contents = set.exitSign
            exitMat.emission.contents = set.exitSign
        }
        func addExit(_ x: CGFloat, _ y: CGFloat, _ z: CGFloat, yaw: CGFloat) {
            let g = SCNPlane(width: 0.95, height: 0.36)
            g.firstMaterial = exitMat
            let holder = SCNNode()
            holder.position = SCNVector3(x, y, z)
            holder.eulerAngles = SCNVector3(0, yaw, 0)
            let n = SCNNode(geometry: g)
            n.renderingOrder = 5
            holder.addChildNode(n)
            neonRoot.addChildNode(holder)
        }
        addExit(5.2, 3.15, 0.02, yaw: 0)
        addExit(0, 3.55, zEnd - 0.02, yaw: CGFloat.pi)

        // Ceiling vents.
        let ventMat = SCNMaterial()
        ventMat.lightingModel = .lambert
        ventMat.diffuse.contents = NSColor(white: 0.2, alpha: 1)
        Self.configure(ventMat.diffuse, repeating: false)
        onTextures { set in ventMat.diffuse.contents = set.vent }
        func addVent(_ x: CGFloat, _ z: CGFloat, yaw: CGFloat = 0) {
            box(staticRoot, 0.9, 0.06, 0.6, ventMat, x, ceilingHeight - 0.03, z, yaw: yaw)
        }
        addVent(-5.5, 3.0)
        addVent(5.5, 5.8)
        var vz = plazaDepth + 3
        while vz < zEnd - 2 {
            addVent(rng.range(-1.6, 1.6), vz, yaw: rng.range(-0.1, 0.1))
            vz += rng.range(7, 10)
        }
        for bay in bays {
            addVent(bay.side * (concourseHalf + rng.range(3, max(4, bay.length - 2))), bay.zk + rng.range(-1.2, 1.2))
        }

        // Change machine against the entrance wall.
        let changeBody = CabinetFactory.makeMaterial(NSColor(srgbRed: 0.18, green: 0.26, blue: 0.40, alpha: 1), specular: 0.5, shininess: 0.5)
        let changeGlow = CabinetFactory.glowMaterial(NSColor(srgbRed: 0.35, green: 1.0, blue: 0.55, alpha: 1), intensity: 1.3)
        let cmX: CGFloat = 6.4, cmZ: CGFloat = 0.62
        box(staticRoot, 0.9, 1.75, 0.6, changeBody, cmX, 0.875, cmZ)
        box(staticRoot, 0.56, 0.2, 0.02, changeGlow, cmX, 1.45, cmZ + 0.31)
        box(staticRoot, 0.5, 0.05, 0.03, canRim, cmX, 1.1, cmZ + 0.31)
        box(staticRoot, 0.4, 0.14, 0.12, canRim, cmX, 0.62, cmZ + 0.34)
        collider(cmX, cmZ, 0.9, 0.62)

        // Trash cans: plaza corners and bay ends.
        let canBody = SCNCylinder(radius: 0.24, height: 0.85)
        canBody.firstMaterial = canMat
        let canLip = SCNCylinder(radius: 0.265, height: 0.05)
        canLip.firstMaterial = canRim
        func addCan(_ x: CGFloat, _ z: CGFloat) {
            let n = SCNNode(geometry: canBody)
            n.position = SCNVector3(x, 0.425, z)
            staticRoot.addChildNode(n)
            let r = SCNNode(geometry: canLip)
            r.position = SCNVector3(x, 0.86, z)
            staticRoot.addChildNode(r)
            collider(x, z, 0.5, 0.5)
        }
        addCan(-8.3, 1.0)
        addCan(8.3, 1.0)
        addCan(8.2, plazaDepth - 1.0)
        for bay in bays where rng.unit() < 0.75 {
            let ex = concourseHalf + bay.length
            addCan(bay.side * (ex - 0.5), bay.zk + (rng.unit() < 0.5 ? -1 : 1) * rng.range(1.2, 1.7))
        }

        // Bench stools: plaza and a few in front of cabinets.
        let seatGeo = SCNCylinder(radius: 0.17, height: 0.06)
        seatGeo.firstMaterial = seatMat
        let postGeo = SCNCylinder(radius: 0.025, height: 0.6)
        postGeo.firstMaterial = metalMat
        let baseGeo = SCNCylinder(radius: 0.15, height: 0.02)
        baseGeo.firstMaterial = metalMat
        func addStool(_ x: CGFloat, _ z: CGFloat) {
            let s = SCNNode(geometry: seatGeo)
            s.position = SCNVector3(x, 0.62, z)
            staticRoot.addChildNode(s)
            let p = SCNNode(geometry: postGeo)
            p.position = SCNVector3(x, 0.3, z)
            staticRoot.addChildNode(p)
            let b = SCNNode(geometry: baseGeo)
            b.position = SCNVector3(x, 0.01, z)
            staticRoot.addChildNode(b)
            collider(x, z, 0.36, 0.36)
        }
        addStool(-7.4, 4.2)
        addStool(-7.1, 5.5)
        addStool(7.2, 3.4)
        addStool(7.6, 5.0)
        for c in cabinets where rng.unit() < 0.12 {
            let lat: CGFloat = rng.unit() < 0.5 ? -0.5 : 0.5
            let d = c.frontDepth + 0.6
            addStool(c.worldX + c.facingX * d + c.facingZ * lat, c.worldZ + c.facingZ * d - c.facingX * lat)
        }

        // Soda cups and token cups on some control panels.
        let sodaGeo = SCNCone(topRadius: 0.042, bottomRadius: 0.03, height: 0.12)
        sodaGeo.firstMaterial = sodaMat
        let lidGeo = SCNCylinder(radius: 0.044, height: 0.012)
        lidGeo.firstMaterial = lidMat
        let tokenGeo = SCNCylinder(radius: 0.032, height: 0.05)
        tokenGeo.firstMaterial = tokenMat
        for c in cabinets where rng.unit() < 0.3 {
            let panelY = CabinetDim.panelCenterY * c.scaleY
            let panelZ = CabinetDim.panelCenterZ * c.scaleZ
            let soda = rng.unit() < 0.6
            let latSign: CGFloat = rng.unit() < 0.5 ? -1 : 1
            let lat = latSign * CabinetDim.halfWidth * c.scaleX * rng.range(0.45, 0.8)
            let wx = c.worldX + c.facingX * panelZ + c.facingZ * lat
            let wz = c.worldZ + c.facingZ * panelZ - c.facingX * lat
            if soda {
                let n = SCNNode(geometry: sodaGeo)
                n.position = SCNVector3(wx, panelY + 0.08, wz)
                staticRoot.addChildNode(n)
                let l = SCNNode(geometry: lidGeo)
                l.position = SCNVector3(wx, panelY + 0.146, wz)
                staticRoot.addChildNode(l)
            } else {
                let n = SCNNode(geometry: tokenGeo)
                n.position = SCNVector3(wx, panelY + 0.05, wz)
                staticRoot.addChildNode(n)
            }
        }

        // Cables snaking across the floor beside cabinets.
        if !cabinets.isEmpty {
            for _ in 0..<16 {
                let c = cabinets[Int(rng.unit() * CGFloat(cabinets.count)) % cabinets.count]
                let rx = c.facingZ, rz = -c.facingX
                let sgn: CGFloat = rng.unit() < 0.5 ? -1 : 1
                let off = CabinetDim.halfWidth * c.scaleX + 0.05
                let ox = c.worldX + c.facingX * (c.frontDepth + 0.12) + rx * sgn * off
                let oz = c.worldZ + c.facingZ * (c.frontDepth + 0.12) + rz * sgn * off
                let phase = rng.range(0, 6)
                var prev = CGPoint(x: ox, y: oz)
                for k in 1...7 {
                    let tt = CGFloat(k)
                    let wob = sin(tt * 0.8 + phase) * 0.14
                    let next = CGPoint(x: ox + rx * sgn * tt * 0.35 + c.facingX * wob,
                                       y: oz + rz * sgn * tt * 0.35 + c.facingZ * wob)
                    let dx = next.x - prev.x, dz = next.y - prev.y
                    let len = (dx * dx + dz * dz).squareRoot()
                    box(staticRoot, len + 0.02, 0.022, 0.03, cableMat, (prev.x + next.x) / 2, 0.03, (prev.y + next.y) / 2,
                        yaw: -atan2(dz, dx))
                    prev = next
                }
            }
        }

        // "Out of Order" notes taped over the screens of a couple of cabinets.
        if cabinets.count > 3 {
            let noteMat = SCNMaterial()
            noteMat.lightingModel = .lambert
            Self.configure(noteMat.diffuse, repeating: false)
            Self.configure(noteMat.emission, repeating: false)
            noteMat.emission.intensity = 0.25
            noteMat.blendMode = .alpha
            noteMat.writesToDepthBuffer = false
            onTextures { set in
                noteMat.diffuse.contents = set.outOfOrder
                noteMat.emission.contents = set.outOfOrder
            }
            for _ in 0..<2 {
                let c = cabinets[Int(rng.unit() * CGFloat(cabinets.count)) % cabinets.count]
                let g = SCNPlane(width: 0.3, height: 0.22)
                g.firstMaterial = noteMat
                let holder = SCNNode()
                let zOff = 0.36 * c.scaleZ
                holder.position = SCNVector3(c.worldX + c.facingX * zOff, 1.16 * c.scaleY, c.worldZ + c.facingZ * zOff)
                holder.eulerAngles = SCNVector3(0, atan2(c.facingX, c.facingZ), 0)
                let n = SCNNode(geometry: g)
                n.eulerAngles = SCNVector3(-0.17, 0, rng.range(-0.1, 0.1))
                holder.addChildNode(n)
                decalRoot.addChildNode(holder)
            }
        }
        colliders.append(contentsOf: extraColliders)
    }

    // MARK: Particles

    private func addParticles(hallHalf: CGFloat, zEnd: CGFloat) {
        guard let tex = textures else {
            pendingParticles = (hallHalf, zEnd)
            return
        }
        // Slow purple haze near the ceiling (birth rate halved).
        let ps = SCNParticleSystem()
        ps.particleImage = tex.smoke
        ps.birthRate = 2
        ps.particleLifeSpan = 20
        ps.particleLifeSpanVariation = 6
        ps.particleSize = 4.5
        ps.particleSizeVariation = 2
        ps.particleColor = NSColor(srgbRed: 0.85, green: 0.7, blue: 0.95, alpha: 0.07)
        ps.particleColorVariation = SCNVector4(0.05, 0.05, 0.05, 0.02)
        ps.particleVelocity = 0.3
        ps.particleVelocityVariation = 0.2
        ps.emittingDirection = SCNVector3(1, 0, 0.35)
        ps.spreadingAngle = 180
        ps.emitterShape = SCNBox(width: hallHalf * 2, height: 1.0, length: zEnd, chamferRadius: 0)
        ps.birthLocation = .volume
        ps.blendMode = .alpha
        ps.isLightingEnabled = false
        ps.sortingMode = .distance
        ps.isLocal = false
        ps.loops = true
        ps.warmupDuration = 20
        smokeNode.position = SCNVector3(0, ceilingHeight - 1.0, zEnd / 2)
        smokeNode.addParticleSystem(ps)

        // Denser pockets of haze that hang near a few random cabinets.
        var rng = ArcadeRNG(seed: 0x5C0)
        if !cabinets.isEmpty {
            for _ in 0..<6 {
                let c = cabinets[Int(rng.unit() * CGFloat(cabinets.count)) % cabinets.count]
                let p = SCNParticleSystem()
                p.particleImage = tex.smoke
                p.birthRate = 1.1
                p.particleLifeSpan = 14
                p.particleLifeSpanVariation = 4
                p.particleSize = 1.7
                p.particleSizeVariation = 0.7
                p.particleColor = NSColor(srgbRed: 0.75, green: 0.65, blue: 0.9, alpha: 0.09)
                p.particleVelocity = 0.07
                p.particleVelocityVariation = 0.05
                p.emittingDirection = SCNVector3(0.4, 0.05, 0.2)
                p.spreadingAngle = 180
                p.emitterShape = SCNBox(width: 1.6, height: 0.7, length: 1.6, chamferRadius: 0)
                p.birthLocation = .volume
                p.blendMode = .alpha
                p.isLightingEnabled = false
                p.sortingMode = .distance
                p.isLocal = false
                p.loops = true
                p.warmupDuration = 14
                let node = SCNNode()
                node.position = SCNVector3(c.worldX + c.facingX * 1.0, 1.1, c.worldZ + c.facingZ * 1.0)
                node.addParticleSystem(p)
                worldRoot.addChildNode(node)
                pocketNodes.append(node)
            }
            applyPockets()
        }

        // Slow dust motes drifting through the light: a small emitter that rides on the player rig.
        let dust = SCNParticleSystem()
        dust.particleImage = tex.dust
        dust.birthRate = 20
        dust.particleLifeSpan = 9
        dust.particleLifeSpanVariation = 3
        dust.particleSize = 0.022
        dust.particleSizeVariation = 0.01
        dust.particleColor = NSColor(srgbRed: 1.0, green: 0.95, blue: 0.85, alpha: 0.18)
        dust.particleVelocity = 0.05
        dust.particleVelocityVariation = 0.04
        dust.emittingDirection = SCNVector3(0.3, 0.15, 0.2)
        dust.spreadingAngle = 180
        dust.emitterShape = SCNBox(width: 18, height: 3.2, length: 18, chamferRadius: 0)
        dust.birthLocation = .volume
        dust.blendMode = .additive
        dust.isLightingEnabled = false
        dust.isLocal = false
        dust.loops = true
        dust.warmupDuration = 9
        dustNode.addParticleSystem(dust)
    }

    // MARK: Navigation helpers (minimap, aisle menu)

    private func isWalkable(_ p: CGPoint) -> Bool {
        let b = layout.bounds
        if p.x < b.minX + 0.4 || p.x > b.maxX - 0.4 || p.y < b.minY + 0.4 || p.y > b.maxY - 0.4 { return false }
        for c in layout.colliders where p.x > c.minX - 0.4 && p.x < c.maxX + 0.4 && p.y > c.minY - 0.4 && p.y < c.maxY + 0.4 {
            return false
        }
        if layout.concourse.insetBy(dx: 0.2, dy: 0).contains(p) { return true }
        if p.y < layout.concourse.minY, abs(p.x) < plazaHalf { return true }
        for a in layout.aisles {
            let lane = CGRect(x: a.rect.minX, y: a.entry.y - laneHalf, width: a.rect.width, height: laneHalf * 2)
            if lane.contains(p) { return true }
        }
        return false
    }

    /// Waypoints for the player to reach `target` (snapped to a walkable spot).
    func route(from: CGPoint, to target: CGPoint) -> [CGPoint] {
        var dest = target
        if !isWalkable(dest), let n = nav.nearest(dest) { dest = nav.nodes[n] }
        return nav.route(from: from, to: dest)
    }

    func route(toAisle index: Int, from: CGPoint) -> [CGPoint] {
        guard index >= 0, index < layout.aisles.count else { return [] }
        return nav.route(from: from, to: layout.aisles[index].entry)
    }

    func patronPositions() -> [CGPoint] { patrons.positions() }

    // MARK: Streaming (level of detail, video)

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

        // Only the nearest two cabinets play video (a currently playing one gets a small stickiness bonus).
        let allowed = Set(videoCandidates
            .sorted { ($0.1 - (cabinets[$0.0].isPlayingVideo ? 0.6 : 0)) < ($1.1 - (cabinets[$1.0].isPlayingVideo ? 0.6 : 0)) }
            .prefix(min(2, quality.maxVideos)).map { $0.0 })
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


    // MARK: Per-frame (main thread; movement and patrons run in the render loop)

    private func flicker(_ t: CGFloat, seed: CGFloat) -> CGFloat {
        let a = sin(t * 41.3 + seed * 7.1) * sin(t * 17.9 + seed * 3.3)
        var f = 1 - 0.03 * sin(t * 95 + seed)
        if a > 0.9 { f *= 0.55 }
        return f
    }

    private func tubeLevel(_ tube: TubeRuntime) -> CGFloat {
        switch tube.mode {
        case 2:
            // Dead tube: dark with a rare blip.
            let blip = sin(clock * 3.1 + tube.seed * 5) * sin(clock * 7.7 + tube.seed)
            return blip > 0.96 ? 0.55 : 0.03
        case 1:
            // Flaky tube: stuttering bursts.
            let a = sin(clock * 13.7 + tube.seed * 7.1) * sin(clock * 5.3 + tube.seed * 2.3)
            var f = 1 - 0.05 * sin(clock * 95 + tube.seed)
            if a > 0.3 { f *= sin(clock * 60 + tube.seed) > 0 ? 0.12 : 0.7 }
            return f
        default:
            return flicker(clock, seed: tube.seed)
        }
    }

    func tick(dt: CGFloat, playerX: CGFloat, playerZ: CGFloat) {
        clock += dt
        for c in cabinets where c.needsTick { c.tick(dt: dt) }

        // CRT shimmer: crawl the shared scanline texture by whole scanline periods (3 px of 384) and pulse it.
        if let m = CabinetFactory.overlayMaterial {
            let period: CGFloat = 3.0 / 384.0
            let off = (clock * 0.02).truncatingRemainder(dividingBy: period)
            m.diffuse.contentsTransform = SCNMatrix4MakeTranslation(0, off, 0)
            m.transparency = 0.92 + 0.06 * sin(clock * 5.3)
        }

        if tubeLevels.count != tubes.count { tubeLevels = [CGFloat](repeating: 1, count: tubes.count) }
        for i in 0..<tubes.count {
            let v = tubeLevel(tubes[i])
            tubeLevels[i] = v
            tubes[i].mat.emission.intensity = tubes[i].base * v
        }
        guard !aisles.isEmpty else { return }

        // Three real omni lights hover near the player over the nearest aisles (nearest set refreshed 5x/s).
        omniClock += dt
        if omniClock >= 0.2 || omniOrder.count != aisles.count {
            omniClock = 0
            omniOrder = aisles.indices.sorted {
                let a = aisles[$0].center, b = aisles[$1].center
                let da = (a.x - playerX) * (a.x - playerX) + (a.y - playerZ) * (a.y - playerZ)
                let db = (b.x - playerX) * (b.x - playerX) + (b.y - playerZ) * (b.y - playerZ)
                return da < db
            }
        }
        let k = min(1, dt * 3)
        for (slot, node) in omniNodes.enumerated() {
            var tx = playerX, tz = playerZ + 2
            var intensity: CGFloat = 550
            if slot < omniOrder.count {
                let ai = omniOrder[slot]
                let c = aisles[ai].center
                tx = min(max(c.x, playerX - 7), playerX + 7)
                tz = min(max(c.y, playerZ - 7), playerZ + 7)
                if omniAisle[slot] != ai {
                    omniAisle[slot] = ai
                    node.light?.color = aisles[ai].accent.arcadeMixed(with: NSColor(srgbRed: 1, green: 0.92, blue: 0.85, alpha: 1), 0.7)
                }
                let ti = aisles[ai].tube
                intensity = 420 * (ti < tubeLevels.count ? tubeLevels[ti] : 1)
            }
            let p = node.position
            node.position = SCNVector3(p.x + (tx - p.x) * k, 3.4, p.z + (tz - p.z) * k)
            node.light?.intensity = intensity
        }
    }

    func teardown() {
        for c in cabinets { c.teardown() }
        audio.detach(from: scene.rootNode)
    }
}
