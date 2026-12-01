import SwiftUI
import AppKit
import DaphtZingsCore

enum BBMetrics {
    /// 1.0 at 1920x1080; scales every hard-coded point value.
    static func scale(for size: CGSize) -> CGFloat {
        max(0.5, min(size.height / 1080, size.width / 1700))
    }
}

// MARK: - Backdrop

struct BBCategoryGradient: View {
    let category: GameCategory

    var body: some View {
        let c = category.themeColor
        ZStack {
            LinearGradient(colors: [c.opacity(0.35), Color.black], startPoint: .topTrailing, endPoint: .bottomLeading)
            RadialGradient(colors: [c.opacity(0.30), .clear], center: .init(x: 0.7, y: 0.4), startRadius: 20, endRadius: 900)
        }
    }
}

struct BBBackdropLayer: View {
    let game: Game
    let url: URL?
    let kenBurns: Bool
    let seed: Int
    @State private var moved = false

    private var drift: CGSize {
        let dirs: [CGSize] = [CGSize(width: -50, height: -26), CGSize(width: 50, height: -26),
                              CGSize(width: -50, height: 26), CGSize(width: 50, height: 26)]
        return dirs[abs(seed) % dirs.count]
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                BBCategoryGradient(category: game.category)
                BBAsyncImage(url: url, maxPixel: BBSize.backdrop, contentMode: .fill) { Color.clear }
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
                    .scaleEffect(kenBurns ? (moved ? 1.22 : 1.05) : 1.0)
                    .offset(kenBurns && moved ? drift : .zero)
                    .opacity(kenBurns ? 0.92 : 0.62)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        .onAppear {
            if kenBurns { withAnimation(.linear(duration: 9)) { moved = true } }
        }
    }
}

struct BBBackdrop: View {
    let game: Game?
    let art: BBArt?
    let kenBurns: Bool
    let seed: Int

    var body: some View {
        ZStack {
            if let game {
                BBBackdropLayer(game: game, url: art?.backdrop, kenBurns: kenBurns, seed: seed)
                    .id("\(game.id)#\(kenBurns ? seed : -1)")
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.6), value: game?.id)
        .animation(.easeInOut(duration: 0.6), value: seed)
    }
}

struct BBVignette: View {
    let strong: Bool

    var body: some View {
        ZStack {
            Color.black.opacity(strong ? 0.35 : 0.30)
            RadialGradient(colors: [.clear, Color.black.opacity(0.80)], center: .center, startRadius: 280, endRadius: 1250)
            LinearGradient(colors: [Color.black.opacity(0.85), .clear], startPoint: .top, endPoint: .init(x: 0.5, y: 0.18))
            LinearGradient(colors: [.clear, Color.black.opacity(0.90)], startPoint: .init(x: 0.5, y: 0.82), endPoint: .bottom)
            LinearGradient(colors: [Color.black.opacity(strong ? 0.2 : 0.65), .clear], startPoint: .leading, endPoint: .init(x: 0.62, y: 0.5))
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
    }
}

// MARK: - Glyphs, chips

struct BBGlyph: View {
    let label: String
    let color: Color
    let u: CGFloat

    var body: some View {
        Text(label)
            .font(.system(size: 17 * u, weight: .heavy, design: .rounded))
            .foregroundStyle(.black.opacity(0.8))
            .frame(width: 32 * u, height: 32 * u)
            .background(Circle().fill(color))
            .shadow(color: color.opacity(0.6), radius: 6 * u)
    }
}

struct BBPill: View {
    let label: String
    let u: CGFloat

    var body: some View {
        Text(label)
            .font(.system(size: 14 * u, weight: .heavy, design: .rounded))
            .foregroundStyle(.white.opacity(0.85))
            .padding(.horizontal, 10 * u)
            .frame(height: 28 * u)
            .background(RoundedRectangle(cornerRadius: 8 * u, style: .continuous).fill(Color.white.opacity(0.16)))
            .overlay(RoundedRectangle(cornerRadius: 8 * u, style: .continuous).strokeBorder(Color.white.opacity(0.35), lineWidth: 1))
    }
}

struct BBChip: View {
    let text: String
    var symbol: String? = nil
    let color: Color
    let u: CGFloat

