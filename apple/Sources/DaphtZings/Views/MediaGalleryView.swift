import SwiftUI
import AppKit
import DaphtZingsCore

// MARK: - Media items

struct MediaItem: Identifiable, Hashable {
    let label: String
    let url: URL
    var id: String { url.path }

    /// Every image we have for a game, in a sensible order, de-duplicated by file.
    static func all(for assets: GameAssets) -> [MediaItem] {
        var items: [MediaItem] = []
        var seen = Set<String>()
        func add(_ label: String, _ url: URL?) {
            guard let url, seen.insert(url.path).inserted else { return }
            items.append(MediaItem(label: label, url: url))
        }
        add("Marquee", assets.marquee)
        add("Cabinet", assets.cabinet)
        add("Bezel", assets.bezel)
        add("Control Panel", assets.controlPanel)
        add("Flyer — Front", assets.boxart)
        add("Flyer — Back", assets.flyerBack)
        add("3D Box", assets.box3D)
        add("Circuit Board", assets.circuitBoard)
        add("Controls Info", assets.controlsInfo)
        add("Title Screen", assets.title)
        add("Screenshot", assets.snap)
        for (index, url) in assets.gallery.enumerated() {
            add("Gallery \(index + 1)", url)
        }
        add("Banner", assets.banner)
        add("Background", assets.background)
        add("Fan Art", assets.fanart)
        add("Clear Logo", assets.logo)
        return items
    }
}

// MARK: - Grid

struct MediaGalleryGrid: View {
    let items: [MediaItem]
    let accent: Color
    let onSelect: (Int) -> Void

    private let columns = [GridItem(.adaptive(minimum: 170, maximum: 260), spacing: 14, alignment: .top)]

    var body: some View {
        if items.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.system(size: 32))
                    .foregroundStyle(Theme.textTertiary)
                Text("No artwork yet")
                    .font(Theme.label(15, weight: .bold))
                    .foregroundStyle(.white)
                Text("Use Library ▸ Download Artwork to fetch marquees, cabinets, flyers and more.")
                    .font(Theme.label(12, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 40)
        } else {
            LazyVGrid(columns: columns, spacing: 16) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    MediaThumb(item: item, accent: accent) { onSelect(index) }
                }
            }
        }
    }
}

private struct MediaThumb: View {
    let item: MediaItem
    let accent: Color
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                AsyncFileImage(url: item.url, contentMode: .fit) {
                    ProgressView().controlSize(.small)
                }
                .frame(height: 118)
                .frame(maxWidth: .infinity)
                .background(Color.black.opacity(0.4))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(accent.opacity(hovering ? 0.9 : 0.25), lineWidth: hovering ? 2 : 1)
                )
                .shadow(color: accent.opacity(hovering ? 0.45 : 0), radius: 12)
                .scaleEffect(hovering ? 1.03 : 1)

                Text(item.label)
                    .font(Theme.label(11, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(Theme.quick, value: hovering)
        .accessibilityLabel("\(item.label), open full size")
    }
}

// MARK: - Lightbox

/// Full-panel zoomable viewer: ←/→ to browse, + / - / 0 to zoom, double-click toggles zoom, Esc closes.
struct ImageLightbox: View {
    let items: [MediaItem]
    @Binding var index: Int?

    @State private var zoom: CGFloat = 1
    @State private var baseZoom: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var dragStart: CGSize = .zero

    private let minZoom: CGFloat = 1
    private let maxZoom: CGFloat = 6

