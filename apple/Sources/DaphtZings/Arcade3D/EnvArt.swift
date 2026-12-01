import AppKit
import SceneKit

/// Layout of the shared decal atlases (posters; stickers and graffiti). One material per atlas means every poster
/// and sticker in the hall flattens into a single draw call.
enum EnvAtlas {
    static let posterCols = 6
    static let posterRows = 6
    static let cellW = 256
    static let cellH = 384
    static let variantsPerPoster = 3          // fresh, aged, torn
    static let decalCols = 4
    static let decalRows = 4
    static let decalCell = 256
    static let stickerCount = 8
    static let tagCount = 6

    static var posterSize: CGSize { CGSize(width: posterCols * cellW, height: posterRows * cellH) }
    static var decalSize: CGSize { CGSize(width: decalCols * decalCell, height: decalRows * decalCell) }

    /// UV rectangle (v up) of a poster cell, inset a couple of pixels so mip filtering does not bleed.
    static func posterUV(design: Int, variant: Int) -> CGRect {
        let idx = (design * variantsPerPoster + variant) % (posterCols * posterRows)
        let col = idx % posterCols, row = idx / posterCols
        let W = CGFloat(posterCols * cellW), H = CGFloat(posterRows * cellH)
        let x = CGFloat(col * cellW), y = H - CGFloat((row + 1) * cellH)
        return CGRect(x: x + 2, y: y + 2, width: CGFloat(cellW) - 4, height: CGFloat(cellH) - 4)
            .applying(CGAffineTransform(scaleX: 1 / W, y: 1 / H))
    }

    /// Sticker cells 0..<8, graffiti tags 8..<14.
    static func decalUV(_ index: Int) -> CGRect {
        let idx = index % (decalCols * decalRows)
        let col = idx % decalCols, row = idx / decalCols
        let W = CGFloat(decalCols * decalCell), H = CGFloat(decalRows * decalCell)
        let x = CGFloat(col * decalCell), y = H - CGFloat((row + 1) * decalCell)
        return CGRect(x: x + 2, y: y + 2, width: CGFloat(decalCell) - 4, height: CGFloat(decalCell) - 4)
            .applying(CGAffineTransform(scaleX: 1 / W, y: 1 / H))
    }
}

