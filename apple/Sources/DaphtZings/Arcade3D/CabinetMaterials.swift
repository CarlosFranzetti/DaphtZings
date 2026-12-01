import AppKit
import CoreGraphics
import ImageIO
import DaphtZingsCore

// MARK: - Height-field noise and normal maps (pure Swift, tileable, cached by the callers)

enum CabinetNoise {
    private static func hash(_ x: Int, _ y: Int, _ seed: UInt32) -> Float {
        var h = UInt32(truncatingIfNeeded: x) &* 374_761_393
        h = h &+ UInt32(truncatingIfNeeded: y) &* 668_265_263
        h = h &+ seed &* 2_246_822_519
        h = (h ^ (h >> 13)) &* 1_274_126_177
        h ^= h >> 16
        return Float(h & 0xFF_FFFF) / Float(0x100_0000)
    }

    /// Tileable value noise at (u, v) in [0, 1) over a lattice of px by py cells.
    private static func noise(_ u: Float, _ v: Float, px: Int, py: Int, seed: UInt32) -> Float {
        let fx = u * Float(px), fy = v * Float(py)
        let x0 = Int(fx.rounded(.down)), y0 = Int(fy.rounded(.down))
        let tx = fx - Float(x0), ty = fy - Float(y0)
        let sx = tx * tx * (3 - 2 * tx), sy = ty * ty * (3 - 2 * ty)
        func lattice(_ x: Int, _ y: Int) -> Float {
            hash(((x % px) + px) % px, ((y % py) + py) % py, seed)
        }
        let a = lattice(x0, y0), b = lattice(x0 + 1, y0)
        let c = lattice(x0, y0 + 1), d = lattice(x0 + 1, y0 + 1)
        let top = a + (b - a) * sx
        let bottom = c + (d - c) * sx
        return top + (bottom - top) * sy
    }

    /// Fractal value noise in 0...1. `baseX` / `baseY` are the lattice cells of the first octave.
    static func heightField(width: Int, height: Int, seed: UInt32, baseX: Int, baseY: Int, octaves: Int) -> [Float] {
        var out = [Float](repeating: 0, count: width * height)
        var amp: Float = 1
        var total: Float = 0
        var px = max(1, baseX), py = max(1, baseY)
        for o in 0..<max(1, octaves) {
            let s = seed &+ UInt32(o) &* 101
            for y in 0..<height {
                let v = Float(y) / Float(height)
                for x in 0..<width {
                    let u = Float(x) / Float(width)
                    out[y * width + x] += amp * noise(u, v, px: px, py: py, seed: s)
                }
            }
            total += amp
            amp *= 0.5
            px *= 2
            py *= 2
        }
        if total > 0 { for i in 0..<out.count { out[i] /= total } }
        return out
    }

    private static func makeImage(_ pixels: inout [UInt8], width: Int, height: Int) -> CGImage? {
        let cs = CGColorSpaceCreateDeviceRGB()
        return pixels.withUnsafeMutableBytes { (raw: UnsafeMutableRawBufferPointer) -> CGImage? in
            guard let ctx = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: cs,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            return ctx.makeImage()
        }
    }

    /// Tangent-space normal map from a height field with wrap-around Sobel-style central differences.
    static func normalMap(heights: [Float], width: Int, height: Int, strength: Float) -> CGImage? {
        guard heights.count == width * height, width > 2, height > 2 else { return nil }
        var px = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            let ym = (y + height - 1) % height, yp = (y + 1) % height
            for x in 0..<width {
                let xm = (x + width - 1) % width, xp = (x + 1) % width
                let dx = (heights[y * width + xp] - heights[y * width + xm]) * strength
                let dy = (heights[yp * width + x] - heights[ym * width + x]) * strength
                let len = (dx * dx + dy * dy + 1).squareRoot()
                let i = (y * width + x) * 4
                px[i] = UInt8(max(0, min(255, (-dx / len * 0.5 + 0.5) * 255)))
                px[i + 1] = UInt8(max(0, min(255, (dy / len * 0.5 + 0.5) * 255)))
                px[i + 2] = UInt8(max(0, min(255, (1 / len * 0.5 + 0.5) * 255)))
                px[i + 3] = 255
            }
        }
        return makeImage(&px, width: width, height: height)
    }

    /// Fine orange-peel and roller marks for painted or laminated sides (256 x 512).
    static func paintNormal() -> CGImage? {
        let w = 256, h = 512
        let peel = heightField(width: w, height: h, seed: 0x51DE, baseX: 48, baseY: 96, octaves: 3)
        let streak = heightField(width: w, height: h, seed: 0x7A11, baseX: 96, baseY: 6, octaves: 2)
        var combined = [Float](repeating: 0, count: w * h)
        for i in 0..<combined.count { combined[i] = peel[i] * 0.65 + streak[i] * 0.35 }
        return normalMap(heights: combined, width: w, height: h, strength: 2.6)
    }

    /// Subtle MDF / textured black paint for the cabinet body (128 x 128).
    static func bodyNormal() -> CGImage? {
        let w = 128, h = 128
        let hf = heightField(width: w, height: h, seed: 0xB0D7, baseX: 16, baseY: 16, octaves: 3)
        return normalMap(heights: hf, width: w, height: h, strength: 2.0)
    }

    /// Brushed metal: grooves running along x (128 x 128).
    static func brushedNormal() -> CGImage? {
        let w = 128, h = 128
        let hf = heightField(width: w, height: h, seed: 0x3E7A1, baseX: 2, baseY: 48, octaves: 3)
        return normalMap(heights: hf, width: w, height: h, strength: 1.6)
    }
}