    var body: some View {
        ZStack {
            Color.black.opacity(0.94)
                .ignoresSafeArea()
                .onTapGesture { close() }

            if let i = index, items.indices.contains(i) {
                let item = items[i]

                AsyncFileImage(url: item.url, contentMode: .fit) {
                    ProgressView()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 64)
                .padding(.vertical, 70)
                .scaleEffect(zoom)
                .offset(offset)
                .gesture(
                    MagnifyGesture()
                        .onChanged { value in zoom = clamp(baseZoom * value.magnification) }
                        .onEnded { _ in
                            baseZoom = zoom
                            if zoom <= 1.01 { resetPan() }
                        }
                )
                .simultaneousGesture(
                    DragGesture()
                        .onChanged { value in
                            guard zoom > 1 else { return }
                            offset = CGSize(width: dragStart.width + value.translation.width,
                                            height: dragStart.height + value.translation.height)
                        }
                        .onEnded { _ in dragStart = offset }
                )
                .onTapGesture(count: 2) { toggleZoom() }
                .id(item.id)
                .transition(.opacity)
                .accessibilityLabel(item.label)
                .accessibilityAddTraits(.isImage)

                topBar(item: item, position: i)

                if items.count > 1 {
                    HStack {
                        navButton(systemImage: "chevron.left", label: "Previous image") { step(-1) }
                        Spacer()
                        navButton(systemImage: "chevron.right", label: "Next image") { step(1) }
                    }
                    .padding(.horizontal, 14)
                }
            }

            keyboardShortcuts
        }
        .onChange(of: index) { _, _ in resetZoom() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Image viewer")
    }

    // MARK: Chrome

    private func topBar(item: MediaItem, position: Int) -> some View {
        VStack {
            HStack(spacing: 10) {
                Text(item.label)
                    .font(Theme.display(18))
                    .foregroundStyle(.white)
                Text("\(position + 1) / \(items.count)")
                    .font(Theme.label(12, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
                    .monospacedDigit()
                Spacer()
                IconButton(systemImage: "minus.magnifyingglass", label: "Zoom out (-)") { setZoom(zoom / 1.4) }
                IconButton(systemImage: "plus.magnifyingglass", label: "Zoom in (+)") { setZoom(zoom * 1.4) }
                IconButton(systemImage: "arrow.up.left.and.down.right.magnifyingglass", label: "Fit (0)") { resetZoom() }
                IconButton(systemImage: "xmark", label: "Close viewer (Esc)") { close() }
            }
            .padding(.horizontal, 18)
            .padding(.top, 16)
            Spacer()
        }
    }

    private func navButton(systemImage: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 64)
                .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }

    /// Invisible buttons that carry the keyboard shortcuts.
    private var keyboardShortcuts: some View {
        ZStack {
            Button("Close") { close() }
                .keyboardShortcut(.cancelAction)
            Button("Previous") { step(-1) }
                .keyboardShortcut(.leftArrow, modifiers: [])
            Button("Next") { step(1) }
                .keyboardShortcut(.rightArrow, modifiers: [])
            Button("Zoom In") { setZoom(zoom * 1.4) }
                .keyboardShortcut("=", modifiers: [])
            Button("Zoom In Plus") { setZoom(zoom * 1.4) }
                .keyboardShortcut("+", modifiers: [])
            Button("Zoom Out") { setZoom(zoom / 1.4) }
                .keyboardShortcut("-", modifiers: [])
            Button("Fit") { resetZoom() }
                .keyboardShortcut("0", modifiers: [])
        }
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }

    // MARK: Actions

    private func close() {
        withAnimation(Theme.quick) { index = nil }
    }

    private func step(_ delta: Int) {
        guard let i = index, !items.isEmpty else { return }
        let next = (i + delta + items.count) % items.count
        withAnimation(Theme.quick) { index = next }
    }

    private func clamp(_ value: CGFloat) -> CGFloat { min(max(value, minZoom), maxZoom) }

    private func setZoom(_ value: CGFloat) {
        withAnimation(Theme.quick) {
            zoom = clamp(value)
            baseZoom = zoom
            if zoom <= 1.01 { resetPan() }
        }
    }

    private func toggleZoom() { setZoom(zoom > 1.01 ? 1 : 2.5) }

    private func resetPan() {
        offset = .zero
        dragStart = .zero
    }

    private func resetZoom() {
        withAnimation(Theme.quick) {
            zoom = 1
            baseZoom = 1
            resetPan()
        }
    }
}
