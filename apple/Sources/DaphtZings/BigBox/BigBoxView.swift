import SwiftUI
import AppKit
import DaphtZingsCore

/// Fullscreen, controller-first "Big Box" front end.
struct BigBoxView: View {
    @ObservedObject private var app: AppModel
    @StateObject private var bb: BigBoxModel
    @AppStorage("uiSounds") private var uiSounds = true

    init(model: AppModel, onExit: @escaping () -> Void) {
        _app = ObservedObject(wrappedValue: model)
        _bb = StateObject(wrappedValue: BigBoxModel(app: model, onExit: onExit))
    }

    var body: some View {
        GeometryReader { geo in
            let u = BBMetrics.scale(for: geo.size)
            let game = bb.selected
            let art = bb.selectedArt
            ZStack {
                Color.black

                BBBackdrop(game: game, art: art, kenBurns: bb.isAttract, seed: bb.attractSeed)
                BBVignette(strong: bb.isAttract)

                if bb.isAttract, let game, let art {
                    BBAttractLayer(game: game, art: art, video: bb.video, u: u)
                        .transition(.opacity)
                } else if let game, let art {
                    browse(game: game, art: art, u: u, size: geo.size)
                        .transition(.opacity)
                } else {
                    emptyState(u: u)
                }

                if bb.showInfo, !bb.isAttract, let game, let art {
                    BBInfoOverlay(bb: bb, game: game, art: art, u: u)
                        .transition(.opacity)
                        .zIndex(20)
                }

                if let toast = bb.toast {
                    VStack {
                        Spacer()
                        Text(toast)
                            .font(Theme.label(22 * u, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 26 * u)
                            .padding(.vertical, 12 * u)
                            .background(Capsule().fill(Color.black.opacity(0.85)))
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.25), lineWidth: 1))
                            .padding(.bottom, 120 * u)
                    }
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                    .zIndex(30)
                }

                if bb.showSplash {
                    BBSplash()
                        .transition(.opacity)
                        .zIndex(100)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .animation(.easeInOut(duration: 0.4), value: bb.isAttract)
        }
        .background(Color.black)
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .onAppear {
            bb.soundsEnabled = uiSounds
            bb.start()
        }
        .onDisappear { bb.stop() }
        .onChange(of: uiSounds) { _, newValue in bb.soundsEnabled = newValue }
        .onChange(of: app.games) { _, _ in bb.gamesChanged() }
        .onChange(of: app.installs.count) { _, _ in bb.gamesChanged() }
    }

    // MARK: Browse layout

    @ViewBuilder
    private func browse(game: Game, art: BBArt, u: CGFloat, size: CGSize) -> some View {
        VStack(spacing: 0) {
            BBTopBar(categoryIndex: bb.categoryIndex, controllerName: bb.controllerName, u: u)

            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 30 * u) {
                    HStack(alignment: .center, spacing: 34 * u) {
                        BBTVFrame(game: game, art: art, video: bb.video, u: u)
                        BBBoxArt(game: game, art: art, u: u)
                    }
                    .id(game.id)
                    BBInfoBlock(game: game, availability: bb.availabilityLabel(for: game), u: u)
                        .frame(maxWidth: 1010 * u, alignment: .leading)
                        .id("info-\(game.id)")
                }
                .frame(width: 1010 * u, alignment: .leading)
                .padding(.leading, 70 * u)
                .animation(.easeOut(duration: 0.22), value: game.id)

                Spacer(minLength: 0)

                BBWheel(bb: bb, u: u)
                    .frame(width: 640 * u)
                    .frame(maxHeight: .infinity)
                    .padding(.trailing, 50 * u)
            }
            .frame(maxHeight: .infinity)

            BBHintBar(showInfo: bb.showInfo, position: bb.index + 1, total: bb.list.count, u: u)
        }
    }

    private func emptyState(u: CGFloat) -> some View {
        VStack(spacing: 0) {
            BBTopBar(categoryIndex: bb.categoryIndex, controllerName: bb.controllerName, u: u)
            Spacer()
            VStack(spacing: 14 * u) {
                Image(systemName: "opticaldisc")
                    .font(.system(size: 80 * u))
                    .foregroundStyle(bb.category.color)
                Text("No games in \(bb.category.title)")
                    .font(Theme.display(44 * u))
                    .foregroundStyle(.white)
                Text("Use LB / RB or ← → to switch category")
                    .font(Theme.label(22 * u))
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            BBHintBar(showInfo: false, position: 0, total: 0, u: u)
        }
    }
}
