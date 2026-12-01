import SwiftUI
import AppKit
import UniformTypeIdentifiers
import DaphtZingsCore

private final class WizardDropCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [URL] = []
    func add(_ url: URL) { lock.lock(); storage.append(url); lock.unlock() }
    var urls: [URL] { lock.lock(); defer { lock.unlock() }; return storage }
}

/// "Add Your Own Files": a four-step sheet (Choose, Checklist, Place, Verify) plus a library-wide check.
/// It only ever works with files that are already on this Mac.
struct ImportWizardView: View {
    @ObservedObject private var app: AppModel
    @StateObject private var wizard: ImportWizardModel
    @Environment(\.dismiss) private var dismiss
    @State private var isDropTargeted = false

    init(model: AppModel, request: ImportWizardRequest) {
        _app = ObservedObject(wrappedValue: model)
        _wizard = StateObject(wrappedValue: ImportWizardModel(app: model, request: request))
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(Theme.hairline)
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider().overlay(Theme.hairline)
            footer
        }
        .frame(width: 900, height: 660)
        .background(DaphtBackground())
        .preferredColorScheme(.dark)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted, perform: handleDrop)
        .overlay { if isDropTargeted && wizard.tab == .addFiles { dropOverlay } }
    }

    // MARK: Header

    private var header: some View {
        VStack(spacing: 12) {
            HStack(alignment: .center, spacing: 14) {
                Image(systemName: "plus.square.on.square")
                    .font(.system(size: 28))
                    .foregroundStyle(Color.cyan)
                    .neonGlow(.cyan.opacity(0.6), radius: 8)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Add Your Own Files").font(Theme.display(22))
                        .accessibilityAddTraits(.isHeader)
                    Text("Use files you own that are already on this Mac. Nothing is downloaded.")
                        .font(Theme.label(12, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                Picker("Mode", selection: $wizard.tab) {
                    ForEach(WizardTab.allCases) { tab in
                        Text(tab.title).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 290)
                .disabled(wizard.isExecuting)
                .accessibilityLabel("Wizard mode")
                .onChange(of: wizard.tab) { _, newTab in
                    if newTab == .checkLibrary && wizard.libraryResults.isEmpty && !wizard.isCheckingLibrary {
                        wizard.startLibraryCheck()
                    }
                }
            }
            if wizard.tab == .addFiles { stepIndicator }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
    }

    private var stepIndicator: some View {
        HStack(spacing: 6) {
            ForEach(WizardStep.allCases) { step in
                let active = step == wizard.step
                let done = step.rawValue < wizard.step.rawValue
                HStack(spacing: 6) {
                    Image(systemName: done ? "checkmark.circle.fill" : step.systemImage)
                    Text("\(step.rawValue + 1). \(step.title)")
                }
                .font(Theme.label(12, weight: active ? .heavy : .semibold))
                .foregroundStyle(active ? Color.cyan : (done ? Color.green : Theme.textTertiary))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(active ? Color.cyan.opacity(0.14) : Color.clear, in: Capsule())
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Step \(step.rawValue + 1), \(step.title)\(active ? ", current" : "")")
                if step != WizardStep.allCases.last {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Theme.textTertiary)
                        .accessibilityHidden(true)
                }
            }
            Spacer()
        }
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        switch wizard.tab {
        case .checkLibrary:
            ImportWizardLibraryCheckView(wizard: wizard)
        case .addFiles:
            switch wizard.step {
            case .choose: ImportWizardChooseStep(wizard: wizard)
            case .checklist: ImportWizardChecklistStep(wizard: wizard)
            case .place: ImportWizardPlaceStep(wizard: wizard)
            case .verify: ImportWizardVerifyStep(wizard: wizard)
            }
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 10) {
            Text(footerHint)
                .font(Theme.label(11, weight: .medium))
                .foregroundStyle(Theme.textTertiary)
                .lineLimit(2)
            Spacer()
            Button("Close") { dismiss() }
                .keyboardShortcut(.cancelAction)
                .disabled(wizard.isExecuting)
            if wizard.tab == .addFiles { stepButtons }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 12)
    }

    private var footerHint: String {
        if wizard.tab == .checkLibrary {
            return "Checks every game you've started installing. Pick one to fix it step by step."
        }
        switch wizard.step {
        case .choose: return "Drop files or folders anywhere in this window. Esc closes."
        case .checklist: return "Green is good, amber works but needs tidying, red stops the game from starting."
        case .place: return "Your originals are only touched if you choose Move."
        case .verify: return "Everything is checked again from the library after placing."
        }
    }

    @ViewBuilder
    private var stepButtons: some View {
        if wizard.step == .checklist || wizard.step == .place {
            Button("Back") { wizard.goBack() }
                .keyboardShortcut("[", modifiers: .command)
                .disabled(wizard.isExecuting)
        }
        switch wizard.step {
        case .choose:
            GlowButton(title: "Next: Checklist", systemImage: "arrow.right") { wizard.goNext() }
                .keyboardShortcut(.defaultAction)
                .disabled(!wizard.canGoNext)
        case .checklist:
            GlowButton(title: "Next: Place Files", systemImage: "arrow.right") { wizard.goNext() }
                .keyboardShortcut(.defaultAction)
                .disabled(!wizard.canGoNext)
        case .place:
            if wizard.isExecuting {
                GlowButton(title: "Cancel", systemImage: "xmark", color: .red, prominent: false) { wizard.cancelExecution() }
            } else if let plan = wizard.plan, !plan.isEmpty {
                GlowButton(title: "Place Files", systemImage: "square.and.arrow.down.on.square") { wizard.execute() }
                    .keyboardShortcut(.defaultAction)
            } else {
                GlowButton(title: "Verify", systemImage: "checkmark.seal") { wizard.verify() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(wizard.plan == nil)
            }
        case .verify:
            if wizard.canPlay, let game = wizard.game {
                GlowButton(title: "Play", systemImage: "play.fill", color: .green) {
                    dismiss()
                    app.play(game)
                }
                .keyboardShortcut(.defaultAction)
            } else {
                GlowButton(title: "Done", systemImage: "checkmark") { dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(wizard.isVerifying)
            }
        }
    }

    // MARK: Drop

    private var dropOverlay: some View {
        ZStack {
            Color.black.opacity(0.5)
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(style: StrokeStyle(lineWidth: 3, dash: [14, 10]))
                .foregroundStyle(Color.cyan)
                .padding(24)
                .neonGlow(.cyan, radius: 14)
            VStack(spacing: 8) {
                Image(systemName: "tray.and.arrow.down.fill").font(.system(size: 44))
                Text("Drop your files or folders").font(Theme.display(22))
            }
            .foregroundStyle(.white)
        }
        .allowsHitTesting(false)
        .transition(.opacity)
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard wizard.tab == .addFiles, !wizard.isExecuting else { return false }
        let collector = WizardDropCollector()
        let group = DispatchGroup()
        var accepted = false
        for provider in providers where provider.canLoadObject(ofClass: URL.self) {
            accepted = true
            group.enter()
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                if let url, url.isFileURL { collector.add(url) }
                group.leave()
            }
        }
        let wizard = self.wizard
        group.notify(queue: .main) {
            let urls = collector.urls
            Task { @MainActor in wizard.filesDropped(urls) }
        }
        return accepted
    }
}
