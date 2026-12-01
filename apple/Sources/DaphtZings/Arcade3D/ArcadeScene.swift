import AppKit
import SceneKit
import DaphtZingsCore

/// Builds and owns the procedural arcade hall: an entrance plaza with a prize counter, a wide tiled
/// concourse running front to back, and short carpeted bays (aisles) branching off it.
@MainActor
final class ArcadeScene {
    // Layout constants (metres).
    private let concourseHalf: CGFloat = 3.0          // 6 m wide concourse
    private let laneHalf: CGFloat = 1.75              // 3.5 m clear lane in each bay
    private let rowPitch: CGFloat = 6.8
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
    private let audio = ArcadeAudio()
    private let patrons = PatronSystem()

    private struct AisleRuntime {
        var center: CGPoint
        var accent: NSColor
        var tube: SCNMaterial
        var seed: CGFloat
    }
    private var aisles: [AisleRuntime] = []
    private var concourseTube: SCNMaterial?
    private var clock: CGFloat = 0

    private(set) var cabinets: [CabinetNode] = []
    private(set) var layout = ArcadeLayout.empty
    private(set) var quality: ArcadeQuality
    private var focusedIndex: Int?
    private var signImages: [String: CGImage] = [:]
    private var nav = ArcadeNav()

    private let fogColor = NSColor(srgbRed: 0.13, green: 0.08, blue: 0.20, alpha: 1)

    init(games: [Game], quality: ArcadeQuality) {
        self.quality = quality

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

        // Lights (5 in total, no shadows): ambient ~0.35, one soft directional, three moving omni tubes.
        let amb = SCNLight()
        amb.type = .ambient
        amb.color = NSColor(srgbRed: 1.0, green: 0.93, blue: 0.86, alpha: 1)
        amb.intensity = 350
        let ambNode = SCNNode()
        ambNode.light = amb
        scene.rootNode.addChildNode(ambNode)

        let sun = SCNLight()
        sun.type = .directional
        sun.color = NSColor(srgbRed: 1.0, green: 0.96, blue: 0.9, alpha: 1)
        sun.intensity = 520
        sun.castsShadow = false
        let sunNode = SCNNode()
        sunNode.light = sun
        sunNode.eulerAngles = SCNVector3(-1.15, 0.5, 0)
        scene.rootNode.addChildNode(sunNode)

        for _ in 0..<3 {
            let l = SCNLight()
            l.type = .omni
            l.color = NSColor(srgbRed: 1.0, green: 0.88, blue: 0.75, alpha: 1)
            l.intensity = 800
            l.attenuationStartDistance = 1
            l.attenuationEndDistance = 12
            l.castsShadow = false
            let n = SCNNode()
            n.light = l
            n.position = SCNVector3(0, 3.4, 8)
            scene.rootNode.addChildNode(n)
            omniNodes.append(n)
        }

        scene.rootNode.addChildNode(smokeNode)
        scene.rootNode.addChildNode(dustNode)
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
        patrons.setCount(q == .low ? 10 : (q == .medium ? 12 : 14))
    }

