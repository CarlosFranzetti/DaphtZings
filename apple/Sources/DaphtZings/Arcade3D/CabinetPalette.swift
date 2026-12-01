import AppKit
import CoreGraphics
import ImageIO
import DaphtZingsCore

// MARK: - GameAssets shim (compiles before and after Core grows `controlPanel` / `cabinet`)

extension GameAssets {
    /// Control panel art, if Core provides a `controlPanel: URL?` field.
    var dzControlPanel: URL? { dzOptionalURL(named: "controlPanel") }

    /// Photo of the real cabinet, if Core provides a `cabinet: URL?` field.
    var dzCabinet: URL? { dzOptionalURL(named: "cabinet") }

    private func dzOptionalURL(named name: String) -> URL? {
        for child in Mirror(reflecting: self).children where child.label == name {
            if let url = child.value as? URL { return url }
        }
        return nil
    }
}

// MARK: - Colour scheme types

struct CabinetRGB: Codable, Hashable, Sendable {
    var r: Double
    var g: Double
    var b: Double

    init(r: Double, g: Double, b: Double) {
        self.r = r
        self.g = g
        self.b = b
    }

    init(_ color: NSColor) {
        let c = color.usingColorSpace(.sRGB) ?? color
        self.r = Double(c.redComponent)
        self.g = Double(c.greenComponent)
        self.b = Double(c.blueComponent)
    }

    var nsColor: NSColor {
        NSColor(srgbRed: CGFloat(r), green: CGFloat(g), blue: CGFloat(b), alpha: 1)
    }

    /// 4 bits per channel, used to cache textures per colour.
    var key: Int {
        (Int(max(0, min(15, r * 15.99))) << 8) | (Int(max(0, min(15, g * 15.99))) << 4) | Int(max(0, min(15, b * 15.99)))
    }

    func scaled(_ f: Double) -> CabinetRGB {
        CabinetRGB(r: min(1, r * f), g: min(1, g * f), b: min(1, b * f))
    }

    func distance(to o: CabinetRGB) -> Double {
        let dr = r - o.r, dg = g - o.g, db = b - o.b
        return (dr * dr + dg * dg + db * db).squareRoot()
    }
}

struct CabinetColors: Codable, Hashable, Sendable {
    var primary: CabinetRGB
    var secondary: CabinetRGB
    /// Path of the artwork the colours were computed from (cache invalidation).
    var source: String
}

// MARK: - Palette cache (memory + ~/Library/Caches/DaphtZings/palette.json)

final class CabinetPaletteStore: @unchecked Sendable {
    static let shared = CabinetPaletteStore()

    private let lock = NSLock()
    private var entries: [String: CabinetColors] = [:]
    private var loaded = false
    private let fileURL: URL

    private init() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        fileURL = caches.appendingPathComponent("DaphtZings", isDirectory: true).appendingPathComponent("palette.json")
    }

    private func loadIfNeededLocked() {
        if loaded { return }
        loaded = true
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([String: CabinetColors].self, from: data) else { return }
        entries = decoded
    }

    func cached(id: String, source: String) -> CabinetColors? {
        lock.lock()
        defer { lock.unlock() }
        loadIfNeededLocked()
        guard let hit = entries[id], hit.source == source else { return nil }
        return hit
    }

    func store(id: String, colors: CabinetColors) {
        lock.lock()
        loadIfNeededLocked()
        entries[id] = colors
        let snapshot = entries
        lock.unlock()

        let url = fileURL
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        DispatchQueue.global(qos: .utility).async {
            let dir = url.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }
    }
}

// MARK: - Image operations (all decoding happens off the main actor)

enum CabinetImageOps {
    /// Result of analysing a Bezel Project style overlay.
    struct BezelResult: @unchecked Sendable {
        let image: CGImage
        /// Transparent screen hole inside `image`, normalised, origin bottom-left.
        let hole: CGRect
    }

    private static func srgb() -> CGColorSpace {
        CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    }

