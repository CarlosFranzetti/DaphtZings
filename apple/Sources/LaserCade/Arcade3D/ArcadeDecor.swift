import AppKit
import SceneKit

/// Procedural dressing art for the 3D arcade: grimy carpet and walls, original fake posters, exit sign,
/// vent grille, floor chevrons. Pure Core Graphics, nonisolated, generated once off the main thread.
/// Everything is original; the poster titles are invented.
enum ArcadeDecor {
    static let posterTitles: [(String, String)] = [
        ("HIGH SCORE NIGHT", "FRI · 8PM"),
        ("LASER LEAGUE", "SEASON 3"),
        ("TOKENS 4 FOR $1", "TODAY ONLY"),
        ("INSERT COIN", "PLAYER 1 READY"),
        ("GALAXY GRAND PRIX", "RACE THE STARS"),
        ("PIXEL PIRATES", "ALL AGES"),
        ("TURBO ZONE", "NEW CABINETS"),
        ("DISC DUEL", "FINAL ROUND"),
        ("MIDNIGHT MADNESS", "OPEN TIL 2AM"),
        ("BEAT THE CLOCK", "TEAM TOURNEY"),
        ("NO RE-ENTRY", "KEEP YOUR STAMP"),
        ("WORLD TOUR '94", "LIVE ON SCREEN")
    ]
    static var posterCount: Int { posterTitles.count }

    // MARK: Grimy carpet

