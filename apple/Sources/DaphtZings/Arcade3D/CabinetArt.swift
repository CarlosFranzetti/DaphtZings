import AppKit
import SceneKit
import DaphtZingsCore

// MARK: - Procedural cabinet art (all original, generated at runtime)

extension ArcadeArt {
    // MARK: Coin door "25 cents" sticker

    static func coinSticker() -> CGImage? {
        bitmap(256, 144) { ctx in
            let rect = CGRect(x: 0, y: 0, width: 256, height: 144)
            ctx.setFillColor(CGColor(srgbRed: 0.97, green: 0.86, blue: 0.20, alpha: 1))
            ctx.fill(rect)
            ctx.setStrokeColor(CGColor(srgbRed: 0.75, green: 0.10, blue: 0.10, alpha: 1))
            ctx.setLineWidth(8)
            ctx.stroke(rect.insetBy(dx: 7, dy: 7))
            let big = fittedFont("25\u{00A2}", maxWidth: 200, maxSize: 82, weight: .black, rounded: false)
            drawText("25\u{00A2}", in: CGRect(x: 0, y: 44, width: 256, height: 84), ctx: ctx, font: big,
                     color: NSColor(srgbRed: 0.72, green: 0.06, blue: 0.08, alpha: 1))
            let small = font(size: 20, weight: .bold, rounded: false)
            drawText("PER PLAY", in: CGRect(x: 0, y: 14, width: 256, height: 28), ctx: ctx, font: small,
                     color: NSColor(srgbRed: 0.20, green: 0.12, blue: 0.05, alpha: 1))
            // Age spots.
            var rng = ArcadeRNG(seed: 0x25C)
            for _ in 0..<22 {
                ctx.setFillColor(CGColor(srgbRed: 0.35, green: 0.22, blue: 0.08, alpha: rng.range(0.05, 0.16)))
                let s = rng.range(2, 7)
                ctx.fillEllipse(in: CGRect(x: rng.unit() * 256, y: rng.unit() * 144, width: s, height: s))
            }
        }
    }

    // MARK: Painted cabinet side (palette colours)

    static func paintedSide(primary: NSColor, secondary: NSColor) -> CGImage? {
        let seed = 0xAA17 &+ UInt64(abs(primary.redComponent * 255)) &* 131
        return bitmap(512, 1024) { ctx in
            drawLaminate(into: ctx, width: 512, height: 1024, primary: primary, secondary: secondary, seed: seed)
        }
    }