/// Aged posters, stickers, graffiti and prop artwork. Pure Core Graphics, safe off the main thread.
enum EnvArt {
    private static func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: r, green: g, blue: b, alpha: a)
    }

    // MARK: Posters

    /// level 0 fresh, 1 yellowed and creased, 2 torn and stained.
    static func aged(_ base: CGImage, level: Int, seed: UInt64) -> CGImage? {
        let W = 256, H = 384
        guard let cv = EnvCanvas(w: W, h: H) else { return nil }
        var rng = ArcadeRNG(seed: seed)
        let ctx = cv.ctx
        let fw = CGFloat(W), fh = CGFloat(H)
        ctx.draw(base, in: CGRect(x: 0, y: 0, width: fw, height: fh))
        ctx.setBlendMode(.sourceAtop)
        if level >= 1 {
            ctx.setFillColor(c(0.62, 0.48, 0.20, level == 1 ? 0.30 : 0.42))
            ctx.fill(CGRect(x: 0, y: 0, width: fw, height: fh))
            ctx.setFillColor(c(0.8, 0.8, 0.85, 0.10))                // sun fade
            ctx.fill(CGRect(x: 0, y: fh * 0.5, width: fw, height: fh * 0.5))
        }
        // Creases (fold lines), staple holes, grime at the edges.
        for _ in 0..<(level == 0 ? 2 : 5) {
            let y = rng.range(30, fh - 30)
            EnvDraw.line(ctx, from: CGPoint(x: 0, y: y), to: CGPoint(x: fw, y: y + rng.range(-8, 8)), width: 1.4,
                         color: rng.unit() < 0.5 ? c(1, 1, 1, 0.16) : c(0, 0, 0, 0.2))
        }
        if level >= 1 {
            for _ in 0..<2 {
                EnvDraw.blotch(ctx, cx: rng.unit() * fw, cy: rng.unit() * fh, rx: rng.range(24, 60), ry: rng.range(20, 50),
                               color: c(0.22, 0.14, 0.06, 0.30), blur: 22)
            }
        }
        if let g = CGGradient(colorsSpace: EnvImage.colorSpace, colors: [c(0, 0, 0, 0.0), c(0, 0, 0, 0.42)] as CFArray, locations: [0, 1]) {
            ctx.drawRadialGradient(g, startCenter: CGPoint(x: fw / 2, y: fh / 2), startRadius: fh * 0.35,
                                   endCenter: CGPoint(x: fw / 2, y: fh / 2), endRadius: fh * 0.75, options: [.drawsAfterEndLocation])
        }
        ctx.setBlendMode(.normal)
        // Staples and tape on the fresher ones.
        if level <= 1 {
            for (x, y) in [(10.0, Double(H) - 12), (Double(W) - 10, Double(H) - 12)] where rng.unit() < 0.7 {
                ctx.setFillColor(c(0.7, 0.7, 0.72, 0.9))
                ctx.fill(CGRect(x: x - 3, y: y, width: 6, height: 1.6))
            }
            if rng.unit() < 0.4 {
                ctx.setFillColor(c(0.9, 0.85, 0.55, 0.5))
                ctx.fill(CGRect(x: 0, y: fh - 22, width: 34, height: 16))
            }
        }
        if level == 2 { tear(cv, rng: &rng) }
        return cv.image()
    }

    /// Rips one or two ragged edges off the poster, leaving a pale paper rim.
    private static func tear(_ cv: EnvCanvas, rng: inout ArcadeRNG) {
        let w = cv.w, h = cv.h
        let edge = Int(rng.unit() * 3) % 3          // 0 top, 1 bottom, 2 left
        let depth = rng.range(24, 80)
        let seed = UInt32(truncatingIfNeeded: rng.next64())
        var cleared = [Bool](repeating: false, count: w * h)
        for x in 0..<w {
            let n = EnvNoise.value(Float(x) * 0.06, 0.5, px: 4096, py: 4096, seed: seed)
            let n2 = EnvNoise.value(Float(x) * 0.22, 3.5, px: 4096, py: 4096, seed: seed &+ 1)
            let d = Int(Float(depth) * (0.35 + 0.65 * n) + 6 * n2)
            for k in 0..<max(0, d) {
                if edge == 0 { cleared[k * w + x] = true }
                else if edge == 1 { cleared[(h - 1 - k) * w + x] = true }
            }
        }
        if edge == 2 {
            for y in 0..<h {
                let n = EnvNoise.value(Float(y) * 0.06, 0.5, px: 4096, py: 4096, seed: seed)
                let d = Int(Float(depth) * (0.35 + 0.65 * n))
                for k in 0..<max(0, d) { cleared[y * w + k] = true }
            }
        }
        // Plus a torn-off corner.
        let cut = Int(rng.range(30, 70))
        for y in 0..<h {
            for x in 0..<w where (w - 1 - x) + (h - 1 - y) < cut + Int(8 * EnvNoise.value(Float(x) * 0.2, Float(y) * 0.2, px: 4096, py: 4096, seed: seed &+ 2)) {
                cleared[y * w + x] = true
            }
        }
        for y in 0..<h {
            for x in 0..<w {
                let i = y * w + x
                let p = i * 4
                if cleared[i] {
                    cv.buf[p] = 0; cv.buf[p + 1] = 0; cv.buf[p + 2] = 0; cv.buf[p + 3] = 0
                    continue
                }
                var rim = false
                for k in 1...3 {
                    if (x >= k && cleared[i - k]) || (x + k < w && cleared[i + k]) || (y >= k && cleared[i - k * w]) || (y + k < h && cleared[i + k * w]) {
                        rim = true
                        break
                    }
                }
                if rim && cv.buf[p + 3] > 200 {
                    cv.buf[p] = 214; cv.buf[p + 1] = 205; cv.buf[p + 2] = 184
                }
            }
        }
    }

    static func posterAtlas(bases: [CGImage?], seed: UInt64) -> CGImage? {
        let size = EnvAtlas.posterSize
        guard let cv = EnvCanvas(w: Int(size.width), h: Int(size.height)) else { return nil }
        for (d, base) in bases.enumerated() {
            guard let base else { continue }
            for v in 0..<EnvAtlas.variantsPerPoster {
                guard let img = aged(base, level: v, seed: seed &+ UInt64(d * 7 + v)) else { continue }
                let idx = d * EnvAtlas.variantsPerPoster + v
                if idx >= EnvAtlas.posterCols * EnvAtlas.posterRows { continue }
                let col = idx % EnvAtlas.posterCols, row = idx / EnvAtlas.posterCols
                let y = Int(size.height) - (row + 1) * EnvAtlas.cellH
                cv.ctx.draw(img, in: CGRect(x: col * EnvAtlas.cellW, y: y, width: EnvAtlas.cellW, height: EnvAtlas.cellH))
            }
        }
        return cv.image()
    }

    // MARK: Stickers and graffiti (4 x 4 cells of 256)

    static func decalAtlas(seed: UInt64) -> CGImage? {
        let size = EnvAtlas.decalSize
        guard let cv = EnvCanvas(w: Int(size.width), h: Int(size.height)) else { return nil }
        var rng = ArcadeRNG(seed: seed)
        for i in 0..<(EnvAtlas.stickerCount + EnvAtlas.tagCount) {
            let img = i < EnvAtlas.stickerCount ? sticker(i, rng: &rng) : tag(i - EnvAtlas.stickerCount, rng: &rng)
            guard let img else { continue }
            let col = i % EnvAtlas.decalCols, row = i / EnvAtlas.decalCols
            let y = Int(size.height) - (row + 1) * EnvAtlas.decalCell
            cv.ctx.draw(img, in: CGRect(x: col * EnvAtlas.decalCell, y: y, width: EnvAtlas.decalCell, height: EnvAtlas.decalCell))
        }
        return cv.image()
    }

    private static func sticker(_ kind: Int, rng: inout ArcadeRNG) -> CGImage? {
        guard let cv = EnvCanvas(w: 256, h: 256) else { return nil }
        let ctx = cv.ctx
        let rect = CGRect(x: 28, y: 28, width: 200, height: 200)
        let path = CGMutablePath()
        let fill: CGColor, ink: NSColor, text: String
        switch kind {
        case 0: path.addEllipse(in: rect); fill = c(1.0, 0.82, 0.10); ink = .black; text = "HYPE"
        case 1:
            for i in 0..<10 {
                let a = CGFloat(i) * .pi / 5 - .pi / 2
                let r: CGFloat = i % 2 == 0 ? 100 : 46
                let p = CGPoint(x: 128 + cos(a) * r, y: 128 + sin(a) * r)
                if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
            }
            path.closeSubpath()
            fill = c(0.35, 0.90, 0.30); ink = .black; text = "1UP"
        case 2: path.addRoundedRect(in: CGRect(x: 14, y: 70, width: 228, height: 116), cornerWidth: 14, cornerHeight: 14)
            fill = c(0.10, 0.85, 0.90); ink = NSColor(srgbRed: 0.02, green: 0.1, blue: 0.15, alpha: 1); text = "CRT 4EVR"
        case 3:
            path.move(to: CGPoint(x: 40, y: 220)); path.addLine(to: CGPoint(x: 216, y: 220)); path.addLine(to: CGPoint(x: 216, y: 120))
            path.addQuadCurve(to: CGPoint(x: 128, y: 28), control: CGPoint(x: 216, y: 50)); path.addQuadCurve(to: CGPoint(x: 40, y: 120), control: CGPoint(x: 40, y: 50))
            path.closeSubpath()
            fill = c(0.85, 0.12, 0.15); ink = .white; text = "FREE PLAY"
        case 4: path.addEllipse(in: CGRect(x: 40, y: 20, width: 176, height: 216)); fill = c(0.45, 0.85, 0.35); ink = .black; text = ""
        case 5:
            for (i, p) in [(30.0, 230.0), (150, 230), (112, 140), (210, 140), (90, 20), (126, 110), (40, 110)].enumerated() {
                let pt = CGPoint(x: p.0, y: p.1)
                if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
            }
            path.closeSubpath()
            fill = c(0.95, 0.20, 0.65); ink = .white; text = ""
        case 6: path.addRoundedRect(in: CGRect(x: 30, y: 50, width: 196, height: 156), cornerWidth: 70, cornerHeight: 70)
            fill = c(1.0, 0.45, 0.60); ink = .white; text = "INSERT"
        default: path.addRect(CGRect(x: 18, y: 78, width: 220, height: 100)); fill = c(0.93, 0.92, 0.88); ink = .black; text = "NO REFUNDS"
        }
        // Die-cut white border, then the colour.
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -3), blur: 5, color: c(0, 0, 0, 0.5))
        ctx.addPath(path)
        ctx.setStrokeColor(c(0.96, 0.96, 0.94))
        ctx.setLineWidth(16)
        ctx.setLineJoin(.round)
        ctx.strokePath()
        ctx.restoreGState()
        ctx.addPath(path)
        ctx.setFillColor(fill)
        ctx.fillPath()
        if kind == 4 {
            ctx.setFillColor(c(0, 0, 0))
            ctx.fillEllipse(in: CGRect(x: 62, y: 118, width: 46, height: 66))
            ctx.fillEllipse(in: CGRect(x: 148, y: 118, width: 46, height: 66))
        }
        if !text.isEmpty {
            let f = ArcadeArt.fittedFont(text, maxWidth: kind == 2 || kind == 7 ? 190 : 140, maxSize: 52, weight: .black, rounded: true)
            ArcadeArt.drawText(text, in: CGRect(x: 28, y: 88, width: 200, height: 80), ctx: ctx, font: f, color: ink)
        }
        // Wear: scratches and a missing chunk.
        ctx.setBlendMode(.sourceAtop)
        for _ in 0..<10 {
            EnvDraw.line(ctx, from: CGPoint(x: rng.range(20, 230), y: rng.range(20, 230)),
                         to: CGPoint(x: rng.range(20, 230), y: rng.range(20, 230)), width: 1, color: c(1, 1, 1, 0.22))
        }
        EnvDraw.blotch(ctx, cx: rng.range(60, 200), cy: rng.range(60, 200), rx: 30, ry: 24, color: c(0.2, 0.15, 0.1, 0.25), blur: 18)
        ctx.setBlendMode(.normal)
        return cv.image()
    }

    private static func tag(_ kind: Int, rng: inout ArcadeRNG) -> CGImage? {
        guard let cv = EnvCanvas(w: 256, h: 256) else { return nil }
        let ctx = cv.ctx
        let cols: [CGColor] = [c(0.95, 0.95, 0.9, 0.85), c(1.0, 0.85, 0.15, 0.85), c(1.0, 0.2, 0.6, 0.85),
                               c(0.2, 0.9, 1.0, 0.85), c(0.15, 0.95, 0.4, 0.85), c(0.95, 0.35, 0.1, 0.85)]
        let col = cols[kind % cols.count]
        let area = CGRect(x: 30, y: 60, width: 196, height: 130)
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 2, color: col)
        for pass in 0..<3 {
            EnvDraw.scribble(ctx, rng: &rng, in: area, segments: 5 + pass * 2, width: 7 - CGFloat(pass) * 1.6, color: col)
        }
        // Underline swash and drips.
        EnvDraw.line(ctx, from: CGPoint(x: 34, y: 54), to: CGPoint(x: 220, y: 66), width: 5, color: col)
        for _ in 0..<4 {
            let x = rng.range(50, 210), y = rng.range(60, 110), len = rng.range(10, 44)
            EnvDraw.line(ctx, from: CGPoint(x: x, y: y), to: CGPoint(x: x, y: y - len), width: 3, color: col)
        }
        if kind % 3 == 0 {
            let crown = CGMutablePath()
            crown.move(to: CGPoint(x: 90, y: 196)); crown.addLine(to: CGPoint(x: 100, y: 226)); crown.addLine(to: CGPoint(x: 128, y: 204))
            crown.addLine(to: CGPoint(x: 156, y: 226)); crown.addLine(to: CGPoint(x: 166, y: 196))
            ctx.addPath(crown)
            ctx.setStrokeColor(col)
            ctx.setLineWidth(5)
            ctx.strokePath()
        }
        ctx.restoreGState()
        return cv.image()
    }

    // MARK: Prop artwork

    static func vendingFront() -> CGImage? {
        guard let cv = EnvCanvas(w: 256, h: 512) else { return nil }
        let ctx = cv.ctx
        var rng = ArcadeRNG(seed: 0x7E9D)
        cv.fill(0.08, 0.08, 0.10)
        ctx.setFillColor(c(0.80, 0.10, 0.12))
        ctx.fill(CGRect(x: 8, y: 440, width: 240, height: 64))
        let f = ArcadeArt.fittedFont("FIZZ-O!", maxWidth: 200, maxSize: 52, weight: .black, rounded: true)
        ArcadeArt.drawText("FIZZ-O!", in: CGRect(x: 8, y: 444, width: 240, height: 56), ctx: ctx, font: f, color: .white)
        ctx.setFillColor(c(0.70, 0.78, 0.85, 0.92))
        ctx.fill(CGRect(x: 14, y: 120, width: 170, height: 308))
        let canCols: [CGColor] = [c(0.9, 0.1, 0.1), c(0.1, 0.5, 0.95), c(0.95, 0.75, 0.1), c(0.2, 0.75, 0.3), c(0.7, 0.3, 0.9), c(0.95, 0.5, 0.1)]
        for row in 0..<4 {
            let y = 130 + CGFloat(row) * 74
            ctx.setFillColor(c(0.15, 0.15, 0.17))
            ctx.fill(CGRect(x: 14, y: y - 4, width: 170, height: 5))
            for col in 0..<4 {
                let x = 22 + CGFloat(col) * 40
                ctx.setFillColor(canCols[Int(rng.unit() * 6) % 6])
                ctx.fill(CGRect(x: x, y: y, width: 28, height: 56))
                ctx.setFillColor(c(1, 1, 1, 0.5))
                ctx.fill(CGRect(x: x + 4, y: y + 4, width: 5, height: 48))
                ctx.setFillColor(c(0.85, 0.85, 0.9))
                ctx.fill(CGRect(x: x, y: y + 50, width: 28, height: 6))
            }
        }
        ctx.setFillColor(c(0.05, 0.05, 0.06))
        ctx.fill(CGRect(x: 196, y: 120, width: 50, height: 308))
        ctx.setFillColor(c(0.2, 0.9, 0.3))
        ctx.fill(CGRect(x: 202, y: 390, width: 38, height: 24))
        for i in 0..<6 {
            ctx.setFillColor(c(0.7, 0.7, 0.72))
            ctx.fill(CGRect(x: 204, y: 340 - CGFloat(i) * 22, width: 34, height: 14))
        }
        ctx.setFillColor(c(0, 0, 0))
        ctx.fill(CGRect(x: 40, y: 20, width: 120, height: 70))
        return cv.image()
    }

    static func atmSign() -> CGImage? {
        guard let cv = EnvCanvas(w: 512, h: 256) else { return nil }
        let ctx = cv.ctx
        cv.fill(0.02, 0.18, 0.08)
        ctx.setStrokeColor(c(0.6, 1.0, 0.7))
        ctx.setLineWidth(8)
        ctx.stroke(CGRect(x: 10, y: 10, width: 492, height: 236))
        let f = ArcadeArt.font(size: 140, weight: .black, rounded: false)
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 14, color: c(0.4, 1, 0.6))
        ArcadeArt.drawText("ATM", in: CGRect(x: 0, y: 80, width: 512, height: 160), ctx: ctx, font: f, color: .white)
        ctx.restoreGState()
        let f2 = ArcadeArt.font(size: 34, weight: .bold, rounded: false)
        ArcadeArt.drawText("CASH  ·  TOKENS  ·  NO FEES*", in: CGRect(x: 0, y: 28, width: 512, height: 44), ctx: ctx, font: f2,
                           color: NSColor(srgbRed: 0.6, green: 1, blue: 0.7, alpha: 1))
        return cv.image()
    }

    static func wetFloorSign() -> CGImage? {
        guard let cv = EnvCanvas(w: 128, h: 256) else { return nil }
        let ctx = cv.ctx
        cv.fill(0.98, 0.80, 0.05)
        let f = ArcadeArt.fittedFont("CAUTION", maxWidth: 110, maxSize: 26, weight: .black, rounded: false)
        ArcadeArt.drawText("CAUTION", in: CGRect(x: 0, y: 214, width: 128, height: 34), ctx: ctx, font: f, color: .black)
        let f2 = ArcadeArt.fittedFont("WET FLOOR", maxWidth: 112, maxSize: 24, weight: .black, rounded: false)
        ArcadeArt.drawText("WET FLOOR", in: CGRect(x: 0, y: 20, width: 128, height: 34), ctx: ctx, font: f2, color: .black)
        ctx.setStrokeColor(c(0, 0, 0))
        ctx.setFillColor(c(0, 0, 0))
        ctx.setLineWidth(6)
        ctx.setLineCap(.round)
        ctx.fillEllipse(in: CGRect(x: 76, y: 168, width: 18, height: 18))
        ctx.move(to: CGPoint(x: 70, y: 160)); ctx.addLine(to: CGPoint(x: 52, y: 118)); ctx.addLine(to: CGPoint(x: 36, y: 96))
        ctx.move(to: CGPoint(x: 62, y: 140)); ctx.addLine(to: CGPoint(x: 94, y: 128))
        ctx.move(to: CGPoint(x: 52, y: 118)); ctx.addLine(to: CGPoint(x: 78, y: 86))
        ctx.strokePath()
        return cv.image()
    }
}