    var body: some View {
        HStack(spacing: 8 * u) {
            if let symbol { Image(systemName: symbol) }
            Text(text)
        }
        .font(Theme.label(19 * u, weight: .bold))
        .foregroundStyle(color)
        .padding(.horizontal, 16 * u)
        .padding(.vertical, 7 * u)
        .background(Capsule().fill(color.opacity(0.16)))
        .overlay(Capsule().strokeBorder(color.opacity(0.55), lineWidth: 1.5))
    }
}

enum BBGlyphColors {
    static let a = Color(red: 0.30, green: 0.85, blue: 0.45)
    static let b = Color(red: 0.95, green: 0.33, blue: 0.33)
    static let x = Color(red: 0.30, green: 0.58, blue: 1.0)
    static let y = Color(red: 1.0, green: 0.82, blue: 0.25)
}

// MARK: - Top bar

struct BBTopBar: View {
    let categoryIndex: Int
    let controllerName: String?
    let u: CGFloat

    var body: some View {
        HStack(spacing: 24 * u) {
            VStack(alignment: .leading, spacing: 0) {
                Text("DAPHTZINGS")
                    .font(Theme.display(30 * u))
                    .tracking(3 * u)
                    .foregroundStyle(.white)
                Text("BIG BOX")
                    .font(Theme.label(13 * u, weight: .heavy))
                    .tracking(6 * u)
                    .foregroundStyle(Theme.textSecondary)
            }
            .frame(width: 250 * u, alignment: .leading)

            Spacer(minLength: 0)

            HStack(spacing: 10 * u) {
                BBPill(label: "LB", u: u)
                ForEach(Array(BBCategory.allCases.enumerated()), id: \.element) { pair in
                    let cat = pair.element
                    let selected = pair.offset == categoryIndex
                    Text(cat.title.uppercased())
                        .font(Theme.label(18 * u, weight: .heavy))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(selected ? Color.black : Theme.textSecondary)
                        .padding(.horizontal, 16 * u)
                        .padding(.vertical, 9 * u)
                        .background(Capsule().fill(selected ? cat.color : Color.white.opacity(0.06)))
                        .shadow(color: selected ? cat.color.opacity(0.7) : .clear, radius: 12 * u)
                }
                BBPill(label: "RB", u: u)
            }
            .animation(Theme.spring, value: categoryIndex)

            Spacer(minLength: 0)

            HStack(spacing: 14 * u) {
                if controllerName != nil {
                    Image(systemName: "gamecontroller.fill")
                        .font(.system(size: 22 * u))
                        .foregroundStyle(BBGlyphColors.a)
                }
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(context.date.formatted(date: .omitted, time: .shortened))
                        .font(Theme.display(30 * u))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                }
            }
            .frame(width: 250 * u, alignment: .trailing)
        }
        .padding(.horizontal, 70 * u)
        .frame(height: 104 * u)
    }
}

// MARK: - Hint bar

struct BBHintBar: View {
    let showInfo: Bool
    let position: Int
    let total: Int
    let u: CGFloat

    private func hint(_ glyph: String, _ color: Color, _ text: String) -> some View {
        HStack(spacing: 10 * u) {
            BBGlyph(label: glyph, color: color, u: u)
            Text(text.uppercased())
                .font(Theme.label(16 * u, weight: .bold))
                .tracking(1.5 * u)
                .foregroundStyle(Theme.textSecondary)
        }
    }

