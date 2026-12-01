import AppKit
import SceneKit

// MARK: - Look (pure data, derived from the launch seed)

struct PatronRGB: Sendable {
    var r: CGFloat, g: CGFloat, b: CGFloat
    var ns: NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: 1) }
    var cg: CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: 1) }
    func scaled(_ k: CGFloat) -> PatronRGB { PatronRGB(r: min(1, r * k), g: min(1, g * k), b: min(1, b * k)) }
}

/// One individual patron: a jacket archetype plus randomised skin, hair, accessories and build.
struct PatronLook: Sendable {
    enum Style: Int, CaseIterable, Sendable { case bomber, varsity, leather, track, hawaiian, cyber }
    enum Hair: Int, CaseIterable, Sendable { case pompadour, buzz, ponytail, cap, beanie }

    var style: Style
    var hair: Hair
    var skin: PatronRGB
    var hairColor: PatronRGB
    var body: PatronRGB          // jacket / shirt base
    var accent: PatronRGB        // trim, sleeves, stripes
    var jeans: Int               // 0 indigo, 1 black, 2 light wash, 3 grey
    var shoe: PatronRGB
    var height: CGFloat
    var build: CGFloat
    var glasses: Bool
    var headphones: Bool
    var chain: Bool
    var cigarette: Bool
    var letter: String
    var seed: UInt64

    static func plan(count: Int, seed: UInt64) -> [PatronLook] {
        var rng = ArcadeRNG(seed: seed &* 0x2545F4914F6CDD1D &+ 99)
        func pick<T>(_ a: [T]) -> T { a[Int(rng.unit() * CGFloat(a.count)) % a.count] }
        var styles = Style.allCases
        for i in stride(from: styles.count - 1, to: 0, by: -1) {
            let j = Int(rng.unit() * CGFloat(i + 1)) % (i + 1)
            styles.swapAt(i, j)
        }
        let skins: [PatronRGB] = [PatronRGB(r: 0.93, g: 0.76, b: 0.62), PatronRGB(r: 0.84, g: 0.62, b: 0.46),
                                  PatronRGB(r: 0.70, g: 0.48, b: 0.34), PatronRGB(r: 0.52, g: 0.34, b: 0.24),
                                  PatronRGB(r: 0.38, g: 0.24, b: 0.17), PatronRGB(r: 0.96, g: 0.82, b: 0.70)]
        let hairs: [PatronRGB] = [PatronRGB(r: 0.04, g: 0.035, b: 0.03), PatronRGB(r: 0.17, g: 0.10, b: 0.06),
                                  PatronRGB(r: 0.33, g: 0.20, b: 0.10), PatronRGB(r: 0.72, g: 0.55, b: 0.25),
                                  PatronRGB(r: 0.55, g: 0.55, b: 0.57), PatronRGB(r: 0.75, g: 0.15, b: 0.40)]
        let shoes: [PatronRGB] = [PatronRGB(r: 0.88, g: 0.88, b: 0.9), PatronRGB(r: 0.06, g: 0.06, b: 0.07),
                                  PatronRGB(r: 0.75, g: 0.12, b: 0.14), PatronRGB(r: 0.45, g: 0.30, b: 0.18)]
        let letters = ["L", "B", "R", "D", "K", "M"]
        var out: [PatronLook] = []
        for i in 0..<count {
            let style = styles[i % styles.count]
            var body = PatronRGB(r: 0.1, g: 0.1, b: 0.1), accent = PatronRGB(r: 0.8, g: 0.8, b: 0.8)
            switch style {
            case .bomber: body = pick([PatronRGB(r: 0.20, g: 0.24, b: 0.14), PatronRGB(r: 0.07, g: 0.07, b: 0.09), PatronRGB(r: 0.45, g: 0.24, b: 0.10)]); accent = PatronRGB(r: 0.95, g: 0.45, b: 0.10)
            case .varsity: body = pick([PatronRGB(r: 0.45, g: 0.07, b: 0.10), PatronRGB(r: 0.08, g: 0.14, b: 0.38), PatronRGB(r: 0.08, g: 0.32, b: 0.18)]); accent = PatronRGB(r: 0.90, g: 0.86, b: 0.74)
            case .leather: body = pick([PatronRGB(r: 0.05, g: 0.045, b: 0.05), PatronRGB(r: 0.22, g: 0.10, b: 0.06)]); accent = PatronRGB(r: 0.7, g: 0.7, b: 0.72)
            case .track: body = pick([PatronRGB(r: 0.10, g: 0.30, b: 0.62), PatronRGB(r: 0.70, g: 0.12, b: 0.16), PatronRGB(r: 0.10, g: 0.45, b: 0.35)]); accent = PatronRGB(r: 0.95, g: 0.95, b: 0.92)
            case .hawaiian: body = pick([PatronRGB(r: 0.05, g: 0.28, b: 0.30), PatronRGB(r: 0.05, g: 0.07, b: 0.20), PatronRGB(r: 0.30, g: 0.05, b: 0.12)]); accent = PatronRGB(r: 1.0, g: 0.55, b: 0.60)
            case .cyber: body = PatronRGB(r: 0.04, g: 0.04, b: 0.06); accent = pick([PatronRGB(r: 0.1, g: 0.95, b: 1.0), PatronRGB(r: 1.0, g: 0.15, b: 0.7)])
            }
            let hair: Hair = style == .varsity ? pick([Hair.cap, .buzz, .pompadour]) : (style == .cyber ? pick([Hair.ponytail, .beanie]) : pick(Hair.allCases))
            out.append(PatronLook(style: style, hair: hair, skin: pick(skins), hairColor: pick(hairs), body: body, accent: accent,
                                  jeans: Int(rng.unit() * 4) % 4, shoe: pick(shoes),
                                  height: rng.range(1.62, 1.88), build: rng.range(0.9, 1.18),
                                  glasses: rng.unit() < 0.35, headphones: style == .cyber || rng.unit() < 0.2,
                                  chain: style == .hawaiian || style == .bomber || rng.unit() < 0.2,
                                  cigarette: style == .leather, letter: pick(letters),
                                  seed: seed &+ UInt64(i) &* 7919))
        }
        return out
    }
}