    /// Painted laminate side: gradient, contrasting kick stripes, roller speckle, routed T-moulding groove,
    /// grime at the foot and light scratches. Pure Core Graphics, safe off the main thread.
    static func drawLaminate(into ctx: CGContext, width: Int, height: Int, primary: NSColor, secondary: NSColor,
                             seed: UInt64) {
        let W = CGFloat(width), H = CGFloat(height)
        let k = W / 256
        var rng = ArcadeRNG(seed: seed ^ 0x1A3F)
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let base = primary.arcadeScaled(0.5)
        let dark = primary.arcadeScaled(0.28)
        if let g = CGGradient(colorsSpace: cs, colors: [base.cgColor, dark.cgColor] as CFArray, locations: [0, 1]) {
            ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: H), end: CGPoint(x: 0, y: 0), options: [])
        }
        // Contrasting stripes in the secondary colour.
        ctx.setFillColor(secondary.arcadeScaled(0.9).withAlphaComponent(0.9).cgColor)
        ctx.fill(CGRect(x: 0, y: H * 0.293, width: W, height: 14 * k))
        ctx.setFillColor(secondary.arcadeScaled(0.6).withAlphaComponent(0.8).cgColor)
        ctx.fill(CGRect(x: 0, y: H * 0.336, width: W, height: 5 * k))
        ctx.fill(CGRect(x: 0, y: H * 0.273, width: W, height: 5 * k))
        // Roller-paint speckle.
        for _ in 0..<Int(1400 * k * k) {
            let light = rng.unit() > 0.5
            ctx.setFillColor(CGColor(gray: light ? 1 : 0, alpha: rng.range(0.02, 0.07)))
            ctx.fill(CGRect(x: rng.unit() * W, y: rng.unit() * H, width: 2 * k, height: 2 * k))
        }
        // Routed T-moulding groove along the edges.
        ctx.setStrokeColor(CGColor(gray: 0, alpha: 0.35))
        ctx.setLineWidth(2 * k)
        ctx.stroke(CGRect(x: 0, y: 0, width: W, height: H).insetBy(dx: 3 * k, dy: 3 * k))
        ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.06))
        ctx.setLineWidth(1 * k)
        ctx.stroke(CGRect(x: 0, y: 0, width: W, height: H).insetBy(dx: 5 * k, dy: 5 * k))
        // Grime at the foot.
        ctx.setFillColor(CGColor(gray: 0, alpha: 0.32))
        ctx.fill(CGRect(x: 0, y: 0, width: W, height: H * 0.11))
        // Light scratches.
        for _ in 0..<Int(16 * k) {
            ctx.saveGState()
            ctx.translateBy(x: rng.unit() * W, y: rng.unit() * H)
            ctx.rotate(by: rng.range(-1.2, 1.2))
            ctx.setStrokeColor(CGColor(gray: 0.85, alpha: rng.range(0.04, 0.10)))
            ctx.setLineWidth(0.8 * k)
            ctx.move(to: .zero)
            ctx.addLine(to: CGPoint(x: rng.range(10, 40) * k, y: 0))
            ctx.strokePath()
            ctx.restoreGState()
        }
    }

    // MARK: Stickers (256 x 144, applied to the coin door and lower door)

    private static func stickerPlate(bg: CGColor, border: CGColor, lines: [(String, CGFloat, NSColor)], seed: UInt64,
                                     stripes: Bool = false) -> CGImage? {
        bitmap(256, 144) { ctx in
            let rect = CGRect(x: 0, y: 0, width: 256, height: 144)
            ctx.setFillColor(bg)
            ctx.fill(rect)
            if stripes {
                ctx.saveGState()
                ctx.clip(to: CGRect(x: 0, y: 0, width: 256, height: 16))
                ctx.setFillColor(CGColor(gray: 0.05, alpha: 1))
                var x: CGFloat = -20
                while x < 280 {
                    ctx.move(to: CGPoint(x: x, y: 0)); ctx.addLine(to: CGPoint(x: x + 14, y: 0))
                    ctx.addLine(to: CGPoint(x: x + 30, y: 16)); ctx.addLine(to: CGPoint(x: x + 16, y: 16))
                    ctx.fillPath()
                    x += 28
                }
                ctx.restoreGState()
            }
            ctx.setStrokeColor(border)
            ctx.setLineWidth(7)
            ctx.stroke(rect.insetBy(dx: 7, dy: 7))
            let total = max(1, lines.reduce(0) { $0 + $1.1 })
            let inner: CGFloat = 144 - 36
            var y: CGFloat = 144 - 18
            for (text, weight, color) in lines {
                let lh = inner * weight / total
                let f = fittedFont(text, maxWidth: 206, maxSize: lh * 0.92, weight: .heavy, rounded: false)
                drawText(text, in: CGRect(x: 0, y: y - lh, width: 256, height: lh), ctx: ctx, font: f, color: color)
                y -= lh
            }
            var rng = ArcadeRNG(seed: seed)
            for _ in 0..<26 {
                ctx.setFillColor(CGColor(srgbRed: 0.35, green: 0.22, blue: 0.08, alpha: rng.range(0.05, 0.16)))
                let s = rng.range(2, 7)
                ctx.fillEllipse(in: CGRect(x: rng.unit() * 256, y: rng.unit() * 144, width: s, height: s))
            }
            // A peeled corner crease.
            ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.35))
            ctx.setLineWidth(1.4)
            ctx.move(to: CGPoint(x: 0, y: rng.range(30, 110)))
            ctx.addLine(to: CGPoint(x: rng.range(30, 90), y: 144))
            ctx.strokePath()
        }
    }

    /// Coin door price stickers. Variant 0 is the classic 25 cent label.
    static func sticker(variant: Int) -> CGImage? {
        let red = NSColor(srgbRed: 0.72, green: 0.06, blue: 0.08, alpha: 1)
        let ink = NSColor(srgbRed: 0.12, green: 0.08, blue: 0.05, alpha: 1)
        switch ((variant % 5) + 5) % 5 {
        case 1:
            return stickerPlate(bg: CGColor(srgbRed: 0.97, green: 0.92, blue: 0.45, alpha: 1),
                                border: CGColor(srgbRed: 0.75, green: 0.10, blue: 0.10, alpha: 1),
                                lines: [("INSERT", 1, red), ("2 COINS", 1.2, red)], seed: 0x11)
        case 2:
            return stickerPlate(bg: CGColor(srgbRed: 0.95, green: 0.55, blue: 0.15, alpha: 1),
                                border: CGColor(gray: 0.1, alpha: 1),
                                lines: [("50\u{00A2}", 2, ink), ("PER GAME", 0.8, ink)], seed: 0x12)
        case 3:
            return stickerPlate(bg: CGColor(srgbRed: 0.45, green: 0.80, blue: 0.95, alpha: 1),
                                border: CGColor(srgbRed: 0.05, green: 0.2, blue: 0.5, alpha: 1),
                                lines: [("2 PLAYS", 1.2, NSColor(srgbRed: 0.04, green: 0.16, blue: 0.4, alpha: 1)),
                                        ("$1.00", 1.4, NSColor(srgbRed: 0.04, green: 0.16, blue: 0.4, alpha: 1))], seed: 0x13)
        case 4:
            return stickerPlate(bg: CGColor(srgbRed: 0.96, green: 0.96, blue: 0.9, alpha: 1),
                                border: CGColor(gray: 0.1, alpha: 1),
                                lines: [("NOT RESPONSIBLE", 0.8, ink), ("FOR LOST COINS", 0.8, ink)], seed: 0x14,
                                stripes: true)
        default:
            return coinSticker()
        }
    }

    /// Smaller notices stuck on the lower door.
    static func notice(variant: Int) -> CGImage? {
        let ink = NSColor(srgbRed: 0.1, green: 0.1, blue: 0.12, alpha: 1)
        switch ((variant % 4) + 4) % 4 {
        case 1:
            return stickerPlate(bg: CGColor(srgbRed: 0.93, green: 0.2, blue: 0.18, alpha: 1), border: CGColor(gray: 1, alpha: 1),
                                lines: [("NO LEANING", 1, .white), ("ON MACHINE", 0.8, .white)], seed: 0x21)
        case 2:
            return stickerPlate(bg: CGColor(srgbRed: 0.95, green: 0.95, blue: 0.95, alpha: 1), border: CGColor(gray: 0.15, alpha: 1),
                                lines: [("ASK ATTENDANT", 1, ink), ("FOR CHANGE", 0.9, ink)], seed: 0x22)
        case 3:
            return stickerPlate(bg: CGColor(srgbRed: 0.98, green: 0.85, blue: 0.2, alpha: 1), border: CGColor(gray: 0.1, alpha: 1),
                                lines: [("CAUTION", 1, ink), ("DO NOT SHAKE", 0.9, ink)], seed: 0x23, stripes: true)
        default:
            return stickerPlate(bg: CGColor(srgbRed: 0.96, green: 0.96, blue: 0.96, alpha: 1), border: CGColor(gray: 0.2, alpha: 1),
                                lines: [("SERVICE", 0.9, ink), ("555-0147", 1.1, ink)], seed: 0x24)
        }
    }

    // MARK: Side wear: bare wood at the edges, peeling decal corners (alpha overlay)

    static func sideWear(variant: Int) -> CGImage? {
        bitmap(256, 512) { ctx in
            var rng = ArcadeRNG(seed: 0x51DE0 &+ UInt64(variant) &* 977)
            let wood = CGColor(srgbRed: 0.55, green: 0.40, blue: 0.26, alpha: 1)
            let paleWood = CGColor(srgbRed: 0.72, green: 0.58, blue: 0.40, alpha: 1)
            // Worn edge strips: ragged patches along the borders where paint has gone.
            for edge in 0..<4 {
                var t: CGFloat = 0
                let length: CGFloat = edge < 2 ? 512 : 256
                while t < length {
                    let seg = rng.range(10, 46)
                    let depth = rng.range(1.5, 9) * (rng.unit() > 0.55 ? 1 : 0.2)
                    let patch = rng.unit() > 0.5 ? wood : paleWood
                    ctx.setFillColor(patch.copy(alpha: 0.8) ?? patch)
                    switch edge {
                    case 0: ctx.fill(CGRect(x: 0, y: t, width: depth, height: seg))
                    case 1: ctx.fill(CGRect(x: 256 - depth, y: t, width: depth, height: seg))
                    case 2: ctx.fill(CGRect(x: t, y: 0, width: seg, height: depth * 1.6))
                    default: ctx.fill(CGRect(x: t, y: 512 - depth, width: seg, height: depth))
                    }
                    t += seg
                }
            }
            // Peeling decal flaps at a couple of corners (pale curled paper).
            for _ in 0..<(1 + variant % 3) {
                let cornerX: CGFloat = rng.unit() > 0.5 ? 0 : 256
                let cornerY: CGFloat = rng.unit() > 0.5 ? 70 : 480
                let s = rng.range(26, 60)
                ctx.saveGState()
                ctx.setShadow(offset: CGSize(width: 2, height: -2), blur: 5, color: CGColor(gray: 0, alpha: 0.5))
                ctx.setFillColor(CGColor(srgbRed: 0.86, green: 0.82, blue: 0.72, alpha: 0.85))
                ctx.move(to: CGPoint(x: cornerX, y: cornerY))
                ctx.addLine(to: CGPoint(x: cornerX + (cornerX == 0 ? s : -s), y: cornerY))
                ctx.addLine(to: CGPoint(x: cornerX, y: cornerY + (cornerY < 256 ? s : -s)))
                ctx.closePath()
                ctx.fillPath()
                ctx.restoreGState()
            }
            // Scuffs and scrapes.
            for _ in 0..<26 {
                ctx.saveGState()
                ctx.translateBy(x: rng.unit() * 256, y: rng.range(0, 260))
                ctx.rotate(by: rng.range(-0.6, 0.6))
                ctx.setStrokeColor(CGColor(srgbRed: 0.8, green: 0.7, blue: 0.55, alpha: rng.range(0.10, 0.28)))
                ctx.setLineWidth(rng.range(0.6, 1.8))
                ctx.move(to: .zero)
                ctx.addLine(to: CGPoint(x: rng.range(14, 70), y: 0))
                ctx.strokePath()
                ctx.restoreGState()
            }
            // Dirt where hands and shoes meet the cabinet.
            ctx.setFillColor(CGColor(gray: 0, alpha: 0.22))
            ctx.fill(CGRect(x: 0, y: 0, width: 256, height: 42))
        }
    }

    // MARK: Control panel wear: scratches, cigarette burns, stickers

    static func panelWear(variant: Int) -> CGImage? {
        bitmap(512, 192) { ctx in
            var rng = ArcadeRNG(seed: 0xC0DE0 &+ UInt64(variant) &* 733)
            // Scratches, denser near the joystick (left) and buttons (right).
            for i in 0..<70 {
                let clusterX: CGFloat = i % 2 == 0 ? 130 : 330
                let x = clusterX + rng.range(-110, 110)
                let y = rng.range(30, 150)
                ctx.saveGState()
                ctx.translateBy(x: x, y: y)
                ctx.rotate(by: rng.range(-1.4, 1.4))
                ctx.setStrokeColor(CGColor(gray: 0.92, alpha: rng.range(0.10, 0.34)))
                ctx.setLineWidth(rng.range(0.5, 1.4))
                ctx.move(to: .zero)
                ctx.addLine(to: CGPoint(x: rng.range(10, 60), y: rng.range(-3, 3)))
                ctx.strokePath()
                ctx.restoreGState()
            }
            // Cigarette burns: brown ring, dark core.
            for _ in 0..<(2 + variant % 3) {
                let x = rng.range(30, 480), y = rng.range(24, 168), r = rng.range(5, 9)
                ctx.setFillColor(CGColor(srgbRed: 0.30, green: 0.16, blue: 0.06, alpha: 0.75))
                ctx.fillEllipse(in: CGRect(x: x - r, y: y - r * 0.8, width: r * 2, height: r * 1.6))
                ctx.setFillColor(CGColor(gray: 0.02, alpha: 0.9))
                ctx.fillEllipse(in: CGRect(x: x - r * 0.55, y: y - r * 0.45, width: r * 1.1, height: r * 0.9))
            }
            // Stickers.
            let colours: [(CGFloat, CGFloat, CGFloat)] = [(0.95, 0.25, 0.30), (0.20, 0.75, 0.95), (0.95, 0.85, 0.20), (0.45, 0.90, 0.35)]
            for _ in 0..<(1 + variant % 2) {
                let c = colours[Int(rng.unit() * CGFloat(colours.count)) % colours.count]
                let w = rng.range(34, 70), h = rng.range(18, 34)
                ctx.saveGState()
                ctx.translateBy(x: rng.range(60, 450), y: rng.range(30, 160))
                ctx.rotate(by: rng.range(-0.3, 0.3))
                ctx.setFillColor(CGColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 0.88))
                ctx.fill(CGRect(x: -w / 2, y: -h / 2, width: w, height: h))
                ctx.setStrokeColor(CGColor(gray: 0.05, alpha: 0.7))
                ctx.setLineWidth(2)
                ctx.move(to: CGPoint(x: -w * 0.35, y: 0))
                for k in 1...6 {
                    ctx.addLine(to: CGPoint(x: -w * 0.35 + w * 0.7 * CGFloat(k) / 6, y: (k % 2 == 0 ? 1 : -1) * h * 0.22))
                }
                ctx.strokePath()
                ctx.restoreGState()
            }
            // Grime ring around where hands rest.
            ctx.setFillColor(CGColor(gray: 0, alpha: 0.14))
            ctx.fill(CGRect(x: 0, y: 0, width: 512, height: 18))
        }
    }

    // MARK: Front / coin door grime

    static func frontGrime(variant: Int) -> CGImage? {
        bitmap(256, 256) { ctx in
            var rng = ArcadeRNG(seed: 0xF20171 &+ UInt64(variant) &* 411)
            let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
            if let g = CGGradient(colorsSpace: cs,
                                  colors: [CGColor(gray: 0, alpha: 0.55), CGColor(gray: 0, alpha: 0)] as CFArray,
                                  locations: [0, 1]) {
                ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: 120), options: [])
            }
            for _ in 0..<24 {
                let cx = rng.unit() * 256, cy = rng.range(0, 200), r = rng.range(10, 40)
                let col = CGColor(srgbRed: 0.10, green: 0.07, blue: 0.04, alpha: rng.range(0.08, 0.22))
                ctx.saveGState()
                ctx.setShadow(offset: .zero, blur: r * 0.7, color: col)
                ctx.setFillColor(col)
                ctx.fillEllipse(in: CGRect(x: cx - r / 2, y: cy - r * 0.3, width: r, height: r * 0.6))
                ctx.restoreGState()
            }
            // Coin-door wear: polished scuffs around the coin plate.
            for _ in 0..<30 {
                ctx.saveGState()
                ctx.translateBy(x: rng.range(70, 190), y: rng.range(90, 190))
                ctx.rotate(by: rng.range(-0.5, 0.5))
                ctx.setStrokeColor(CGColor(gray: 0.9, alpha: rng.range(0.08, 0.2)))
                ctx.setLineWidth(rng.range(0.5, 1.5))
                ctx.move(to: .zero)
                ctx.addLine(to: CGPoint(x: rng.range(8, 36), y: 0))
                ctx.strokePath()
                ctx.restoreGState()
            }
        }
    }

    // MARK: Inner bezel shadow (transparent centre, dark rim)

    static func innerShadow() -> CGImage? {
        bitmap(256, 192) { ctx in
            let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
            guard let g = CGGradient(colorsSpace: cs,
                                     colors: [CGColor(gray: 0, alpha: 0.65), CGColor(gray: 0, alpha: 0)] as CFArray,
                                     locations: [0, 1]) else { return }
            let w: CGFloat = 256, h: CGFloat = 192, d: CGFloat = 22
            ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: 0), end: CGPoint(x: d, y: 0), options: [])
            ctx.drawLinearGradient(g, start: CGPoint(x: w, y: 0), end: CGPoint(x: w - d, y: 0), options: [])
            ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: h), end: CGPoint(x: 0, y: h - d), options: [])
            ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: d), options: [])
        }
    }

    // MARK: Screen glow cast onto the control panel

    static func panelGlow() -> CGImage? {
        bitmap(128, 64) { ctx in
            let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
            guard let g = CGGradient(colorsSpace: cs,
                                     colors: [CGColor(gray: 1, alpha: 0.9), CGColor(gray: 1, alpha: 0.3), CGColor(gray: 1, alpha: 0)] as CFArray,
                                     locations: [0, 0.5, 1]) else { return }
            ctx.drawRadialGradient(g, startCenter: CGPoint(x: 64, y: 64), startRadius: 0,
                                   endCenter: CGPoint(x: 64, y: 64), endRadius: 64, options: [])
        }
    }

    // MARK: Cracked glass corner

    static func crack(variant: Int) -> CGImage? {
        bitmap(256, 256) { ctx in
            var rng = ArcadeRNG(seed: 0xC8AC4 &+ UInt64(variant) &* 53)
            let origin = CGPoint(x: 232, y: 232)          // top-right corner of the image
            ctx.setLineCap(.round)
            for pass in 0..<2 {
                ctx.setStrokeColor(pass == 0 ? CGColor(gray: 0, alpha: 0.55) : CGColor(gray: 1, alpha: 0.75))
                var local = ArcadeRNG(seed: 0xC8AC4 &+ UInt64(variant) &* 53)
                for _ in 0..<7 {
                    var p = origin
                    var ang = local.range(.pi * 1.05, .pi * 1.45)
                    ctx.setLineWidth(pass == 0 ? 2.6 : 1.1)
                    ctx.move(to: CGPoint(x: p.x + (pass == 0 ? 1 : 0), y: p.y - (pass == 0 ? 1 : 0)))
                    for _ in 0..<7 {
                        let len = local.range(14, 36)
                        ang += local.range(-0.35, 0.35)
                        p = CGPoint(x: p.x + cos(ang) * len, y: p.y + sin(ang) * len)
                        ctx.addLine(to: p)
                    }
                    ctx.strokePath()
                }
            }
            _ = rng.unit()
        }
    }

    // MARK: Soft environment gradient used as the glass reflection

    static func glassReflection() -> CGImage? {
        bitmap(128, 128) { ctx in
            let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
            ctx.setFillColor(CGColor(srgbRed: 0.04, green: 0.04, blue: 0.07, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: 128, height: 128))
            if let g = CGGradient(colorsSpace: cs,
                                  colors: [CGColor(srgbRed: 0.85, green: 0.78, blue: 1.0, alpha: 1), CGColor(gray: 0, alpha: 0)] as CFArray,
                                  locations: [0, 1]) {
                ctx.drawRadialGradient(g, startCenter: CGPoint(x: 38, y: 92), startRadius: 0,
                                       endCenter: CGPoint(x: 38, y: 92), endRadius: 60, options: [])
            }
            if let g = CGGradient(colorsSpace: cs,
                                  colors: [CGColor(srgbRed: 1.0, green: 0.85, blue: 0.6, alpha: 0.8), CGColor(gray: 0, alpha: 0)] as CFArray,
                                  locations: [0, 1]) {
                ctx.drawRadialGradient(g, startCenter: CGPoint(x: 100, y: 30), startRadius: 0,
                                       endCenter: CGPoint(x: 100, y: 30), endRadius: 44, options: [])
            }
        }
    }

    // MARK: Procedural bezel (used when no Bezel Project art exists)

    /// Normalised screen hole of `proceduralBezel`, origin bottom-left.
    static let proceduralBezelHole = CGRect(x: 0.09, y: 0.10, width: 0.82, height: 0.80)

    static func proceduralBezel(title: String, primary: NSColor, secondary: NSColor) -> CGImage? {
        bitmap(1024, 768) { ctx in
            let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
            let full = CGRect(x: 0, y: 0, width: 1024, height: 768)
            let top = primary.arcadeScaled(0.34)
            let bottom = secondary.arcadeScaled(0.16)
            if let g = CGGradient(colorsSpace: cs, colors: [top.cgColor, bottom.cgColor] as CFArray, locations: [0, 1]) {
                ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: 768), end: CGPoint(x: 0, y: 0), options: [])
            }
            // Outer rounded frame highlight.
            let frame = CGPath(roundedRect: full.insetBy(dx: 10, dy: 10), cornerWidth: 46, cornerHeight: 46, transform: nil)
            ctx.addPath(frame)
            ctx.setStrokeColor(primary.arcadeScaled(1.0).withAlphaComponent(0.8).cgColor)
            ctx.setLineWidth(5)
            ctx.strokePath()
            let frame2 = CGPath(roundedRect: full.insetBy(dx: 24, dy: 24), cornerWidth: 38, cornerHeight: 38, transform: nil)
            ctx.addPath(frame2)
            ctx.setStrokeColor(CGColor(gray: 0, alpha: 0.5))
            ctx.setLineWidth(3)
            ctx.strokePath()

            // Cut the transparent screen hole.
            let h = proceduralBezelHole
            let hole = CGRect(x: h.minX * 1024, y: h.minY * 768, width: h.width * 1024, height: h.height * 768)
            let holePath = CGPath(roundedRect: hole, cornerWidth: 34, cornerHeight: 34, transform: nil)
            ctx.saveGState()
            ctx.addPath(holePath)
            ctx.clip()
            ctx.clear(hole)
            ctx.restoreGState()
            // Glowing lip around the hole.
            ctx.addPath(holePath)
            ctx.setStrokeColor(primary.arcadeMixed(with: .white, 0.4).withAlphaComponent(0.9).cgColor)
            ctx.setLineWidth(6)
            ctx.strokePath()
            ctx.addPath(CGPath(roundedRect: hole.insetBy(dx: -8, dy: -8), cornerWidth: 40, cornerHeight: 40, transform: nil))
            ctx.setStrokeColor(CGColor(gray: 0, alpha: 0.55))
            ctx.setLineWidth(5)
            ctx.strokePath()

            // Title in small caps along the lower bar.
            drawSmallCaps(title, in: CGRect(x: 80, y: 12, width: 864, height: 56), ctx: ctx,
                          size: 40, color: primary.arcadeMixed(with: .white, 0.55))
        }
    }

    /// Small caps: the first letter of each word full size, the rest uppercase at a reduced size.
    static func drawSmallCaps(_ text: String, in rect: CGRect, ctx: CGContext, size: CGFloat, color: NSColor) {
        var fontSize = size
        var attr = smallCapsString(text, size: fontSize, color: color)
        while fontSize > 10, attr.size().width > rect.width {
            fontSize -= 2
            attr = smallCapsString(text, size: fontSize, color: color)
        }
        let s = attr.size()
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        attr.draw(at: CGPoint(x: rect.midX - s.width / 2, y: rect.midY - s.height / 2))
        NSGraphicsContext.restoreGraphicsState()
    }

    private static func smallCapsString(_ text: String, size: CGFloat, color: NSColor) -> NSAttributedString {
        let out = NSMutableAttributedString()
        let big = font(size: size, weight: .heavy, rounded: true)
        let small = font(size: size * 0.78, weight: .heavy, rounded: true)
        let words = text.split(separator: " ", omittingEmptySubsequences: true)
        for (wi, word) in words.enumerated() {
            let upper = word.uppercased()
            guard let first = upper.first else { continue }
            let rest = String(upper.dropFirst())
            out.append(NSAttributedString(string: String(first), attributes: [.font: big, .foregroundColor: color, .kern: size * 0.04]))
            if !rest.isEmpty {
                out.append(NSAttributedString(string: rest, attributes: [.font: small, .foregroundColor: color, .kern: size * 0.04]))
            }
            if wi < words.count - 1 {
                out.append(NSAttributedString(string: "  ", attributes: [.font: small, .foregroundColor: color]))
            }
        }
        return out
    }
}

