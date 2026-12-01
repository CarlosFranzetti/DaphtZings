import SwiftUI
import AppKit
import DaphtZingsCore

// MARK: - Async file image

private final class ImageBox: @unchecked Sendable {
    let image: NSImage?
    init(_ image: NSImage?) { self.image = image }
}

@MainActor
enum FileImageCache {
    static let shared: NSCache<NSURL, NSImage> = {
        let c = NSCache<NSURL, NSImage>()
        c.countLimit = 300
        return c
    }()
}

/// Loads an image from a file URL off the main actor, shows `placeholder` until ready or on failure.
struct AsyncFileImage<Placeholder: View>: View {
    let url: URL?
    let contentMode: ContentMode
    let placeholder: Placeholder

    @State private var image: NSImage?

    init(url: URL?, contentMode: ContentMode = .fill, @ViewBuilder placeholder: () -> Placeholder) {
        self.url = url
        self.contentMode = contentMode
        self.placeholder = placeholder()
    }

    var body: some View {
        Color.clear
            .overlay {
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: contentMode)
                        .transition(.opacity)
                } else {
                    placeholder
                }
            }
            .clipped()
            .task(id: url) { await load() }
    }

    @MainActor
    private func load() async {
        guard let url else { image = nil; return }
        if let cached = FileImageCache.shared.object(forKey: url as NSURL) {
            image = cached
            return
        }
        image = nil
        let box = await Task.detached(priority: .utility) { ImageBox(NSImage(contentsOf: url)) }.value
        guard !Task.isCancelled, let loaded = box.image else { return }
        FileImageCache.shared.setObject(loaded, forKey: url as NSURL)
        withAnimation(.easeOut(duration: 0.25)) { image = loaded }
    }
}

/// Game artwork: the given file if present, otherwise an original generated marquee.
struct GameArt: View {
    let game: Game
    let url: URL?
    var contentMode: ContentMode = .fill

    var body: some View {
        AsyncFileImage(url: url, contentMode: contentMode) {
            Image(nsImage: PlaceholderArt.render(title: game.title, category: game.category,
                                                 size: CGSize(width: 800, height: 500)))
                .resizable()
                .aspectRatio(contentMode: .fill)
        }
    }
}

// MARK: - Chips and badges

struct CategoryChip: View {
    let category: GameCategory
    var compact = false

    var body: some View {
        let color = category.themeColor
        Text(category.displayName.uppercased())
            .font(.system(size: compact ? 9 : 11, weight: .bold, design: .rounded))
            .tracking(0.8)
            .foregroundStyle(color)
            .padding(.horizontal, compact ? 7 : 10)
            .padding(.vertical, compact ? 2 : 4)
            .background(color.opacity(0.16), in: Capsule())
            .overlay(Capsule().strokeBorder(color.opacity(0.55), lineWidth: 1))
            .fixedSize()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Category: \(category.displayName)")
    }
}

extension Availability {
    var badgeColor: Color {
        switch self {
        case .playable: return Color(red: 0.30, green: 0.90, blue: 0.50)
        case .missingMedia, .missingRom, .missingScript, .missingFramefile: return Color(red: 1.0, green: 0.65, blue: 0.20)
        case .historyOnly: return Color(red: 0.62, green: 0.65, blue: 0.72)
        case .notInstalled: return Color(red: 0.55, green: 0.62, blue: 0.85)
        }
    }

    var badgeSymbol: String {
        switch self {
        case .playable: return "checkmark.circle.fill"
        case .missingMedia, .missingRom, .missingScript, .missingFramefile: return "exclamationmark.triangle.fill"
        case .historyOnly: return "book.closed.fill"
        case .notInstalled: return "arrow.down.circle"
        }
    }

    var isMissingFiles: Bool {
        switch self {
        case .missingMedia, .missingRom, .missingScript, .missingFramefile: return true
        default: return false
        }
    }
}

struct AvailabilityBadge: View {
    let availability: Availability
    var compact = false

    var body: some View {
        let color = availability.badgeColor
        HStack(spacing: 5) {
            Image(systemName: availability.badgeSymbol)
            Text(availability.label)
        }
        .font(.system(size: compact ? 10 : 12, weight: .semibold, design: .rounded))
        .foregroundStyle(color)
        .padding(.horizontal, compact ? 7 : 10)
        .padding(.vertical, compact ? 2 : 4)
        .background(color.opacity(0.14), in: Capsule())
        .lineLimit(1)
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Status: \(availability.label)")
    }
}

// MARK: - Buttons

