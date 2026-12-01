import SwiftUI
import LaserCadeCore

/// A catalog entry that plays one of the game types a report suggests.
struct RevisionVariant: Identifiable {
    let suggestion: RevisionSwitch
    let game: Game

    var id: String { game.id }
}

/// "You have / This entry needs / Verdict" for one game's ROM and disc revisions.
struct RevisionReportView: View {
    let report: RevisionReport
    var variants: [RevisionVariant] = []
    var onUse: (Game) -> Void = { _ in }

    private var verdictColor: Color {
        switch report.verdict.level {
        case .ok: return .green
        case .mismatch: return .orange
        case .unknown: return .secondary
        }
    }

    private var verdictSymbol: String {
        switch report.verdict.level {
        case .ok: return "checkmark.circle.fill"
        case .mismatch: return "exclamationmark.triangle.fill"
        case .unknown: return "questionmark.circle.fill"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: verdictSymbol).foregroundStyle(verdictColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(report.verdict.title)
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                    Text(report.verdict.reason)
                        .font(.system(size: 12, design: .rounded))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)

            block("You have", lines: report.haveLines)
            block("This entry needs", lines: report.needLines)
            if !report.advice.isEmpty {
                block("What to do", lines: report.advice)
            }
            ForEach(variants) { variant in
                Button("Use \(variant.game.title) instead") { onUse(variant.game) }
                    .controlSize(.small)
                    .help(variant.suggestion.reason)
                    .accessibilityHint(variant.suggestion.reason)
            }
        }
    }

    private func block(_ heading: String, lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(heading)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(.system(size: 12, design: .rounded))
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
        }
    }
}