// MARK: - Printed side art and kick plate textures (composed off the main actor)

struct CabinetSideArt: @unchecked Sendable {
    let left: CGImage
    let right: CGImage
}

private func cabinetSRGB() -> CGColorSpace {
    CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
}

extension CabinetImageOps {
    /// Side art zone in texture space (u of the left cap; the right cap mirrors it), origin bottom-left.
    private static let zoneU0: CGFloat = 0.07
    private static let zoneU1: CGFloat = 0.64
    private static let zoneV0: CGFloat = 0.075
    private static let zoneV1: CGFloat = 0.79

    /// Two printed side textures (left and right cap) with the downloaded art on a laminate base.
    /// With no `artURL` the plain painted laminate is returned (both sides identical).
    static func sideArt(artURL: URL?, primary: CabinetRGB, secondary: CabinetRGB, seed: UInt64,
                        fade: Double, wear: Double, width: Int, height: Int) async -> CabinetSideArt? {
        await Task.detached(priority: .utility) { () -> CabinetSideArt? in
            let art: CGImage? = artURL.flatMap { decode(url: $0, maxPixel: max(width, height)) }
            func render(mirrored: Bool) -> CGImage? {
                guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: cabinetSRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
                ctx.interpolationQuality = .high
                ArcadeArt.drawLaminate(into: ctx, width: width, height: height, primary: primary.nsColor,
                                       secondary: secondary.nsColor, seed: seed)
                if let art {
                    let W = CGFloat(width), H = CGFloat(height)
                    let u0 = mirrored ? 1 - zoneU1 : zoneU0
                    let u1 = mirrored ? 1 - zoneU0 : zoneU1
                    let zone = CGRect(x: u0 * W, y: zoneV0 * H, width: (u1 - u0) * W, height: (zoneV1 - zoneV0) * H)
                    drawPrintedArt(ctx, art: art, zone: zone, secondary: secondary.nsColor, seed: seed &+ (mirrored ? 7 : 0),
                                   fade: fade, wear: wear)
                }
                return ctx.makeImage()
            }
            guard let l = render(mirrored: false), let r = render(mirrored: true) else { return nil }
            return CabinetSideArt(left: l, right: r)
        }.value
    }