// MARK: - Textures

struct PatronTextureSet: @unchecked Sendable {
    var jacket: EnvPBR
    var sleeve: EnvPBR
    var jeans: EnvPBR
    var face: CGImage?
    var hair: CGImage?
    var cap: CGImage?
}

enum PatronTex {
    private static func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: r, green: g, blue: b, alpha: a)
    }

    static func generate(_ look: PatronLook) -> PatronTextureSet {
        let (jacket, sleeve) = jacketPair(look)
        return PatronTextureSet(jacket: jacket, sleeve: sleeve, jeans: jeans(look), face: face(look), hair: hairTexture(look.hairColor, seed: look.seed),
                                cap: look.hair == .cap ? capTexture(look) : nil)
    }

    /// Fabric weave / leather crackle relief and roughness shared by all garments.
    private static func finish(_ cv: EnvCanvas, seed: UInt32, grainCells: Int, weave: Float, rough: Float, roughVar: Float, strength: Float,
                               emission: CGImage? = nil) -> EnvPBR {
        let w = cv.w, h = cv.h
        let g = EnvNoise.field(w: w, h: h, cellsX: grainCells, cellsY: grainCells, octaves: 2, gain: 0.6, seed: seed)
        let lum = cv.luma()
        var height = [Float](repeating: 0, count: w * h)
        var rg = [Float](repeating: 0, count: w * h)
        for i in 0..<(w * h) {
            height[i] = g[i] * weave + lum[i] * (1 - weave) * 0.6
            rg[i] = min(1, max(0.12, rough + roughVar * (g[i] - 0.5)))
        }
        cv.modulate(g, base: 0.9, gain: 0.30)
        return EnvPBR(diffuse: cv.image(), normal: EnvImage.normalMap(height: height, w: w, h: h, strength: strength),
                      roughness: EnvImage.gray(rg, w: w, h: h), emission: emission)
    }

    // MARK: Jackets

    private static func jacketPair(_ look: PatronLook) -> (EnvPBR, EnvPBR) {
        guard let t = EnvCanvas(w: 256, h: 256), let s = EnvCanvas(w: 128, h: 256) else { return (.empty, .empty) }
        var rng = ArcadeRNG(seed: look.seed &+ 1)
        let b = look.body, a = look.accent
        let T = t.ctx, S = s.ctx
        t.fill(b.r, b.g, b.b)
        var emission: CGImage?
        var rough: Float = 0.8, rv: Float = 0.3, strength: Float = 2.5, sleeveRough: Float = 0.8
        // Shared rib hem and collar on the torso.
        func ribs(_ ctx: CGContext, col: CGColor, width: CGFloat, hemH: CGFloat, topH: CGFloat) {
            ctx.setFillColor(col)
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: hemH))
            ctx.fill(CGRect(x: 0, y: 256 - topH, width: width, height: topH))
            ctx.setStrokeColor(c(0, 0, 0, 0.30))
            ctx.setLineWidth(1)
            var x: CGFloat = 0
            while x < width {
                ctx.move(to: CGPoint(x: x, y: 0)); ctx.addLine(to: CGPoint(x: x, y: hemH))
                ctx.move(to: CGPoint(x: x, y: 256 - topH)); ctx.addLine(to: CGPoint(x: x, y: 256))
                x += 4
            }
            ctx.strokePath()
        }
        func zipper(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat, col: CGColor) {
            T.setStrokeColor(col)
            T.setLineWidth(3)
            T.move(to: CGPoint(x: x0, y: y0)); T.addLine(to: CGPoint(x: x1, y: y1))
            T.strokePath()
            T.setStrokeColor(c(0, 0, 0, 0.5))
            T.setLineWidth(1)
            T.setLineDash(phase: 0, lengths: [2, 2])
            T.move(to: CGPoint(x: x0, y: y0)); T.addLine(to: CGPoint(x: x1, y: y1))
            T.strokePath()
            T.setLineDash(phase: 0, lengths: [])
        }
        s.fill(b.r, b.g, b.b)
        switch look.style {
        case .bomber:
            ribs(T, col: a.scaled(0.45).cg, width: 256, hemH: 30, topH: 22)
            ribs(S, col: a.scaled(0.45).cg, width: 128, hemH: 22, topH: 22)
            T.setFillColor(a.cg)
            T.fill(CGRect(x: 0, y: 30, width: 256, height: 3))
            // Slash pockets, flight patch, sleeve pocket on the sleeve.
            T.setStrokeColor(c(0, 0, 0, 0.5)); T.setLineWidth(2)
            for x in [60.0, 196.0] { T.move(to: CGPoint(x: x - 18, y: 78)); T.addLine(to: CGPoint(x: x + 14, y: 100)) }
            T.strokePath()
            T.setFillColor(c(0.85, 0.80, 0.55)); T.fill(CGRect(x: 156, y: 168, width: 34, height: 22))
            T.setFillColor(c(0.1, 0.1, 0.1)); T.fill(CGRect(x: 160, y: 172, width: 26, height: 14))
            S.setFillColor(a.cg); S.fill(CGRect(x: 40, y: 120, width: 44, height: 7))
            zipper(128, 30, 128, 236, col: c(0.75, 0.75, 0.7))
            rough = 0.38; rv = 0.25; sleeveRough = 0.38
        case .varsity:
            ribs(T, col: a.cg, width: 256, hemH: 28, topH: 24)
            T.setFillColor(look.body.scaled(0.7).cg); T.fill(CGRect(x: 0, y: 24, width: 256, height: 3))
            // Wool body, leather sleeves (accent colour).
            s.fill(a.r, a.g, a.b)
            ribs(S, col: b.cg, width: 128, hemH: 24, topH: 24)
            S.setFillColor(c(0, 0, 0, 0.12)); S.fill(CGRect(x: 0, y: 0, width: 4, height: 256))
            // Big chenille letter on the left chest (outline in the sleeve colour).
            let f = ArcadeArt.font(size: 110, weight: .black, rounded: false)
            T.saveGState()
            T.setShadow(offset: CGSize(width: 2, height: -2), blur: 3, color: c(0, 0, 0, 0.6))
            ArcadeArt.drawText(look.letter, in: CGRect(x: 140, y: 108, width: 80, height: 110), ctx: T, font: f, color: a.ns)
            T.restoreGState()
            T.setFillColor(a.cg)
            for k in 0..<6 { T.fillEllipse(in: CGRect(x: 125, y: 40 + CGFloat(k) * 32, width: 6, height: 6)) }   // snaps
            rough = 0.9; rv = 0.15; strength = 3.2; sleeveRough = 0.45
        case .leather:
            ribs(T, col: b.scaled(0.8).cg, width: 256, hemH: 14, topH: 0)
            // Asymmetric biker zipper, lapels, belt, epaulettes.
            zipper(150, 30, 96, 236, col: c(0.7, 0.7, 0.72))
            T.setStrokeColor(c(0, 0, 0, 0.5)); T.setLineWidth(2)
            T.move(to: CGPoint(x: 96, y: 236)); T.addLine(to: CGPoint(x: 52, y: 180)); T.addLine(to: CGPoint(x: 110, y: 150))
            T.move(to: CGPoint(x: 150, y: 236)); T.addLine(to: CGPoint(x: 190, y: 190)); T.addLine(to: CGPoint(x: 140, y: 150))
            T.strokePath()
            T.setFillColor(c(0.03, 0.03, 0.03)); T.fill(CGRect(x: 0, y: 50, width: 256, height: 16))
            T.setFillColor(c(0.8, 0.75, 0.5)); T.fill(CGRect(x: 118, y: 52, width: 20, height: 12))
            for x in stride(from: 12.0, to: 256.0, by: 22.0) {
                T.setFillColor(c(0.75, 0.75, 0.78)); T.fillEllipse(in: CGRect(x: x, y: 238, width: 5, height: 5))
            }
            // Highlights and cracking.
            for _ in 0..<70 {
                let x = rng.unit() * 256, y = rng.unit() * 256
                EnvDraw.line(T, from: CGPoint(x: x, y: y), to: CGPoint(x: x + rng.range(-14, 14), y: y + rng.range(-10, 10)), width: 1,
                             color: c(1, 1, 1, rng.range(0.04, 0.14)))
            }
            for x in [30.0, 80.0] { S.setFillColor(c(0.7, 0.7, 0.72)); S.fill(CGRect(x: x, y: 230, width: 3, height: 20)) }
            rough = 0.34; rv = 0.55; strength = 3.8; sleeveRough = 0.34
        case .track:
            ribs(T, col: b.scaled(0.8).cg, width: 256, hemH: 22, topH: 26)
            // Colour-blocked chest, two side stripes, crest.
            T.setFillColor(a.cg); T.fill(CGRect(x: 0, y: 150, width: 256, height: 8))
            T.setFillColor(look.body.scaled(0.65).cg); T.fill(CGRect(x: 0, y: 158, width: 256, height: 80))
            T.setFillColor(a.cg)
            T.fill(CGRect(x: 16, y: 22, width: 8, height: 130)); T.fill(CGRect(x: 30, y: 22, width: 4, height: 130))
            T.fill(CGRect(x: 232, y: 22, width: 8, height: 130)); T.fill(CGRect(x: 222, y: 22, width: 4, height: 130))
            T.setFillColor(a.cg); T.fillEllipse(in: CGRect(x: 150, y: 178, width: 26, height: 26))
            T.setFillColor(b.cg); T.fillEllipse(in: CGRect(x: 156, y: 184, width: 14, height: 14))
            zipper(128, 22, 128, 238, col: c(0.85, 0.85, 0.85))
            S.setFillColor(a.cg); S.fill(CGRect(x: 36, y: 0, width: 8, height: 256)); S.fill(CGRect(x: 52, y: 0, width: 4, height: 256))
            ribs(S, col: b.scaled(0.8).cg, width: 128, hemH: 0, topH: 22)
            rough = 0.6; rv = 0.2; strength = 2.0; sleeveRough = 0.6
        case .hawaiian:
            // Floral print over a dark base.
            for _ in 0..<26 {
                let x = rng.unit() * 256, y = rng.unit() * 256, r = rng.range(14, 26)
                let petal: CGColor = [c(1.0, 0.45, 0.55), c(1.0, 0.85, 0.25), c(0.95, 0.95, 0.9), c(1.0, 0.6, 0.2)][Int(rng.unit() * 4) % 4]
                for k in 0..<5 {
                    let ang = CGFloat(k) * .pi * 2 / 5 + rng.range(0, 0.2)
                    T.setFillColor(petal)
                    T.fillEllipse(in: CGRect(x: x + cos(ang) * r * 0.55 - r * 0.38, y: y + sin(ang) * r * 0.55 - r * 0.38, width: r * 0.76, height: r * 0.76))
                }
                T.setFillColor(c(0.9, 0.2, 0.15)); T.fillEllipse(in: CGRect(x: x - 3, y: y - 3, width: 6, height: 6))
                for k in 0..<3 {
                    T.saveGState()
                    T.translateBy(x: x, y: y)
                    T.rotate(by: CGFloat(k) * 2.1 + rng.range(0, 1))
                    T.setFillColor(c(0.10, 0.45, 0.22, 0.9))
                    T.fillEllipse(in: CGRect(x: r * 0.9, y: -4, width: r * 1.1, height: 8))
                    T.restoreGState()
                }
            }
            // Open collar V and white buttons.
            T.setFillColor(look.skin.cg)
            T.move(to: CGPoint(x: 100, y: 256)); T.addLine(to: CGPoint(x: 156, y: 256)); T.addLine(to: CGPoint(x: 128, y: 182)); T.closePath()
            T.fillPath()
            T.setFillColor(c(0.95, 0.95, 0.9))
            for k in 0..<5 { T.fillEllipse(in: CGRect(x: 125, y: 30 + CGFloat(k) * 28, width: 6, height: 6)) }
            s.fill(b.r, b.g, b.b)
            for _ in 0..<10 {
                S.setFillColor(c(1.0, 0.55, 0.55, 0.9)); S.fillEllipse(in: CGRect(x: rng.unit() * 128, y: rng.unit() * 256, width: 16, height: 16))
            }
            rough = 0.85; rv = 0.15; strength = 1.6
        case .cyber:
            // Techwear: hex mesh, emissive piping.
            T.setStrokeColor(c(0.2, 0.2, 0.26, 0.5)); T.setLineWidth(1)
            for row in 0..<16 { for col in 0..<12 {
                let cx = CGFloat(col) * 22 + (row % 2 == 0 ? 0 : 11), cy = CGFloat(row) * 17
                T.addEllipse(in: CGRect(x: cx - 6, y: cy - 6, width: 12, height: 12))
            } }
            T.strokePath()
            ribs(T, col: c(0.02, 0.02, 0.03), width: 256, hemH: 24, topH: 30)
            guard let e = EnvCanvas(w: 256, h: 256), let es = EnvCanvas(w: 128, h: 256) else { break }
            e.fill(0, 0, 0)
            es.fill(0, 0, 0)
            let glow = a.cg, E = e.ctx, ES = es.ctx
            for (ctx, W) in [(E, 256.0), (ES, 128.0)] {
                ctx.setStrokeColor(glow); ctx.setLineWidth(3); ctx.setLineCap(.round)
                ctx.setShadow(offset: .zero, blur: 6, color: glow)
                _ = W
            }
            E.move(to: CGPoint(x: 112, y: 24)); E.addLine(to: CGPoint(x: 112, y: 226))
            E.move(to: CGPoint(x: 144, y: 24)); E.addLine(to: CGPoint(x: 144, y: 226))
            E.move(to: CGPoint(x: 60, y: 200)); E.addLine(to: CGPoint(x: 100, y: 150)); E.addLine(to: CGPoint(x: 112, y: 150))
            E.move(to: CGPoint(x: 196, y: 200)); E.addLine(to: CGPoint(x: 156, y: 150)); E.addLine(to: CGPoint(x: 144, y: 150))
            E.move(to: CGPoint(x: 0, y: 26)); E.addLine(to: CGPoint(x: 256, y: 26))
            E.strokePath()
            ES.move(to: CGPoint(x: 64, y: 0)); ES.addLine(to: CGPoint(x: 64, y: 256))
            ES.move(to: CGPoint(x: 0, y: 236)); ES.addLine(to: CGPoint(x: 128, y: 236))
            ES.strokePath()
            // The same lines tint the diffuse so the piping is bright even unlit.
            T.setStrokeColor(a.scaled(0.6).cg); T.setLineWidth(2)
            T.move(to: CGPoint(x: 112, y: 24)); T.addLine(to: CGPoint(x: 112, y: 226)); T.move(to: CGPoint(x: 144, y: 24)); T.addLine(to: CGPoint(x: 144, y: 226))
            T.strokePath()
            let sleeveEmission = es.image()
            emission = e.image()
            rough = 0.5; rv = 0.4; strength = 2.2; sleeveRough = 0.5
            let jt = finish(t, seed: look.seed32, grainCells: 64, weave: 0.7, rough: rough, roughVar: rv, strength: strength, emission: emission)
            let js = finish(s, seed: look.seed32 &+ 3, grainCells: 48, weave: 0.7, rough: sleeveRough, roughVar: rv, strength: strength, emission: sleeveEmission)
            return (jt, js)
        }
        let jt = finish(t, seed: look.seed32, grainCells: 64, weave: 0.7, rough: rough, roughVar: rv, strength: strength)
        let js = finish(s, seed: look.seed32 &+ 3, grainCells: 48, weave: 0.7, rough: sleeveRough, roughVar: rv, strength: strength)
        return (jt, js)
    }

    // MARK: Jeans (128 x 256: u around the leg, v from ankle (0) to hip (1))

    private static func jeans(_ look: PatronLook) -> EnvPBR {
        guard let cv = EnvCanvas(w: 128, h: 256) else { return .empty }
        var rng = ArcadeRNG(seed: look.seed &+ 2)
        let ctx = cv.ctx
        let base: [(CGFloat, CGFloat, CGFloat)] = [(0.10, 0.15, 0.30), (0.045, 0.045, 0.05), (0.30, 0.42, 0.58), (0.22, 0.22, 0.24)]
        let p = base[look.jeans % 4]
        cv.fill(p.0, p.1, p.2)
        // Fades: whiskers at the hip, honeycombs behind the knee, a pale thigh.
        EnvDraw.blotch(ctx, cx: 64, cy: 190, rx: 40, ry: 50, color: c(0.8, 0.85, 1, 0.20), blur: 18)
        EnvDraw.blotch(ctx, cx: 64, cy: 100, rx: 36, ry: 22, color: c(0.8, 0.85, 1, 0.16), blur: 14)
        for _ in 0..<14 {
            let y = rng.range(190, 250), x = rng.range(10, 118)
            EnvDraw.line(ctx, from: CGPoint(x: x, y: y), to: CGPoint(x: x + rng.range(10, 30), y: y - rng.range(2, 8)), width: 1.4, color: c(0.9, 0.92, 1, 0.16))
        }
        // Seams with orange top-stitching, worn hem.
        ctx.setFillColor(c(0, 0, 0, 0.25)); ctx.fill(CGRect(x: 0, y: 0, width: 3, height: 256)); ctx.fill(CGRect(x: 62, y: 0, width: 3, height: 256))
        ctx.setFillColor(c(0.85, 0.55, 0.2, 0.6)); ctx.fill(CGRect(x: 6, y: 0, width: 1, height: 256)); ctx.fill(CGRect(x: 69, y: 0, width: 1, height: 256))
        ctx.setFillColor(c(0.7, 0.7, 0.7, 0.35)); ctx.fill(CGRect(x: 0, y: 0, width: 128, height: 6))
        if look.jeans != 1 && rng.unit() < 0.5 {      // a rip across the knee
            ctx.setFillColor(c(0.75, 0.7, 0.62)); ctx.fill(CGRect(x: 36, y: 124, width: 30, height: 8))
            ctx.setFillColor(c(0.15, 0.1, 0.08, 0.7)); ctx.fill(CGRect(x: 40, y: 126, width: 22, height: 4))
        }
        // Twill weave in the relief.
        let w = cv.w, h = cv.h
        let weave = EnvNoise.field(w: w, h: h, cellsX: 64, cellsY: 128, octaves: 2, gain: 0.7, seed: look.seed32 &+ 5)
        var height = [Float](repeating: 0, count: w * h)
        for ry in 0..<h { for x in 0..<w { height[ry * w + x] = weave[ry * w + x] * 0.6 + Float((x + ry) % 4) * 0.1 } }
        cv.modulate(weave, base: 0.9, gain: 0.35)
        return EnvPBR(diffuse: cv.image(), normal: EnvImage.normalMap(height: height, w: w, h: h, strength: 2.4),
                      roughness: EnvImage.gray([Float](repeating: 0.85, count: w * h), w: w, h: h))
    }

    // MARK: Face (512 x 256, front at u = 0.5, chin v = 0 at the bottom)

    private static func face(_ look: PatronLook) -> CGImage? {
        guard let cv = EnvCanvas(w: 512, h: 256) else { return nil }
        var rng = ArcadeRNG(seed: look.seed &+ 4)
        let ctx = cv.ctx
        let s = look.skin
        cv.fill(s.r, s.g, s.b)
        // Soft shading: darker jaw and temples, warm cheeks.
        EnvDraw.blotch(ctx, cx: 256, cy: 20, rx: 120, ry: 40, color: c(0, 0, 0, 0.18), blur: 30)
        EnvDraw.blotch(ctx, cx: 224, cy: 110, rx: 26, ry: 18, color: c(0.9, 0.3, 0.25, 0.14), blur: 14)
        EnvDraw.blotch(ctx, cx: 288, cy: 110, rx: 26, ry: 18, color: c(0.9, 0.3, 0.25, 0.14), blur: 14)
        // Eyes.
        for dx in [-34.0, 34.0] {
            let cx = 256 + CGFloat(dx), cy: CGFloat = 150
            ctx.setFillColor(c(0.95, 0.94, 0.92)); ctx.fillEllipse(in: CGRect(x: cx - 13, y: cy - 7, width: 26, height: 14))
            let iris: CGColor = [c(0.22, 0.14, 0.08), c(0.10, 0.25, 0.40), c(0.15, 0.30, 0.15)][Int(look.seed % 3)]
            ctx.setFillColor(iris); ctx.fillEllipse(in: CGRect(x: cx - 6, y: cy - 6, width: 12, height: 12))
            ctx.setFillColor(c(0, 0, 0)); ctx.fillEllipse(in: CGRect(x: cx - 3, y: cy - 3, width: 6, height: 6))
            ctx.setStrokeColor(c(0.08, 0.04, 0.03, 0.8)); ctx.setLineWidth(2.2)
            ctx.strokeEllipse(in: CGRect(x: cx - 13, y: cy - 7, width: 26, height: 14))
            // Brows.
            let hc = look.hairColor.scaled(0.8).cg
            EnvDraw.line(ctx, from: CGPoint(x: cx - 15, y: cy + 17), to: CGPoint(x: cx + 14, y: cy + 21 + (dx < 0 ? 1 : -1)), width: 5, color: hc)
        }
        // Nose shadow, nostrils, mouth.
        EnvDraw.blotch(ctx, cx: 256, cy: 112, rx: 7, ry: 20, color: c(0, 0, 0, 0.14), blur: 8)
        ctx.setFillColor(c(0.15, 0.06, 0.05, 0.6))
        ctx.fillEllipse(in: CGRect(x: 246, y: 98, width: 6, height: 4)); ctx.fillEllipse(in: CGRect(x: 260, y: 98, width: 6, height: 4))
        ctx.setFillColor(c(min(1, s.r * 0.78), s.g * 0.5, s.b * 0.5))
        ctx.fill(CGRect(x: 238, y: 66, width: 36, height: 7))
        ctx.setStrokeColor(c(0.2, 0.06, 0.05, 0.8)); ctx.setLineWidth(1.6)
        ctx.move(to: CGPoint(x: 238, y: 70)); ctx.addLine(to: CGPoint(x: 274, y: 70)); ctx.strokePath()
        // Stubble or freckles.
        let stubble = rng.unit() < 0.5
        for _ in 0..<(stubble ? 900 : 160) {
            let x = 200 + rng.unit() * 112, y = stubble ? rng.range(10, 80) : rng.range(100, 140)
            ctx.setFillColor(stubble ? c(0, 0, 0, 0.12) : c(0.5, 0.25, 0.12, 0.35))
            ctx.fill(CGRect(x: x, y: y, width: 1.4, height: 1.4))
        }
        let skinNoise = EnvNoise.field(w: 512, h: 256, cellsX: 48, cellsY: 24, octaves: 3, gain: 0.55, seed: look.seed32 &+ 6)
        cv.modulate(skinNoise, base: 0.96, gain: 0.14)
        return cv.image()
    }

    private static func hairTexture(_ col: PatronRGB, seed: UInt64) -> CGImage? {
        guard let cv = EnvCanvas(w: 128, h: 128) else { return nil }
        var rng = ArcadeRNG(seed: seed &+ 8)
        cv.fill(col.r, col.g, col.b)
        for _ in 0..<420 {
            let x = rng.unit() * 128, y = rng.unit() * 128, len = rng.range(18, 60)
            let k: CGFloat = rng.unit() < 0.5 ? 1.35 : 0.65
            EnvDraw.line(cv.ctx, from: CGPoint(x: x, y: y), to: CGPoint(x: x + rng.range(-3, 3), y: y + len), width: 1.2,
                         color: c(min(1, col.r * k + 0.04), min(1, col.g * k + 0.04), min(1, col.b * k + 0.04), 0.5))
        }
        return cv.image()
    }

    private static func capTexture(_ look: PatronLook) -> CGImage? {
        guard let cv = EnvCanvas(w: 128, h: 128) else { return nil }
        let b = look.accent.scaled(0.9)
        cv.fill(b.r, b.g, b.b)
        cv.ctx.setStrokeColor(c(0, 0, 0, 0.3)); cv.ctx.setLineWidth(1.5)
        for k in 0..<6 { cv.ctx.move(to: CGPoint(x: 64 + CGFloat(k - 3) * 6, y: 128)); cv.ctx.addLine(to: CGPoint(x: CGFloat(k) * 25.6, y: 0)) }
        cv.ctx.strokePath()
        cv.ctx.setFillColor(c(0.95, 0.95, 0.9)); cv.ctx.fillEllipse(in: CGRect(x: 52, y: 52, width: 24, height: 24))
        let noise = EnvNoise.field(w: 128, h: 128, cellsX: 32, cellsY: 32, octaves: 2, gain: 0.5, seed: look.seed32 &+ 9)
        cv.modulate(noise, base: 0.95, gain: 0.2)
        return cv.image()
    }
}

extension PatronLook {
    var seed32: UInt32 { UInt32(truncatingIfNeeded: seed ^ (seed >> 32)) }
}