// MARK: - Texture caches

@MainActor
enum CabinetTextures {
    private static var paintedSides: [Int: CGImage] = [:]
    private static var sideWears: [Int: CGImage] = [:]
    private static var panelWears: [Int: CGImage] = [:]
    private static var grimes: [Int: CGImage] = [:]
    private static var cracks: [Int: CGImage] = [:]

    static let coinSticker: CGImage? = ArcadeArt.coinSticker()
    static let innerShadow: CGImage? = ArcadeArt.innerShadow()
    static let panelGlow: CGImage? = ArcadeArt.panelGlow()
    static let glassReflection: CGImage? = ArcadeArt.glassReflection()
    static let paintNormal: CGImage? = CabinetNoise.paintNormal()
    static let bodyNormal: CGImage? = CabinetNoise.bodyNormal()
    static let brushedNormal: CGImage? = CabinetNoise.brushedNormal()
    static let metalRoughness: CGImage? = ArcadeArt.roughnessMap(size: 128, base: 0.32, variation: 0.12, seed: 0x3E7A1)
    static let bodyRoughness: CGImage? = ArcadeArt.roughnessMap(size: 128, base: 0.62, variation: 0.14, seed: 0xB0D7)

    private static var stickers: [Int: CGImage] = [:]
    private static var notices: [Int: CGImage] = [:]

