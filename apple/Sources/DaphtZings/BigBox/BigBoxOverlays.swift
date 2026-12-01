import SwiftUI
import AppKit
import DaphtZingsCore

// MARK: - Splash

struct BBSplash: View {
    @State private var go = false

    var body: some View {
        GeometryReader { geo in
            let u = BBMetrics.scale(for: geo.size)
            let cyan = Color(red: 0.10, green: 0.84, blue: 0.96)
            let magenta = Color(red: 1.0, green: 0.22, blue: 0.84)
            ZStack {
                Color.black
                ZStack {
                    ForEach(0..<14, id: \.self) { i in
                        Circle()
                            .stroke(cyan.opacity(0.07 + 0.30 * (1 - Double(i) / 14)), lineWidth: 1.5 * u)
                            .frame(width: (180 + CGFloat(i) * 46) * u, height: (180 + CGFloat(i) * 46) * u)
                    }
                    Circle()
                        .stroke(AngularGradient(colors: [.clear, cyan.opacity(0.85), .clear, magenta.opacity(0.7), .clear],
                                                center: .center),
                                lineWidth: 10 * u)
                        .frame(width: 820 * u, height: 820 * u)
                        .blur(radius: 2 * u)
                    Circle()
                        .fill(Color.black)
                        .frame(width: 150 * u, height: 150 * u)
                        .overlay(Circle().strokeBorder(cyan.opacity(0.7), lineWidth: 3 * u))
                    Circle().fill(Color(white: 0.04)).frame(width: 34 * u, height: 34 * u)
                }
                .rotationEffect(.degrees(go ? 300 : 0))
                .scaleEffect(go ? 1.0 : 0.45)
                .opacity(go ? 1 : 0)

                Text("DAPHTZINGS")
                    .font(Theme.display(118 * u))
                    .tracking(10 * u)
                    .foregroundStyle(LinearGradient(colors: [.white, cyan], startPoint: .top, endPoint: .bottom))
                    .shadow(color: cyan.opacity(0.8), radius: 24 * u)
                    .scaleEffect(go ? 1.0 : 0.88)
                    .opacity(go ? 1 : 0)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .ignoresSafeArea()
        .onAppear {
            withAnimation(.easeOut(duration: 1.1)) { go = true }
        }
    }
}

// MARK: - Attract mode

struct BBInsertCoin: View {
    let u: CGFloat

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.55)) { context in
            let on = Int(context.date.timeIntervalSinceReferenceDate / 0.55) % 2 == 0
            Text("INSERT COIN")
                .font(Theme.display(46 * u))
                .tracking(8 * u)
                .foregroundStyle(Color(red: 1.0, green: 0.82, blue: 0.25))
                .shadow(color: Color(red: 1.0, green: 0.62, blue: 0.08).opacity(0.9), radius: 16 * u)
                .opacity(on ? 1 : 0.05)
        }
    }
}

struct BBAttractLayer: View {
    let game: Game
    let art: BBArt
    @ObservedObject var video: BBVideoController
    let u: CGFloat

    private var meta: String {
        var parts: [String] = []
        if let year = game.year { parts.append(String(year)) }
        if let maker = game.maker, !maker.isEmpty { parts.append(maker) }
        return parts.joined(separator: "  ·  ")
    }

    var body: some View {
        VStack(spacing: 18 * u) {
            Spacer(minLength: 0)
            BBTVFrame(game: game, art: art, video: video, u: u * 1.28)
                .id(game.id)
                .transition(.opacity)
            Text(game.title.uppercased())
                .font(Theme.display(60 * u))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .shadow(color: game.category.themeColor.opacity(0.8), radius: 16 * u)
            if !meta.isEmpty {
                Text(meta)
                    .font(Theme.label(24 * u))
                    .foregroundStyle(Theme.textSecondary)
            }
            BBInsertCoin(u: u)
                .padding(.top, 6 * u)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 80 * u)
        .animation(.easeInOut(duration: 0.5), value: game.id)
    }
}

// MARK: - Info overlay

struct BBInfoOverlay: View {
    @ObservedObject var bb: BigBoxModel
    let game: Game
    let art: BBArt
    let u: CGFloat

    private var accent: Color { game.category.themeColor }

    private var thumbnails: [(label: String, url: URL)] {
        var out: [(label: String, url: URL)] = []
        if let url = art.marquee { out.append((label: "Marquee", url: url)) }
        if let url = art.cabinet { out.append((label: "Cabinet", url: url)) }
        if let url = art.bezel { out.append((label: "Bezel", url: url)) }
        if let url = art.flyer { out.append((label: "Flyer", url: url)) }
        return out
    }

