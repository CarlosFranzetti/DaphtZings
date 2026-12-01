import SwiftUI
import AppKit
import LaserCadeCore

// MARK: - Shared look

extension ReadinessLevel {
    var wizardColor: Color {
        switch self {
        case .green: return Color(red: 0.30, green: 0.90, blue: 0.50)
        case .yellow: return Color(red: 1.0, green: 0.75, blue: 0.25)
        case .red: return Color(red: 1.0, green: 0.38, blue: 0.40)
        case .unknown: return Color(red: 0.62, green: 0.65, blue: 0.72)
        }
    }

    var wizardSymbol: String {
        switch self {
        case .green: return "checkmark.circle.fill"
        case .yellow: return "exclamationmark.triangle.fill"
        case .red: return "xmark.octagon.fill"
        case .unknown: return "questionmark.circle"
        }
    }

    var wizardWord: String {
        switch self {
        case .green: return "Good"
        case .yellow: return "Needs tidying"
        case .red: return "Missing"
        case .unknown: return "Unknown"
        }
    }
}

private func formattedBytes(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}

/// A small panel used to group content in the wizard.
private struct WizardPanel<Content: View>: View {
    let title: String
    var systemImage: String? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: title, systemImage: systemImage)
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }
}

// MARK: - Step 1: choose

