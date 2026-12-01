import SwiftUI
import AppKit
import DaphtZingsCore

// MARK: - Category colors

extension GameCategory {
    /// EmuELEC-inspired neon accent per category.
    var themeNSColor: NSColor {
        switch self {
        case .arcadeOriginal: return NSColor(srgbRed: 1.00, green: 0.62, blue: 0.08, alpha: 1)   // amber
        case .singePort:      return NSColor(srgbRed: 0.10, green: 0.84, blue: 0.96, alpha: 1)   // cyan
        case .lightgun:       return NSColor(srgbRed: 1.00, green: 0.25, blue: 0.30, alpha: 1)   // red
        case .remaster:       return NSColor(srgbRed: 0.97, green: 0.82, blue: 0.28, alpha: 1)   // gold
        case .fanMade:        return NSColor(srgbRed: 1.00, green: 0.22, blue: 0.84, alpha: 1)   // magenta
        case .homebrew:       return NSColor(srgbRed: 0.27, green: 0.95, blue: 0.46, alpha: 1)   // green
        case .historyOnly:    return NSColor(srgbRed: 0.62, green: 0.65, blue: 0.72, alpha: 1)   // gray
        }
    }

    var themeColor: Color { Color(nsColor: themeNSColor) }

    var themeSymbol: String {
        switch self {
        case .arcadeOriginal: return "gamecontroller.fill"
        case .singePort:      return "opticaldisc.fill"
        case .lightgun:       return "scope"
        case .remaster:       return "sparkles"
        case .fanMade:        return "heart.fill"
        case .homebrew:       return "hammer.fill"
        case .historyOnly:    return "book.closed.fill"
        }
    }
}

// MARK: - Theme constants

enum Theme {
    static let spring = Animation.spring(response: 0.35, dampingFraction: 0.8)
    static let flip = Animation.spring(response: 0.42, dampingFraction: 0.78)
    static let slide = Animation.spring(response: 0.38, dampingFraction: 0.86)
    static let quick = Animation.easeOut(duration: 0.18)

    static let backgroundTop = Color(red: 0.020, green: 0.022, blue: 0.045)
    static let backgroundBottom = Color(red: 0.060, green: 0.035, blue: 0.110)
    static let textSecondary = Color.white.opacity(0.62)
    static let textTertiary = Color.white.opacity(0.40)
    static let hairline = Color.white.opacity(0.10)

    static let cornerRadius: CGFloat = 16
    static let spacing: CGFloat = 16

    /// Large rounded display font used for titles and the wordmark.
    static func display(_ size: CGFloat) -> Font {
        .system(size: size, weight: .heavy, design: .rounded)
    }

    static func label(_ size: CGFloat = 12, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
}

// MARK: - Background

struct DaphtBackground: View {
    var tint: Color? = nil

    var body: some View {
        ZStack {
            LinearGradient(colors: [Theme.backgroundTop, Theme.backgroundBottom],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            if let tint {
                RadialGradient(colors: [tint.opacity(0.28), .clear],
                               center: .init(x: 0.5, y: 0.35), startRadius: 20, endRadius: 700)
                    .blendMode(.plusLighter)
                    .transition(.opacity)
            }
        }
        .animation(Theme.spring, value: tint)
        .ignoresSafeArea()
    }
}

// MARK: - Glow

struct NeonGlow: ViewModifier {
    var color: Color
    var radius: CGFloat

    func body(content: Content) -> some View {
        content
            .shadow(color: color.opacity(0.85), radius: radius * 0.35)
            .shadow(color: color.opacity(0.55), radius: radius)
    }
}

extension View {
    func neonGlow(_ color: Color, radius: CGFloat = 12) -> some View {
        modifier(NeonGlow(color: color, radius: radius))
    }

    /// Frosted-glass card with a hairline border.
    func glassCard(cornerRadius: CGFloat = Theme.cornerRadius, tint: Color? = nil) -> some View {
        modifier(GlassCard(cornerRadius: cornerRadius, tint: tint))
    }
}

struct GlassCard: ViewModifier {
    var cornerRadius: CGFloat
    var tint: Color?

    func body(content: Content) -> some View {
        content
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder((tint ?? Color.white).opacity(tint == nil ? 0.12 : 0.35), lineWidth: 1)
            )
    }
}
