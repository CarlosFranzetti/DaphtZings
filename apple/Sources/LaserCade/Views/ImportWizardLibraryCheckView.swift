import SwiftUI
import LaserCadeCore

/// "Check my library": readiness for every game that is installed or partly installed.
struct ImportWizardLibraryCheckView: View {
    @ObservedObject var wizard: ImportWizardModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            toolbar
            if wizard.isCheckingLibrary && wizard.libraryResults.isEmpty {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("Checking your games\u{2026}")
                        .font(Theme.label(13, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if wizard.libraryResults.isEmpty {
                emptyState(title: "Nothing installed yet",
                           message: "Once you add files for a game, it shows up here with a checklist.")
            } else if wizard.visibleLibraryResults.isEmpty {
                emptyState(title: "Everything looks good",
                           message: "Every game you've started installing has what it needs.")
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(wizard.visibleLibraryResults) { result in
                            LibraryResultRow(result: result) { wizard.fix(result) }
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 14)
                }
            }
        }
        .padding(.top, 14)
    }

    private var counts: (green: Int, yellow: Int, red: Int) {
        var g = 0, y = 0, r = 0
        for result in wizard.libraryResults {
            switch result.level {
            case .green: g += 1
            case .yellow: y += 1
            case .red: r += 1
            case .unknown: break
            }
        }
        return (g, y, r)
    }

    private var toolbar: some View {
        let c = counts
        return HStack(spacing: 14) {
            countChip(c.green, level: .green, word: "ready")
            countChip(c.yellow, level: .yellow, word: "to tidy")
            countChip(c.red, level: .red, word: "missing files")
            Spacer()
            Picker("Show", selection: $wizard.libraryFilter) {
                ForEach(LibraryCheckFilter.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 220)
            .accessibilityLabel("Filter")
            Button { wizard.startLibraryCheck() } label: {
                Label("Re-check", systemImage: "arrow.clockwise")
            }
            .keyboardShortcut("r", modifiers: .command)
            .disabled(wizard.isCheckingLibrary)
            if wizard.isCheckingLibrary { ProgressView().controlSize(.small) }
        }
        .padding(.horizontal, 18)
    }

    private func countChip(_ count: Int, level: ReadinessLevel, word: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: level.wizardSymbol).foregroundStyle(level.wizardColor)
            Text("\(count) \(word)").font(Theme.label(12, weight: .semibold))
        }
        .accessibilityElement(children: .combine)
    }

    private func emptyState(title: String, message: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "checkmark.seal")
                .font(.system(size: 36))
                .foregroundStyle(Theme.textTertiary)
            Text(title).font(Theme.display(18))
            Text(message)
                .font(Theme.label(12, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct LibraryResultRow: View {
    let result: GameReadiness
    let onFix: () -> Void

    var body: some View {
        let level = result.level
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: level.wizardSymbol)
                .font(.system(size: 20))
                .foregroundStyle(level.wizardColor)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(result.title).font(Theme.label(14, weight: .bold))
                Text(result.summary)
                    .font(Theme.label(12, weight: .semibold))
                    .foregroundStyle(level.wizardColor)
                ForEach(result.problems.prefix(3)) { problem in
                    Text("\u{2022} \(problem.title): \(problem.status.label.lowercased())")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                if result.problems.count > 3 {
                    Text("and \(result.problems.count - 3) more")
                        .font(Theme.label(11, weight: .medium))
                        .foregroundStyle(Theme.textTertiary)
                }
                if let report = result.revision, report.verdict.level == .mismatch {
                    Text("Revisions: \(report.verdict.reason)")
                        .font(Theme.label(11, weight: .medium))
                        .foregroundStyle(ReadinessLevel.yellow.wizardColor)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            if level != .green {
                Button("Fix\u{2026}", action: onFix)
                    .accessibilityLabel("Fix \(result.title)")
            } else {
                Button("Open", action: onFix)
                    .accessibilityLabel("Open wizard for \(result.title)")
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }
}