    var body: some View {
        HStack(spacing: 34 * u) {
            if showInfo {
                hint("A", BBGlyphColors.a, "Play")
                hint("B", BBGlyphColors.b, "Close")
                hint("X", BBGlyphColors.x, "Open in Library")
            } else {
                hint("A", BBGlyphColors.a, "Play")
                hint("B", BBGlyphColors.b, "Back")
                hint("X", BBGlyphColors.x, "Favorite")
                hint("Y", BBGlyphColors.y, "Info")
                HStack(spacing: 8 * u) {
                    BBPill(label: "LB", u: u)
                    BBPill(label: "RB", u: u)
                    Text("CATEGORY")
                        .font(Theme.label(16 * u, weight: .bold))
                        .tracking(1.5 * u)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            Spacer(minLength: 0)
            if total > 0 {
                Text("\(position) / \(total)")
                    .font(Theme.label(18 * u, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.textTertiary)
            }
        }
        .padding(.horizontal, 70 * u)
        .frame(height: 88 * u)
    }
}

// MARK: - Wheel

private struct BBWheelItem: Identifiable {
    let game: Game
    let offset: Int
    var id: String { game.id }
}

struct BBWheelRow: View {
    let game: Game
    let art: BBArt
    let offset: Int
    let u: CGFloat

    var body: some View {
        let a = abs(offset)
        let focused = offset == 0
        let accent = game.category.themeColor
        let rowW = 520 * u
        let rowH = 104 * u
        let y = CGFloat(offset) * 108 * u + (offset == 0 ? 0 : (offset > 0 ? 20 : -20) * u)

        ZStack {
            if focused {
                RoundedRectangle(cornerRadius: 22 * u, style: .continuous)
                    .fill(accent.opacity(0.16))
                    .overlay(RoundedRectangle(cornerRadius: 22 * u, style: .continuous)
                        .strokeBorder(accent.opacity(0.85), lineWidth: 2.5 * u))
                    .shadow(color: accent.opacity(0.65), radius: 22 * u)
            }
            BBAsyncImage(url: art.logo, maxPixel: BBSize.logo) {
                BBPlaceholder(game: game, pixelSize: CGSize(width: 480, height: 110))
                    .clipShape(RoundedRectangle(cornerRadius: 12 * u, style: .continuous))
            }
            .padding(.horizontal, 22 * u)
            .padding(.vertical, 10 * u)
            .shadow(color: .black.opacity(0.6), radius: 8 * u, y: 3 * u)
        }
        .frame(width: rowW, height: rowH)
        .scaleEffect(focused ? 1.16 : max(0.5, 0.86 - 0.12 * CGFloat(a)))
        .opacity(max(0, 1.0 - 0.30 * Double(a)))
        .offset(x: CGFloat(a * a) * 18 * u, y: y)
        .rotation3DEffect(.degrees(Double(offset) * -14), axis: (x: 1, y: 0, z: 0), perspective: 0.5)
        .zIndex(focused ? 10 : Double(5 - a))
    }
}

struct BBWheel: View {
    @ObservedObject var bb: BigBoxModel
    let u: CGFloat

    private func items() -> [BBWheelItem] {
        let count = bb.list.count
        guard count > 0 else { return [] }
        var seen = Set<String>()
        var out: [BBWheelItem] = []
        for offset in -3...3 {
            guard let g = bb.game(atOffset: offset), seen.insert(g.id).inserted else { continue }
            out.append(BBWheelItem(game: g, offset: offset))
        }
        return out
    }

    var body: some View {
        ZStack {
            ForEach(items()) { item in
                BBWheelRow(game: item.game, art: bb.art(for: item.game), offset: item.offset, u: u)
            }
        }
        .animation(Theme.spring, value: bb.index)
        .animation(Theme.spring, value: bb.categoryIndex)
    }
}

// MARK: - CRT "TV"

struct BBTVFrame: View {
    let game: Game
    let art: BBArt
    @ObservedObject var video: BBVideoController
    let u: CGFloat

    var body: some View {
        let accent = game.category.themeColor
        let corner = 34 * u
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(LinearGradient(colors: [Color(white: 0.24), Color(white: 0.11), Color(white: 0.06)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .strokeBorder(Color.white.opacity(0.16), lineWidth: 1.5 * u)

            screen
                .frame(width: 584 * u, height: 438 * u)
                .clipShape(RoundedRectangle(cornerRadius: 22 * u, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 22 * u, style: .continuous)
                    .strokeBorder(Color.black.opacity(0.9), lineWidth: 4 * u))
                .shadow(color: accent.opacity(0.45), radius: 26 * u)
                .padding(.top, 26 * u)

            VStack {
                Spacer(minLength: 0)
                HStack(spacing: 16 * u) {
                    Text("DAPHTZINGS")
                        .font(.system(size: 12 * u, weight: .heavy, design: .rounded))
                        .tracking(3 * u)
                        .foregroundStyle(Color.white.opacity(0.35))
                    Spacer(minLength: 0)
                    Circle().fill(accent).frame(width: 9 * u, height: 9 * u).shadow(color: accent, radius: 5 * u)
                    ForEach(0..<2, id: \.self) { _ in
                        Circle()
                            .fill(LinearGradient(colors: [Color(white: 0.45), Color(white: 0.12)], startPoint: .top, endPoint: .bottom))
                            .frame(width: 20 * u, height: 20 * u)
                            .overlay(Circle().strokeBorder(Color.black.opacity(0.6), lineWidth: 1))
                    }
                }
                .padding(.horizontal, 36 * u)
                .padding(.bottom, 17 * u)
            }
        }
        .frame(width: 640 * u, height: 520 * u)
        .shadow(color: .black.opacity(0.7), radius: 28 * u, y: 12 * u)
    }

    private var screen: some View {
        ZStack {
            Color.black
            BBAsyncImage(url: art.snap, maxPixel: BBSize.snap, contentMode: .fill) {
                BBPlaceholder(game: game, pixelSize: CGSize(width: 640, height: 480), mode: .fill)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()

            if let url = art.video {
                BBVideoLayer(player: video.player)
                    .id(url)
                    .opacity(video.isShowing ? 1 : 0)
                    .animation(.easeInOut(duration: 0.4), value: video.isShowing)
            }

            Canvas { ctx, size in
                var y: CGFloat = 0
                while y < size.height {
                    ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1)), with: .color(.black.opacity(0.20)))
                    y += 3
                }
            }
            .allowsHitTesting(false)

            RadialGradient(colors: [.clear, Color.black.opacity(0.55)], center: .center, startRadius: 120 * u, endRadius: 420 * u)
                .allowsHitTesting(false)
            LinearGradient(colors: [Color.white.opacity(0.10), .clear], startPoint: .topLeading, endPoint: .init(x: 0.55, y: 0.45))
                .allowsHitTesting(false)
        }
    }
}

// MARK: - Box art

struct BBBoxArt: View {
    let game: Game
    let art: BBArt
    let u: CGFloat

    var body: some View {
        BBAsyncImage(url: art.box, maxPixel: BBSize.box) {
            BBPlaceholder(game: game, pixelSize: CGSize(width: 360, height: 480))
                .clipShape(RoundedRectangle(cornerRadius: 10 * u, style: .continuous))
        }
        .frame(width: 330 * u, height: 480 * u)
        .shadow(color: .black.opacity(0.75), radius: 22 * u, x: 8 * u, y: 12 * u)
    }
}

// MARK: - Info block (title, meta, chips, overview)

struct BBInfoBlock: View {
    let game: Game
    let availability: (text: String, playable: Bool)
    let u: CGFloat

    private var meta: String {
        var parts: [String] = []
        if let year = game.year { parts.append(String(year)) }
        if let maker = game.maker, !maker.isEmpty { parts.append(maker) }
        return parts.joined(separator: "  ·  ")
    }

    private var overview: String {
        if let o = game.overview, !o.isEmpty { return o }
        return game.summary
    }

    var body: some View {
        let accent = game.category.themeColor
        VStack(alignment: .leading, spacing: 12 * u) {
            Text(game.title)
                .font(Theme.display(58 * u))
                .foregroundStyle(.white)
                .lineLimit(2)
                .minimumScaleFactor(0.55)
                .shadow(color: accent.opacity(0.6), radius: 14 * u)
            if !meta.isEmpty {
                Text(meta)
                    .font(Theme.label(24 * u, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
            }
            HStack(spacing: 12 * u) {
                BBChip(text: game.category.displayName, symbol: game.category.themeSymbol, color: accent, u: u)
                BBChip(text: game.players == 1 ? "1 Player" : "\(game.players) Players", symbol: "person.2.fill", color: .white.opacity(0.85), u: u)
                BBChip(text: game.controls.capitalized, symbol: "gamecontroller", color: .white.opacity(0.85), u: u)
                BBChip(text: availability.playable ? "Ready" : availability.text,
                       symbol: availability.playable ? "checkmark.circle.fill" : "exclamationmark.triangle.fill",
                       color: availability.playable ? BBGlyphColors.a : BBGlyphColors.y, u: u)
            }
            .lineLimit(1)
            if !overview.isEmpty {
                Text(overview)
                    .font(.system(size: 22 * u, weight: .regular, design: .rounded))
                    .foregroundStyle(.white.opacity(0.80))
                    .lineLimit(3)
                    .lineSpacing(4 * u)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4 * u)
            }
        }
    }
}
