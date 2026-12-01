import AppKit
import SceneKit

// MARK: - Launch seed

/// One seed per app launch. Everything random in the environment (prop placement, posters, which lights flicker,
/// which NPCs show up) derives from it, so the hall is stable while the app runs and different next time.
/// `--arcade-seed N` on the command line pins it; snapshot mode defaults to a fixed seed.
enum ArcadeSeed {
    static let value: UInt64 = {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--arcade-seed"), i + 1 < args.count, let v = UInt64(args[i + 1]) { return v }
        if args.contains("--arcade-shots") { return 0x5EED_0A1 }
        return UInt64.random(in: 1...UInt64.max)
    }()

    static func rng(_ salt: UInt64) -> ArcadeRNG {
        ArcadeRNG(seed: value &* 0x9E37_79B9_7F4A_7C15 &+ salt &* 0xD1B5_4A32_D192_ED03)
    }

    static var seed32: UInt32 { UInt32(truncatingIfNeeded: value ^ (value >> 32)) }
}

// MARK: - PBR image bundle

struct EnvPBR: @unchecked Sendable {
    var diffuse: CGImage?
    var normal: CGImage?
    var roughness: CGImage?
    var emission: CGImage? = nil

    static let empty = EnvPBR(diffuse: nil, normal: nil, roughness: nil)
}

// MARK: - Tileable value noise

enum EnvNoise {
    @inline(__always)
    static func hash(_ x: Int, _ y: Int, _ seed: UInt32) -> Float {
        var h = UInt32(truncatingIfNeeded: x) &* 374_761_393
        h = h &+ UInt32(truncatingIfNeeded: y) &* 668_265_263
        h = h &+ seed &* 2_246_822_519
        h = (h ^ (h >> 13)) &* 1_274_126_177
        h = h ^ (h >> 16)
        return Float(h & 0xFFFF) / 65535.0
    }

    /// Smooth value noise on a lattice that wraps every `px` x `py` cells.
    @inline(__always)
    static func value(_ x: Float, _ y: Float, px: Int, py: Int, seed: UInt32) -> Float {
        let xf = floor(x), yf = floor(y)
        let xi = Int(xf), yi = Int(yf)
        let fx = x - xf, fy = y - yf
        let u = fx * fx * (3 - 2 * fx)
        let v = fy * fy * (3 - 2 * fy)
        let x0 = ((xi % px) + px) % px, x1 = (x0 + 1) % px
        let y0 = ((yi % py) + py) % py, y1 = (y0 + 1) % py
        let a = hash(x0, y0, seed), b = hash(x1, y0, seed)
        let c = hash(x0, y1, seed), d = hash(x1, y1, seed)
        return a + (b - a) * u + (c - a) * v + (a - b - c + d) * u * v
    }

    /// Fractal noise on a w x h grid, tileable, normalised to roughly 0...1 (row-major, row 0 = top of the image).
    static func field(w: Int, h: Int, cellsX: Int, cellsY: Int, octaves: Int, gain: Float = 0.5, seed: UInt32) -> [Float] {
        var out = [Float](repeating: 0, count: w * h)
        var amp: Float = 1
        var total: Float = 0
        for o in 0..<octaves {
            let px = max(1, cellsX << o), py = max(1, cellsY << o)
            let s = seed &+ UInt32(o) &* 7919
            let sx = Float(px) / Float(w), sy = Float(py) / Float(h)
            for y in 0..<h {
                let fy = Float(y) * sy
                let row = y * w
                for x in 0..<w {
                    out[row + x] += amp * value(Float(x) * sx, fy, px: px, py: py, seed: s)
                }
            }
            total += amp
            amp *= gain
        }
        let inv = total > 0 ? 1 / total : 1
        for i in 0..<out.count { out[i] *= inv }
        return out
    }

    /// Stretches the contrast of a field so it spans 0...1.
    static func stretch(_ f: inout [Float]) {
        guard let lo = f.min(), let hi = f.max(), hi - lo > 0.0001 else { return }
        let inv = 1 / (hi - lo)
        for i in 0..<f.count { f[i] = (f[i] - lo) * inv }
    }
}

