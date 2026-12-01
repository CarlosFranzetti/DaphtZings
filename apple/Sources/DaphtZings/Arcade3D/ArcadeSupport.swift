import AppKit
import ImageIO
import SceneKit
import DaphtZingsCore

// MARK: - Quality

/// Performance / quality presets for the 3D arcade. Persisted in UserDefaults under "arcadeQuality".
enum ArcadeQuality: String, CaseIterable, Identifiable, Sendable {
    case low, medium, high

    var id: String { rawValue }

    static let defaultsKey = "arcadeQuality"

    static var stored: ArcadeQuality {
        get { ArcadeQuality(rawValue: UserDefaults.standard.string(forKey: defaultsKey) ?? "") ?? .high }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: defaultsKey) }
    }

    var label: String {
        switch self {
        case .low: return "Low"
        case .medium: return "Medium"
        case .high: return "High"
        }
    }

    var antialiasing: SCNAntialiasingMode {
        switch self {
        case .low: return .none
        case .medium: return .multisampling2X
        case .high: return .multisampling4X
        }
    }

    var bloomIntensity: CGFloat {
        switch self {
        case .low: return 0
        case .medium: return 0.45
        case .high: return 0.7
        }
    }

    var bloomIterations: Int {
        switch self {
        case .low: return 1
        case .medium: return 2
        case .high: return 3
        }
    }

    var bloomBlurRadius: CGFloat {
        switch self {
        case .low: return 4
        case .medium: return 7
        case .high: return 10
        }
    }

    var shadowsEnabled: Bool { self != .low }

    var shadowMapSize: CGFloat {
        switch self {
        case .low: return 512
        case .medium: return 1024
        case .high: return 2048
        }
    }

    var shadowSampleCount: Int {
        switch self {
        case .low: return 1
        case .medium: return 4
        case .high: return 8
        }
    }

    /// How many cabinets may play preview video at once.
    var maxVideos: Int {
        switch self {
        case .low: return 1
        case .medium: return 2
        case .high: return 2
        }
    }

    var aisleLights: Bool { self == .high }

    var drawDistance: CGFloat {
        switch self {
        case .low: return 45
        case .medium: return 60
        case .high: return 85
        }
    }
}

// MARK: - Aisles and palette

/// A themed aisle. Several `GameCategory` values may share one aisle.
enum AisleKind: Int, CaseIterable {
    case originals, lightgun, remasters, fanMade, homebrew, lost

    var title: String {
        switch self {
        case .originals: return "Arcade Originals"
        case .lightgun: return "Lightgun Alley"
        case .remasters: return "Singe Remasters"
        case .fanMade: return "Fan-Made Corner"
        case .homebrew: return "Homebrew"
        case .lost: return "Lost & Rare"
        }
    }

    var categories: [GameCategory] {
        switch self {
        case .originals: return [.arcadeOriginal]
        case .lightgun: return [.lightgun]
        case .remasters: return [.singePort, .remaster]
        case .fanMade: return [.fanMade]
        case .homebrew: return [.homebrew]
        case .lost: return [.historyOnly]
        }
    }

    var accent: NSColor {
        switch self {
        case .originals: return ArcadePalette.nsColor(for: .arcadeOriginal)
        case .lightgun: return ArcadePalette.nsColor(for: .lightgun)
        case .remasters: return ArcadePalette.nsColor(for: .remaster)
        case .fanMade: return ArcadePalette.nsColor(for: .fanMade)
        case .homebrew: return ArcadePalette.nsColor(for: .homebrew)
        case .lost: return ArcadePalette.nsColor(for: .historyOnly)
        }
    }
}

enum ArcadePalette {
    static func nsColor(for category: GameCategory) -> NSColor {
        switch category {
        case .arcadeOriginal: return NSColor(srgbRed: 1.00, green: 0.56, blue: 0.12, alpha: 1)
        case .singePort: return NSColor(srgbRed: 0.10, green: 0.82, blue: 0.76, alpha: 1)
        case .lightgun: return NSColor(srgbRed: 1.00, green: 0.22, blue: 0.28, alpha: 1)
        case .remaster: return NSColor(srgbRed: 0.68, green: 0.42, blue: 1.00, alpha: 1)
        case .fanMade: return NSColor(srgbRed: 0.52, green: 1.00, blue: 0.30, alpha: 1)
        case .homebrew: return NSColor(srgbRed: 0.26, green: 0.58, blue: 1.00, alpha: 1)
        case .historyOnly: return NSColor(srgbRed: 0.62, green: 0.64, blue: 0.72, alpha: 1)
        }
    }
}