    /// Synchronous ImageIO downsample. Call only from background contexts.
    static func decode(url: URL, maxPixel: Int) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
    }

    // MARK: Aspect-fit composition (marquee, screen, control panel)

    /// Decodes `url` and draws it aspect-fit inside a canvas, letterboxed with `background` (r, g, b, a).
    /// Within `tolerance` of the canvas aspect the image is stretched instead. `wash` adds a sun-bleach veil.
    static func fitted(url: URL, canvasW: Int, canvasH: Int, background: [Double],
                       wash: Double, tolerance: Double) async -> ArcadeSendableImage? {
        await Task.detached(priority: .utility) { () -> ArcadeSendableImage? in
            guard let img = decode(url: url, maxPixel: 1024), img.width > 0, img.height > 0 else { return nil }
            guard let ctx = CGContext(data: nil, width: canvasW, height: canvasH, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: srgb(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            ctx.interpolationQuality = .high
            let bg = background + [0, 0, 0, 1]
            let full = CGRect(x: 0, y: 0, width: CGFloat(canvasW), height: CGFloat(canvasH))
            ctx.setFillColor(CGColor(srgbRed: CGFloat(bg[0]), green: CGFloat(bg[1]), blue: CGFloat(bg[2]), alpha: CGFloat(bg[3])))
            ctx.fill(full)

            let cw = CGFloat(canvasW), ch = CGFloat(canvasH)
            let ia = CGFloat(img.width) / CGFloat(img.height)
            let ca = cw / ch
            var rect = full
            if abs(ia / ca - 1) > CGFloat(tolerance) {
                if ia > ca {
                    let h = cw / ia
                    rect = CGRect(x: 0, y: (ch - h) / 2, width: cw, height: h)
                } else {
                    let w = ch * ia
                    rect = CGRect(x: (cw - w) / 2, y: 0, width: w, height: ch)
                }
            }
            ctx.draw(img, in: rect)
            if wash > 0 {
                ctx.setFillColor(CGColor(gray: 0.78, alpha: CGFloat(wash)))
                ctx.fill(rect)
            }
            guard let out = ctx.makeImage() else { return nil }
            return ArcadeSendableImage(image: out)
        }.value
    }

    // MARK: Bezel overlays

    /// Finds the transparent screen hole of a (usually 16:9) bezel overlay and crops around it with a margin.
    /// Returns nil when the image has no usable transparent hole, so an opaque image never hides the screen.
    static func bezel(url: URL) async -> BezelResult? {
        await Task.detached(priority: .utility) { () -> BezelResult? in
            guard let img = decode(url: url, maxPixel: 1024), img.width > 8, img.height > 8 else { return nil }

            let aw = 256
            let ah = max(8, Int((Double(aw) * Double(img.height) / Double(img.width)).rounded()))
            var alpha = [UInt8](repeating: 0, count: aw * ah * 4)
            let drew: Bool = alpha.withUnsafeMutableBytes { raw in
                guard let ctx = CGContext(data: raw.baseAddress, width: aw, height: ah, bitsPerComponent: 8,
                                          bytesPerRow: aw * 4, space: srgb(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
                ctx.interpolationQuality = .medium
                ctx.draw(img, in: CGRect(x: 0, y: 0, width: aw, height: ah))
                return true
            }
            guard drew else { return nil }

            let threshold: UInt8 = 40
            func isHole(_ x: Int, _ y: Int) -> Bool { alpha[(y * aw + x) * 4 + 3] < threshold }

            // Seed: the centre, else the nearest transparent pixel within the central region.
            var seed: (Int, Int)?
            let cx = aw / 2, cy = ah / 2
            if isHole(cx, cy) {
                seed = (cx, cy)
            } else {
                var r = 1
                let maxR = min(aw, ah) * 3 / 10
                search: while r <= maxR {
                    for dy in stride(from: -r, through: r, by: max(1, r / 2)) {
                        for dx in stride(from: -r, through: r, by: max(1, r / 2)) {
                            let x = cx + dx, y = cy + dy
                            if x >= 0, y >= 0, x < aw, y < ah, isHole(x, y) { seed = (x, y); break search }
                        }
                    }
                    r += 2
                }
            }
            guard let start = seed else { return nil }

            // 4-connected flood fill over transparent pixels.
            var visited = [Bool](repeating: false, count: aw * ah)
            var stack: [Int] = [start.1 * aw + start.0]
            visited[start.1 * aw + start.0] = true
            var minX = aw, maxX = 0, minY = ah, maxY = 0, count = 0
            while let p = stack.popLast() {
                let x = p % aw, y = p / aw
                count += 1
                if x < minX { minX = x }
                if x > maxX { maxX = x }
                if y < minY { minY = y }
                if y > maxY { maxY = y }
                if x > 0, !visited[p - 1], isHole(x - 1, y) { visited[p - 1] = true; stack.append(p - 1) }
                if x < aw - 1, !visited[p + 1], isHole(x + 1, y) { visited[p + 1] = true; stack.append(p + 1) }
                if y > 0, !visited[p - aw], isHole(x, y - 1) { visited[p - aw] = true; stack.append(p - aw) }
                if y < ah - 1, !visited[p + aw], isHole(x, y + 1) { visited[p + aw] = true; stack.append(p + aw) }
            }
            let area = aw * ah
            let bw = maxX - minX + 1, bh = maxY - minY + 1
            if count < area / 50 { return nil }                      // no real hole
            if bw >= aw - 2 && bh >= ah - 2 { return nil }           // fully transparent image
            if bw < 12 || bh < 12 { return nil }

            // Hole in full-resolution pixels (top-left origin).
            let sx = Double(img.width) / Double(aw)
            let sy = Double(img.height) / Double(ah)
            let hx0 = Double(minX) * sx, hx1 = Double(maxX + 1) * sx
            let hy0 = Double(minY) * sy, hy1 = Double(maxY + 1) * sy
            let hw = hx1 - hx0, hh = hy1 - hy0

            // Crop around the hole with a 10% margin, clamped to the image.
            let mx = hw * 0.10, my = hh * 0.10
            let cx0 = max(0, hx0 - mx), cx1 = min(Double(img.width), hx1 + mx)
            let cy0 = max(0, hy0 - my), cy1 = min(Double(img.height), hy1 + my)
            let cropRect = CGRect(x: cx0.rounded(.down), y: cy0.rounded(.down),
                                  width: (cx1 - cx0).rounded(.up), height: (cy1 - cy0).rounded(.up))
            guard let cropped = img.cropping(to: cropRect), cropped.width > 8, cropped.height > 8 else { return nil }

            let cw = Double(cropped.width), ch = Double(cropped.height)
            let nx = (hx0 - Double(cropRect.minX)) / cw
            let nw = hw / cw
            let nyTop = (hy0 - Double(cropRect.minY)) / ch
            let nh = hh / ch
            let nyBottom = 1 - (nyTop + nh)
            let hole = CGRect(x: nx, y: nyBottom, width: nw, height: nh)
            return BezelResult(image: cropped, hole: hole)
        }.value
    }

    // MARK: Dominant colours

    /// Two dominant colours from a 32x32 downsample histogram, ignoring near-black and near-white pixels.
    static func colors(id: String, url: URL) async -> CabinetColors? {
        let source = url.path
        let result: CabinetColors? = await Task.detached(priority: .utility) { () -> CabinetColors? in
            dominant(url: url, source: source)
        }.value
        if let result { CabinetPaletteStore.shared.store(id: id, colors: result) }
        return result
    }

    private static func dominant(url: URL, source: String) -> CabinetColors? {
        guard let img = decode(url: url, maxPixel: 64) else { return nil }
        let side = 32
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drew: Bool = pixels.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(data: raw.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                      bytesPerRow: side * 4, space: srgb(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(img, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drew else { return nil }

        var weight = [Double](repeating: 0, count: 4096)
        var sr = [Double](repeating: 0, count: 4096)
        var sg = [Double](repeating: 0, count: 4096)
        var sb = [Double](repeating: 0, count: 4096)
        for i in 0..<(side * side) {
            let a = Double(pixels[i * 4 + 3]) / 255
            if a < 0.5 { continue }
            let r = min(1, Double(pixels[i * 4]) / 255 / a)
            let g = min(1, Double(pixels[i * 4 + 1]) / 255 / a)
            let b = min(1, Double(pixels[i * 4 + 2]) / 255 / a)
            let mx = max(r, max(g, b)), mn = min(r, min(g, b))
            if mx < 0.14 { continue }            // near black
            if mn > 0.86 { continue }            // near white
            let sat = mx > 0 ? (mx - mn) / mx : 0
            let w = 1 + 2.5 * sat
            let bin = (Int(r * 15.99) << 8) | (Int(g * 15.99) << 4) | Int(b * 15.99)
            weight[bin] += w
            sr[bin] += r * w
            sg[bin] += g * w
            sb[bin] += b * w
        }

        var candidates: [(Double, CabinetRGB)] = []
        for bin in 0..<4096 where weight[bin] > 0 {
            let w = weight[bin]
            candidates.append((w, CabinetRGB(r: sr[bin] / w, g: sg[bin] / w, b: sb[bin] / w)))
        }
        guard !candidates.isEmpty else { return nil }
        candidates.sort { $0.0 > $1.0 }
        let primary = candidates[0].1
        var secondary: CabinetRGB?
        for c in candidates.dropFirst() where c.1.distance(to: primary) > 0.32 {
            secondary = c.1
            break
        }
        let second = secondary ?? primary.scaled(0.5)
        return CabinetColors(primary: primary, secondary: second, source: source)
    }
}