// MARK: - Image helpers

enum EnvImage {
    static let colorSpace: CGColorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    @inline(__always)
    static func byte(_ v: Float) -> UInt8 { UInt8(max(0, min(255, v))) }

    static func rgba(_ bytes: [UInt8], w: Int, h: Int) -> CGImage? {
        guard bytes.count >= w * h * 4, let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                       space: colorSpace,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    /// Greyscale (stored as RGB, SceneKit reads red) from a 0...1 field.
    static func gray(_ f: [Float], w: Int, h: Int) -> CGImage? {
        var bytes = [UInt8](repeating: 255, count: w * h * 4)
        for i in 0..<(w * h) {
            let b = byte(f[i] * 255)
            bytes[i * 4] = b
            bytes[i * 4 + 1] = b
            bytes[i * 4 + 2] = b
        }
        return rgba(bytes, w: w, h: h)
    }

    /// Tangent-space normal map from a height field using a Sobel filter (wraps at the edges, so it tiles).
    static func normalMap(height: [Float], w: Int, h: Int, strength: Float) -> CGImage? {
        var bytes = [UInt8](repeating: 255, count: w * h * 4)
        let k = strength * 0.25
        for y in 0..<h {
            let ym = ((y + h - 1) % h) * w, y0 = y * w, yp = ((y + 1) % h) * w
            for x in 0..<w {
                let xm = (x + w - 1) % w, xp = (x + 1) % w
                let tl = height[ym + xm], t = height[ym + x], tr = height[ym + xp]
                let l = height[y0 + xm], r = height[y0 + xp]
                let bl = height[yp + xm], b = height[yp + x], br = height[yp + xp]
                let dx = (tr + 2 * r + br) - (tl + 2 * l + bl)
                let dy = (bl + 2 * b + br) - (tl + 2 * t + tr)
                var nx = -dx * k
                var ny = dy * k
                var nz: Float = 1
                let inv = 1 / (nx * nx + ny * ny + nz * nz).squareRoot()
                nx *= inv; ny *= inv; nz *= inv
                let p = (y0 + x) * 4
                bytes[p] = byte((nx * 0.5 + 0.5) * 255)
                bytes[p + 1] = byte((ny * 0.5 + 0.5) * 255)
                bytes[p + 2] = byte((nz * 0.5 + 0.5) * 255)
            }
        }
        return rgba(bytes, w: w, h: h)
    }
}

// MARK: - Canvas with direct pixel access

/// A CoreGraphics bitmap whose pixel buffer we own, so drawing and per-pixel post-processing can be mixed.
/// Memory row 0 is the top of the image; Core Graphics y = 0 is the bottom.
final class EnvCanvas {
    let w: Int
    let h: Int
    let buf: UnsafeMutablePointer<UInt8>
    let ctx: CGContext

    init?(w: Int, h: Int, clear: Bool = true) {
        let count = w * h * 4
        let p = UnsafeMutablePointer<UInt8>.allocate(capacity: count)
        p.initialize(repeating: 0, count: count)
        guard let c = CGContext(data: p, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                space: EnvImage.colorSpace,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            p.deallocate()
            return nil
        }
        c.interpolationQuality = .high
        c.setAllowsAntialiasing(true)
        self.w = w
        self.h = h
        self.buf = p
        self.ctx = c
    }

    deinit { buf.deallocate() }

    var width: CGFloat { CGFloat(w) }
    var height: CGFloat { CGFloat(h) }

    func image() -> CGImage? { ctx.makeImage() }

    func fill(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) {
        ctx.setFillColor(CGColor(srgbRed: r, green: g, blue: b, alpha: a))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    }

    /// Runs `draw` once per wrap offset so shapes crossing an edge reappear on the opposite edge (seamless tiles).
    func wrapped(_ draw: (CGFloat, CGFloat) -> Void) {
        let W = width, H = height
        for ox in [-W, 0, W] {
            for oy in [-H, 0, H] { draw(ox, oy) }
        }
    }