extension NSColor {
    func arcadeScaled(_ factor: CGFloat) -> NSColor {
        let c = usingColorSpace(.sRGB) ?? self
        return NSColor(srgbRed: min(1, c.redComponent * factor),
                       green: min(1, c.greenComponent * factor),
                       blue: min(1, c.blueComponent * factor),
                       alpha: c.alphaComponent)
    }

    func arcadeMixed(with other: NSColor, _ t: CGFloat) -> NSColor {
        let a = usingColorSpace(.sRGB) ?? self
        let b = other.usingColorSpace(.sRGB) ?? other
        return NSColor(srgbRed: a.redComponent + (b.redComponent - a.redComponent) * t,
                       green: a.greenComponent + (b.greenComponent - a.greenComponent) * t,
                       blue: a.blueComponent + (b.blueComponent - a.blueComponent) * t,
                       alpha: a.alphaComponent + (b.alphaComponent - a.alphaComponent) * t)
    }
}

// MARK: - Layout (shared with the HUD mini map)

struct ArcadeLayout: @unchecked Sendable {
    struct Aisle: @unchecked Sendable {
        var rect: CGRect          // x/z extents of the aisle bay
        var title: String
        var accent: NSColor
        var entry: CGPoint        // lane point just inside the bay (x/z)
        var yaw: CGFloat          // yaw that looks down the bay from its entry
    }

    struct Dot: @unchecked Sendable {
        var point: CGPoint        // x/z
        var accent: NSColor
    }

    var bounds: CGRect            // walkable x/z rectangle (z stored in y)
    var concourse: CGRect
    var aisles: [Aisle]
    var dots: [Dot]
    var colliders: [CGRect]       // x/z AABBs (z stored in y)
    var spawn: CGPoint
    var spawnYaw: CGFloat

    static let empty = ArcadeLayout(bounds: CGRect(x: -20, y: 0, width: 40, height: 50),
                                    concourse: CGRect(x: -3, y: 0, width: 6, height: 50),
                                    aisles: [], dots: [], colliders: [],
                                    spawn: CGPoint(x: 0, y: 1.5), spawnYaw: .pi)
}

// MARK: - Deterministic RNG

struct ArcadeRNG {
    var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next64() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func unit() -> CGFloat {
        CGFloat(next64() >> 11) / CGFloat(UInt64(1) << 53)
    }

    mutating func range(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * unit() }
}

// MARK: - Async image loading (ImageIO, off the main thread)

struct ArcadeSendableImage: @unchecked Sendable {
    let image: CGImage
}

enum ArcadeImageLoader {
    static func thumbnail(url: URL, maxPixel: Int) async -> ArcadeSendableImage? {
        await Task.detached(priority: .utility) { () -> ArcadeSendableImage? in
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            let opts: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixel
            ]
            guard let img = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
            return ArcadeSendableImage(image: img)
        }.value
    }
}

// MARK: - Procedural art (Core Graphics)

/// All artwork here is original and generated at runtime. Pure Core Graphics, so it is nonisolated and
/// safe to call from a background task (the 3D arcade generates its textures off the main thread).
enum ArcadeArt {
    static func bitmap(_ w: Int, _ h: Int, _ draw: (CGContext) -> Void) -> CGImage? {
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.setAllowsAntialiasing(true)
        draw(ctx)
        return ctx.makeImage()
    }

    // MARK: Text helpers