    static func grimyCarpet() -> CGImage? {
        let size = 512
        guard let base = ArcadeArt.carpet(size: size) else { return nil }
        var rng = ArcadeRNG(seed: 0x6A1)
        return ArcadeArt.bitmap(size, size) { ctx in
            let S = CGFloat(size)
            ctx.draw(base, in: CGRect(x: 0, y: 0, width: S, height: S))
            // Darken and desaturate toward a dingy brown-black.
            ctx.setFillColor(CGColor(srgbRed: 0.02, green: 0.015, blue: 0.02, alpha: 0.52))
            ctx.fill(CGRect(x: 0, y: 0, width: S, height: S))
            // Stains: soft blotches (wrapped so the tile stays seamless).
            for _ in 0..<26 {
                let cx = rng.unit() * S, cy = rng.unit() * S
                let r = rng.range(20, 90)
                let kind = rng.unit()
                let col: CGColor
                if kind < 0.5 {
                    col = CGColor(srgbRed: 0.05, green: 0.03, blue: 0.02, alpha: rng.range(0.25, 0.5))
                } else if kind < 0.8 {
                    col = CGColor(srgbRed: 0.20, green: 0.11, blue: 0.04, alpha: rng.range(0.18, 0.34))
                } else {
                    col = CGColor(srgbRed: 0.32, green: 0.30, blue: 0.40, alpha: rng.range(0.06, 0.12))
                }
                for ox in [-S, 0, S] {
                    for oy in [-S, 0, S] {
                        ctx.saveGState()
                        ctx.setShadow(offset: .zero, blur: r * 0.6, color: col)
                        ctx.setFillColor(col)
                        ctx.fillEllipse(in: CGRect(x: cx + ox - r * 0.5, y: cy + oy - r * 0.36, width: r, height: r * 0.72))
                        ctx.restoreGState()
                    }
                }
            }
            // Gum dots and cigarette burns.
            for _ in 0..<48 {
                let cx = rng.unit() * S, cy = rng.unit() * S, r = rng.range(1.5, 3.5)
                let gum = rng.unit() < 0.6
                ctx.setFillColor(gum ? CGColor(gray: 0.35, alpha: 0.55) : CGColor(gray: 0.0, alpha: 0.7))
                ctx.fillEllipse(in: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
            }
            // Worn traffic lanes: lighter, scuffed streaks.
            for _ in 0..<16 {
                let cx = rng.unit() * S, cy = rng.unit() * S
                let len = rng.range(60, 180), ang = rng.range(-0.3, 0.3)
                ctx.saveGState()
                ctx.translateBy(x: cx, y: cy)
                ctx.rotate(by: ang)
                ctx.setStrokeColor(CGColor(srgbRed: 0.5, green: 0.46, blue: 0.5, alpha: rng.range(0.03, 0.07)))
                ctx.setLineWidth(rng.range(6, 18))
                ctx.setLineCap(.round)
                ctx.move(to: CGPoint(x: -len / 2, y: 0))
                ctx.addLine(to: CGPoint(x: len / 2, y: 0))
                ctx.strokePath()
                ctx.restoreGState()
            }
        }
    }

    // MARK: Grimy wall

    static func grimyWall() -> CGImage? {
        let size = 512
        guard let base = ArcadeArt.paintedWall() else { return nil }
        var rng = ArcadeRNG(seed: 0x6B2)
        return ArcadeArt.bitmap(size, size) { ctx in
            let S = CGFloat(size)
            let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
            ctx.draw(base, in: CGRect(x: 0, y: 0, width: S, height: S))
            ctx.setFillColor(CGColor(srgbRed: 0.03, green: 0.02, blue: 0.03, alpha: 0.38))
            ctx.fill(CGRect(x: 0, y: 0, width: S, height: S))
            // Heavy dirt near the floor.
            if let g = CGGradient(colorsSpace: cs,
                                  colors: [CGColor(srgbRed: 0.02, green: 0.015, blue: 0.01, alpha: 0.85),
                                           CGColor(srgbRed: 0.02, green: 0.015, blue: 0.01, alpha: 0)] as CFArray,
                                  locations: [0, 1]) {
                ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: 230), options: [])
            }
            // Water stains: long vertical streaks running down from the top, with darker tide marks.
            for _ in 0..<22 {
                let x = rng.unit() * S, w = rng.range(6, 30)
                let top = S - rng.range(0, 40)
                let h = rng.range(120, 420)
                let alpha = rng.range(0.10, 0.26)
                if let g = CGGradient(colorsSpace: cs,
                                      colors: [CGColor(srgbRed: 0.12, green: 0.08, blue: 0.03, alpha: alpha),
                                               CGColor(srgbRed: 0.12, green: 0.08, blue: 0.03, alpha: 0)] as CFArray,
                                      locations: [0, 1]) {
                    ctx.saveGState()
                    ctx.clip(to: CGRect(x: x, y: top - h, width: w, height: h))
                    ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: top), end: CGPoint(x: 0, y: top - h), options: [])
                    ctx.restoreGState()
                }
                ctx.setFillColor(CGColor(srgbRed: 0.08, green: 0.05, blue: 0.02, alpha: alpha * 0.8))
                ctx.fill(CGRect(x: x, y: top - h, width: w, height: 2))
            }
            // Scuffs and handprints low on the wall.
            for _ in 0..<70 {
                let x = rng.unit() * S, y = rng.range(0, 260)
                let len = rng.range(8, 46), ang = rng.range(-0.8, 0.8)
                ctx.saveGState()
                ctx.translateBy(x: x, y: y)
                ctx.rotate(by: ang)
                let light = rng.unit() < 0.4
                ctx.setStrokeColor(light ? CGColor(gray: 0.75, alpha: rng.range(0.04, 0.12)) : CGColor(gray: 0, alpha: rng.range(0.1, 0.28)))
                ctx.setLineWidth(rng.range(1.5, 5))
                ctx.setLineCap(.round)
                ctx.move(to: .zero)
                ctx.addLine(to: CGPoint(x: len, y: 0))
                ctx.strokePath()
                ctx.restoreGState()
            }
            // Big blotches of grime.
            for _ in 0..<18 {
                let cx = rng.unit() * S, cy = rng.range(0, 360), r = rng.range(30, 100)
                let col = CGColor(srgbRed: 0.02, green: 0.015, blue: 0.015, alpha: 0.22)
                ctx.saveGState()
                ctx.setShadow(offset: .zero, blur: r * 0.6, color: col)
                ctx.setFillColor(col)
                ctx.fillEllipse(in: CGRect(x: cx - r / 2, y: cy - r / 2, width: r, height: r * 0.8))
                ctx.restoreGState()
            }
        }
    }

    // MARK: Posters (256 x 384)

    static func poster(index: Int) -> CGImage? {
        let (title, sub) = posterTitles[index % posterTitles.count]
        var rng = ArcadeRNG(seed: 0x7057 &+ UInt64(index) &* 977)
        let palettes: [(CGColor, CGColor, CGColor)] = [
            (CGColor(srgbRed: 0.10, green: 0.04, blue: 0.30, alpha: 1), CGColor(srgbRed: 1.0, green: 0.25, blue: 0.60, alpha: 1), CGColor(srgbRed: 1.0, green: 0.90, blue: 0.20, alpha: 1)),
            (CGColor(srgbRed: 0.02, green: 0.18, blue: 0.22, alpha: 1), CGColor(srgbRed: 0.10, green: 0.90, blue: 0.85, alpha: 1), CGColor(srgbRed: 1.0, green: 0.45, blue: 0.10, alpha: 1)),
            (CGColor(srgbRed: 0.30, green: 0.04, blue: 0.06, alpha: 1), CGColor(srgbRed: 1.0, green: 0.80, blue: 0.15, alpha: 1), CGColor(srgbRed: 0.95, green: 0.95, blue: 0.95, alpha: 1)),
            (CGColor(srgbRed: 0.05, green: 0.10, blue: 0.35, alpha: 1), CGColor(srgbRed: 0.35, green: 0.95, blue: 0.35, alpha: 1), CGColor(srgbRed: 1.0, green: 0.30, blue: 0.40, alpha: 1)),
            (CGColor(srgbRed: 0.06, green: 0.06, blue: 0.08, alpha: 1), CGColor(srgbRed: 0.95, green: 0.35, blue: 0.10, alpha: 1), CGColor(srgbRed: 0.95, green: 0.90, blue: 0.75, alpha: 1)),
            (CGColor(srgbRed: 0.20, green: 0.05, blue: 0.28, alpha: 1), CGColor(srgbRed: 0.20, green: 0.85, blue: 1.0, alpha: 1), CGColor(srgbRed: 1.0, green: 0.55, blue: 0.85, alpha: 1))
        ]
        let pal = palettes[index % palettes.count]
        return ArcadeArt.bitmap(256, 384) { ctx in
            let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
            let W: CGFloat = 256, H: CGFloat = 384
            ctx.setFillColor(pal.0)
            ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
            // Bold shapes: sunburst rays, a big disc, triangles, stripes.
            let centre = CGPoint(x: W / 2, y: H * 0.62)
            ctx.saveGState()
            ctx.clip(to: CGRect(x: 0, y: 0, width: W, height: H))
            let rays = 14 + (index % 3) * 4
            for r in 0..<rays where r % 2 == 0 {
                let a0 = CGFloat(r) / CGFloat(rays) * .pi * 2
                let a1 = CGFloat(r + 1) / CGFloat(rays) * .pi * 2
                ctx.setFillColor(pal.1.copy(alpha: 0.28) ?? pal.1)
                ctx.move(to: centre)
                ctx.addLine(to: CGPoint(x: centre.x + cos(a0) * 500, y: centre.y + sin(a0) * 500))
                ctx.addLine(to: CGPoint(x: centre.x + cos(a1) * 500, y: centre.y + sin(a1) * 500))
                ctx.closePath()
                ctx.fillPath()
            }
            ctx.restoreGState()
            let discR = rng.range(52, 76)
            ctx.setFillColor(pal.2)
            ctx.fillEllipse(in: CGRect(x: centre.x - discR, y: centre.y - discR, width: discR * 2, height: discR * 2))
            ctx.setFillColor(pal.0)
            ctx.fillEllipse(in: CGRect(x: centre.x - discR * 0.62, y: centre.y - discR * 0.62, width: discR * 1.24, height: discR * 1.24))
            ctx.setFillColor(pal.1)
            switch index % 3 {
            case 0:
                ctx.move(to: CGPoint(x: centre.x - 30, y: centre.y - 24))
                ctx.addLine(to: CGPoint(x: centre.x + 34, y: centre.y))
                ctx.addLine(to: CGPoint(x: centre.x - 30, y: centre.y + 26))
                ctx.closePath()
                ctx.fillPath()
            case 1:
                ctx.fill(CGRect(x: centre.x - 26, y: centre.y - 26, width: 52, height: 52))
            default:
                ctx.fillEllipse(in: CGRect(x: centre.x - 24, y: centre.y - 24, width: 48, height: 48))
            }
            // Chunky stripes across the lower third.
            for k in 0..<5 {
                ctx.setFillColor(k % 2 == 0 ? pal.1 : pal.2)
                ctx.fill(CGRect(x: 0, y: 120 + CGFloat(k) * 7, width: W, height: 4))
            }
            // Title band.
            ctx.setFillColor(CGColor(gray: 0, alpha: 0.55))
            ctx.fill(CGRect(x: 0, y: 24, width: W, height: 92))
            let f = ArcadeArt.fittedFont(title, maxWidth: 220, maxSize: 34, weight: .black, rounded: true)
            ArcadeArt.drawText(title, in: CGRect(x: 10, y: 62, width: 236, height: 44), ctx: ctx, font: f, color: NSColor(cgColor: pal.2) ?? .white)
            let f2 = ArcadeArt.fittedFont(sub, maxWidth: 200, maxSize: 16, weight: .bold, rounded: true)
            ArcadeArt.drawText(sub, in: CGRect(x: 10, y: 34, width: 236, height: 24), ctx: ctx, font: f2, color: .white)
            // Inset border.
            ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.8))
            ctx.setLineWidth(4)
            ctx.stroke(CGRect(x: 6, y: 6, width: W - 12, height: H - 12))
            // Creases and age.
            for _ in 0..<5 {
                let y = rng.range(40, H - 40)
                ctx.setStrokeColor(CGColor(gray: rng.unit() < 0.5 ? 1 : 0, alpha: rng.range(0.06, 0.16)))
                ctx.setLineWidth(1.4)
                ctx.move(to: CGPoint(x: 0, y: y))
                ctx.addLine(to: CGPoint(x: W, y: y + rng.range(-10, 10)))
                ctx.strokePath()
            }
            ctx.setFillColor(CGColor(srgbRed: 0.18, green: 0.12, blue: 0.05, alpha: 0.18))
            ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))

            // Peeling corner on most posters: cut it away and draw the curled paper back.
            if index % 4 != 3 {
                let corner = index % 4        // 0 BR, 1 TR, 2 BL
                let s: CGFloat = 54
                let p0: CGPoint, p1: CGPoint, p2: CGPoint, back: CGPoint
                switch corner {
                case 0:
                    p0 = CGPoint(x: W, y: s); p1 = CGPoint(x: W - s, y: 0); p2 = CGPoint(x: W, y: 0); back = CGPoint(x: W - s * 0.62, y: s * 0.62)
                case 1:
                    p0 = CGPoint(x: W, y: H - s); p1 = CGPoint(x: W - s, y: H); p2 = CGPoint(x: W, y: H); back = CGPoint(x: W - s * 0.62, y: H - s * 0.62)
                default:
                    p0 = CGPoint(x: 0, y: s); p1 = CGPoint(x: s, y: 0); p2 = CGPoint(x: 0, y: 0); back = CGPoint(x: s * 0.62, y: s * 0.62)
                }
                ctx.saveGState()
                ctx.setBlendMode(.clear)
                ctx.move(to: p0); ctx.addLine(to: p1); ctx.addLine(to: p2); ctx.closePath()
                ctx.fillPath()
                ctx.restoreGState()
                ctx.saveGState()
                ctx.setShadow(offset: CGSize(width: 0, height: -2), blur: 5, color: CGColor(gray: 0, alpha: 0.6))
                ctx.setFillColor(CGColor(srgbRed: 0.86, green: 0.84, blue: 0.78, alpha: 1))
                ctx.move(to: p0); ctx.addLine(to: p1); ctx.addLine(to: back); ctx.closePath()
                ctx.fillPath()
                ctx.restoreGState()
            }
        }
    }

    // MARK: Exit sign (256 x 96)

    static func exitSign() -> CGImage? {
        ArcadeArt.bitmap(256, 96) { ctx in
            let rect = CGRect(x: 4, y: 4, width: 248, height: 88)
            let path = CGPath(roundedRect: rect, cornerWidth: 12, cornerHeight: 12, transform: nil)
            ctx.addPath(path)
            ctx.setFillColor(CGColor(srgbRed: 0.02, green: 0.22, blue: 0.08, alpha: 1))
            ctx.fillPath()
            ctx.addPath(path)
            ctx.setStrokeColor(CGColor(srgbRed: 0.35, green: 1.0, blue: 0.5, alpha: 1))
            ctx.setLineWidth(4)
            ctx.strokePath()
            let green = NSColor(srgbRed: 0.45, green: 1.0, blue: 0.6, alpha: 1)
            let f = ArcadeArt.font(size: 58, weight: .heavy, rounded: true)
            ctx.saveGState()
            ctx.setShadow(offset: .zero, blur: 10, color: green.cgColor)
            ArcadeArt.drawText("EXIT", in: CGRect(x: 8, y: 8, width: 240, height: 80), ctx: ctx, font: f, color: green)
            ctx.restoreGState()
        }
    }

    // MARK: Ceiling vent (128 x 128)

    static func ventGrille() -> CGImage? {
        ArcadeArt.bitmap(128, 128) { ctx in
            ctx.setFillColor(CGColor(gray: 0.20, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: 128, height: 128))
            for i in 0..<12 {
                let y = 8 + CGFloat(i) * 9.5
                ctx.setFillColor(CGColor(gray: 0.05, alpha: 1))
                ctx.fill(CGRect(x: 8, y: y, width: 112, height: 5))
                ctx.setFillColor(CGColor(gray: 0.34, alpha: 1))
                ctx.fill(CGRect(x: 8, y: y + 5, width: 112, height: 1.5))
            }
            ctx.setStrokeColor(CGColor(gray: 0.45, alpha: 1))
            ctx.setLineWidth(4)
            ctx.stroke(CGRect(x: 2, y: 2, width: 124, height: 124))
            // Dust and rust.
            ctx.setFillColor(CGColor(srgbRed: 0.25, green: 0.12, blue: 0.05, alpha: 0.25))
            ctx.fill(CGRect(x: 90, y: 0, width: 14, height: 128))
        }
    }

    // MARK: Floor chevrons (256 x 128, tiles every 1.2 m)

    static func chevrons(color: NSColor) -> CGImage? {
        ArcadeArt.bitmap(256, 128) { ctx in
            let c = color.arcadeMixed(with: .white, 0.15)
            // Edge lines.
            ctx.setFillColor(c.withAlphaComponent(0.55).cgColor)
            ctx.fill(CGRect(x: 0, y: 6, width: 256, height: 6))
            ctx.fill(CGRect(x: 0, y: 116, width: 256, height: 6))
            // Two bold chevrons pointing +x.
            for k in 0..<2 {
                let ox = CGFloat(k) * 128 + 18
                ctx.setFillColor(c.withAlphaComponent(0.85).cgColor)
                ctx.move(to: CGPoint(x: ox, y: 26))
                ctx.addLine(to: CGPoint(x: ox + 36, y: 26))
                ctx.addLine(to: CGPoint(x: ox + 76, y: 64))
                ctx.addLine(to: CGPoint(x: ox + 36, y: 102))
                ctx.addLine(to: CGPoint(x: ox, y: 102))
                ctx.addLine(to: CGPoint(x: ox + 40, y: 64))
                ctx.closePath()
                ctx.fillPath()
            }
        }
    }
}