    /// Multiplies every pixel by `base + gain * (f - 0.5)` (f is a 0...1 field of the same size).
    func modulate(_ f: [Float], base: Float, gain: Float) {
        for i in 0..<(w * h) {
            let m = base + gain * (f[i] - 0.5)
            let p = i * 4
            buf[p] = EnvImage.byte(Float(buf[p]) * m)
            buf[p + 1] = EnvImage.byte(Float(buf[p + 1]) * m)
            buf[p + 2] = EnvImage.byte(Float(buf[p + 2]) * m)
        }
    }

    /// Per-pixel luminance, 0...1 (memory order).
    func luma() -> [Float] {
        var out = [Float](repeating: 0, count: w * h)
        for i in 0..<(w * h) {
            let p = i * 4
            out[i] = (0.299 * Float(buf[p]) + 0.587 * Float(buf[p + 1]) + 0.114 * Float(buf[p + 2])) / 255
        }
        return out
    }

    /// Adds a colour tint (0...1 per channel, scaled by the field) to every pixel.
    func tint(_ f: [Float], r: Float, g: Float, b: Float, amount: Float) {
        for i in 0..<(w * h) {
            let t = f[i] * amount
            let p = i * 4
            buf[p] = EnvImage.byte(Float(buf[p]) + r * 255 * t)
            buf[p + 1] = EnvImage.byte(Float(buf[p + 1]) + g * 255 * t)
            buf[p + 2] = EnvImage.byte(Float(buf[p + 2]) + b * 255 * t)
        }
    }
}

// MARK: - Soft shapes

enum EnvDraw {
    static func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: r, green: g, blue: b, alpha: a)
    }

    /// A blurred blotch (stain, scuff, smudge).
    static func blotch(_ ctx: CGContext, cx: CGFloat, cy: CGFloat, rx: CGFloat, ry: CGFloat, color: CGColor, blur: CGFloat) {
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: blur, color: color)
        ctx.setFillColor(color)
        ctx.fillEllipse(in: CGRect(x: cx - rx, y: cy - ry, width: rx * 2, height: ry * 2))
        ctx.restoreGState()
    }

    static func line(_ ctx: CGContext, from a: CGPoint, to b: CGPoint, width: CGFloat, color: CGColor) {
        ctx.setStrokeColor(color)
        ctx.setLineWidth(width)
        ctx.setLineCap(.round)
        ctx.move(to: a)
        ctx.addLine(to: b)
        ctx.strokePath()
    }

    /// A wobbly marker stroke through random points.
    static func scribble(_ ctx: CGContext, rng: inout ArcadeRNG, in rect: CGRect, segments: Int, width: CGFloat, color: CGColor) {
        ctx.saveGState()
        ctx.setStrokeColor(color)
        ctx.setLineWidth(width)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        var p = CGPoint(x: rect.minX + rng.unit() * rect.width, y: rect.minY + rng.unit() * rect.height)
        ctx.move(to: p)
        for _ in 0..<segments {
            let c1 = CGPoint(x: p.x + rng.range(-1, 1) * rect.width * 0.4, y: p.y + rng.range(-1, 1) * rect.height * 0.4)
            let c2 = CGPoint(x: p.x + rng.range(-1, 1) * rect.width * 0.4, y: p.y + rng.range(-1, 1) * rect.height * 0.4)
            let q = CGPoint(x: min(rect.maxX, max(rect.minX, p.x + rng.range(-1, 1) * rect.width * 0.35)),
                            y: min(rect.maxY, max(rect.minY, p.y + rng.range(-1, 1) * rect.height * 0.35)))
            ctx.addCurve(to: q, control1: c1, control2: c2)
            p = q
        }
        ctx.strokePath()
        ctx.restoreGState()
    }
}

// MARK: - Custom meshes

struct EnvRing {
    var y: CGFloat
    var rx: CGFloat
    var rz: CGFloat
    var cx: CGFloat = 0
    var cz: CGFloat = 0
}