struct ImportWizardChooseStep: View {
    @ObservedObject var wizard: ImportWizardModel

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            gameList
                .frame(maxWidth: .infinity)
            filesPanel
                .frame(width: 360)
        }
        .padding(18)
    }

    private var gameList: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "1. Pick the game", systemImage: "gamecontroller")
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.textTertiary)
                TextField("Search games", text: $wizard.searchText)
                    .textFieldStyle(.plain)
                    .accessibilityLabel("Search games")
                if !wizard.searchText.isEmpty {
                    Button { wizard.searchText = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.textTertiary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            List(selection: $wizard.gameID) {
                ForEach(wizard.selectableGames) { game in
                    GameChoiceRow(game: game, availability: wizard.app.availability(for: game))
                        .tag(Optional(game.id))
                        .listRowBackground(Color.clear)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Color.black.opacity(0.18), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                if wizard.selectableGames.isEmpty {
                    Text("No games match \u{201C}\(wizard.searchText)\u{201D}")
                        .font(Theme.label(13, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .accessibilityLabel("Games")
        }
    }

    private var filesPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "2. Show me your files (optional)", systemImage: "tray.and.arrow.down")
            dropZone
            if !wizard.sources.isEmpty {
                sourceList
            }
            identificationSummary
            Spacer(minLength: 0)
        }
    }

    private var dropZone: some View {
        VStack(spacing: 8) {
            Image(systemName: "square.and.arrow.down.on.square")
                .font(.system(size: 26))
                .foregroundStyle(Color.cyan)
            Text("Drop zips, frame files, videos, scripts or folders here")
                .font(Theme.label(12, weight: .semibold))
                .multilineTextAlignment(.center)
            Text("Files you own, already on this Mac. The wizard works out which game they belong to.")
                .font(Theme.label(11, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
            Button("Choose Files\u{2026}") { wizard.chooseFiles() }
                .keyboardShortcut("o", modifiers: .command)
                .controlSize(.regular)
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [7, 6]))
                .foregroundStyle(Color.cyan.opacity(0.5))
        )
    }

    private var sourceList: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(wizard.sources, id: \.self) { url in
                HStack(spacing: 6) {
                    Image(systemName: url.hasDirectoryPath ? "folder.fill" : "doc.fill")
                        .foregroundStyle(Theme.textSecondary)
                    Text(url.lastPathComponent)
                        .font(.system(size: 12, design: .monospaced))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(url.path)
                    Spacer(minLength: 0)
                    Button { wizard.removeSource(url) } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.textTertiary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove \(url.lastPathComponent)")
                }
            }
            HStack {
                Spacer()
                Button("Clear all") { wizard.clearSources() }
                    .buttonStyle(.link)
                    .font(Theme.label(11))
            }
        }
        .padding(10)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    @ViewBuilder
    private var identificationSummary: some View {
        if wizard.isIdentifying {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Looking at your files\u{2026}").font(Theme.label(12, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
            }
        } else if let result = wizard.identification {
            VStack(alignment: .leading, spacing: 8) {
                if let id = wizard.gameID, !wizard.items(for: id).isEmpty {
                    let count = wizard.items(for: id).count
                    Label("\(count) of your files look like part of this game.", systemImage: "checkmark.circle.fill")
                        .font(Theme.label(12, weight: .medium))
                        .foregroundStyle(ReadinessLevel.green.wizardColor)
                } else if wizard.gameID != nil {
                    Label("None of these files look like they belong to the picked game.", systemImage: "questionmark.circle")
                        .font(Theme.label(12, weight: .medium))
                        .foregroundStyle(ReadinessLevel.yellow.wizardColor)
                }
                if let suggestion = wizard.suggestedGameID, let game = wizard.app.game(id: suggestion) {
                    HStack(spacing: 8) {
                        Text("These look like \(game.title).")
                            .font(Theme.label(12, weight: .medium))
                        Spacer(minLength: 0)
                        Button("Use this game") { wizard.useGame(suggestion) }
                    }
                }
                if result.groups.count > 1 {
                    Text("Your files cover \(result.groups.count) games. Run the wizard once per game.")
                        .font(Theme.label(11, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                }
                if !result.unidentified.isEmpty {
                    Text("\(result.unidentified.count) file\(result.unidentified.count == 1 ? "" : "s") couldn't be matched to a game and will be ignored.")
                        .font(Theme.label(11, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                }
                if result.truncated {
                    Text("That folder is very large, so only part of it was looked at. Pick a smaller folder if something is missing.")
                        .font(Theme.label(11, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }
}

private struct GameChoiceRow: View {
    let game: Game
    let availability: Availability

    var body: some View {
        HStack(spacing: 10) {
            Circle().fill(game.category.themeColor).frame(width: 8, height: 8)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(game.title).font(Theme.label(13, weight: .bold)).lineLimit(1)
                Text(subtitle)
                    .font(Theme.label(11, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            AvailabilityBadge(availability: availability, compact: true)
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
    }

    private var subtitle: String {
        var parts: [String] = []
        if let maker = game.maker, !maker.isEmpty { parts.append(maker) }
        if let year = game.year { parts.append(String(year)) }
        return parts.joined(separator: " \u{00B7} ")
    }
}

// MARK: - Requirement rows (used by steps 2 and 4)

struct RequirementRow: View {
    let requirement: ReadinessRequirement
    var ffmpegAvailable = false
    var showFix = true

    @State private var copied = false

    var body: some View {
        let level = requirement.level
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: level.wizardSymbol)
                .font(.system(size: 16))
                .foregroundStyle(level.wizardColor)
                .frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(requirement.title)
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .lineLimit(2)
                        .textSelection(.enabled)
                    if requirement.status != .ok {
                        Text(requirement.status.label.uppercased())
                            .font(.system(size: 9, weight: .heavy, design: .rounded))
                            .tracking(0.6)
                            .foregroundStyle(level.wizardColor)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(level.wizardColor.opacity(0.15), in: Capsule())
                    }
                }
                Text(requirement.message)
                    .font(Theme.label(12, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if showFix, requirement.status != .ok {
                    fixCaption
                }
                if let example = requirement.ffmpegExample, requirement.status != .ok {
                    ffmpegBox(example)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(requirement.title). \(requirement.status.label). \(requirement.message)")
    }

    @ViewBuilder
    private var fixCaption: some View {
        if let label = requirement.fixLabel {
            HStack(spacing: 5) {
                Image(systemName: requirement.fix?.isAutomatic == true ? "wand.and.stars" : "hand.point.right")
                Text(label)
            }
            .font(Theme.label(11, weight: .semibold))
            .foregroundStyle(requirement.level == .yellow ? ReadinessLevel.yellow.wizardColor : Color.cyan)
        }
    }

    private func ffmpegBox(_ example: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(ffmpegAvailable ? "ffmpeg found. The Place step can convert this for you. Or run it yourself:"
                                 : "ffmpeg isn't installed here. If you install it, you can convert with:")
                .font(Theme.label(11, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
            HStack(alignment: .top, spacing: 8) {
                Text(example)
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button(copied ? "Copied" : "Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(example, forType: .string)
                    copied = true
                }
                .controlSize(.small)
            }
            .padding(8)
            .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }
}

/// All requirements of one kind, problems first. Long runs of green rows collapse.
struct RequirementSection: View {
    let kind: RequirementKind
    let items: [ReadinessRequirement]
    var ffmpegAvailable = false

    var body: some View {
        let problems = items.filter { !$0.status.isOK }
        let good = items.filter { $0.status.isOK }
        WizardPanel(title: kind.displayName) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(problems) { RequirementRow(requirement: $0, ffmpegAvailable: ffmpegAvailable) }
                if good.count > 3 {
                    DisclosureGroup("\(good.count) files OK") {
                        ForEach(good) { RequirementRow(requirement: $0) }
                    }
                    .font(Theme.label(12, weight: .semibold))
                } else {
                    ForEach(good) { RequirementRow(requirement: $0) }
                }
            }
        }
    }
}

/// The requirement list shared by the checklist and verify steps.
private struct ReadinessReport: View {
    let readiness: GameReadiness
    var ffmpegAvailable = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !readiness.isApplicable {
                Text(readiness.notes.first ?? "Nothing to install for this game.")
                    .font(Theme.label(13, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
            }
            ForEach(kinds, id: \.self) { kind in
                RequirementSection(kind: kind, items: readiness.checks(of: kind), ffmpegAvailable: ffmpegAvailable)
            }
            if let report = readiness.revision {
                WizardPanel(title: "Revision details", systemImage: "checkmark.seal") {
                    RevisionReportView(report: report)
                }
            }
            if !readiness.notes.isEmpty && readiness.isApplicable {
                WizardPanel(title: "Notes", systemImage: "info.circle") {
                    ForEach(readiness.notes, id: \.self) { note in
                        Text(note)
                            .font(Theme.label(12, weight: .medium))
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private var kinds: [RequirementKind] {
        RequirementKind.allCases.filter { !readiness.checks(of: $0).isEmpty }
    }
}

private struct ReadinessHeadline: View {
    let readiness: GameReadiness
    let title: String

    var body: some View {
        let level = readiness.level
        HStack(spacing: 12) {
            Image(systemName: level.wizardSymbol)
                .font(.system(size: 30))
                .foregroundStyle(level.wizardColor)
                .neonGlow(level.wizardColor.opacity(0.5), radius: 8)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Theme.display(20))
                Text(readiness.summary)
                    .font(Theme.label(13, weight: .medium))
                    .foregroundStyle(level.wizardColor)
            }
            Spacer()
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Step 2: checklist

struct ImportWizardChecklistStep: View {
    @ObservedObject var wizard: ImportWizardModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let readiness = wizard.readiness {
                ReadinessHeadline(readiness: readiness, title: readiness.title)
                    .padding(.horizontal, 18)
                    .padding(.top, 14)
                ScrollView {
                    ReadinessReport(readiness: readiness, ffmpegAvailable: wizard.ffmpegAvailable)
                        .padding(.horizontal, 18)
                        .padding(.bottom, 14)
                }
                HStack(spacing: 10) {
                    Button { wizard.chooseFiles() } label: {
                        Label("Add Files\u{2026}", systemImage: "plus")
                    }
                    Button { wizard.runChecklist() } label: {
                        Label("Check again", systemImage: "arrow.clockwise")
                    }
                    .keyboardShortcut("r", modifiers: .command)
                    if wizard.isChecking { ProgressView().controlSize(.small) }
                    Spacer()
                    Text(wizard.target.label)
                        .font(Theme.label(11, weight: .medium))
                        .foregroundStyle(Theme.textTertiary)
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 10)
            } else {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("Checking what this game needs\u{2026}")
                        .font(Theme.label(13, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

// MARK: - Step 3: place

struct ImportWizardPlaceStep: View {
    @ObservedObject var wizard: ImportWizardModel

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            optionsColumn
                .frame(width: 300)
            planColumn
                .frame(maxWidth: .infinity)
        }
        .padding(18)
    }

    private var targetBinding: Binding<PlacementTarget> {
        Binding(get: { wizard.target }, set: { wizard.changeTarget($0) })
    }

    private var modeBinding: Binding<ImportService.Mode> {
        Binding(get: { wizard.transferMode }, set: { wizard.transferMode = $0 })
    }

    private var optionsColumn: some View {
        VStack(alignment: .leading, spacing: 12) {
            WizardPanel(title: "How", systemImage: "arrow.right.doc.on.clipboard") {
                Picker("How to place files", selection: modeBinding) {
                    Text("Copy into library").tag(ImportService.Mode.copy)
                    Text("Move into library").tag(ImportService.Mode.move)
                    Text("Leave in place (link)").tag(ImportService.Mode.symlink)
                }
                .pickerStyle(.radioGroup)
                .labelsHidden()
                .disabled(wizard.isExecuting)
                Text(modeExplanation)
                    .font(Theme.label(11, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            WizardPanel(title: "Where", systemImage: "externaldrive") {
                Picker("Destination", selection: targetBinding) {
                    Text("LaserCade library").tag(PlacementTarget.library)
                    ForEach(wizard.externalTargets, id: \.self) { url in
                        Text(url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent)
                            .tag(PlacementTarget.externalRoot(url))
                    }
                    if case .externalRoot(let url) = wizard.target, !wizard.externalTargets.contains(url) {
                        Text(url.lastPathComponent).tag(PlacementTarget.externalRoot(url))
                    }
                }
                .labelsHidden()
                .disabled(wizard.isExecuting)
                .accessibilityLabel("Destination")
                Button {
                    wizard.app.addExternalRoot()
                    if let added = wizard.app.paths.externalRoots.last, wizard.target == .library {
                        wizard.changeTarget(.externalRoot(added))
                    }
                } label: {
                    Label("Add EmuELEC / Batocera folder\u{2026}", systemImage: "plus")
                }
                .controlSize(.small)
                .disabled(wizard.isExecuting)
                if wizard.target.isExternal {
                    Text("Files go to daphne/ and singe/ inside that folder, with the layout those systems expect.")
                        .font(Theme.label(11, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Toggle("Replace files that are already there", isOn: $wizard.overwrite)
                .font(Theme.label(12, weight: .medium))
                .disabled(wizard.isExecuting)
            Spacer(minLength: 0)
        }
    }

    private var modeExplanation: String {
        switch wizard.transferMode {
        case .copy: return "Your originals stay where they are. Uses extra disk space."
        case .move: return "Your originals are taken out of their folders and put in the library."
        case .symlink: return "The library points at your files. Don't move or delete them afterwards."
        }
    }

    // MARK: Plan

    @ViewBuilder
    private var planColumn: some View {
        if let plan = wizard.plan {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    SectionHeader(title: "What will happen", systemImage: "list.bullet.rectangle")
                    Spacer()
                    if plan.totalBytes > 0 {
                        Text(formattedBytes(plan.totalBytes))
                            .font(Theme.label(12, weight: .semibold))
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        if plan.steps.isEmpty {
                            nothingToPlace
                        }
                        ForEach(plan.steps) { step in
                            PlanStepRow(step: step, result: result(for: step), ffmpegAvailable: wizard.ffmpegAvailable)
                        }
                        if plan.needsFFmpeg && !wizard.ffmpegAvailable {
                            note("ffmpeg isn't installed, so the conversion steps will be skipped. The copy-and-paste command is in the checklist.",
                                 color: ReadinessLevel.yellow.wizardColor)
                        }
                        ForEach(plan.warnings, id: \.self) { warning in
                            note(warning, color: ReadinessLevel.yellow.wizardColor)
                        }
                        if !plan.unresolved.isEmpty {
                            WizardPanel(title: "Still needed from you", systemImage: "hand.point.right") {
                                ForEach(plan.unresolved) { RequirementRow(requirement: $0, showFix: false) }
                            }
                        }
                        reportView
                    }
                }
                if wizard.isExecuting { progressView }
            }
        } else {
            VStack { ProgressView() }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var nothingToPlace: some View {
        Text("Nothing needs to be copied. Press Verify to check the library.")
            .font(Theme.label(12, weight: .medium))
            .foregroundStyle(Theme.textSecondary)
    }

    private func note(_ text: String, color: Color) -> some View {
        Label(text, systemImage: "exclamationmark.triangle")
            .font(Theme.label(12, weight: .medium))
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func result(for step: PlanStep) -> StepResult? {
        wizard.executionReport?.results.first { $0.step.id == step.id }
    }

    @ViewBuilder
    private var reportView: some View {
        if let report = wizard.executionReport, report.wasCancelled {
            note("Cancelled. What was already placed stays in place. Run it again to finish.",
                 color: ReadinessLevel.yellow.wizardColor)
        }
    }

    private var progressView: some View {
        VStack(alignment: .leading, spacing: 4) {
            ProgressView(value: wizard.progress?.fraction ?? 0)
            Text(progressText)
                .font(Theme.label(11, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Placing files. \(progressText)")
    }

    private var progressText: String {
        guard let p = wizard.progress else { return "Starting\u{2026}" }
        return "Step \(min(p.stepIndex + 1, p.stepCount)) of \(p.stepCount): \(p.label)"
    }
}

private struct PlanStepRow: View {
    let step: PlanStep
    let result: StepResult?
    let ffmpegAvailable: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(iconColor)
                .frame(width: 18)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(step.title).font(Theme.label(13, weight: .bold))
                Text(step.detail)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
                if let status = statusText {
                    Text(status)
                        .font(Theme.label(11, weight: .semibold))
                        .foregroundStyle(statusColor)
                }
            }
            Spacer(minLength: 0)
            if step.sizeBytes > 0 {
                Text(formattedBytes(step.sizeBytes))
                    .font(Theme.label(11, weight: .medium))
                    .foregroundStyle(Theme.textTertiary)
            }
        }
        .padding(10)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var icon: String {
        if let result {
            return result.isSuccess ? "checkmark.circle.fill" : "exclamationmark.circle.fill"
        }
        if step.willSkip { return "equal.circle" }
        switch step.operation {
        case .transfer: return "doc.on.doc"
        case .extract: return "archivebox"
        case .writeFramefile: return "square.and.pencil"
        case .convert: return "film"
        }
    }

    private var iconColor: Color {
        if let result { return result.isSuccess ? ReadinessLevel.green.wizardColor : ReadinessLevel.red.wizardColor }
        return step.willSkip ? Theme.textTertiary : Color.cyan
    }

    private var statusText: String? {
        if let result {
            switch result.outcome {
            case .done: return "Done"
            case .alreadyThere: return "Already there"
            case .skippedExists: return "Skipped, a file is already there"
            case .skippedNoFFmpeg: return "Skipped, ffmpeg isn't installed"
            case .failed(let message): return "Failed: \(message)"
            case .cancelled: return "Cancelled"
            }
        }
        if step.willSkip { return "Already there, will be left alone" }
        if step.replacesExisting && step.destinationExists { return "Replaces the file that is there now" }
        if step.needsFFmpeg && !ffmpegAvailable { return "Needs ffmpeg" }
        return nil
    }

    private var statusColor: Color {
        if let result {
            return result.isSuccess ? ReadinessLevel.green.wizardColor : ReadinessLevel.red.wizardColor
        }
        return ReadinessLevel.yellow.wizardColor
    }
}

// MARK: - Step 4: verify

struct ImportWizardVerifyStep: View {
    @ObservedObject var wizard: ImportWizardModel

    var body: some View {
        if wizard.isVerifying || wizard.finalReadiness == nil {
            VStack(spacing: 10) {
                ProgressView()
                Text("Checking the library again\u{2026}")
                    .font(Theme.label(13, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let readiness = wizard.finalReadiness {
            VStack(alignment: .leading, spacing: 12) {
                ReadinessHeadline(readiness: readiness, title: readiness.isReady ? "Ready to play" : readiness.title)
                    .padding(.horizontal, 18)
                    .padding(.top, 14)
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if let note = wizard.repairNote {
                            Label(note, systemImage: "wand.and.stars")
                                .font(Theme.label(12, weight: .medium))
                                .foregroundStyle(Color.cyan)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        reportProblems
                        ReadinessReport(readiness: readiness, ffmpegAvailable: wizard.ffmpegAvailable)
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 14)
                }
                HStack(spacing: 10) {
                    Button { wizard.addMoreFiles() } label: {
                        Label("Add more files", systemImage: "plus")
                    }
                    Button { wizard.runChecklist() } label: {
                        Label("Back to checklist", systemImage: "checklist")
                    }
                    Spacer()
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 10)
            }
        }
    }

    @ViewBuilder
    private var reportProblems: some View {
        if let report = wizard.executionReport {
            let failed = report.failed
            let ffmpegSkips = report.skippedForFFmpeg
            let existing = report.skippedExisting
            if !failed.isEmpty || !ffmpegSkips.isEmpty || !existing.isEmpty {
                WizardPanel(title: "While placing files", systemImage: "exclamationmark.triangle") {
                    ForEach(failed) { item in
                        if case .failed(let message) = item.outcome {
                            Label("\(item.step.title): \(message)", systemImage: "xmark.circle.fill")
                                .font(Theme.label(12, weight: .medium))
                                .foregroundStyle(ReadinessLevel.red.wizardColor)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    ForEach(ffmpegSkips) { item in
                        if case .skippedNoFFmpeg(let example) = item.outcome {
                            VStack(alignment: .leading, spacing: 2) {
                                Label("\(item.step.title) needs ffmpeg.", systemImage: "film")
                                    .font(Theme.label(12, weight: .medium))
                                    .foregroundStyle(ReadinessLevel.yellow.wizardColor)
                                Text(example)
                                    .font(.system(size: 11, design: .monospaced))
                                    .textSelection(.enabled)
                                    .foregroundStyle(Theme.textSecondary)
                            }
                        }
                    }
                    ForEach(existing) { item in
                        Label("\(item.step.title): a file was already there, so it was left alone.", systemImage: "equal.circle")
                            .font(Theme.label(12, weight: .medium))
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
            }
        }
    }
}