    static func sticker(_ variant: Int) -> CGImage? {
        if let hit = stickers[variant] { return hit }
        guard let img = ArcadeArt.sticker(variant: variant) else { return nil }
        stickers[variant] = img
        return img
    }

    static func notice(_ variant: Int) -> CGImage? {
        if let hit = notices[variant] { return hit }
        guard let img = ArcadeArt.notice(variant: variant) else { return nil }
        notices[variant] = img
        return img
    }

    static func paintedSide(primary: CabinetRGB, secondary: CabinetRGB) -> CGImage? {
        let key = primary.key << 12 | secondary.key
        if let hit = paintedSides[key] { return hit }
        guard let img = ArcadeArt.paintedSide(primary: primary.nsColor, secondary: secondary.nsColor) else { return nil }
        paintedSides[key] = img
        return img
    }

    static func sideWear(_ variant: Int) -> CGImage? {
        if let hit = sideWears[variant] { return hit }
        guard let img = ArcadeArt.sideWear(variant: variant) else { return nil }
        sideWears[variant] = img
        return img
    }

    static func panelWear(_ variant: Int) -> CGImage? {
        if let hit = panelWears[variant] { return hit }
        guard let img = ArcadeArt.panelWear(variant: variant) else { return nil }
        panelWears[variant] = img
        return img
    }

    static func grime(_ variant: Int) -> CGImage? {
        if let hit = grimes[variant] { return hit }
        guard let img = ArcadeArt.frontGrime(variant: variant) else { return nil }
        grimes[variant] = img
        return img
    }

    static func crack(_ variant: Int) -> CGImage? {
        if let hit = cracks[variant] { return hit }
        guard let img = ArcadeArt.crack(variant: variant) else { return nil }
        cracks[variant] = img
        return img
    }
}
