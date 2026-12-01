import SwiftUI
import AppKit
import DaphtZingsCore

struct ImportReportView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let report: ImportReport

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if !report.imported.isEmpty { importedSection }
                    if !report.unmatched.isEmpty { unmatchedSection }
                    if !report.messages.isEmpty { messagesSection }
                    if report.imported.isEmpty && report.unmatched.isEmpty && report.messages.isEmpty {
                        Text("Nothing to import. Try dropping .zip ROMs, .daphne folders, .m2v/.ogg media, frame files or .singe scripts.")
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(22)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            HStack {
                Text("Files go to \(model.paths.root.path)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Button("Show Library") { NSWorkspace.shared.open(model.paths.root) }
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(14)
        }
        .frame(width: 560, height: 520)
        .background(DaphtBackground())
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image(systemName: report.imported.isEmpty ? "tray" : "checkmark.seal.fill")
                .font(.system(size: 30))
                .foregroundStyle(report.imported.isEmpty ? Color.secondary : Color.green)
            VStack(alignment: .leading, spacing: 2) {
                Text("Import Report").font(Theme.display(22))
                Text(summary).font(Theme.label(13, weight: .medium)).foregroundStyle(Theme.textSecondary)
            }
            Spacer()
        }
        .padding(22)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var summary: String {
        let n = report.imported.count
        let u = report.unmatched.count
        var parts = ["\(n) \(n == 1 ? "file" : "files") imported"]
        if u > 0 { parts.append("\(u) not recognised") }
        return parts.joined(separator: " · ")
    }

    private var importedSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Imported", systemImage: "checkmark.circle")
            ForEach(Array(report.imported.enumerated()), id: \.offset) { _, item in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "doc.fill").foregroundStyle(.green)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.file).font(.system(size: 12, design: .monospaced)).lineLimit(2)
                        if let id = item.gameID, let game = model.game(id: id) {
                            Text("→ \(game.title)")
                                .font(Theme.label(12, weight: .semibold))
                                .foregroundStyle(game.category.themeColor)
                        } else {
                            Text("Added to library, not matched to a catalog game")
                                .font(Theme.label(11, weight: .medium))
                                .foregroundStyle(Theme.textTertiary)
                        }
                    }
                }
            }
        }
    }

    private var unmatchedSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Not recognised", systemImage: "questionmark.circle")
            ForEach(report.unmatched, id: \.self) { name in
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text(name).font(.system(size: 12, design: .monospaced)).lineLimit(2)
                }
            }
        }
    }

    private var messagesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Still needed", systemImage: "info.circle")
            ForEach(report.messages, id: \.self) { message in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "info.circle.fill").foregroundStyle(Color.cyan)
                    Text(message).font(.system(size: 13, design: .rounded)).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}