    static func font(size: CGFloat, weight: NSFont.Weight, rounded: Bool) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        if rounded, let d = base.fontDescriptor.withDesign(.rounded), let f = NSFont(descriptor: d, size: size) {
            return f
        }
        return base
    }

    static func fittedFont(_ s: String, maxWidth: CGFloat, maxSize: CGFloat, weight: NSFont.Weight, rounded: Bool) -> NSFont {
        var size = maxSize
        var f = font(size: size, weight: weight, rounded: rounded)
        while size > 8 {
            f = font(size: size, weight: weight, rounded: rounded)
            let w = (s as NSString).size(withAttributes: [.font: f]).width
            if w <= maxWidth { break }
            size -= 2
        }
        return f
    }

    static func drawText(_ s: String, in rect: CGRect, ctx: CGContext, font: NSFont, color: NSColor) {
        let ps = NSMutableParagraphStyle()
        ps.alignment = .center
        ps.lineBreakMode = .byClipping
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: ps]
        let str = NSAttributedString(string: s, attributes: attrs)
        let size = str.size()
        let r = CGRect(x: rect.minX, y: rect.midY - size.height / 2, width: rect.width, height: size.height)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        str.draw(in: r)
        NSGraphicsContext.restoreGraphicsState()
    }

    // MARK: Carpet: neon confetti (seamless tile)

    static func carpet(size: Int = 512) -> CGImage? {
        var rng = ArcadeRNG(seed: 0xDA97F7)
        let palette: [(CGFloat, CGFloat, CGFloat)] = [
            (1.00, 0.12, 0.62), (0.10, 0.88, 1.00), (1.00, 0.84, 0.12), (0.52, 1.00, 0.22), (0.62, 0.32, 1.00)
        ]
        return bitmap(size, size) { ctx in
            let S = CGFloat(size)
            ctx.setFillColor(CGColor(srgbRed: 0.030, green: 0.027, blue: 0.058, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: S, height: S))

            // Fibre speckle.
            for _ in 0..<2600 {
                let x = rng.unit() * S, y = rng.unit() * S
                ctx.setFillColor(CGColor(srgbRed: 0.55, green: 0.55, blue: 0.85, alpha: rng.range(0.02, 0.07)))
                ctx.fill(CGRect(x: x, y: y, width: 1.6, height: 1.6))
            }

            // Confetti: bars, triangles, dots, zigzags, rings. Drawn at 9 offsets so the tile wraps.
            for _ in 0..<64 {
                let cx = rng.unit() * S, cy = rng.unit() * S
                let kind = Int(rng.unit() * 5) % 5
                let sz = rng.range(7, 22)
                let ang = rng.range(0, .pi)
                let p = palette[Int(rng.unit() * CGFloat(palette.count)) % palette.count]
                let alpha = rng.range(0.38, 0.62)
                let col = CGColor(srgbRed: p.0, green: p.1, blue: p.2, alpha: alpha)
                for ox in [-S, 0, S] {
                    for oy in [-S, 0, S] {
                        ctx.saveGState()
                        ctx.translateBy(x: cx + ox, y: cy + oy)
                        ctx.rotate(by: ang)
                        ctx.setFillColor(col)
                        ctx.setStrokeColor(col)
                        ctx.setLineWidth(max(2, sz * 0.16))
                        ctx.setLineCap(.round)
                        ctx.setLineJoin(.round)
                        switch kind {
                        case 0:
                            ctx.fill(CGRect(x: -sz, y: -sz * 0.17, width: sz * 2, height: sz * 0.34))
                        case 1:
                            ctx.move(to: CGPoint(x: -sz * 0.8, y: -sz * 0.6))
                            ctx.addLine(to: CGPoint(x: sz * 0.8, y: -sz * 0.6))
                            ctx.addLine(to: CGPoint(x: 0, y: sz * 0.8))
                            ctx.closePath()
                            ctx.fillPath()
                        case 2:
                            ctx.fillEllipse(in: CGRect(x: -sz * 0.4, y: -sz * 0.4, width: sz * 0.8, height: sz * 0.8))
                        case 3:
                            ctx.move(to: CGPoint(x: -sz, y: 0))
                            for k in 1...8 {
                                let x = -sz + 2 * sz * CGFloat(k) / 8
                                let y = (k % 2 == 0 ? 1 : -1) * sz * 0.38
                                ctx.addLine(to: CGPoint(x: x, y: y))
                            }
                            ctx.strokePath()
                        default:
                            ctx.strokeEllipse(in: CGRect(x: -sz * 0.5, y: -sz * 0.5, width: sz, height: sz))
                        }
                        ctx.restoreGState()
                    }
                }
            }

            // Wear: soft stains and scuffs (wrapped so the tile stays seamless).
            for _ in 0..<14 {
                let cx = rng.unit() * S, cy = rng.unit() * S
                let r = rng.range(24, 70)
                let tint = rng.unit() > 0.5
                let col = tint ? CGColor(srgbRed: 0.20, green: 0.10, blue: 0.05, alpha: 0.20)
                                : CGColor(srgbRed: 0.0, green: 0.0, blue: 0.0, alpha: 0.28)
                for ox in [-S, 0, S] {
                    for oy in [-S, 0, S] {
                        ctx.saveGState()
                        ctx.setShadow(offset: .zero, blur: r * 0.7, color: col)
                        ctx.setFillColor(col)
                        ctx.fillEllipse(in: CGRect(x: cx + ox - r * 0.5, y: cy + oy - r * 0.35, width: r, height: r * 0.7))
                        ctx.restoreGState()
                    }
                }
            }
            for _ in 0..<40 {
                let cx = rng.unit() * S, cy = rng.unit() * S
                let len = rng.range(30, 90), ang = rng.range(-0.5, 0.5)
                ctx.saveGState()
                ctx.translateBy(x: cx, y: cy)
                ctx.rotate(by: ang)
                ctx.setStrokeColor(CGColor(srgbRed: 0.55, green: 0.5, blue: 0.62, alpha: rng.range(0.03, 0.08)))
                ctx.setLineWidth(rng.range(2, 6))
                ctx.setLineCap(.round)
                ctx.move(to: CGPoint(x: -len / 2, y: 0))
                ctx.addLine(to: CGPoint(x: len / 2, y: 0))
                ctx.strokePath()
                ctx.restoreGState()
            }
        }
    }

    /// Grey roughness map (SceneKit reads the red channel). Mostly rough with worn, shinier patches.
    static func roughnessMap(size: Int, base: CGFloat, variation: CGFloat, seed: UInt64) -> CGImage? {
        var rng = ArcadeRNG(seed: seed)
        return bitmap(size, size) { ctx in
            let S = CGFloat(size)
            ctx.setFillColor(CGColor(gray: base, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: S, height: S))
            for _ in 0..<60 {
                let cx = rng.unit() * S, cy = rng.unit() * S
                let r = rng.range(10, 60)
                let g = max(0.15, min(1, base + rng.range(-variation, variation)))
                let col = CGColor(gray: g, alpha: 0.5)
                for ox in [-S, 0, S] {
                    for oy in [-S, 0, S] {
                        ctx.saveGState()
                        ctx.setShadow(offset: .zero, blur: r * 0.6, color: col)
                        ctx.setFillColor(col)
                        ctx.fillEllipse(in: CGRect(x: cx + ox - r / 2, y: cy + oy - r / 2, width: r, height: r))
                        ctx.restoreGState()
                    }
                }
            }
        }
    }

    // MARK: Dirty walls (tiles horizontally)

    static func wallTexture() -> CGImage? {
        var rng = ArcadeRNG(seed: 0x57A11)
        return bitmap(512, 512) { ctx in
            let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
            if let g = CGGradient(colorsSpace: cs,
                                  colors: [CGColor(srgbRed: 0.04, green: 0.03, blue: 0.05, alpha: 1),
                                           CGColor(srgbRed: 0.13, green: 0.10, blue: 0.15, alpha: 1),
                                           CGColor(srgbRed: 0.08, green: 0.06, blue: 0.09, alpha: 1)] as CFArray,
                                  locations: [0, 0.45, 1]) {
                ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: 512), options: [])
            }
            // Vertical grime streaks.
            for _ in 0..<70 {
                let x = rng.unit() * 512
                let w = rng.range(2, 14)
                let h = rng.range(80, 380)
                let top = rng.range(250, 512)
                ctx.setFillColor(CGColor(srgbRed: 0.02, green: 0.015, blue: 0.02, alpha: rng.range(0.06, 0.2)))
                ctx.fill(CGRect(x: x, y: top - h, width: w, height: h))
            }
            // Blotches and speckle.
            for _ in 0..<30 {
                let cx = rng.unit() * 512, cy = rng.unit() * 512, r = rng.range(20, 80)
                let col = CGColor(srgbRed: 0.03, green: 0.02, blue: 0.03, alpha: 0.18)
                ctx.saveGState()
                ctx.setShadow(offset: .zero, blur: r * 0.6, color: col)
                ctx.setFillColor(col)
                ctx.fillEllipse(in: CGRect(x: cx - r / 2, y: cy - r / 2, width: r, height: r))
                ctx.restoreGState()
            }
            for _ in 0..<1800 {
                ctx.setFillColor(CGColor(gray: rng.unit() > 0.5 ? 0.6 : 0, alpha: rng.range(0.02, 0.06)))
                ctx.fill(CGRect(x: rng.unit() * 512, y: rng.unit() * 512, width: 2, height: 2))
            }
            // Dirt gradient at the foot of the wall.
            if let dg = CGGradient(colorsSpace: cs,
                                   colors: [CGColor(gray: 0, alpha: 0.55), CGColor(gray: 0, alpha: 0)] as CFArray,
                                   locations: [0, 1]) {
                ctx.drawLinearGradient(dg, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: 150), options: [])
            }
        }
    }

    // MARK: Smoke, light pool, contact shadow

    static func smokeSprite() -> CGImage? {
        bitmap(128, 128) { ctx in
            let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
            guard let g = CGGradient(colorsSpace: cs,
                                     colors: [CGColor(gray: 1, alpha: 0.9), CGColor(gray: 1, alpha: 0.35), CGColor(gray: 1, alpha: 0)] as CFArray,
                                     locations: [0, 0.5, 1]) else { return }
            ctx.drawRadialGradient(g, startCenter: CGPoint(x: 64, y: 64), startRadius: 0,
                                   endCenter: CGPoint(x: 64, y: 64), endRadius: 64, options: [])
        }
    }

    static func contactShadow() -> CGImage? {
        bitmap(128, 128) { ctx in
            let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
            guard let g = CGGradient(colorsSpace: cs,
                                     colors: [CGColor(gray: 0, alpha: 0.85), CGColor(gray: 0, alpha: 0.5), CGColor(gray: 0, alpha: 0)] as CFArray,
                                     locations: [0, 0.55, 1]) else { return }
            ctx.drawRadialGradient(g, startCenter: CGPoint(x: 64, y: 64), startRadius: 0,
                                   endCenter: CGPoint(x: 64, y: 64), endRadius: 64, options: [])
        }
    }

    // MARK: Cabinet side: dark wood grain with a thin inlaid stripe in the category colour

    static func sidePattern(accent: NSColor) -> CGImage? {
        bitmap(256, 512) { ctx in
            var rng = ArcadeRNG(seed: 0xB0A7 &+ UInt64(accent.redComponent * 255) &* 31)
            let rect = CGRect(x: 0, y: 0, width: 256, height: 512)
            ctx.setFillColor(CGColor(srgbRed: 0.20, green: 0.115, blue: 0.065, alpha: 1))
            ctx.fill(rect)
            // Long grain streaks running vertically.
            for _ in 0..<150 {
                let x = rng.unit() * 256
                let w = rng.range(0.8, 4.5)
                let dark = rng.unit() > 0.45
                ctx.setFillColor(dark ? CGColor(srgbRed: 0.08, green: 0.04, blue: 0.02, alpha: rng.range(0.12, 0.35))
                                      : CGColor(srgbRed: 0.42, green: 0.26, blue: 0.14, alpha: rng.range(0.06, 0.18)))
                // Slightly wavy: a few stacked segments.
                var y: CGFloat = 0
                var xx = x
                while y < 512 {
                    let h = rng.range(40, 120)
                    ctx.fill(CGRect(x: xx, y: y, width: w, height: h))
                    xx += rng.range(-1.2, 1.2)
                    y += h
                }
            }
            // A few knots.
            for _ in 0..<3 {
                let cx = rng.unit() * 256, cy = rng.unit() * 512
                for r in stride(from: CGFloat(16), to: 3, by: -4) {
                    ctx.setStrokeColor(CGColor(srgbRed: 0.07, green: 0.035, blue: 0.02, alpha: 0.35))
                    ctx.setLineWidth(1.2)
                    ctx.strokeEllipse(in: CGRect(x: cx - r * 0.6, y: cy - r * 1.6, width: r * 1.2, height: r * 3.2))
                }
            }
            // Inlaid accent stripes and a lighter edge.
            ctx.setFillColor(accent.withAlphaComponent(0.9).cgColor)
            ctx.fill(CGRect(x: 10, y: 0, width: 4, height: 512))
            ctx.fill(CGRect(x: 242, y: 0, width: 4, height: 512))
            ctx.setFillColor(accent.withAlphaComponent(0.55).cgColor)
            ctx.fill(CGRect(x: 0, y: 66, width: 256, height: 3))
            ctx.setFillColor(CGColor(gray: 0, alpha: 0.32))
            ctx.fill(CGRect(x: 0, y: 0, width: 256, height: 64))
            // Subtle scratches.
            for _ in 0..<18 {
                let x = rng.unit() * 256, y = rng.unit() * 512
                let len = rng.range(10, 40), ang = rng.range(-1.2, 1.2)
                ctx.saveGState()
                ctx.translateBy(x: x, y: y)
                ctx.rotate(by: ang)
                ctx.setStrokeColor(CGColor(gray: 0.8, alpha: rng.range(0.05, 0.12)))
                ctx.setLineWidth(0.8)
                ctx.move(to: .zero)
                ctx.addLine(to: CGPoint(x: len, y: 0))
                ctx.strokePath()
                ctx.restoreGState()
            }
        }
    }

    // MARK: Brushed metal (control panels)

    static func brushedMetal() -> CGImage? {
        var rng = ArcadeRNG(seed: 0xB7054)
        return bitmap(256, 128) { ctx in
            let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
            if let g = CGGradient(colorsSpace: cs,
                                  colors: [CGColor(gray: 0.50, alpha: 1), CGColor(gray: 0.36, alpha: 1), CGColor(gray: 0.46, alpha: 1)] as CFArray,
                                  locations: [0, 0.5, 1]) {
                ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: 128), end: CGPoint(x: 256, y: 0), options: [])
            }
            for _ in 0..<420 {
                let y = rng.unit() * 128
                let x = rng.unit() * 256
                let len = rng.range(40, 256)
                ctx.setFillColor(CGColor(gray: rng.unit() > 0.5 ? 0.85 : 0.1, alpha: rng.range(0.03, 0.10)))
                ctx.fill(CGRect(x: x - len / 2, y: y, width: len, height: 0.8))
            }
        }
    }

    // MARK: Concourse tile floor

    static func tileFloor() -> CGImage? {
        var rng = ArcadeRNG(seed: 0x711E)
        return bitmap(256, 256) { ctx in
            let tile: CGFloat = 64
            for r in 0..<4 {
                for c in 0..<4 {
                    let light = (r + c) % 2 == 0
                    let base: (CGFloat, CGFloat, CGFloat) = light ? (0.80, 0.76, 0.68) : (0.16, 0.30, 0.34)
                    let v = rng.range(-0.025, 0.025)
                    ctx.setFillColor(CGColor(srgbRed: base.0 + v, green: base.1 + v, blue: base.2 + v, alpha: 1))
                    ctx.fill(CGRect(x: CGFloat(c) * tile, y: CGFloat(r) * tile, width: tile, height: tile))
                }
            }
            ctx.setFillColor(CGColor(gray: 0.05, alpha: 0.9))
            for i in 0...4 {
                ctx.fill(CGRect(x: CGFloat(i) * tile - 1.5, y: 0, width: 3, height: 256))
                ctx.fill(CGRect(x: 0, y: CGFloat(i) * tile - 1.5, width: 256, height: 3))
            }
            for _ in 0..<500 {
                ctx.setFillColor(CGColor(gray: rng.unit() > 0.5 ? 1 : 0, alpha: rng.range(0.02, 0.06)))
                ctx.fill(CGRect(x: rng.unit() * 256, y: rng.unit() * 256, width: 2, height: 2))
            }
        }
    }

    // MARK: Painted wall with a dado rail (4.2 m tall, tiles horizontally every 4 m)

    static func paintedWall() -> CGImage? {
        var rng = ArcadeRNG(seed: 0x9A117)
        return bitmap(512, 512) { ctx in
            let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
            // Upper wall: warm plum paint with a soft vertical gradient.
            if let g = CGGradient(colorsSpace: cs,
                                  colors: [CGColor(srgbRed: 0.34, green: 0.22, blue: 0.42, alpha: 1),
                                           CGColor(srgbRed: 0.46, green: 0.30, blue: 0.52, alpha: 1)] as CFArray,
                                  locations: [0, 1]) {
                ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: 512), end: CGPoint(x: 0, y: 130), options: [])
            }
            // Dado panel (below ~1.1 m): deep teal with panel mouldings.
            let dado = CGRect(x: 0, y: 0, width: 512, height: 125)
            ctx.setFillColor(CGColor(srgbRed: 0.10, green: 0.27, blue: 0.31, alpha: 1))
            ctx.fill(dado)
            ctx.setStrokeColor(CGColor(srgbRed: 0.05, green: 0.15, blue: 0.18, alpha: 1))
            ctx.setLineWidth(3)
            for i in 0..<4 {
                ctx.stroke(CGRect(x: CGFloat(i) * 128 + 14, y: 14, width: 100, height: 92))
            }
            // Dado rail and skirting.
            ctx.setFillColor(CGColor(srgbRed: 0.88, green: 0.84, blue: 0.74, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 125, width: 512, height: 10))
            ctx.setFillColor(CGColor(srgbRed: 0.62, green: 0.58, blue: 0.5, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 135, width: 512, height: 3))
            ctx.setFillColor(CGColor(srgbRed: 0.88, green: 0.84, blue: 0.74, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: 512, height: 9))
            // Subtle grime: a few soft streaks and scuffs near the bottom.
            for _ in 0..<26 {
                let x = rng.unit() * 512, w = rng.range(2, 10), h = rng.range(40, 140)
                ctx.setFillColor(CGColor(gray: 0, alpha: rng.range(0.03, 0.09)))
                ctx.fill(CGRect(x: x, y: 512 - h - rng.range(0, 40), width: w, height: h))
            }
            for _ in 0..<900 {
                ctx.setFillColor(CGColor(gray: rng.unit() > 0.5 ? 1 : 0, alpha: rng.range(0.015, 0.04)))
                ctx.fill(CGRect(x: rng.unit() * 512, y: rng.unit() * 512, width: 2, height: 2))
            }
        }
    }

    // MARK: Soft dust mote

    static func dustSprite() -> CGImage? {
        bitmap(32, 32) { ctx in
            let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
            guard let g = CGGradient(colorsSpace: cs,
                                     colors: [CGColor(gray: 1, alpha: 1), CGColor(gray: 1, alpha: 0)] as CFArray,
                                     locations: [0, 1]) else { return }
            ctx.drawRadialGradient(g, startCenter: CGPoint(x: 16, y: 16), startRadius: 0,
                                   endCenter: CGPoint(x: 16, y: 16), endRadius: 16, options: [])
        }
    }

    // MARK: Screen overlay: scanlines + vignette + glass glare

    static func screenOverlay() -> CGImage? {
        bitmap(512, 384) { ctx in
            let W: CGFloat = 512, H: CGFloat = 384
            ctx.setFillColor(CGColor(gray: 0, alpha: 0.20))
            var y: CGFloat = 0
            while y < H {
                ctx.fill(CGRect(x: 0, y: y, width: W, height: 1.2))
                y += 3
            }
            let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
            // Fingerprint-like smudges on the glass.
            var srng = ArcadeRNG(seed: 0x5AD)
            for _ in 0..<9 {
                let cx = srng.unit() * W, cy = srng.unit() * H, r = srng.range(18, 60)
                let col = CGColor(gray: 1, alpha: srng.range(0.03, 0.07))
                ctx.saveGState()
                ctx.setShadow(offset: .zero, blur: r * 0.5, color: col)
                ctx.setFillColor(col)
                ctx.fillEllipse(in: CGRect(x: cx - r / 2, y: cy - r * 0.35, width: r, height: r * 0.7))
                ctx.restoreGState()
            }
            if let vg = CGGradient(colorsSpace: cs,
                                   colors: [CGColor(gray: 0, alpha: 0), CGColor(gray: 0, alpha: 0.05), CGColor(gray: 0, alpha: 0.62)] as CFArray,
                                   locations: [0, 0.55, 1]) {
                ctx.drawRadialGradient(vg, startCenter: CGPoint(x: W / 2, y: H / 2), startRadius: 0,
                                       endCenter: CGPoint(x: W / 2, y: H / 2), endRadius: 330,
                                       options: [.drawsAfterEndLocation])
            }
            if let gg = CGGradient(colorsSpace: cs,
                                   colors: [CGColor(gray: 1, alpha: 0.13), CGColor(gray: 1, alpha: 0)] as CFArray,
                                   locations: [0, 1]) {
                ctx.drawLinearGradient(gg, start: CGPoint(x: 0, y: H), end: CGPoint(x: W * 0.55, y: H * 0.35), options: [])
            }
        }
    }

    // MARK: Out of order sign

    static func outOfOrderSign() -> CGImage? {
        bitmap(512, 208) { ctx in
            let rect = CGRect(x: 0, y: 0, width: 512, height: 208)
            ctx.setFillColor(CGColor(srgbRed: 0.95, green: 0.93, blue: 0.84, alpha: 1))
            ctx.fill(rect)
            ctx.setStrokeColor(CGColor(srgbRed: 0.80, green: 0.10, blue: 0.10, alpha: 1))
            ctx.setLineWidth(10)
            ctx.stroke(rect.insetBy(dx: 12, dy: 12))
            let f = fittedFont("OUT OF ORDER", maxWidth: 430, maxSize: 78, weight: .black, rounded: false)
            drawText("OUT OF ORDER", in: CGRect(x: 0, y: 70, width: 512, height: 100), ctx: ctx, font: f,
                     color: NSColor(srgbRed: 0.78, green: 0.08, blue: 0.08, alpha: 1))
            let sf = font(size: 24, weight: .semibold, rounded: false)
            drawText("SORRY - CHECK BACK SOON", in: CGRect(x: 0, y: 28, width: 512, height: 40), ctx: ctx, font: sf,
                     color: NSColor(srgbRed: 0.25, green: 0.2, blue: 0.2, alpha: 1))
            // Tape strips.
            ctx.setFillColor(CGColor(srgbRed: 0.9, green: 0.88, blue: 0.7, alpha: 0.55))
            ctx.fill(CGRect(x: 0, y: 176, width: 130, height: 30))
            ctx.fill(CGRect(x: 380, y: 2, width: 132, height: 30))
        }
    }

    // MARK: Neon sign

    static func neonSign(text: String, color: NSColor) -> CGImage? {
        bitmap(1024, 256) { ctx in
            let rect = CGRect(x: 0, y: 0, width: 1024, height: 256)
            let tube = color.arcadeMixed(with: .white, 0.18)
            let border = CGPath(roundedRect: rect.insetBy(dx: 28, dy: 28), cornerWidth: 48, cornerHeight: 48, transform: nil)
            let passes: [(CGFloat, CGFloat, CGFloat)] = [(36, 15, 0.45), (16, 10, 0.8), (3, 5, 1.0)]
            for (blur, width, alpha) in passes {
                ctx.saveGState()
                ctx.setShadow(offset: .zero, blur: blur, color: color.cgColor)
                ctx.setStrokeColor(tube.withAlphaComponent(alpha).cgColor)
                ctx.setLineWidth(width)
                ctx.addPath(border)
                ctx.strokePath()
                ctx.restoreGState()
            }
            let f = fittedFont(text.uppercased(), maxWidth: 810, maxSize: 118, weight: .heavy, rounded: true)
            let textRect = CGRect(x: 40, y: 40, width: 944, height: 176)
            for pass in 0..<3 {
                ctx.saveGState()
                ctx.setShadow(offset: .zero, blur: pass == 0 ? 34 : 12, color: color.cgColor)
                drawText(text.uppercased(), in: textRect, ctx: ctx, font: f,
                         color: pass == 2 ? color.arcadeMixed(with: .white, 0.7) : tube)
                ctx.restoreGState()
            }
        }
    }

    // MARK: Brass title plate

    static func brassPlate(title: String) -> CGImage? {
        bitmap(512, 112) { ctx in
            let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
            let rect = CGRect(x: 0, y: 0, width: 512, height: 112)
            if let g = CGGradient(colorsSpace: cs,
                                  colors: [CGColor(srgbRed: 0.86, green: 0.68, blue: 0.30, alpha: 1),
                                           CGColor(srgbRed: 0.60, green: 0.43, blue: 0.16, alpha: 1)] as CFArray,
                                  locations: [0, 1]) {
                ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: 112), end: CGPoint(x: 0, y: 0), options: [])
            }
            ctx.setStrokeColor(CGColor(srgbRed: 1.0, green: 0.9, blue: 0.6, alpha: 0.8))
            ctx.setLineWidth(4)
            ctx.stroke(rect.insetBy(dx: 5, dy: 5))
            ctx.setStrokeColor(CGColor(srgbRed: 0.3, green: 0.2, blue: 0.05, alpha: 0.7))
            ctx.setLineWidth(2)
            ctx.stroke(rect.insetBy(dx: 10, dy: 10))
            // Screws.
            ctx.setFillColor(CGColor(srgbRed: 0.35, green: 0.25, blue: 0.08, alpha: 1))
            ctx.fillEllipse(in: CGRect(x: 16, y: 48, width: 14, height: 14))
            ctx.fillEllipse(in: CGRect(x: 482, y: 48, width: 14, height: 14))
            let f = fittedFont(title.uppercased(), maxWidth: 420, maxSize: 54, weight: .bold, rounded: false)
            drawText(title.uppercased(), in: CGRect(x: 36, y: 10, width: 440, height: 92), ctx: ctx, font: f,
                     color: NSColor(srgbRed: 0.20, green: 0.12, blue: 0.03, alpha: 1))
        }
    }

    // MARK: Radial glow

    static func radialGlow(color: NSColor) -> CGImage? {
        bitmap(256, 256) { ctx in
            let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
            guard let g = CGGradient(colorsSpace: cs,
                                     colors: [color.withAlphaComponent(0.85).cgColor, color.withAlphaComponent(0.25).cgColor,
                                              color.withAlphaComponent(0).cgColor] as CFArray,
                                     locations: [0, 0.55, 1]) else { return }
            ctx.drawRadialGradient(g, startCenter: CGPoint(x: 128, y: 128), startRadius: 0,
                                   endCenter: CGPoint(x: 128, y: 128), endRadius: 128, options: [])
        }
    }
}
