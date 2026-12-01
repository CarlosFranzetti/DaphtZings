import CoreGraphics
import Foundation
import DaphtZingsCore

// MARK: - Control kinds and cabinet kinds

/// What the player grips on the control panel.
enum CabinetControls: String, Hashable, Sendable {
    case joystick, lightgun, yoke, wheel, trackball, keyboard

    static func parse(_ s: String?) -> CabinetControls? {
        guard let t = s?.lowercased(), !t.isEmpty else { return nil }
        if t.contains("gun") { return .lightgun }
        if t.contains("yoke") { return .yoke }
        if t.contains("wheel") { return .wheel }
        if t.contains("track") { return .trackball }
        if t.contains("key") { return .keyboard }
        return .joystick
    }
}

/// Kind of machine as written in data/cabinets.json.
enum CabinetKind: String, Sendable {
    case upright
    case lightgunUpright = "lightgun-upright"
    case cockpit
    case sitdown
    case motorcycle
    case cabaret
    case showcase

    static func parse(_ s: String?) -> CabinetKind? {
        guard let raw = s?.lowercased().replacingOccurrences(of: "_", with: "-").replacingOccurrences(of: " ", with: "-"),
              !raw.isEmpty else { return nil }
        if let k = CabinetKind(rawValue: raw) { return k }
        switch raw {
        case "lightgun", "gun", "gun-upright": return .lightgunUpright
        case "sit-down", "driving": return .sitdown
        case "bike", "motorbike": return .motorcycle
        case "hologram", "holographic": return .showcase
        default: return nil
        }
    }

    var style: CabinetStyle {
        switch self {
        case .upright, .cabaret: return .classicUpright
        case .lightgunUpright: return .gunDeluxe
        case .cockpit, .sitdown: return .cockpitSitDown
        case .motorcycle: return .motorcycleSitDown
        case .showcase: return .hologram
        }
    }
}

// MARK: - Table

/// One raw entry of data/cabinets.json. Everything is optional so `like` and category defaults can fill gaps.
struct CabinetSpec: Decodable, Sendable {
    var like: String?
    var style: String?
    var heightM: Double?
    var widthM: Double?
    var depthM: Double?
    var monitorInches: Double?
    var monitorOrientation: String?
    var controls: String?
    var confidence: String?
    var note: String?

    /// Fields set here win; missing ones come from `base`.
    func over(_ base: CabinetSpec) -> CabinetSpec {
        var o = self
        o.style = style ?? base.style
        o.heightM = heightM ?? base.heightM
        o.widthM = widthM ?? base.widthM
        o.depthM = depthM ?? base.depthM
        o.monitorInches = monitorInches ?? base.monitorInches
        o.monitorOrientation = monitorOrientation ?? base.monitorOrientation
        o.controls = controls ?? base.controls
        o.confidence = confidence ?? base.confidence
        o.note = note ?? base.note
        return o
    }
}

struct CabinetSpecFile: Decodable, Sendable {
    var schemaVersion: Int?
    var categoryDefaults: [String: CabinetSpec]?
    var cabinets: [String: CabinetSpec]
}

/// A fully resolved, clamped entry.
struct ResolvedCabinetSpec: Sendable {
    var kind: CabinetKind
    var height: CGFloat
    var width: CGFloat
    var depth: CGFloat
    var monitorInches: CGFloat
    var controls: CabinetControls
    var documented: Bool
}

/// Loads `data/cabinets.json` (copied into the resource bundle next to catalog.json) once and resolves entries.
final class CabinetSpecStore: @unchecked Sendable {
    static let shared = CabinetSpecStore()

    private let lock = NSLock()
    private var file: CabinetSpecFile?
    private var loaded = false
    private var cache: [String: ResolvedCabinetSpec] = [:]
    private var misses: Set<String> = []

    private init() {}

    private func loadLocked() {
        if loaded { return }
        loaded = true
        let candidates: [URL?] = [
            Bundle.module.url(forResource: "cabinets", withExtension: "json", subdirectory: "data"),
            Bundle.main.url(forResource: "cabinets", withExtension: "json", subdirectory: "data")
        ]
        for case let url? in candidates {
            if let data = try? Data(contentsOf: url),
               let decoded = try? JSONDecoder().decode(CabinetSpecFile.self, from: data) {
                file = decoded
                return
            }
        }
    }

    private func lookup(_ id: String, depth: Int, in file: CabinetSpecFile) -> CabinetSpec? {
        guard depth < 6, let entry = file.cabinets[id] else { return nil }
        if let like = entry.like, let base = lookup(like, depth: depth + 1, in: file) {
            return entry.over(base)
        }
        return entry
    }

