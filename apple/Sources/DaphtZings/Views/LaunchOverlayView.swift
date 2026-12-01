import SwiftUI
import AppKit
import DaphtZingsCore

/// LaunchBox-style startup screen: blurred background art, the clear logo (or marquee) scaling in,
/// and a "Starting <title>…" caption. AppModel removes it after ~2.5 s or when Hypseus's window appears.
struct LaunchOverlayView: View {
    @EnvironmentObject private var model: AppModel
    let game: Game

    @State private var appeared = false

    var body: some View {
        let assets = model.assets(for: game)
        let color = game.category.themeColor
        let backdrop = assets.background ?? assets.fanart ?? assets.snap ?? assets.title ?? assets.boxart ?? assets.marquee
        let heroURL = assets.logo ?? assets.marquee

        ZStack {
            Color.black

            DaphtBackground(tint: color)

            if let backdrop {
                AsyncFileImage(url: backdrop) { Color.clear }
                    .blur(radius: 34)
                    .scaleEffect(appeared ? 1.22 : 1.06)
                    .opacity(appeared ? 0.62 : 0)
                    .animation(.easeOut(duration: 2.6), value: appeared)
            }

            RadialGradient(colors: [.clear, Color.black.opacity(0.78)],
                           center: .center, startRadius: 160, endRadius: 760)

            VStack(spacing: 34) {
                hero(url: heroURL, color: color)
                    .scaleEffect(appeared ? 1 : 0.55)
                    .opacity(appeared ? 1 : 0)
                    .animation(.spring(response: 0.75, dampingFraction: 0.72), value: appeared)

                HStack(spacing: 12) {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .controlSize(.small)
                        .tint(color)
                    Text("Starting \(game.title)…")
                        .font(Theme.label(18, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 11)
                .glassCard(cornerRadius: 24, tint: color)
                .opacity(appeared ? 1 : 0)
                .offset(y: appeared ? 0 : 14)
                .animation(.easeOut(duration: 0.5).delay(0.25), value: appeared)
            }
            .padding(60)
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture { model.dismissLaunchOverlay() }
        .onAppear { appeared = true }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Starting \(game.title)")
        .accessibilityAddTraits(.updatesFrequently)
    }

    @ViewBuilder
    private func hero(url: URL?, color: Color) -> some View {
        if let url {
            AsyncFileImage(url: url, contentMode: .fit) { titleText(color: color) }
                .frame(maxWidth: 680, maxHeight: 300)
                .shadow(color: .black.opacity(0.7), radius: 24, y: 10)
                .neonGlow(color.opacity(0.35), radius: 26)
        } else {
            titleText(color: color)
        }
    }

    private func titleText(color: Color) -> some View {
        Text(game.title)
            .font(Theme.display(64))
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .minimumScaleFactor(0.5)
            .neonGlow(color.opacity(0.8), radius: 18)
    }
}