    var body: some View {
        let availability = bb.availabilityLabel(for: game)
        ZStack {
            Color.black.opacity(0.74)
                .ignoresSafeArea()
                .onTapGesture { bb.closeInfo() }

            HStack(alignment: .top, spacing: 36 * u) {
                mediaColumn
                    .frame(width: 400 * u)
                textColumn(availability: availability)
            }
            .padding(40 * u)
            .frame(width: 1480 * u, height: 880 * u)
            .background(
                RoundedRectangle(cornerRadius: 30 * u, style: .continuous)
                    .fill(Color(red: 0.04, green: 0.04, blue: 0.08).opacity(0.97))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 30 * u, style: .continuous)
                    .strokeBorder(accent.opacity(0.7), lineWidth: 2 * u)
            )
            .shadow(color: accent.opacity(0.35), radius: 40 * u)
        }
    }

    private var mediaColumn: some View {
        VStack(alignment: .leading, spacing: 18 * u) {
            Text("MEDIA")
                .font(Theme.label(15 * u, weight: .heavy))
                .tracking(4 * u)
                .foregroundStyle(Theme.textTertiary)
            if thumbnails.isEmpty {
                BBBoxArt(game: game, art: art, u: u * 0.8)
                    .frame(maxWidth: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 18 * u) {
                        ForEach(Array(thumbnails.enumerated()), id: \.offset) { pair in
                            thumb(label: pair.element.label, url: pair.element.url)
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func thumb(label: String, url: URL) -> some View {
        VStack(alignment: .leading, spacing: 6 * u) {
            BBAsyncImage(url: url, maxPixel: BBSize.thumb) { Color.white.opacity(0.05) }
                .frame(width: 400 * u, height: 170 * u)
                .background(RoundedRectangle(cornerRadius: 12 * u, style: .continuous).fill(Color.black))
                .clipShape(RoundedRectangle(cornerRadius: 12 * u, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12 * u, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
            Text(label.uppercased())
                .font(Theme.label(13 * u, weight: .bold))
                .tracking(2 * u)
                .foregroundStyle(Theme.textTertiary)
        }
    }

    private func textColumn(availability: (text: String, playable: Bool)) -> some View {
        VStack(alignment: .leading, spacing: 16 * u) {
            Text(game.title)
                .font(Theme.display(48 * u))
                .foregroundStyle(.white)
                .lineLimit(2)
                .minimumScaleFactor(0.6)
            HStack(spacing: 12 * u) {
                BBChip(text: game.category.displayName, symbol: game.category.themeSymbol, color: accent, u: u)
                if let year = game.year {
                    BBChip(text: String(year), color: .white.opacity(0.85), u: u)
                }
                if let maker = game.maker, !maker.isEmpty {
                    BBChip(text: maker, color: .white.opacity(0.85), u: u)
                }
            }
            .lineLimit(1)

            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: true) {
                    LazyVStack(alignment: .leading, spacing: 14 * u) {
                        ForEach(bb.infoBlocks) { block in
                            blockView(block)
                                .id(block.id)
                        }
                    }
                    .padding(.trailing, 20 * u)
                }
                .onChange(of: bb.infoCursor) { _, newValue in
                    withAnimation(.easeInOut(duration: 0.25)) { proxy.scrollTo(newValue, anchor: .top) }
                }
            }

            HStack(spacing: 18 * u) {
                Button { bb.playSelected() } label: {
                    HStack(spacing: 12 * u) {
                        BBGlyph(label: "A", color: BBGlyphColors.a, u: u)
                        Text(availability.playable ? "PLAY" : availability.text.uppercased())
                            .font(Theme.label(22 * u, weight: .heavy))
                            .tracking(3 * u)
                            .lineLimit(1)
                    }
                    .foregroundStyle(availability.playable ? Color.black : Color.white.opacity(0.85))
                    .padding(.horizontal, 26 * u)
                    .padding(.vertical, 12 * u)
                    .background(Capsule().fill(availability.playable ? accent : Color.white.opacity(0.10)))
                    .shadow(color: availability.playable ? accent.opacity(0.7) : .clear, radius: 14 * u)
                }
                .buttonStyle(.plain)

                Button { bb.openInLibrary() } label: {
                    HStack(spacing: 12 * u) {
                        BBGlyph(label: "X", color: BBGlyphColors.x, u: u)
                        Text("OPEN IN LIBRARY")
                            .font(Theme.label(18 * u, weight: .heavy))
                            .tracking(2 * u)
                    }
                    .foregroundStyle(.white.opacity(0.85))
                    .padding(.horizontal, 22 * u)
                    .padding(.vertical, 12 * u)
                    .background(Capsule().fill(Color.white.opacity(0.10)))
                }
                .buttonStyle(.plain)

                Spacer(minLength: 0)
                Text("↑ ↓ SCROLL   ·   B CLOSE")
                    .font(Theme.label(14 * u, weight: .bold))
                    .tracking(2 * u)
                    .foregroundStyle(Theme.textTertiary)
            }
        }
    }

    @ViewBuilder
    private func blockView(_ block: BBBlock) -> some View {
        let isCursor = block.id == bb.infoCursor
        Group {
            switch block.kind {
            case .heading:
                Text(block.text.uppercased())
                    .font(Theme.display(28 * u))
                    .tracking(2 * u)
                    .foregroundStyle(accent)
                    .padding(.top, 14 * u)
            case .paragraph:
                Text(BBMarkdown.inline(block.text))
                    .font(.system(size: 23 * u, weight: .regular, design: .rounded))
                    .foregroundStyle(.white.opacity(0.88))
                    .lineSpacing(5 * u)
                    .fixedSize(horizontal: false, vertical: true)
            case .bullet:
                HStack(alignment: .firstTextBaseline, spacing: 12 * u) {
                    Text("•").foregroundStyle(accent)
                    Text(BBMarkdown.inline(block.text))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.system(size: 23 * u, weight: .regular, design: .rounded))
                .foregroundStyle(.white.opacity(0.88))
            }
        }
        .padding(.leading, 16 * u)
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(accent)
                .frame(width: 3 * u)
                .opacity(isCursor ? 0.9 : 0)
        }
    }
}