enum EnvMesh {
    /// SceneKit samples images with the origin at the top-left (v grows downwards), like Metal. The meshes here are
    /// authored with v up (0 = bottom of the garment / poster), so every v goes through `tv`. If a build shows
    /// upside-down posters or faces, flip this one flag.
    static let topLeftOrigin = true
    @inline(__always) static func tv(_ v: CGFloat) -> CGFloat { topLeftOrigin ? 1 - v : v }

    /// A smooth tube lofted through elliptical rings (front = +z). `u` runs around the tube (0 at the back, 0.5 at the
    /// front), `v` runs along y from 0 (first ring) to 1 (last ring). Winding is counter-clockwise from outside.
    static func loft(_ rings: [EnvRing], segments: Int = 14, capTop: Bool = false, capBottom: Bool = false,
                     v0: CGFloat = 0, v1: CGFloat = 1) -> SCNGeometry {
        let n = rings.count
        guard n >= 2, segments >= 3, let first = rings.first, let last = rings.last else { return SCNSphere(radius: 0.01) }
        let up = last.y >= first.y
        let span = max(0.0001, abs(last.y - first.y))
        let cols = segments + 1
        var verts: [SCNVector3] = []
        var norms: [SCNVector3] = []
        var uvs: [CGPoint] = []
        var idx: [Int32] = []
        verts.reserveCapacity(n * cols + 2 * (cols + 1))
        norms.reserveCapacity(n * cols + 2 * (cols + 1))
        uvs.reserveCapacity(n * cols + 2 * (cols + 1))

        for j in 0..<n {
            let r = rings[j]
            let prev = rings[max(0, j - 1)], next = rings[min(n - 1, j + 1)]
            let dy = next.y - prev.y
            let dr = ((next.rx + next.rz) - (prev.rx + prev.rz)) * 0.5
            let slope: CGFloat = abs(dy) > 0.0001 ? dr / dy : 0
            let v = v0 + (v1 - v0) * (abs(r.y - first.y) / span)
            for i in 0..<cols {
                let phi = CGFloat(i) / CGFloat(segments) * 2 * CGFloat.pi
                let theta = phi - CGFloat.pi
                let s = sin(theta), c = cos(theta)
                verts.append(SCNVector3(r.cx + r.rx * s, r.y, r.cz + r.rz * c))
                var nx = s / max(0.001, r.rx)
                var nz = c / max(0.001, r.rz)
                let hl = max(0.0001, (nx * nx + nz * nz).squareRoot())
                nx /= hl
                nz /= hl
                var ny = -slope
                let l = max(0.0001, (nx * nx + ny * ny + nz * nz).squareRoot())
                nx /= l; ny /= l; nz /= l
                norms.append(SCNVector3(nx, ny, nz))
                uvs.append(CGPoint(x: CGFloat(i) / CGFloat(segments), y: tv(v)))
            }
        }
        for j in 0..<(n - 1) {
            for i in 0..<segments {
                let a = Int32(j * cols + i), b = Int32(j * cols + i + 1)
                let c = Int32((j + 1) * cols + i + 1), d = Int32((j + 1) * cols + i)
                if up {
                    idx.append(contentsOf: [a, b, c, a, c, d])
                } else {
                    idx.append(contentsOf: [a, c, b, a, d, c])
                }
            }
        }

        func addCap(_ r: EnvRing, v: CGFloat, normalUp: Bool) {
            let centre = Int32(verts.count)
            let ny: CGFloat = normalUp ? 1 : -1
            verts.append(SCNVector3(r.cx, r.y, r.cz))
            norms.append(SCNVector3(0, ny, 0))
            uvs.append(CGPoint(x: 0.5, y: tv(v)))
            for i in 0..<cols {
                let phi = CGFloat(i) / CGFloat(segments) * 2 * CGFloat.pi
                let theta = phi - CGFloat.pi
                verts.append(SCNVector3(r.cx + r.rx * sin(theta), r.y, r.cz + r.rz * cos(theta)))
                norms.append(SCNVector3(0, ny, 0))
                uvs.append(CGPoint(x: CGFloat(i) / CGFloat(segments), y: tv(v)))
            }
            for i in 0..<segments {
                let p0 = centre + 1 + Int32(i), p1 = centre + 2 + Int32(i)
                if normalUp { idx.append(contentsOf: [centre, p0, p1]) } else { idx.append(contentsOf: [centre, p1, p0]) }
            }
        }
        if capTop { addCap(last, v: v1, normalUp: up) }
        if capBottom { addCap(first, v: v0, normalUp: !up) }

        let g = SCNGeometry(sources: [SCNGeometrySource(vertices: verts),
                                      SCNGeometrySource(normals: norms),
                                      SCNGeometrySource(textureCoordinates: uvs)],
                            elements: [SCNGeometryElement(indices: idx, primitiveType: .triangles)])
        return g
    }