    private static func drawPrintedArt(_ ctx: CGContext, art: CGImage, zone: CGRect, secondary: NSColor, seed: UInt64,
                                       fade: Double, wear: Double) {
        var rng = ArcadeRNG(seed: seed ^ 0xA27)
        let path = CGPath(roundedRect: zone, cornerWidth: 5, cornerHeight: 5, transform: nil)
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        // Aspect-fill the art into the zone.
        let aw = CGFloat(art.width), ah = CGFloat(art.height)
        let s = max(zone.width / aw, zone.height / ah)
        let dw = aw * s, dh = ah * s
        ctx.draw(art, in: CGRect(x: zone.midX - dw / 2, y: zone.midY - dh / 2, width: dw, height: dh))
        // Printed vinyl sits slightly under the lights: soften peak whites and tame saturation spikes.
        ctx.setFillColor(CGColor(gray: 0, alpha: 0.12))
        ctx.fill(zone)
        if fade > 0 {
            ctx.setFillColor(CGColor(gray: 0.72, alpha: CGFloat(min(0.6, fade * 0.7))))
            ctx.fill(zone)
        }
        // Dirt towards the floor, light from the top.
        let cs = cabinetSRGB()
        if let g = CGGradient(colorsSpace: cs, colors: [CGColor(gray: 0, alpha: 0.42), CGColor(gray: 0, alpha: 0)] as CFArray,
                              locations: [0, 1]) {
            ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: zone.minY),
                                   end: CGPoint(x: 0, y: zone.minY + zone.height * 0.35), options: [])
        }
        // Scuffs through the print.
        let scuffs = Int(8 + wear * 26)
        for _ in 0..<scuffs {
            ctx.saveGState()
            ctx.translateBy(x: zone.minX + rng.unit() * zone.width, y: zone.minY + rng.unit() * zone.height)
            ctx.rotate(by: rng.range(-1.2, 1.2))
            ctx.setStrokeColor(CGColor(gray: 0.9, alpha: rng.range(0.05, 0.16)))
            ctx.setLineWidth(rng.range(0.5, 1.3))
            ctx.move(to: .zero)
            ctx.addLine(to: CGPoint(x: rng.range(6, 30), y: 0))
            ctx.strokePath()
            ctx.restoreGState()
        }
        ctx.restoreGState()
        // Printed border and a hairline shadow where the vinyl ends.
        ctx.addPath(path)
        ctx.setStrokeColor(secondary.arcadeScaled(0.7).withAlphaComponent(0.85).cgColor)
        ctx.setLineWidth(3)
        ctx.strokePath()
        ctx.addPath(CGPath(roundedRect: zone.insetBy(dx: -2.5, dy: -2.5), cornerWidth: 7, cornerHeight: 7, transform: nil))
        ctx.setStrokeColor(CGColor(gray: 0, alpha: 0.45))
        ctx.setLineWidth(1.5)
        ctx.strokePath()
        // Lifting corners and nicks on the vinyl edge.
        let nicks = Int(wear * 14)
        for _ in 0..<nicks {
            let edge = Int(rng.unit() * 4) % 4
            let t = rng.unit()
            let p: CGPoint
            switch edge {
            case 0: p = CGPoint(x: zone.minX + t * zone.width, y: zone.minY)
            case 1: p = CGPoint(x: zone.minX + t * zone.width, y: zone.maxY)
            case 2: p = CGPoint(x: zone.minX, y: zone.minY + t * zone.height)
            default: p = CGPoint(x: zone.maxX, y: zone.minY + t * zone.height)
            }
            let r = rng.range(2, 6)
            ctx.setFillColor(CGColor(srgbRed: 0.55, green: 0.42, blue: 0.28, alpha: 0.75))
            ctx.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r * 0.6, width: r * 2, height: r * 1.2))
        }
    }

    /// Kick plate: painted steel with the game logo (or the title in small caps), screws, scuffs and grime.
    static func kickTexture(logoURL: URL?, title: String, primary: CabinetRGB, secondary: CabinetRGB,
                            seed: UInt64, wear: Double, width: Int, height: Int) async -> ArcadeSendableImage? {
        await Task.detached(priority: .utility) { () -> ArcadeSendableImage? in
            guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: cabinetSRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            ctx.interpolationQuality = .high
            let W = CGFloat(width), H = CGFloat(height)
            var rng = ArcadeRNG(seed: seed ^ 0x4B1C)
            let base = secondary.nsColor.arcadeScaled(0.30)
            let top = secondary.nsColor.arcadeScaled(0.42)
            if let g = CGGradient(colorsSpace: cabinetSRGB(), colors: [top.cgColor, base.cgColor] as CFArray, locations: [0, 1]) {
                ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: H), end: CGPoint(x: 0, y: 0), options: [])
            }
            // Logo or title, centred.
            let box = CGRect(x: W * 0.14, y: H * 0.18, width: W * 0.72, height: H * 0.64)
            if let url = logoURL, let img = decode(url: url, maxPixel: 512) {
                let ia = CGFloat(img.width) / CGFloat(max(1, img.height))
                var r = box
                if ia > box.width / box.height {
                    r.size.height = box.width / ia
                    r.origin.y = box.midY - r.height / 2
                } else {
                    r.size.width = box.height * ia
                    r.origin.x = box.midX - r.width / 2
                }
                ctx.setAlpha(0.92)
                ctx.draw(img, in: r)
                ctx.setAlpha(1)
            } else {
                ArcadeArt.drawSmallCaps(title, in: box, ctx: ctx, size: H * 0.46,
                                        color: primary.nsColor.arcadeMixed(with: .white, 0.35).arcadeScaled(0.85))
            }
            // Screws.
            for sx in [W * 0.04, W * 0.96] {
                ctx.setFillColor(CGColor(gray: 0.55, alpha: 1))
                ctx.fillEllipse(in: CGRect(x: sx - 5, y: H * 0.5 - 5, width: 10, height: 10))
                ctx.setStrokeColor(CGColor(gray: 0.1, alpha: 0.9))
                ctx.setLineWidth(1.4)
                ctx.move(to: CGPoint(x: sx - 3.5, y: H * 0.5 - 1))
                ctx.addLine(to: CGPoint(x: sx + 3.5, y: H * 0.5 + 1))
                ctx.strokePath()
            }
            // Scuffs from shoes, heavier near the floor.
            let scuffs = Int(30 + wear * 90)
            for _ in 0..<scuffs {
                ctx.saveGState()
                ctx.translateBy(x: rng.unit() * W, y: rng.unit() * rng.unit() * H)
                ctx.rotate(by: rng.range(-0.5, 0.5))
                ctx.setStrokeColor(CGColor(gray: rng.unit() > 0.4 ? 0.85 : 0.05, alpha: rng.range(0.08, 0.26)))
                ctx.setLineWidth(rng.range(0.6, 2.0))
                ctx.move(to: .zero)
                ctx.addLine(to: CGPoint(x: rng.range(8, 46), y: 0))
                ctx.strokePath()
                ctx.restoreGState()
            }
            if let g = CGGradient(colorsSpace: cabinetSRGB(), colors: [CGColor(gray: 0, alpha: 0.5), CGColor(gray: 0, alpha: 0)] as CFArray,
                                  locations: [0, 1]) {
                ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: H * 0.5), options: [])
            }
            guard let out = ctx.makeImage() else { return nil }
            return ArcadeSendableImage(image: out)
        }.value
    }
}
