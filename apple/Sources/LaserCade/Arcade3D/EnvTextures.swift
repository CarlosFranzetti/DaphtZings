import AppKit
import SceneKit

/// Procedural PBR surface textures for the arcade hall (diffuse + normal + roughness), generated once off the main
/// thread and cached in `ArcadeTextureSet`. Normal maps come from a Sobel filter over a height field, so every
/// bump (fibre, mortar, grout, pits) lines up with what is painted in the diffuse map. All maps tile.
enum EnvTex {
    private static func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: r, green: g, blue: b, alpha: a)
    }

    private static func smooth(_ e0: Float, _ e1: Float, _ x: Float) -> Float {
        let t = max(0, min(1, (x - e0) / (e1 - e0)))
        return t * t * (3 - 2 * t)
    }

    // MARK: Carpet shared finishing

    /// Stains, burns, gum, traffic lanes, then fibre relief and roughness. Seamless.
    private static func finishCarpet(_ cv: EnvCanvas, seed: UInt32, wear: Float, normalStrength: Float) -> EnvPBR {
        let w = cv.w, h = cv.h
        let S = cv.width
        let ctx = cv.ctx
        var rng = ArcadeRNG(seed: UInt64(seed) &* 2654435761 &+ 17)

        // Pale worn traffic lanes.
        struct Lane { var x, y, len, ang, wd, a: CGFloat }
        var lanes: [Lane] = []
        for _ in 0..<14 {
            lanes.append(Lane(x: rng.unit() * S, y: rng.unit() * S, len: rng.range(80, 220), ang: rng.range(-0.35, 0.35),
                              wd: rng.range(10, 26), a: rng.range(0.025, 0.06)))
        }
        cv.wrapped { ox, oy in
            for l in lanes {
                ctx.saveGState()
                ctx.translateBy(x: l.x + ox, y: l.y + oy)
                ctx.rotate(by: l.ang)
                EnvDraw.line(ctx, from: CGPoint(x: -l.len / 2, y: 0), to: CGPoint(x: l.len / 2, y: 0), width: l.wd,
                             color: c(0.60, 0.56, 0.62, l.a))
                ctx.restoreGState()
            }
        }

        // Stains: dark cola, coffee brown, a pale bleach-ish one, each with a darker rim.
        struct Stain { var x, y, rx, ry: CGFloat; var col: CGColor; var rim: CGColor }
        var stains: [Stain] = []
        for _ in 0..<Int(22 * wear) {
            let k = rng.unit()
            let r = rng.range(14, 70)
            let col: CGColor, rim: CGColor
            if k < 0.45 { col = c(0.03, 0.02, 0.02, rng.range(0.30, 0.55)); rim = c(0.0, 0.0, 0.0, 0.25) }
            else if k < 0.80 { col = c(0.20, 0.11, 0.05, rng.range(0.22, 0.40)); rim = c(0.10, 0.05, 0.02, 0.35) }
            else { col = c(0.45, 0.42, 0.50, rng.range(0.07, 0.14)); rim = c(0.30, 0.28, 0.34, 0.10) }
            stains.append(Stain(x: rng.unit() * S, y: rng.unit() * S, rx: r, ry: r * rng.range(0.55, 0.95), col: col, rim: rim))
        }
        cv.wrapped { ox, oy in
            for s in stains {
                EnvDraw.blotch(ctx, cx: s.x + ox, cy: s.y + oy, rx: s.rx, ry: s.ry, color: s.col, blur: s.rx * 0.55)
                ctx.setStrokeColor(s.rim)
                ctx.setLineWidth(2)
                ctx.strokeEllipse(in: CGRect(x: s.x + ox - s.rx * 0.8, y: s.y + oy - s.ry * 0.8, width: s.rx * 1.6, height: s.ry * 1.6))
            }
        }

        // Cigarette burns and gum.
        struct Spot { var x, y, r: CGFloat; var gum: Bool }
        var spots: [Spot] = []
        for _ in 0..<Int(40 * wear) {
            spots.append(Spot(x: rng.unit() * S, y: rng.unit() * S, r: rng.range(1.6, 4.2), gum: rng.unit() < 0.55))
        }
        cv.wrapped { ox, oy in
            for s in spots {
                if s.gum {
                    ctx.setFillColor(c(0.42, 0.34, 0.36, 0.7))
                    ctx.fillEllipse(in: CGRect(x: s.x + ox - s.r, y: s.y + oy - s.r * 0.8, width: s.r * 2, height: s.r * 1.6))
                } else {
                    ctx.setFillColor(c(0.0, 0.0, 0.0, 0.85))
                    ctx.fillEllipse(in: CGRect(x: s.x + ox - s.r * 0.7, y: s.y + oy - s.r * 0.7, width: s.r * 1.4, height: s.r * 1.4))
                    ctx.setStrokeColor(c(0.12, 0.06, 0.02, 0.6))
                    ctx.setLineWidth(1.5)
                    ctx.strokeEllipse(in: CGRect(x: s.x + ox - s.r * 1.1, y: s.y + oy - s.r * 1.1, width: s.r * 2.2, height: s.r * 2.2))
                }
            }
        }

        let fibre = EnvNoise.field(w: w, h: h, cellsX: w / 4, cellsY: h / 4, octaves: 2, gain: 0.6, seed: seed)
        let blot = EnvNoise.field(w: w, h: h, cellsX: 5, cellsY: 5, octaves: 4, gain: 0.55, seed: seed &+ 11)
        let lum = cv.luma()
        var height = [Float](repeating: 0, count: w * h)
        var rough = [Float](repeating: 0, count: w * h)
        for i in 0..<(w * h) {
            height[i] = fibre[i] * 0.72 + lum[i] * 0.28
            rough[i] = min(1, 0.84 + 0.14 * fibre[i] - 0.22 * smooth(0.62, 0.85, blot[i]))
        }
        cv.modulate(fibre, base: 0.80, gain: 0.60)
        cv.modulate(blot, base: 1.0, gain: 0.50)
        return EnvPBR(diffuse: cv.image(),
                      normal: EnvImage.normalMap(height: height, w: w, h: h, strength: normalStrength),
                      roughness: EnvImage.gray(rough, w: w, h: h))
    }

    // MARK: Carpet A: cosmic

    static func carpetCosmic(size: Int = 512) -> EnvPBR {
        guard let cv = EnvCanvas(w: size, h: size) else { return .empty }
        var rng = ArcadeRNG(seed: 0xC05A1C)
        let S = cv.width
        let ctx = cv.ctx
        cv.fill(0.028, 0.026, 0.070)

        // Faint nebula glows for depth.
        let neb: [CGColor] = [c(0.30, 0.10, 0.50, 0.30), c(0.05, 0.30, 0.45, 0.26), c(0.50, 0.08, 0.30, 0.22)]
        struct Neb { var x, y, r: CGFloat; var col: CGColor }
        var nebs: [Neb] = []
        for k in 0..<7 { nebs.append(Neb(x: rng.unit() * S, y: rng.unit() * S, r: rng.range(60, 130), col: neb[k % 3])) }
        cv.wrapped { ox, oy in
            for n in nebs { EnvDraw.blotch(ctx, cx: n.x + ox, cy: n.y + oy, rx: n.r, ry: n.r * 0.8, color: n.col, blur: n.r * 0.9) }
        }

        let pal: [CGColor] = [c(0.10, 0.85, 0.88, 0.82), c(0.95, 0.15, 0.58, 0.82), c(0.52, 0.30, 0.95, 0.82),
                              c(0.98, 0.66, 0.10, 0.80), c(0.50, 0.95, 0.25, 0.75)]
        struct Motif { var x, y, r, rot: CGFloat; var kind: Int; var a: Int; var b: Int }
        var motifs: [Motif] = []
        for _ in 0..<54 {
            let a = Int(rng.unit() * 5) % 5
            var b = Int(rng.unit() * 5) % 5
            if b == a { b = (a + 2) % 5 }
            motifs.append(Motif(x: rng.unit() * S, y: rng.unit() * S, r: rng.range(9, 30), rot: rng.range(0, .pi * 2),
                                kind: Int(rng.unit() * 8) % 8, a: a, b: b))
        }
        cv.wrapped { ox, oy in
            for m in motifs {
                ctx.saveGState()
                ctx.translateBy(x: m.x + ox, y: m.y + oy)
                motif(ctx, kind: m.kind, r: m.r, col: pal[m.a], alt: pal[m.b], rot: m.rot)
                ctx.restoreGState()
            }
        }
        // A faint diagonal lattice (period divides the tile, so it stays seamless).
        ctx.setStrokeColor(c(0.45, 0.30, 0.85, 0.10))
        ctx.setLineWidth(2)
        var d: CGFloat = -S
        while d <= S * 2 {
            ctx.move(to: CGPoint(x: d, y: 0))
            ctx.addLine(to: CGPoint(x: d + S, y: S))
            ctx.move(to: CGPoint(x: d, y: S))
            ctx.addLine(to: CGPoint(x: d + S, y: 0))
            d += 64
        }
        ctx.strokePath()
        // Knock the brightness down: this is a worn, smoky carpet.
        ctx.setFillColor(c(0.01, 0.008, 0.02, 0.34))
        ctx.fill(CGRect(x: 0, y: 0, width: S, height: S))
        return finishCarpet(cv, seed: 0xCA9A, wear: 1.0, normalStrength: 3.4)
    }

    private static func motif(_ ctx: CGContext, kind: Int, r: CGFloat, col: CGColor, alt: CGColor, rot: CGFloat) {
        ctx.rotate(by: rot)
        ctx.setFillColor(col)
        ctx.setStrokeColor(col)
        ctx.setLineWidth(max(2, r * 0.14))
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        switch kind {
        case 0: // ringed planet
            ctx.fillEllipse(in: CGRect(x: -r * 0.55, y: -r * 0.55, width: r * 1.1, height: r * 1.1))
            ctx.setStrokeColor(alt)
            ctx.setLineWidth(max(2, r * 0.12))
            ctx.rotate(by: 0.5)
            ctx.strokeEllipse(in: CGRect(x: -r * 1.15, y: -r * 0.28, width: r * 2.3, height: r * 0.56))
        case 1: // four-point sparkle
            let p = CGMutablePath()
            for i in 0..<8 {
                let a = CGFloat(i) * .pi / 4
                let rr: CGFloat = i % 2 == 0 ? r : r * 0.2
                let pt = CGPoint(x: cos(a) * rr, y: sin(a) * rr)
                if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
            }
            p.closeSubpath()
            ctx.addPath(p)
            ctx.fillPath()
        case 2: // crescent
            ctx.saveGState()
            ctx.addEllipse(in: CGRect(x: -r * 0.7, y: -r * 0.7, width: r * 1.4, height: r * 1.4))
            ctx.addEllipse(in: CGRect(x: -r * 0.35, y: -r * 0.8, width: r * 1.3, height: r * 1.3))
            ctx.clip(using: .evenOdd)
            ctx.fillEllipse(in: CGRect(x: -r * 0.7, y: -r * 0.7, width: r * 1.4, height: r * 1.4))
            ctx.restoreGState()
        case 3: // zigzag
            ctx.move(to: CGPoint(x: -r, y: 0))
            for k in 1...8 {
                ctx.addLine(to: CGPoint(x: -r + 2 * r * CGFloat(k) / 8, y: (k % 2 == 0 ? 1 : -1) * r * 0.34))
            }
            ctx.strokePath()
        case 4: // triangle outline
            ctx.move(to: CGPoint(x: -r * 0.8, y: -r * 0.6))
            ctx.addLine(to: CGPoint(x: r * 0.8, y: -r * 0.6))
            ctx.addLine(to: CGPoint(x: 0, y: r * 0.8))
            ctx.closePath()
            ctx.strokePath()
        case 5: // orbits
            ctx.setLineWidth(max(1.6, r * 0.09))
            for k in 0..<3 {
                ctx.saveGState()
                ctx.rotate(by: CGFloat(k) * .pi / 3)
                ctx.strokeEllipse(in: CGRect(x: -r, y: -r * 0.32, width: r * 2, height: r * 0.64))
                ctx.restoreGState()
            }
            ctx.setFillColor(alt)
            ctx.fillEllipse(in: CGRect(x: -r * 0.16, y: -r * 0.16, width: r * 0.32, height: r * 0.32))
        case 6: // dot cluster
            for (dx, dy) in [(0.0, 0.0), (0.7, 0.2), (-0.6, 0.5), (0.1, -0.7), (-0.5, -0.5)] {
                ctx.fillEllipse(in: CGRect(x: CGFloat(dx) * r - r * 0.16, y: CGFloat(dy) * r - r * 0.16, width: r * 0.32, height: r * 0.32))
            }
        default: // comet
            ctx.fillEllipse(in: CGRect(x: r * 0.35, y: -r * 0.25, width: r * 0.5, height: r * 0.5))
            ctx.setLineWidth(max(2, r * 0.18))
            ctx.move(to: CGPoint(x: r * 0.4, y: 0))
            ctx.addLine(to: CGPoint(x: -r, y: 0))
            ctx.strokePath()
            ctx.setStrokeColor(alt)
            ctx.setLineWidth(max(1.5, r * 0.08))
            ctx.move(to: CGPoint(x: r * 0.3, y: r * 0.2))
            ctx.addLine(to: CGPoint(x: -r * 0.9, y: r * 0.35))
            ctx.strokePath()
        }
    }

    // MARK: Carpet B: 90s geometric

    static func carpetGeometric(size: Int = 512) -> EnvPBR {
        guard let cv = EnvCanvas(w: size, h: size) else { return .empty }
        var rng = ArcadeRNG(seed: 0x6E0B)
        let S = cv.width
        let ctx = cv.ctx
        cv.fill(0.020, 0.040, 0.058)
        let pal: [CGColor] = [c(0.05, 0.62, 0.66, 0.70), c(0.80, 0.12, 0.45, 0.70), c(0.40, 0.22, 0.78, 0.70),
                              c(0.90, 0.52, 0.08, 0.66)]
        // Broad diagonal bands (period divides the tile).
        for k in 0..<4 {
            ctx.setFillColor(pal[k % 4].copy(alpha: 0.20) ?? pal[k % 4])
            let x0 = CGFloat(k) * S / 4
            ctx.move(to: CGPoint(x: x0, y: 0))
            ctx.addLine(to: CGPoint(x: x0 + 34, y: 0))
            ctx.addLine(to: CGPoint(x: x0 + 34 + S, y: S))
            ctx.addLine(to: CGPoint(x: x0 + S, y: S))
            ctx.closePath()
            ctx.fillPath()
            ctx.move(to: CGPoint(x: x0 - S, y: 0))
            ctx.addLine(to: CGPoint(x: x0 - S + 34, y: 0))
            ctx.addLine(to: CGPoint(x: x0 + 34, y: S))
            ctx.addLine(to: CGPoint(x: x0, y: S))
            ctx.closePath()
            ctx.fillPath()
        }
        struct Shape { var x, y, r, rot: CGFloat; var kind, a: Int }
        var shapes: [Shape] = []
        for _ in 0..<40 {
            shapes.append(Shape(x: rng.unit() * S, y: rng.unit() * S, r: rng.range(12, 34), rot: rng.range(0, .pi),
                                kind: Int(rng.unit() * 6) % 6, a: Int(rng.unit() * 4) % 4))
        }
        cv.wrapped { ox, oy in
            for s in shapes {
                ctx.saveGState()
                ctx.translateBy(x: s.x + ox, y: s.y + oy)
                ctx.rotate(by: s.rot)
                let col = pal[s.a]
                ctx.setFillColor(col)
                ctx.setStrokeColor(col)
                ctx.setLineWidth(max(2.5, s.r * 0.18))
                ctx.setLineCap(.round)
                ctx.setLineJoin(.round)
                let r = s.r
                switch s.kind {
                case 0: // big ring
                    ctx.strokeEllipse(in: CGRect(x: -r, y: -r, width: r * 2, height: r * 2))
                case 1: // filled triangle
                    ctx.move(to: CGPoint(x: -r, y: -r * 0.7))
                    ctx.addLine(to: CGPoint(x: r, y: -r * 0.7))
                    ctx.addLine(to: CGPoint(x: 0, y: r * 0.9))
                    ctx.closePath()
                    ctx.fillPath()
                case 2: // squiggle
                    ctx.move(to: CGPoint(x: -r, y: 0))
                    ctx.addCurve(to: CGPoint(x: 0, y: 0), control1: CGPoint(x: -r * 0.7, y: r * 0.9), control2: CGPoint(x: -r * 0.3, y: -r * 0.9))
                    ctx.addCurve(to: CGPoint(x: r, y: 0), control1: CGPoint(x: r * 0.3, y: r * 0.9), control2: CGPoint(x: r * 0.7, y: -r * 0.9))
                    ctx.strokePath()
                case 3: // dot grid
                    for gx in 0..<3 { for gy in 0..<3 {
                        ctx.fillEllipse(in: CGRect(x: CGFloat(gx - 1) * r * 0.6 - r * 0.12, y: CGFloat(gy - 1) * r * 0.6 - r * 0.12,
                                                   width: r * 0.24, height: r * 0.24))
                    } }
                case 4: // half disc
                    ctx.addArc(center: .zero, radius: r, startAngle: 0, endAngle: .pi, clockwise: false)
                    ctx.closePath()
                    ctx.fillPath()
                default: // bar
                    ctx.fill(CGRect(x: -r, y: -r * 0.14, width: r * 2, height: r * 0.28))
                }
                ctx.restoreGState()
            }
        }
        ctx.setFillColor(c(0.01, 0.01, 0.02, 0.30))
        ctx.fill(CGRect(x: 0, y: 0, width: S, height: S))
        return finishCarpet(cv, seed: 0xCA9B, wear: 1.2, normalStrength: 3.2)
    }

    // MARK: Dark sticky tile (entrance / prize counter)

    static func tile(size: Int = 512) -> EnvPBR {
        guard let cv = EnvCanvas(w: size, h: size) else { return .empty }
        var rng = ArcadeRNG(seed: 0x711E5)
        let ctx = cv.ctx
        let n = 8
        let t = CGFloat(size / n)
        let S = cv.width
        cv.fill(0.03, 0.03, 0.035)
        var tileOffset = [Float](repeating: 0, count: n * n)
        for r in 0..<n {
            for q in 0..<n {
                let dark = (r + q) % 2 == 0
                let v = rng.range(-0.014, 0.014)
                let base: (CGFloat, CGFloat, CGFloat) = dark ? (0.075 + v, 0.075 + v, 0.085 + v) : (0.115 + v, 0.145 + v, 0.152 + v)
                ctx.setFillColor(c(base.0, base.1, base.2))
                let rect = CGRect(x: CGFloat(q) * t, y: CGFloat(r) * t, width: t, height: t)
                ctx.fill(rect)
                tileOffset[r * n + q] = Float(rng.range(-0.04, 0.04))
                // Terrazzo-style flecks.
                for _ in 0..<16 {
                    let g = rng.range(0.20, 0.42)
                    ctx.setFillColor(c(g, g, g * 1.04, rng.range(0.10, 0.28)))
                    let fs = rng.range(1.2, 3.2)
                    ctx.fillEllipse(in: CGRect(x: rect.minX + rng.unit() * t, y: rect.minY + rng.unit() * t, width: fs, height: fs * 0.8))
                }
            }
        }
        // Grout lines.
        ctx.setFillColor(c(0.015, 0.014, 0.013))
        for i in 0..<n {
            let p = CGFloat(i) * t
            ctx.fill(CGRect(x: p - 1.6, y: 0, width: 3.2, height: S))
            ctx.fill(CGRect(x: 0, y: p - 1.6, width: S, height: 3.2))
            ctx.fill(CGRect(x: S - 1.6, y: 0, width: 1.6, height: S))
            ctx.fill(CGRect(x: 0, y: S - 1.6, width: S, height: 1.6))
        }
        // Spills, heel marks and sticky rings.
        struct Mark { var x, y, rx, ry, ang: CGFloat; var kind: Int }
        var marks: [Mark] = []
        for _ in 0..<26 {
            marks.append(Mark(x: rng.unit() * S, y: rng.unit() * S, rx: rng.range(10, 46), ry: rng.range(8, 38),
                              ang: rng.range(0, .pi), kind: Int(rng.unit() * 3) % 3))
        }
        cv.wrapped { ox, oy in
            for m in marks {
                switch m.kind {
                case 0:
                    EnvDraw.blotch(ctx, cx: m.x + ox, cy: m.y + oy, rx: m.rx, ry: m.ry, color: c(0.0, 0.0, 0.0, 0.34), blur: m.rx * 0.6)
                case 1:
                    ctx.saveGState()
                    ctx.translateBy(x: m.x + ox, y: m.y + oy)
                    ctx.rotate(by: m.ang)
                    EnvDraw.line(ctx, from: CGPoint(x: -m.rx, y: 0), to: CGPoint(x: m.rx, y: 0), width: 3, color: c(0.0, 0.0, 0.0, 0.40))
                    ctx.restoreGState()
                default:
                    ctx.setStrokeColor(c(0.18, 0.14, 0.08, 0.30))
                    ctx.setLineWidth(2.2)
                    ctx.strokeEllipse(in: CGRect(x: m.x + ox - m.rx * 0.5, y: m.y + oy - m.rx * 0.5, width: m.rx, height: m.rx))
                }
            }
        }

        let w = cv.w, h = cv.h
        let grain = EnvNoise.field(w: w, h: h, cellsX: 64, cellsY: 64, octaves: 3, gain: 0.55, seed: 0x71A)
        let blot = EnvNoise.field(w: w, h: h, cellsX: 5, cellsY: 5, octaves: 4, gain: 0.55, seed: 0x71B)
        var height = [Float](repeating: 0, count: w * h)
        var rough = [Float](repeating: 0, count: w * h)
        let tf = Float(t)
        for ry in 0..<h {
            for x in 0..<w {
                let i = ry * w + x
                let gx = Float(x).truncatingRemainder(dividingBy: tf)
                let gy = Float(ry).truncatingRemainder(dividingBy: tf)
                let d = min(min(gx, tf - gx), min(gy, tf - gy))
                let tileEdge = smooth(1.0, 3.2, d)           // 0 in the grout, 1 on the tile
                let tx = min(n - 1, x / (size / n)), ty = min(n - 1, ry / (size / n))
                height[i] = 0.25 + 0.65 * tileEdge + tileOffset[ty * n + tx] + grain[i] * 0.07
                let sheen = 0.30 + 0.45 * smooth(0.30, 0.80, 1 - blot[i])    // waxed patches are shinier, worn ones dull
                rough[i] = min(1, tileEdge > 0.5 ? sheen + grain[i] * 0.12 : 0.95)
            }
        }
        cv.modulate(grain, base: 0.92, gain: 0.30)
        cv.modulate(blot, base: 1.0, gain: 0.40)
        return EnvPBR(diffuse: cv.image(),
                      normal: EnvImage.normalMap(height: height, w: w, h: h, strength: 4.0),
                      roughness: EnvImage.gray(rough, w: w, h: h))
    }

    // MARK: Walls (512 x 1024 = 2.0 m x 4.2 m, tiles horizontally)

    private static let wallW = 512
    private static let wallH = 1024

    /// Painted cinder block: variant 0 teal, 1 plum, 2 charcoal.
    static func wallBlock(variant: Int) -> EnvPBR {
        guard let cv = EnvCanvas(w: wallW, h: wallH) else { return .empty }
        var rng = ArcadeRNG(seed: 0xB10C &+ UInt64(variant) &* 131)
        let ctx = cv.ctx
        let W = cv.width, H = cv.height
        let paints: [(CGFloat, CGFloat, CGFloat)] = [(0.075, 0.215, 0.235), (0.215, 0.105, 0.245), (0.135, 0.135, 0.150)]
        let p = paints[variant % paints.count]
        cv.fill(p.0, p.1, p.2)
        let bw: CGFloat = 102.4, bh: CGFloat = 51.2

        // Block-to-block paint variation.
        for row in 0..<Int(H / bh) {
            let off: CGFloat = row % 2 == 0 ? 0 : bw / 2
            for col in -1...Int(W / bw) {
                let x = CGFloat(col) * bw + off
                ctx.setFillColor(c(rng.unit() < 0.5 ? 0 : 1, rng.unit() < 0.5 ? 0 : 1, rng.unit() < 0.5 ? 0 : 1, 0).copy(alpha: 0) ?? c(0, 0, 0, 0))
                let shade = rng.range(-0.05, 0.05)
                ctx.setFillColor(shade > 0 ? c(1, 1, 1, shade) : c(0, 0, 0, -shade))
                ctx.fill(CGRect(x: x, y: CGFloat(row) * bh, width: bw, height: bh))
            }
        }
        // A dull accent stripe about 1.25 m up.
        ctx.setFillColor(c(p.0 * 1.9 + 0.10, p.1 * 1.6 + 0.08, p.2 * 1.6 + 0.08, 0.55))
        ctx.fill(CGRect(x: 0, y: 307, width: W, height: 26))
        ctx.setFillColor(c(0, 0, 0, 0.30))
        ctx.fill(CGRect(x: 0, y: 303, width: W, height: 4))
        // Rubber cove base.
        ctx.setFillColor(c(0.025, 0.025, 0.028))
        ctx.fill(CGRect(x: 0, y: 0, width: W, height: 38))
        ctx.setFillColor(c(0.12, 0.12, 0.13, 0.9))
        ctx.fill(CGRect(x: 0, y: 36, width: W, height: 3))

        // Chipped paint showing grey concrete.
        for _ in 0..<150 {
            let low = rng.unit() < 0.6
            let x = rng.unit() * W
            let y = low ? rng.range(40, 360) : rng.range(40, H - 40)
            let r = rng.range(2.5, 11)
            ctx.setFillColor(c(0.36, 0.35, 0.34, rng.range(0.55, 0.85)))
            let path = CGMutablePath()
            for k in 0..<7 {
                let a = CGFloat(k) / 7 * .pi * 2
                let rr = r * rng.range(0.55, 1.1)
                let pt = CGPoint(x: x + cos(a) * rr * 1.3, y: y + sin(a) * rr * 0.8)
                if k == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
            }
            path.closeSubpath()
            ctx.addPath(path)
            ctx.fillPath()
        }
        // Scuffs, handprints and chair marks low down.
        for _ in 0..<80 {
            let x = rng.unit() * W, y = rng.range(40, 420)
            let len = rng.range(8, 50), ang = rng.range(-0.8, 0.8)
            ctx.saveGState()
            ctx.translateBy(x: x, y: y)
            ctx.rotate(by: ang)
            let light = rng.unit() < 0.45
            EnvDraw.line(ctx, from: .zero, to: CGPoint(x: len, y: 0), width: rng.range(1.5, 5.5),
                         color: light ? c(0.8, 0.8, 0.85, rng.range(0.05, 0.14)) : c(0, 0, 0, rng.range(0.12, 0.30)))
            ctx.restoreGState()
        }
        // Water drips from the top and smoke staining.
        for _ in 0..<26 {
            let x = rng.unit() * W, wd = rng.range(5, 24), top = H - rng.range(0, 60), len = rng.range(150, 520)
            ctx.saveGState()
            ctx.clip(to: CGRect(x: x, y: top - len, width: wd, height: len))
            if let g = CGGradient(colorsSpace: EnvImage.colorSpace,
                                  colors: [c(0.10, 0.07, 0.03, rng.range(0.12, 0.28)), c(0.10, 0.07, 0.03, 0)] as CFArray,
                                  locations: [0, 1]) {
                ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: top), end: CGPoint(x: 0, y: top - len), options: [])
            }
            ctx.restoreGState()
        }
        if let g = CGGradient(colorsSpace: EnvImage.colorSpace, colors: [c(0, 0, 0, 0.55), c(0, 0, 0, 0)] as CFArray, locations: [0, 1]) {
            ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: 330), options: [])
            ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: H), end: CGPoint(x: 0, y: H - 200), options: [])
        }

        // Relief: recessed mortar joints, orange-peel paint, rubber base.
        let w = cv.w, h = cv.h
        let peel = EnvNoise.field(w: w, h: h, cellsX: 96, cellsY: 192, octaves: 2, gain: 0.55, seed: 0xB1)
        let blot = EnvNoise.field(w: w, h: h, cellsX: 4, cellsY: 8, octaves: 4, gain: 0.55, seed: 0xB2)
        var height = [Float](repeating: 0, count: w * h)
        var rough = [Float](repeating: 0, count: w * h)
        let fbw = Float(bw), fbh = Float(bh)
        for ry in 0..<h {
            let yUp = Float(h - 1 - ry)
            let row = Int(yUp / fbh)
            let off: Float = row % 2 == 0 ? 0 : fbw / 2
            let fy = yUp - Float(row) * fbh
            for x in 0..<w {
                let i = ry * w + x
                let fx = (Float(x) + off).truncatingRemainder(dividingBy: fbw)
                let d = min(min(fy, fbh - fy), min(fx, fbw - fx))
                var m = smooth(0.4, 3.6, d)
                if yUp < 38 { m = 0.85 }
                height[i] = 0.25 + 0.55 * m + peel[i] * 0.10 + blot[i] * 0.05
                rough[i] = yUp < 38 ? 0.6 : min(1, 0.62 + 0.30 * blot[i] + 0.10 * peel[i])
            }
        }
        // Mortar reads darker in the diffuse too.
        for ry in 0..<h {
            let yUp = Float(h - 1 - ry)
            if yUp < 38 { continue }
            let row = Int(yUp / fbh)
            let off: Float = row % 2 == 0 ? 0 : fbw / 2
            let fy = yUp - Float(row) * fbh
            for x in 0..<w {
                let fx = (Float(x) + off).truncatingRemainder(dividingBy: fbw)
                let d = min(min(fy, fbh - fy), min(fx, fbw - fx))
                let m = 0.55 + 0.45 * smooth(0.4, 3.6, d)
                let pi = (ry * w + x) * 4
                cv.buf[pi] = EnvImage.byte(Float(cv.buf[pi]) * m)
                cv.buf[pi + 1] = EnvImage.byte(Float(cv.buf[pi + 1]) * m)
                cv.buf[pi + 2] = EnvImage.byte(Float(cv.buf[pi + 2]) * m)
            }
        }
        cv.modulate(blot, base: 1.0, gain: 0.35)
        return EnvPBR(diffuse: cv.image(),
                      normal: EnvImage.normalMap(height: height, w: w, h: h, strength: 5.0),
                      roughness: EnvImage.gray(rough, w: w, h: h))
    }

    /// Black-painted drywall with taped seams, screw pops and scuffs.
    static func wallDrywall() -> EnvPBR {
        guard let cv = EnvCanvas(w: wallW, h: wallH) else { return .empty }
        var rng = ArcadeRNG(seed: 0xD2F11)
        let ctx = cv.ctx
        let W = cv.width, H = cv.height
        cv.fill(0.036, 0.034, 0.042)
        // Vertical butt seam at the tile edge and a horizontal seam about 1.2 m up.
        ctx.setFillColor(c(0.10, 0.095, 0.11, 0.55))
        ctx.fill(CGRect(x: 0, y: 0, width: 5, height: H))
        ctx.fill(CGRect(x: W - 5, y: 0, width: 5, height: H))
        ctx.fill(CGRect(x: 0, y: 300, width: W, height: 6))
        // Screw pops along the seams.
        var y: CGFloat = 20
        while y < H {
            ctx.setFillColor(c(0.16, 0.15, 0.17, 0.55))
            ctx.fillEllipse(in: CGRect(x: 12, y: y, width: 3, height: 3))
            ctx.fillEllipse(in: CGRect(x: W - 15, y: y + 6, width: 3, height: 3))
            y += 51
        }
        // Rubber base.
        ctx.setFillColor(c(0.02, 0.02, 0.022))
        ctx.fill(CGRect(x: 0, y: 0, width: W, height: 38))
        ctx.setFillColor(c(0.10, 0.10, 0.11, 0.9))
        ctx.fill(CGRect(x: 0, y: 36, width: W, height: 3))
        // Scuffs: chair backs, shoes, luggage-grey marks.
        for _ in 0..<110 {
            let x = rng.unit() * W, yy = rng.range(42, 460)
            let len = rng.range(10, 70), ang = rng.range(-0.7, 0.7)
            ctx.saveGState()
            ctx.translateBy(x: x, y: yy)
            ctx.rotate(by: ang)
            EnvDraw.line(ctx, from: .zero, to: CGPoint(x: len, y: 0), width: rng.range(2, 7),
                         color: c(0.55, 0.55, 0.62, rng.range(0.04, 0.16)))
            ctx.restoreGState()
        }
        // Tape residue and old nail holes up high.
        for _ in 0..<26 {
            let x = rng.unit() * W, yy = rng.range(500, H - 20)
            ctx.setFillColor(c(0.18, 0.17, 0.2, rng.range(0.12, 0.25)))
            ctx.fill(CGRect(x: x, y: yy, width: rng.range(10, 24), height: rng.range(6, 12)))
        }
        // Water streaks.
        for _ in 0..<20 {
            let x = rng.unit() * W, wd = rng.range(4, 20), top = H - rng.range(0, 50), len = rng.range(120, 420)
            ctx.saveGState()
            ctx.clip(to: CGRect(x: x, y: top - len, width: wd, height: len))
            if let g = CGGradient(colorsSpace: EnvImage.colorSpace,
                                  colors: [c(0.20, 0.17, 0.12, rng.range(0.08, 0.2)), c(0.20, 0.17, 0.12, 0)] as CFArray,
                                  locations: [0, 1]) {
                ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: top), end: CGPoint(x: 0, y: top - len), options: [])
            }
            ctx.restoreGState()
        }
        if let g = CGGradient(colorsSpace: EnvImage.colorSpace, colors: [c(0, 0, 0, 0.6), c(0, 0, 0, 0)] as CFArray, locations: [0, 1]) {
            ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: 300), options: [])
        }
        let w = cv.w, h = cv.h
        let peel = EnvNoise.field(w: w, h: h, cellsX: 128, cellsY: 256, octaves: 2, gain: 0.6, seed: 0xD3)
        let blot = EnvNoise.field(w: w, h: h, cellsX: 4, cellsY: 8, octaves: 4, gain: 0.55, seed: 0xD4)
        var height = [Float](repeating: 0, count: w * h)
        var rough = [Float](repeating: 0, count: w * h)
        for ry in 0..<h {
            let yUp = Float(h - 1 - ry)
            for x in 0..<w {
                let i = ry * w + x
                var hv = 0.5 + peel[i] * 0.22 + blot[i] * 0.06
                let seamX = min(Float(x), Float(w - 1 - x))
                hv += 0.18 * (1 - smooth(0, 6, seamX))
                hv += 0.14 * (1 - smooth(0, 5, abs(yUp - 303)))
                height[i] = hv
                rough[i] = yUp < 38 ? 0.55 : min(1, 0.50 + 0.38 * blot[i] + 0.1 * peel[i])    // black paint: patchy sheen
            }
        }
        cv.modulate(blot, base: 1.0, gain: 0.5)
        return EnvPBR(diffuse: cv.image(),
                      normal: EnvImage.normalMap(height: height, w: w, h: h, strength: 3.0),
                      roughness: EnvImage.gray(rough, w: w, h: h))
    }

    // MARK: Ceiling: dropped acoustic tile (512 px = 8 tiles = 4.8 m)

    static func ceilingTile(size: Int = 512) -> EnvPBR {
        guard let cv = EnvCanvas(w: size, h: size) else { return .empty }
        var rng = ArcadeRNG(seed: 0xCE11)
        let ctx = cv.ctx
        let S = cv.width
        let n = 8
        let t = S / CGFloat(n)
        cv.fill(0.50, 0.48, 0.43)
        for r in 0..<n {
            for q in 0..<n {
                let v = rng.range(-0.05, 0.04)
                ctx.setFillColor(v > 0 ? c(1, 1, 0.95, v) : c(0.2, 0.15, 0.05, -v))
                ctx.fill(CGRect(x: CGFloat(q) * t, y: CGFloat(r) * t, width: t, height: t))
            }
        }
        // Water-stained tiles.
        var stainTiles: [(Int, Int)] = []
        for _ in 0..<4 { stainTiles.append((Int(rng.unit() * 8) % 8, Int(rng.unit() * 8) % 8)) }
        for (q, r) in stainTiles {
            let cx = (CGFloat(q) + rng.range(0.3, 0.7)) * t, cy = (CGFloat(r) + rng.range(0.3, 0.7)) * t
            EnvDraw.blotch(ctx, cx: cx, cy: cy, rx: t * 0.4, ry: t * 0.35, color: c(0.30, 0.18, 0.05, 0.55), blur: t * 0.3)
            ctx.setStrokeColor(c(0.22, 0.12, 0.03, 0.5))
            ctx.setLineWidth(1.6)
            ctx.strokeEllipse(in: CGRect(x: cx - t * 0.36, y: cy - t * 0.3, width: t * 0.72, height: t * 0.6))
        }
        // Fissures and pits.
        for _ in 0..<380 {
            let x = rng.unit() * S, y = rng.unit() * S
            ctx.setFillColor(c(0.10, 0.08, 0.05, rng.range(0.25, 0.55)))
            ctx.fillEllipse(in: CGRect(x: x, y: y, width: rng.range(1.2, 2.8), height: rng.range(1.0, 2.2)))
        }
        for _ in 0..<70 {
            let x = rng.unit() * S, y = rng.unit() * S, len = rng.range(5, 16), ang = rng.range(0, .pi)
            ctx.saveGState()
            ctx.translateBy(x: x, y: y)
            ctx.rotate(by: ang)
            EnvDraw.line(ctx, from: .zero, to: CGPoint(x: len, y: 0), width: 1, color: c(0.08, 0.06, 0.04, 0.4))
            ctx.restoreGState()
        }
        // T-bar grid.
        for i in 0..<n {
            let p = CGFloat(i) * t
            ctx.setFillColor(c(0.17, 0.17, 0.18))
            ctx.fill(CGRect(x: p - 2.5, y: 0, width: 5, height: S))
            ctx.fill(CGRect(x: 0, y: p - 2.5, width: S, height: 5))
            ctx.setFillColor(c(0.45, 0.45, 0.47, 0.7))
            ctx.fill(CGRect(x: p - 0.6, y: 0, width: 1.2, height: S))
            ctx.fill(CGRect(x: 0, y: p - 0.6, width: S, height: 1.2))
        }
        ctx.fill(CGRect(x: S - 2.5, y: 0, width: 2.5, height: S))
        ctx.fill(CGRect(x: 0, y: S - 2.5, width: S, height: 2.5))
        let w = cv.w, h = cv.h
        let pit = EnvNoise.field(w: w, h: h, cellsX: 128, cellsY: 128, octaves: 2, gain: 0.7, seed: 0xCE2)
        let blot = EnvNoise.field(w: w, h: h, cellsX: 6, cellsY: 6, octaves: 3, gain: 0.55, seed: 0xCE3)
        var height = [Float](repeating: 0, count: w * h)
        var rough = [Float](repeating: 0, count: w * h)
        let tf = Float(t)
        for ry in 0..<h {
            let gy = Float(ry).truncatingRemainder(dividingBy: tf)
            for x in 0..<w {
                let i = ry * w + x
                let gx = Float(x).truncatingRemainder(dividingBy: tf)
                let d = min(min(gx, tf - gx), min(gy, tf - gy))
                let bar = 1 - smooth(1.5, 3.5, d)
                height[i] = 0.4 + pit[i] * 0.35 + bar * 0.45
                rough[i] = min(1, 0.90 + 0.08 * pit[i])
            }
        }
        cv.modulate(pit, base: 0.88, gain: 0.35)
        cv.modulate(blot, base: 1.0, gain: 0.30)
        return EnvPBR(diffuse: cv.image(),
                      normal: EnvImage.normalMap(height: height, w: w, h: h, strength: 3.0),
                      roughness: EnvImage.gray(rough, w: w, h: h))
    }

    // MARK: Galvanised steel (ducts, conduit)

    static func galvanized(size: Int = 256) -> EnvPBR {
        guard let cv = EnvCanvas(w: size, h: size) else { return .empty }
        let w = cv.w, h = cv.h
        cv.fill(0.42, 0.43, 0.45)
        let streak = EnvNoise.field(w: w, h: h, cellsX: 3, cellsY: 64, octaves: 3, gain: 0.5, seed: 0x6A1)
        let spangle = EnvNoise.field(w: w, h: h, cellsX: 24, cellsY: 24, octaves: 2, gain: 0.5, seed: 0x6A2)
        var height = [Float](repeating: 0, count: w * h)
        var rough = [Float](repeating: 0, count: w * h)
        for i in 0..<(w * h) {
            height[i] = streak[i] * 0.5 + spangle[i] * 0.3
            rough[i] = 0.34 + 0.30 * streak[i]
        }
        cv.modulate(streak, base: 0.85, gain: 0.55)
        cv.modulate(spangle, base: 1.0, gain: 0.35)
        // Seams and rust bleed.
        let ctx = cv.ctx
        ctx.setFillColor(c(0.2, 0.2, 0.22, 0.5))
        ctx.fill(CGRect(x: 0, y: 0, width: cv.width, height: 2))
        ctx.setFillColor(c(0.35, 0.18, 0.08, 0.14))
        ctx.fill(CGRect(x: cv.width * 0.7, y: 0, width: 9, height: cv.height))
        return EnvPBR(diffuse: cv.image(),
                      normal: EnvImage.normalMap(height: height, w: w, h: h, strength: 1.4),
                      roughness: EnvImage.gray(rough, w: w, h: h))
    }

    // MARK: Reflection environment (equirectangular, very dark)

    static func environmentMap() -> CGImage? {
        guard let cv = EnvCanvas(w: 512, h: 256) else { return nil }
        let ctx = cv.ctx
        let W = cv.width, H = cv.height
        if let g = CGGradient(colorsSpace: EnvImage.colorSpace,
                              colors: [c(0.03, 0.025, 0.05), c(0.07, 0.05, 0.10), c(0.02, 0.02, 0.03)] as CFArray,
                              locations: [0, 0.5, 1]) {
            ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: H), end: CGPoint(x: 0, y: 0), options: [])
        }
        var rng = ArcadeRNG(seed: 0xE57)
        // Fluorescent troffers high up.
        for i in 0..<9 {
            let x = CGFloat(i) / 9 * W + rng.range(-10, 10)
            ctx.setFillColor(c(1.0, 0.95, 0.85, 0.9))
            ctx.fill(CGRect(x: x, y: H * 0.82, width: 34, height: 6))
        }
        // Neon from the aisles near the horizon.
        let neon: [CGColor] = [c(1, 0.3, 0.1), c(0.1, 0.9, 1), c(0.9, 0.2, 0.8), c(0.5, 1, 0.3)]
        for k in 0..<10 {
            ctx.saveGState()
            let col = neon[k % neon.count]
            ctx.setShadow(offset: .zero, blur: 14, color: col)
            ctx.setFillColor(col.copy(alpha: 0.85) ?? col)
            ctx.fill(CGRect(x: rng.unit() * W, y: H * rng.range(0.42, 0.62), width: rng.range(6, 18), height: rng.range(20, 50)))
            ctx.restoreGState()
        }
        return cv.image()
    }
}