    /// A single quad facing +z centred on the origin, with an explicit texture rectangle (atlas cell).
    static func quad(width: CGFloat, height: CGFloat, uv: CGRect) -> SCNGeometry {
        let hw = width / 2, hh = height / 2
        let verts = [SCNVector3(-hw, -hh, 0), SCNVector3(hw, -hh, 0), SCNVector3(hw, hh, 0), SCNVector3(-hw, hh, 0)]
        let norms = [SCNVector3](repeating: SCNVector3(0, 0, 1), count: 4)
        let uvs = [CGPoint(x: uv.minX, y: tv(uv.minY)), CGPoint(x: uv.maxX, y: tv(uv.minY)),
                   CGPoint(x: uv.maxX, y: tv(uv.maxY)), CGPoint(x: uv.minX, y: tv(uv.maxY))]
        let idx: [Int32] = [0, 1, 2, 0, 2, 3]
        return SCNGeometry(sources: [SCNGeometrySource(vertices: verts),
                                     SCNGeometrySource(normals: norms),
                                     SCNGeometrySource(textureCoordinates: uvs)],
                           elements: [SCNGeometryElement(indices: idx, primitiveType: .triangles)])
    }
}

// MARK: - Materials

enum EnvMat {
    static func configure(_ p: SCNMaterialProperty, repeating: Bool, scaleX: CGFloat = 1, scaleY: CGFloat = 1) {
        p.mipFilter = .linear
        p.minificationFilter = .linear
        p.magnificationFilter = .linear
        if repeating {
            p.wrapS = .repeat
            p.wrapT = .repeat
            p.maxAnisotropy = 8
        }
        if scaleX != 1 || scaleY != 1 { p.contentsTransform = SCNMatrix4MakeScale(scaleX, scaleY, 1) }
    }

    static func pbr(_ color: NSColor, rough: CGFloat, metal: CGFloat = 0) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = color
        m.roughness.contents = rough
        m.metalness.contents = metal
        return m
    }

    static func emissive(_ color: NSColor, intensity: CGFloat) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = color
        m.emission.contents = color
        m.emission.intensity = intensity
        return m
    }

    /// Fills a PBR material from a texture bundle; `scaleX/Y` are repeats across the surface.
    static func apply(_ m: SCNMaterial, _ t: EnvPBR, scaleX: CGFloat, scaleY: CGFloat, normalStrength: CGFloat = 1) {
        m.diffuse.contents = t.diffuse
        configure(m.diffuse, repeating: true, scaleX: scaleX, scaleY: scaleY)
        if let n = t.normal {
            m.normal.contents = n
            m.normal.intensity = normalStrength
            configure(m.normal, repeating: true, scaleX: scaleX, scaleY: scaleY)
        }
        if let r = t.roughness {
            m.roughness.contents = r
            configure(m.roughness, repeating: true, scaleX: scaleX, scaleY: scaleY)
        }
        if let e = t.emission {
            m.emission.contents = e
            configure(m.emission, repeating: true, scaleX: scaleX, scaleY: scaleY)
        }
    }
}
