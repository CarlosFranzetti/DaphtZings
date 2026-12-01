import SwiftUI
import AppKit
import DaphtZingsCore

struct HypseusMissingView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    private let buildCommand = "cd apple && ./scripts/build-hypseus.sh"

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                Image(systemName: "opticaldisc")
                    .font(.system(size: 36))
                    .foregroundStyle(Color.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Hypseus isn’t installed yet").font(Theme.display(22))
                    Text("DaphtZings launches Hypseus Singe to run laserdisc games. It runs as a separate program, so it has to be built or located first.")
                        .font(Theme.label(13, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "Build a native Apple Silicon binary", systemImage: "hammer")
                Text("Run this in Terminal from the DaphtZings repository. The script builds Hypseus for arm64 and places it in your library’s bin folder.")
                    .font(.system(size: 13, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Text(buildCommand)
                        .font(.system(size: 12, design: .monospaced))
                        .textSelection(.enabled)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.black.opacity(0.4), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(buildCommand, forType: .string)
                    } label: {
                        Label("Copy", systemImage: "doc.on.doc")
                    }
                    .accessibilityLabel("Copy build command")
                }
                Text("Expected location: \(model.paths.bin.appendingPathComponent("hypseus").path)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Theme.textTertiary)
                    .textSelection(.enabled)
            }

            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "Other options", systemImage: "arrow.triangle.branch")
                Text("DaphtZings also looks in /opt/homebrew/bin and /usr/local/bin, or you can point it at a binary you already have.")
                    .font(.system(size: 13, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let url = URL(string: "https://github.com/DirtBagXon/hypseus_singe") {
                    Link(destination: url) { Label("Hypseus Singe on GitHub", systemImage: "arrow.up.right.square") }
                }
            }

            if let url = model.hypseusURL {
                Label("Found Hypseus at \(url.path)", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .font(Theme.label(13, weight: .semibold))
            }

            HStack {
                Button("Choose Existing Binary…") { model.chooseHypseusBinary() }
                Button("Check Again") { model.refreshHypseus() }
                Spacer()
                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(26)
        .frame(width: 560)
        .background(DaphtBackground())
        .preferredColorScheme(.dark)
    }
}

struct PlayFailureView: View {
    @Environment(\.dismiss) private var dismiss
    let failure: PlayFailure

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "exclamationmark.octagon.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(Color.red)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(failure.gameTitle) stopped unexpectedly").font(Theme.display(20))
                    Text("Hypseus exited with code \(failure.exitCode). The end of its log is below.")
                        .font(Theme.label(13, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                }
            }

            ScrollView {
                Text(failure.log.isEmpty ? "(Hypseus produced no output.)" : failure.log)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.85))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .frame(height: 260)
            .background(Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            HStack {
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(failure.log, forType: .string)
                } label: {
                    Label("Copy Log", systemImage: "doc.on.doc")
                }
                Spacer()
                Button("Close") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 620)
        .background(DaphtBackground())
        .preferredColorScheme(.dark)
    }
}