    /// Nil when the table is missing or has neither an entry nor a category default for the game.
    func resolved(for game: Game) -> ResolvedCabinetSpec? {
        lock.lock()
        defer { lock.unlock() }
        if let hit = cache[game.id] { return hit }
        if misses.contains(game.id) { return nil }
        loadLocked()
        guard let file else { misses.insert(game.id); return nil }

        var entry = lookup(game.id, depth: 0, in: file)
        let catDefault = file.categoryDefaults?[game.category.rawValue]
        if let e = entry, let d = catDefault {
            entry = e.over(d)
        } else if entry == nil {
            entry = catDefault
        }
        guard let raw = entry else { misses.insert(game.id); return nil }

        let kind = CabinetKind.parse(raw.style) ?? (game.controls == "lightgun" ? .lightgunUpright : .upright)
        func clamp(_ v: Double?, _ lo: Double, _ hi: Double, _ fallback: Double) -> CGFloat {
            CGFloat(min(hi, max(lo, v ?? fallback)))
        }
        let controls = CabinetControls.parse(raw.controls)
            ?? (kind == .lightgunUpright ? .lightgun : (game.controls == "keyboard" ? .keyboard : .joystick))
        let r = ResolvedCabinetSpec(
            kind: kind,
            height: clamp(raw.heightM, 1.30, 2.10, 1.84),
            width: clamp(raw.widthM, 0.50, 1.00, 0.66),
            depth: clamp(raw.depthM, 0.55, 1.90, 0.85),
            monitorInches: clamp(raw.monitorInches, 12, 40, 19),
            controls: controls,
            documented: raw.confidence == "documented")
        cache[game.id] = r
        return r
    }
}

// MARK: - Monitor sizing

enum CabinetMonitor {
    /// Visible raster of a 4:3 tube of the given nominal size, in metres (about 93 percent of the nominal diagonal).
    static func visible(inches: CGFloat) -> (w: CGFloat, h: CGFloat) {
        let diag = inches * 0.0254 * 0.93
        return (diag * 0.8, diag * 0.6)
    }
}

// MARK: - Prototype variant and per-game plan

/// Key of a shared prototype. Dimensions are quantised to 2 cm so that games with similar machines share geometry.
struct CabinetVariant: Hashable, Sendable {
    static let unit: CGFloat = 0.02

    var style: CabinetStyle
    var hwQ: Int
    var swQ: Int
    var shQ: Int
    var controls: CabinetControls

    static func q(_ v: CGFloat) -> Int { Int((v / unit).rounded()) }

    var halfWidth: CGFloat { CGFloat(hwQ) * Self.unit }
    var screenW: CGFloat { CGFloat(swQ) * Self.unit }
    var screenH: CGFloat { CGFloat(shQ) * Self.unit }

    static func standard(_ style: CabinetStyle) -> CabinetVariant {
        let b = style.baseDims
        return CabinetVariant(style: style, hwQ: q(b.halfWidth), swQ: q(b.screenW), shQ: q(b.screenH),
                              controls: style == .gunDeluxe ? .lightgun : .joystick)
    }
}

/// Everything CabinetNode needs to size one machine, derived from the table (or the old seeded heuristics).
struct CabinetPlan {
    let spec: ResolvedCabinetSpec?
    let style: CabinetStyle
    let variant: CabinetVariant
    /// Scale applied to the root node (the prototype is built close to true size, so this stays near 1 in x).
    let rootX: CGFloat
    let rootY: CGFloat
    let rootZ: CGFloat
    /// Footprint factors reported to the layout code (width relative to `CabinetDim.halfWidth * 2`).
    let layoutX: CGFloat

    /// `u1...u3` are seeded unit randoms (consumed in the same order as the old per-game scales).
    static func make(game: Game, u1: CGFloat, u2: CGFloat, u3: CGFloat) -> CabinetPlan {
        let spec = CabinetSpecStore.shared.resolved(for: game)
        let style = CabinetStyle.style(for: game)
        let base = style.baseDims
        guard let s = spec else {
            var v = CabinetVariant.standard(style)
            v.controls = style == .gunDeluxe ? .lightgun : (game.controls == "keyboard" ? .keyboard : .joystick)
            let sx = 0.94 + 0.13 * u1
            return CabinetPlan(spec: nil, style: style, variant: v,
                               rootX: sx, rootY: 0.95 + 0.11 * u2, rootZ: 0.96 + 0.09 * u3,
                               layoutX: (2 * v.halfWidth * sx) / (2 * CabinetDim.halfWidth))
        }

        let jx = 0.985 + 0.03 * u1, jy = 0.99 + 0.02 * u2, jz = 0.99 + 0.02 * u3
        var hw = base.halfWidth
        if base.resizableWidth {
            hw = min(max((s.width / 2 / CabinetVariant.unit).rounded() * CabinetVariant.unit, 0.30), 0.50)
        }
        let rootX = min(max(s.width / (2 * hw), 0.9), 1.12) * jx
        let rootY = min(max(s.height / CabinetDim.height, 0.78), 1.12) * jy
        let maxDepth: CGFloat = base.sitDown ? 1.70 : 1.00
        let rootZ = min(max(min(s.depth, maxDepth) / base.depth, 0.80), 1.12) * jz

        // Screen: from the nominal tube size, clamped to what fits between the cabinet sides.
        let vis = CabinetMonitor.visible(inches: s.monitorInches)
        let inner = 2 * (hw - 0.04)
        let maxW = max(0.36, inner - 0.10)
        let sw = min(max(vis.w, 0.34), maxW)
        let sh = sw * 0.75
        // Pre-compensate for the root scale so the on-screen raster keeps its 4:3 shape and nominal size.
        var v = CabinetVariant(style: style, hwQ: CabinetVariant.q(hw),
                               swQ: CabinetVariant.q(sw / rootX), shQ: CabinetVariant.q(sh / rootY),
                               controls: s.controls)
        if style == .gunDeluxe { v.controls = .lightgun }
        return CabinetPlan(spec: s, style: style, variant: v, rootX: rootX, rootY: rootY, rootZ: rootZ,
                           layoutX: (2 * v.halfWidth * rootX) / (2 * CabinetDim.halfWidth))
    }
}