struct GlowButton: View {
    let title: String
    var systemImage: String? = nil
    var color: Color = .cyan
    var prominent = true
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let systemImage { Image(systemName: systemImage) }
                Text(title)
            }
            .font(.system(size: 15, weight: .bold, design: .rounded))
            .foregroundStyle(prominent ? Color.black.opacity(0.85) : color)
            .padding(.horizontal, 22)
            .padding(.vertical, 10)
            .background(Capsule().fill(prominent ? color : color.opacity(0.14)))
            .overlay(Capsule().strokeBorder(color.opacity(prominent ? 0 : 0.7), lineWidth: 1.5))
            .neonGlow(color.opacity(isEnabled ? 1 : 0), radius: hovering ? 18 : 8)
            .scaleEffect(hovering && isEnabled ? 1.04 : 1)
            .opacity(isEnabled ? 1 : 0.35)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(Theme.quick, value: hovering)
        .accessibilityLabel(title)
    }
}

/// Small circular icon button used in the top bar and overlays.
struct IconButton: View {
    let systemImage: String
    let label: String
    var color: Color = .white
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(color.opacity(hovering ? 1 : 0.75))
                .frame(width: 30, height: 30)
                .background(Circle().fill(Color.white.opacity(hovering ? 0.16 : 0.08)))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

// MARK: - Section header

struct SectionHeader: View {
    let title: String
    var systemImage: String? = nil

    var body: some View {
        HStack(spacing: 8) {
            if let systemImage {
                Image(systemName: systemImage).foregroundStyle(Theme.textSecondary)
            }
            Text(title.uppercased())
                .font(.system(size: 11, weight: .heavy, design: .rounded))
                .tracking(1.2)
                .foregroundStyle(Theme.textSecondary)
        }
        .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Ratings

enum RatingStyle {
    static let gold = Color(red: 1.0, green: 0.80, blue: 0.25)
}

/// Read-only star bar with fractional fill (0...5).
struct StarsView: View {
    let rating: Double
    var size: CGFloat = 12
    var color: Color = RatingStyle.gold

    var body: some View {
        let fraction = CGFloat(max(0, min(5, rating)) / 5)
        HStack(spacing: 1) {
            ForEach(0..<5, id: \.self) { _ in Image(systemName: "star.fill") }
        }
        .font(.system(size: size))
        .foregroundStyle(Color.white.opacity(0.16))
        .overlay {
            HStack(spacing: 1) {
                ForEach(0..<5, id: \.self) { _ in Image(systemName: "star.fill") }
            }
            .font(.system(size: size))
            .foregroundStyle(color)
            .mask(alignment: .leading) {
                GeometryReader { geo in
                    Rectangle().frame(width: geo.size.width * fraction)
                }
            }
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Rating \(String(format: "%.1f", rating)) out of 5")
    }
}

/// Clickable 1–5 stars. Clicking the current rating clears it.
struct InteractiveStars: View {
    let rating: Int?
    var size: CGFloat = 20
    let onChange: (Int?) -> Void

    @State private var hover: Int?

    var body: some View {
        let shown = hover ?? rating ?? 0
        HStack(spacing: 3) {
            ForEach(1...5, id: \.self) { value in
                Button {
                    onChange(rating == value ? nil : value)
                } label: {
                    Image(systemName: value <= shown ? "star.fill" : "star")
                        .font(.system(size: size))
                        .foregroundStyle(value <= shown ? RatingStyle.gold : Color.white.opacity(0.35))
                        .scaleEffect(hover == value ? 1.15 : 1)
                }
                .buttonStyle(.plain)
                .onHover { inside in
                    if inside { hover = value } else if hover == value { hover = nil }
                }
                .accessibilityLabel("Rate \(value) \(value == 1 ? "star" : "stars")")
                .accessibilityAddTraits(rating == value ? .isSelected : [])
            }
        }
        .animation(Theme.quick, value: shown)
    }
}

// MARK: - Tag chip + flow layout

struct TagChip: View {
    let text: String
    var color: Color = .white

    var body: some View {
        Text(text)
            .font(Theme.label(12, weight: .semibold))
            .foregroundStyle(color.opacity(0.92))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(color.opacity(0.12), in: Capsule())
            .overlay(Capsule().strokeBorder(color.opacity(0.28), lineWidth: 1))
            .fixedSize()
    }
}

/// Wraps children onto multiple rows.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, width: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > maxWidth {
                y += rowHeight + spacing
                x = 0
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            width = max(width, x - spacing)
        }
        return CGSize(width: width, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                y += rowHeight + spacing
                x = bounds.minX
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

// MARK: - Formatting

enum LibraryFormat {
    static func duration(_ seconds: Double) -> String {
        guard seconds >= 60 else { return seconds > 0 ? "<1m" : "—" }
        let minutes = Int(seconds / 60)
        let hours = minutes / 60
        return hours > 0 ? "\(hours)h \(String(format: "%02d", minutes % 60))m" : "\(minutes)m"
    }

    static func date(_ date: Date?) -> String {
        guard let date else { return "—" }
        return date.formatted(date: .abbreviated, time: .omitted)
    }

    static func relative(_ date: Date?) -> String {
        guard let date else { return "Never" }
        return date.formatted(.relative(presentation: .named))
    }
}