    private var patronCount: Int { quality == .low ? 10 : (quality == .medium ? 12 : 14) }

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
    }

    private func buildWorld(games: [Game]) {
        let chunks = makeChunks(games)
        let rows = max(1, (chunks.count + 1) / 2)
        var bays: [Bay] = []
        var colliders: [CGRect] = []
        var dots: [ArcadeLayout.Dot] = []
        var globalIndex = 0

        // 1. Cabinets lining both walls of each bay, facing the lane.
        for (a, chunk) in chunks.enumerated() {
            let side: CGFloat = a % 2 == 0 ? -1 : 1
            let row = a / 2
            let zk = firstBayZ + CGFloat(row) * rowPitch
            var rng = ArcadeRNG(seed: 0xA15E &+ UInt64(a) &* 7919)
            var cursor: [CGFloat] = [concourseHalf + 1.7 + rng.range(0, 0.8), concourseHalf + 2.0 + rng.range(0, 0.8)]
            for (i, game) in chunk.games.enumerated() {
                let r = i % 2                                   // 0: row on -z wall, 1: row on +z wall
                let rowSign: CGFloat = r == 0 ? -1 : 1
                let c = CabinetNode(game: game, index: globalIndex)
                globalIndex += 1
                let jitter = rng.range(-4, 4) * .pi / 180
                let depthOff = rng.range(0, 0.14)
                let yaw = (r == 0 ? 0 : CGFloat.pi) + jitter
                let x = side * cursor[r]
                let z = zk + rowSign * (laneHalf + c.frontDepth + depthOff)
                cursor[r] += rng.range(1.6, 2.8)
                c.place(x: x, z: z, yaw: yaw)
                worldRoot.addChildNode(c.root)
                cabinets.append(c)
                colliders.append(c.collisionRect)
                dots.append(ArcadeLayout.Dot(point: CGPoint(x: x, y: z), accent: c.accent))
            }
            var title = chunk.kind.title
            if chunk.parts > 1 { title += chunk.part == 0 ? " I" : (chunk.part == 1 ? " II" : " III") }
            let length = max(9, max(cursor[0], cursor[1]) - concourseHalf + 0.6)
            bays.append(Bay(side: side, row: row, length: length, zk: zk, title: title, accent: chunk.kind.accent))
        }

        let maxLen = max(9, bays.map(\.length).max() ?? 9)
        let hallHalf = concourseHalf + maxLen
        let zEnd = boundaryZ(rows)                 // far end of the concourse
        let plazaDepth = boundaryZ(0)
        let bounds = CGRect(x: -hallHalf, y: 0, width: hallHalf * 2, height: zEnd + wallThickness)

        func bayLength(side: CGFloat, row: Int) -> CGFloat {
            bays.first(where: { $0.side == side && $0.row == row })?.length ?? 0
        }

        // 2. Walls and partitions (each adds a collider).
        func addWall(_ x0: CGFloat, _ x1: CGFloat, _ z0: CGFloat, _ z1: CGFloat) {
            let w = x1 - x0, d = z1 - z0
            guard w > 0.01, d > 0.01 else { return }
            let box = SCNBox(width: w, height: ceilingHeight, length: d, chamferRadius: 0)
            let face = SCNMaterial()
            face.lightingModel = .physicallyBased
            face.diffuse.contents = Self.wallImage
            face.roughness.contents = 0.85
            face.metalness.contents = 0.0
            let longSide = max(w, d)
            face.diffuse.wrapS = .repeat
            face.diffuse.contentsTransform = SCNMatrix4MakeScale(longSide / 4, 1, 1)
            face.diffuse.mipFilter = .linear
            let end = CabinetFactory.makeMaterial(NSColor(srgbRed: 0.30, green: 0.2, blue: 0.36, alpha: 1))
            // SCNBox materials: front, right, back, left, top, bottom.
            box.materials = w >= d ? [face, end, face, end, end, end] : [end, face, end, face, end, end]
            let n = SCNNode(geometry: box)
            n.position = SCNVector3((x0 + x1) / 2, ceilingHeight / 2, (z0 + z1) / 2)
            n.castsShadow = false
            worldRoot.addChildNode(n)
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

        // 4. Lighting tubes and signs.
        var aisleInfos: [ArcadeLayout.Aisle] = []
        for bay in bays {
            let tubeMat = SCNMaterial()
            tubeMat.lightingModel = .constant
            let tubeColor = bay.accent.arcadeMixed(with: .white, 0.55)
            tubeMat.diffuse.contents = tubeColor
            tubeMat.emission.contents = tubeColor
            tubeMat.emission.intensity = 1.4
            let tube = SCNNode(geometry: Self.tubeGeometry(material: tubeMat))
            tube.scale = SCNVector3(bay.length, 1, 1)
            tube.position = SCNVector3(bay.side * (concourseHalf + bay.length / 2), ceilingHeight - 0.2, bay.zk)
            tube.castsShadow = false
            worldRoot.addChildNode(tube)

            let cx = bay.side * (concourseHalf + bay.length / 2)
            aisles.append(AisleRuntime(center: CGPoint(x: cx, y: bay.zk), accent: bay.accent, tube: tubeMat,
                                       seed: CGFloat(aisles.count) * 3.7 + 1))

            // Big overhead sign facing the concourse, plus a blade sign readable from along it.
            let big = makeSign(text: bay.title, color: bay.accent, width: 5.6, doubleSided: false)
            big.position = SCNVector3(bay.side * (concourseHalf + 0.5), 3.3, bay.zk)
            big.eulerAngles.y = bay.side < 0 ? CGFloat.pi / 2 : -CGFloat.pi / 2
            worldRoot.addChildNode(big)
            let blade = makeSign(text: bay.title, color: bay.accent, width: 2.8, doubleSided: true)
            blade.position = SCNVector3(bay.side * (concourseHalf - 0.45), 3.15, bay.zk - 1.4)
            blade.eulerAngles.y = CGFloat.pi
            worldRoot.addChildNode(blade)

            let entry = CGPoint(x: bay.side * (concourseHalf + 2.6), y: bay.zk)
            let rect = bay.side < 0
                ? CGRect(x: -(concourseHalf + bay.length), y: bay.zk - rowPitch / 2, width: bay.length, height: rowPitch)
                : CGRect(x: concourseHalf, y: bay.zk - rowPitch / 2, width: bay.length, height: rowPitch)
            aisleInfos.append(ArcadeLayout.Aisle(rect: rect, title: bay.title, accent: bay.accent, entry: entry,
                                                  yaw: bay.side < 0 ? CGFloat.pi / 2 : -CGFloat.pi / 2))
        }
        // Steady concourse tube.
        let ctMat = SCNMaterial()
        ctMat.lightingModel = .constant
        ctMat.diffuse.contents = NSColor(srgbRed: 1.0, green: 0.95, blue: 0.85, alpha: 1)
        ctMat.emission.contents = NSColor(srgbRed: 1.0, green: 0.95, blue: 0.85, alpha: 1)
        ctMat.emission.intensity = 1.2
        concourseTube = ctMat
        let ct = SCNNode(geometry: Self.tubeGeometry(material: ctMat))
        ct.eulerAngles.y = CGFloat.pi / 2
        ct.scale = SCNVector3(zEnd - plazaDepth, 1, 1)
        ct.position = SCNVector3(0, ceilingHeight - 0.2, (zEnd + plazaDepth) / 2)
        ct.castsShadow = false
        worldRoot.addChildNode(ct)
        for z in [CGFloat(2.5), CGFloat(5.5)] {
            let pt = SCNNode(geometry: Self.tubeGeometry(material: ctMat))
            pt.scale = SCNVector3(10, 1, 1)
            pt.position = SCNVector3(0, ceilingHeight - 0.2, z)
            pt.castsShadow = false
            worldRoot.addChildNode(pt)
        }

        // 5. Entrance: door frame, title sign, prize counter.
        buildEntrance(colliders: &colliders)

        // 6. Waypoint graph for patrons and minimap travel.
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

        // 7. Ambient particles.
        addParticles(hallHalf: hallHalf, zEnd: zEnd)

        // 8. Patrons.
        patrons.rebuild(nav: nav, cabinets: cabinets, count: patronCount)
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
            worldRoot.addChildNode(n)
        }
        func texturedMaterial(diffuse: CGImage?, rough: CGImage?, scaleX: CGFloat, scaleY: CGFloat, metal: CGFloat) -> SCNMaterial {
            let m = SCNMaterial()
            m.lightingModel = .physicallyBased
            m.diffuse.contents = diffuse
            m.roughness.contents = rough
            m.metalness.contents = metal
            let t = SCNMatrix4MakeScale(scaleX, scaleY, 1)
            for p in [m.diffuse, m.roughness] {
                p.wrapS = .repeat
                p.wrapT = .repeat
                p.contentsTransform = t
                p.mipFilter = .linear
                p.maxAnisotropy = 8
            }
            return m
        }

        let totalW = hallHalf * 2
        // Carpet under everything; the tile planes sit just above it.
        let carpet = texturedMaterial(diffuse: Self.carpetImage, rough: Self.carpetRoughness,
                                      scaleX: totalW / 2.5, scaleY: zEnd / 2.5, metal: 0)
        plane(totalW, zEnd, center: CGPoint(x: 0, y: zEnd / 2), y: 0, material: carpet, up: true)

        let conLen = zEnd - plazaDepth
        let tileC = texturedMaterial(diffuse: Self.tileImage, rough: Self.tileRoughness,
                                     scaleX: (concourseHalf * 2) / 2, scaleY: conLen / 2, metal: 0)
        plane(concourseHalf * 2, conLen, center: CGPoint(x: 0, y: plazaDepth + conLen / 2), y: 0.02, material: tileC, up: true)
        let tileP = texturedMaterial(diffuse: Self.tileImage, rough: Self.tileRoughness,
                                     scaleX: (plazaHalf * 2) / 2, scaleY: plazaDepth / 2, metal: 0)
        plane(plazaHalf * 2, plazaDepth, center: CGPoint(x: 0, y: plazaDepth / 2), y: 0.02, material: tileP, up: true)

        let ceil = SCNMaterial()
        ceil.lightingModel = .physicallyBased
        ceil.diffuse.contents = NSColor(srgbRed: 0.16, green: 0.12, blue: 0.20, alpha: 1)
        ceil.roughness.contents = 0.95
        ceil.metalness.contents = 0.0
        plane(totalW, zEnd, center: CGPoint(x: 0, y: zEnd / 2), y: ceilingHeight, material: ceil, up: false)
    }

    private func buildEntrance(colliders: inout [CGRect]) {
        // Glowing door frame on the entrance wall.
        let frameMat = CabinetFactory.glowMaterial(NSColor(srgbRed: 1.0, green: 0.25, blue: 0.7, alpha: 1), intensity: 1.4)
        func frameBox(_ w: CGFloat, _ h: CGFloat, _ x: CGFloat, _ y: CGFloat) {
            let g = SCNBox(width: w, height: h, length: 0.12, chamferRadius: 0)
            g.firstMaterial = frameMat
            let n = SCNNode(geometry: g)
            n.position = SCNVector3(x, y, 0.08)
            n.castsShadow = false
            worldRoot.addChildNode(n)
        }
        frameBox(0.12, 2.7, -1.3, 1.35)
        frameBox(0.12, 2.7, 1.3, 1.35)
        frameBox(2.72, 0.12, 0, 2.7)
        let door = SCNBox(width: 2.48, height: 2.6, length: 0.05, chamferRadius: 0)
        door.firstMaterial = CabinetFactory.glowMaterial(NSColor(srgbRed: 0.35, green: 0.55, blue: 0.95, alpha: 1), intensity: 0.8)
        let doorNode = SCNNode(geometry: door)
        doorNode.position = SCNVector3(0, 1.3, 0.03)
        doorNode.castsShadow = false
        worldRoot.addChildNode(doorNode)

        let title = makeSign(text: "DaphtZings", color: NSColor(srgbRed: 1.0, green: 0.25, blue: 0.7, alpha: 1), width: 7, doubleSided: false)
        title.position = SCNVector3(0, 3.3, 0.14)
        worldRoot.addChildNode(title)

        // Prize and change counter: a clear landmark just inside the entrance.
        let wood = CabinetFactory.makeMaterial(NSColor(srgbRed: 0.35, green: 0.18, blue: 0.09, alpha: 1), specular: 0.3, shininess: 0.4)
        let top = CabinetFactory.makeMaterial(NSColor(srgbRed: 0.08, green: 0.08, blue: 0.1, alpha: 1), specular: 0.5, shininess: 0.85)
        let trim = CabinetFactory.glowMaterial(NSColor(srgbRed: 1.0, green: 0.8, blue: 0.2, alpha: 1), intensity: 1.2)
        func block(_ w: CGFloat, _ h: CGFloat, _ d: CGFloat, _ m: SCNMaterial, _ x: CGFloat, _ y: CGFloat, _ z: CGFloat) {
            let g = SCNBox(width: w, height: h, length: d, chamferRadius: 0)
            g.firstMaterial = m
            let n = SCNNode(geometry: g)
            n.position = SCNVector3(x, y, z)
            worldRoot.addChildNode(n)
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
        let counterSign = makeSign(text: "Prizes · Change", color: NSColor(srgbRed: 1.0, green: 0.8, blue: 0.2, alpha: 1), width: 4.4, doubleSided: false)
        counterSign.position = SCNVector3(cx, 3.1, cz + 0.2)
        counterSign.eulerAngles.y = CGFloat.pi
        worldRoot.addChildNode(counterSign)
        colliders.append(CGRect(x: cx - 2.1, y: cz - 0.55, width: 4.2, height: 1.9))
    }

    private func addParticles(hallHalf: CGFloat, zEnd: CGFloat) {
        // Slow purple haze near the ceiling.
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

        // Slow dust motes drifting through the light.
        let dust = SCNParticleSystem()
        dust.particleImage = ArcadeArt.dustSprite()
        dust.birthRate = 40
        dust.particleLifeSpan = 14
        dust.particleLifeSpanVariation = 4
        dust.particleSize = 0.05
        dust.particleSizeVariation = 0.025
        dust.particleColor = NSColor(srgbRed: 1.0, green: 0.95, blue: 0.85, alpha: 0.5)
        dust.particleVelocity = 0.05
        dust.particleVelocityVariation = 0.04
        dust.emittingDirection = SCNVector3(0.3, 0.15, 0.2)
        dust.spreadingAngle = 180
        dust.emitterShape = SCNBox(width: hallHalf * 2, height: 3.2, length: zEnd, chamferRadius: 0)
        dust.birthLocation = .volume
        dust.blendMode = .additive
        dust.isLightingEnabled = false
        dust.isLocal = false
        dust.loops = true
        dust.warmupDuration = 14
        dustNode.position = SCNVector3(0, 1.8, zEnd / 2)
        dustNode.addParticleSystem(dust)
    }

    // MARK: Shared procedural textures (generated once)

    private static let carpetImage: CGImage? = ArcadeArt.carpet()
    private static let carpetRoughness: CGImage? = ArcadeArt.roughnessMap(size: 256, base: 0.9, variation: 0.12, seed: 0xCA9)
    private static let tileImage: CGImage? = ArcadeArt.tileFloor()
    private static let tileRoughness: CGImage? = ArcadeArt.roughnessMap(size: 128, base: 0.62, variation: 0.12, seed: 0x711)
    private static let wallImage: CGImage? = ArcadeArt.paintedWall()

    private func makeSign(text: String, color: NSColor, width: CGFloat, doubleSided: Bool) -> SCNNode {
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
        m.emission.intensity = 1.3
        m.blendMode = .alpha
        m.writesToDepthBuffer = false
        m.isDoubleSided = doubleSided
        let g = SCNPlane(width: width, height: width / 4)
        g.firstMaterial = m
        let plane = SCNNode(geometry: g)
        plane.castsShadow = false
        plane.renderingOrder = 5

        let back = SCNBox(width: width * 0.97, height: width / 4 * 0.9, length: 0.05, chamferRadius: 0.02)
        back.firstMaterial = CabinetFactory.makeMaterial(NSColor(srgbRed: 0.06, green: 0.045, blue: 0.08, alpha: 1))
        let backNode = SCNNode(geometry: back)
        backNode.position = SCNVector3(0, 0, -0.04)
        backNode.castsShadow = false

        let root = SCNNode()
        root.addChildNode(backNode)
        root.addChildNode(plane)
        return root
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

    // MARK: Per-frame

    private func flicker(_ t: CGFloat, seed: CGFloat) -> CGFloat {
        let a = sin(t * 41.3 + seed * 7.1) * sin(t * 17.9 + seed * 3.3)
        var f = 1 - 0.03 * sin(t * 95 + seed)
        if a > 0.9 { f *= 0.55 }
        return f
    }

    func tick(dt: CGFloat, playerX: CGFloat, playerZ: CGFloat) {
        clock += dt
        for c in cabinets where c.needsTick { c.tick(dt: dt) }
        patrons.update(dt: dt, player: CGPoint(x: playerX, y: playerZ))

        // CRT shimmer: crawl the shared scanline texture by whole scanline periods (3 px of 384) and pulse it.
        if let m = CabinetFactory.overlayMaterial {
            let period: CGFloat = 3.0 / 384.0
            let off = (clock * 0.02).truncatingRemainder(dividingBy: period)
            m.diffuse.contentsTransform = SCNMatrix4MakeTranslation(0, off, 0)
            m.transparency = 0.92 + 0.06 * sin(clock * 5.3)
        }

        concourseTube?.emission.intensity = 1.2 * (1 - 0.02 * sin(clock * 90))
        guard !aisles.isEmpty else { return }
        var f: [CGFloat] = []
        for a in aisles {
            let v = flicker(clock, seed: a.seed)
            f.append(v)
            a.tube.emission.intensity = 1.4 * v
        }
        // Three real omni lights hover near the player over the nearest aisles.
        let order = aisles.indices.sorted {
            let a = aisles[$0].center, b = aisles[$1].center
            let da = (a.x - playerX) * (a.x - playerX) + (a.y - playerZ) * (a.y - playerZ)
            let db = (b.x - playerX) * (b.x - playerX) + (b.y - playerZ) * (b.y - playerZ)
            return da < db
        }
        let k = min(1, dt * 3)
        for (slot, node) in omniNodes.enumerated() {
            var tx = playerX, tz = playerZ + 2
            var intensity: CGFloat = 700
            if slot < order.count {
                let ai = order[slot]
                let c = aisles[ai].center
                tx = min(max(c.x, playerX - 7), playerX + 7)
                tz = min(max(c.y, playerZ - 7), playerZ + 7)
                if omniAisle[slot] != ai {
                    omniAisle[slot] = ai
                    node.light?.color = aisles[ai].accent.arcadeMixed(with: NSColor(srgbRed: 1, green: 0.92, blue: 0.85, alpha: 1), 0.7)
                }
                intensity = 800 * f[ai]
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