// MARK: - One-time texture set (generated off the main thread)

struct ArcadeTextureSet: @unchecked Sendable {
    let carpetA: EnvPBR
    let carpetB: EnvPBR
    let tile: EnvPBR
    let wallBlockTeal: EnvPBR
    let wallBlockPlum: EnvPBR
    let wallDrywall: EnvPBR
    let ceiling: EnvPBR
    let galvanized: EnvPBR
    let smoke: CGImage?
    let dust: CGImage?
    let vent: CGImage?
    let exitSign: CGImage?
    let outOfOrder: CGImage?
    let posterAtlas: CGImage?
    let decalAtlas: CGImage?
    let vending: CGImage?
    let atm: CGImage?
    let wetFloor: CGImage?
    let environment: CGImage?
    let chevrons: [CGImage?]       // indexed by AisleKind.rawValue
    let patrons: [PatronTextureSet]
    let patronLooks: [PatronLook]

    static let patronPlanCount = 6

    /// Every texture is at most 1024 px wide (posters atlas is 1536 x 2304; mipmapped on upload).
    static func generate() -> ArcadeTextureSet {
        var bases: [CGImage?] = []
        for i in 0..<ArcadeDecor.posterCount { bases.append(ArcadeDecor.poster(index: i)) }
        var chev: [CGImage?] = []
        for kind in AisleKind.allCases { chev.append(ArcadeDecor.chevrons(color: kind.accent)) }
        let looks = PatronLook.plan(count: patronPlanCount, seed: ArcadeSeed.value)
        return ArcadeTextureSet(
            carpetA: EnvTex.carpetCosmic(),
            carpetB: EnvTex.carpetGeometric(),
            tile: EnvTex.tile(),
            wallBlockTeal: EnvTex.wallBlock(variant: 0),
            wallBlockPlum: EnvTex.wallBlock(variant: 1),
            wallDrywall: EnvTex.wallDrywall(),
            ceiling: EnvTex.ceilingTile(),
            galvanized: EnvTex.galvanized(),
            smoke: ArcadeArt.smokeSprite(),
            dust: ArcadeArt.dustSprite(),
            vent: ArcadeDecor.ventGrille(),
            exitSign: ArcadeDecor.exitSign(),
            outOfOrder: ArcadeArt.outOfOrderSign(),
            posterAtlas: EnvArt.posterAtlas(bases: bases, seed: ArcadeSeed.value),
            decalAtlas: EnvArt.decalAtlas(seed: ArcadeSeed.value &+ 5),
            vending: EnvArt.vendingFront(),
            atm: EnvArt.atmSign(),
            wetFloor: EnvArt.wetFloorSign(),
            environment: EnvTex.environmentMap(),
            chevrons: chev,
            patrons: looks.map { PatronTex.generate($0) },
            patronLooks: looks
        )
    }
}

enum ArcadeTextureStore {
    /// Started on first access; awaited on the main actor, which then applies the images to materials.
    static let task: Task<ArcadeTextureSet, Never> = Task.detached(priority: .userInitiated) {
        ArcadeTextureSet.generate()
    }
}
