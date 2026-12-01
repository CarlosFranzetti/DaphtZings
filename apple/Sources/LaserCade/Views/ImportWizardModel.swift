import SwiftUI
import AppKit
import LaserCadeCore

enum WizardTab: String, CaseIterable, Identifiable {
    case addFiles, checkLibrary

    var id: String { rawValue }

    var title: String {
        switch self {
        case .addFiles: return "Add Files"
        case .checkLibrary: return "Check My Library"
        }
    }
}

enum WizardStep: Int, CaseIterable, Identifiable {
    case choose, checklist, place, verify

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .choose: return "Choose"
        case .checklist: return "Checklist"
        case .place: return "Place"
        case .verify: return "Verify"
        }
    }

    var systemImage: String {
        switch self {
        case .choose: return "square.and.arrow.down"
        case .checklist: return "checklist"
        case .place: return "folder.badge.plus"
        case .verify: return "checkmark.seal"
        }
    }
}

enum LibraryCheckFilter: String, CaseIterable, Identifiable {
    case needsAttention, all

    var id: String { rawValue }

    var title: String {
        switch self {
        case .needsAttention: return "Needs attention"
        case .all: return "Everything"
        }
    }
}

@MainActor
final class ImportWizardModel: ObservableObject {
    let app: AppModel

    @Published var tab: WizardTab
    @Published var step: WizardStep = .choose

    // Step 1
    @Published var gameID: String?
    @Published var searchText = ""
    @Published private(set) var sources: [URL] = []
    @Published private(set) var identification: IdentificationResult?
    @Published private(set) var isIdentifying = false

    // Step 2
    @Published private(set) var readiness: GameReadiness?
    @Published private(set) var isChecking = false
    @Published private(set) var ffmpegURL: URL?

    // Step 3
    @Published var transferMode: ImportService.Mode {
        didSet { if oldValue != transferMode { rebuildPlan() } }
    }
    @Published var target: PlacementTarget = .library
    @Published var overwrite = false {
        didSet { if oldValue != overwrite { rebuildPlan() } }
    }
    @Published private(set) var plan: ImportPlan?
    @Published private(set) var isExecuting = false
    @Published private(set) var progress: ExecutionProgress?
    @Published private(set) var executionReport: ExecutionReport?

    // Step 4
    @Published private(set) var finalReadiness: GameReadiness?
    @Published private(set) var isVerifying = false
    @Published private(set) var repairNote: String?

    // Check my library
    @Published private(set) var libraryResults: [GameReadiness] = []
    @Published private(set) var isCheckingLibrary = false
    @Published var libraryFilter: LibraryCheckFilter = .needsAttention

    private var cancellation = OperationCancellation()

    init(app: AppModel, request: ImportWizardRequest) {
        self.app = app
        self.transferMode = app.importMode.mode
        self.gameID = request.gameID
        self.tab = request.startsInLibraryCheck ? .checkLibrary : .addFiles
        self.ffmpegURL = FFmpegLocator.find()
        if request.startsInLibraryCheck { startLibraryCheck() }
    }

    // MARK: Derived

    var game: Game? {
        guard let id = gameID else { return nil }
        return app.game(id: id)
    }

    /// Games the wizard can work on (history-only entries have nothing to install).
    var selectableGames: [Game] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return app.games.filter { game in
            guard game.engine != .none, game.launch != nil else { return false }
            if query.isEmpty { return true }
            if game.title.lowercased().contains(query) { return true }
            if let maker = game.maker, maker.lowercased().contains(query) { return true }
            if let year = game.year, String(year).contains(query) { return true }
            return game.tags.contains { $0.lowercased().contains(query) }
        }
    }

    var canGoNext: Bool {
        switch step {
        case .choose: return game != nil && !isIdentifying
        case .checklist: return readiness != nil && !isChecking
        case .place: return false
        case .verify: return false
        }
    }

    var externalTargets: [URL] { app.paths.externalRoots }

    var canPlay: Bool {
        guard let readiness = finalReadiness, readiness.isReady, let id = gameID else { return false }
        return app.installs[id]?.availability.isPlayable == true && app.runningGameID == nil
    }

    // MARK: Step 1: choose

    func chooseFiles() {
        let panel = NSOpenPanel()
        panel.title = "Choose your files"
        panel.message = "Pick the zips, frame files, videos, scripts or folders you already have for this game."
        panel.prompt = "Use These Files"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        addSources(panel.urls)
    }

    func addSources(_ urls: [URL]) {
        var changed = false
        for url in urls where url.isFileURL && !sources.contains(url) {
            sources.append(url)
            changed = true
        }
        if changed { identifySources() }
    }

    /// Files dropped on the window: add them and go back to the first step, since the checklist is now out of date.
    func filesDropped(_ urls: [URL]) {
        guard !isExecuting else { return }
        addSources(urls)
        if step != .choose {
            step = .choose
            readiness = nil
            plan = nil
            executionReport = nil
            finalReadiness = nil
        }
    }

    func removeSource(_ url: URL) {
        sources.removeAll { $0 == url }
        if sources.isEmpty {
            identification = nil
        } else {
            identifySources()
        }
    }

    func clearSources() {
        sources = []
        identification = nil
    }

    private func identifySources() {
        let games = app.games
        let urls = sources
        isIdentifying = true
        Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                ImportIdentifier(games: games).identify(urls)
            }.value
            guard let self else { return }
            // Ignore a result for a list that has changed since.
            guard self.sources == urls else { return }
            self.identification = result
            self.isIdentifying = false
            if self.gameID == nil, let best = result.groups.first {
                self.gameID = best.gameID
            }
        }
    }

    func useGame(_ id: String) {
        gameID = id
    }

    /// The identifier's best guess when it disagrees with the game picked by hand.
    var suggestedGameID: String? {
        guard let best = identification?.groups.first?.gameID, best != gameID else { return nil }
        return best
    }

    func items(for gameID: String) -> [IdentifiedItem] {
        identification?.groups.first { $0.gameID == gameID }?.items ?? []
    }

    // MARK: Step 2: checklist

    func goNext() {
        switch step {
        case .choose: runChecklist()
        case .checklist: buildPlan()
        case .place, .verify: break
        }
    }

    func goBack() {
        guard !isExecuting else { return }
        switch step {
        case .choose: break
        case .checklist: step = .choose
        case .place: step = .checklist
        case .verify: step = .choose
        }
    }

    func runChecklist() {
        guard let game else { return }
        step = .checklist
        recheck(game: game)
    }

    private func recheck(game: Game) {
        isChecking = true
        ffmpegURL = FFmpegLocator.find()
        let paths = app.paths
        let target = self.target
        let roots = sources
        let assigned = assignedFiles(for: game.id)
        let revisions = BundledRevisions.database
        let flags = app.globalSettings.extraArguments
        Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                ReadinessChecker(paths: paths, target: target, sourceRoots: roots, assigned: assigned,
                                 revisions: revisions, launchFlags: flags).check(game)
            }.value
            guard let self else { return }
            self.readiness = result
            self.isChecking = false
            if self.step == .place { self.rebuildPlan() }
        }
    }

    /// Files whose names don't match the catalog but which the identifier tied to this game.
    private func assignedFiles(for id: String) -> [AssignedFile] {
        let wanted: Set<ImportFileKind> = [.boardROMZip, .scriptZip, .singeScript, .framefile]
        return items(for: id)
            .filter { wanted.contains($0.kind) }
            .map { AssignedFile(url: $0.url, kind: $0.kind) }
    }

    // MARK: Step 3: place

    func buildPlan() {
        step = .place
        rebuildPlan()
    }

    func rebuildPlan() {
        guard let readiness else {
            plan = nil
            return
        }
        plan = ImportPlanner(paths: app.paths, mode: transferMode, sourceRoots: sources, overwrite: overwrite)
            .plan(for: readiness, target: target)
    }

    /// Switching the destination changes where every file belongs, so the checklist is rerun.
    func changeTarget(_ newTarget: PlacementTarget) {
        guard newTarget != target else { return }
        target = newTarget
        if let game { recheck(game: game) }
    }

    var ffmpegAvailable: Bool { ffmpegURL != nil }

    func execute() {
        guard let plan, !isExecuting else { return }
        let paths = app.paths
        let ffmpeg = ffmpegURL
        let token = OperationCancellation()
        cancellation = token
        isExecuting = true
        progress = nil
        executionReport = nil
        let sink: @Sendable (ExecutionProgress) -> Void = { [weak self] update in
            Task { @MainActor in self?.progress = update }
        }
        Task { [weak self] in
            let report = await Task.detached(priority: .userInitiated) {
                ImportExecutor(paths: paths, ffmpeg: ffmpeg).execute(plan, cancellation: token, progress: sink)
            }.value
            guard let self else { return }
            self.isExecuting = false
            self.executionReport = report
            self.progress = nil
            if report.wasCancelled {
                // Stay on this step so the user can see what was done and run it again.
                self.recheckAfterPartialRun()
            } else {
                self.verify()
            }
        }
    }

    func cancelExecution() {
        cancellation.cancel()
    }

    private func recheckAfterPartialRun() {
        if let game { recheck(game: game) }
    }

    // MARK: Step 4: verify

    func verify() {
        guard let game else { return }
        step = .verify
        isVerifying = true
        repairNote = nil
        finalReadiness = nil

        if case .externalRoot(let root) = target, !app.paths.externalRoots.contains(root) {
            app.registerExternalRoot(root)
            repairNote = "Added \(root.lastPathComponent) to your libraries so its games show up."
        }
        let paths = app.paths
        let target = self.target
        let revisions = BundledRevisions.database
        let flags = app.globalSettings.extraArguments
        Task { [weak self] in
            // Placed files can still need small repairs (frame file media line, odd letter case).
            let repaired = await Task.detached(priority: .userInitiated) { () -> Int in
                let checker = ReadinessChecker(paths: paths, target: target)
                let first = checker.check(game)
                let repair = ImportPlanner(paths: paths).repairPlan(for: first, target: target)
                if repair.isEmpty { return 0 }
                let report = ImportExecutor(paths: paths, ffmpeg: nil).execute(repair)
                return report.succeeded
            }.value
            await self?.app.rescanAndWait()
            let final = await Task.detached(priority: .userInitiated) {
                ReadinessChecker(paths: paths, target: target, revisions: revisions, launchFlags: flags).check(game)
            }.value
            guard let self else { return }
            if repaired > 0 {
                let fixed = repaired == 1 ? "1 small fix" : "\(repaired) small fixes"
                let note = "Applied \(fixed) automatically (frame file or file names)."
                self.repairNote = [self.repairNote, note].compactMap { $0 }.joined(separator: " ")
            }
            self.finalReadiness = final
            self.isVerifying = false
        }
    }

    /// Back to step 1 for the same game, keeping what has been placed.
    func addMoreFiles() {
        clearSources()
        plan = nil
        readiness = nil
        executionReport = nil
        step = .choose
    }

    // MARK: Check my library

    func startLibraryCheck() {
        let candidates = app.games.filter { game in
            guard game.engine != .none, game.launch != nil else { return false }
            switch app.availability(for: game) {
            case .notInstalled, .historyOnly: return false
            default: return true
            }
        }
        let paths = app.paths
        let revisions = BundledRevisions.database
        let flags = app.globalSettings.extraArguments
        isCheckingLibrary = true
        Task { [weak self] in
            let results = await Task.detached(priority: .userInitiated) {
                ReadinessChecker(paths: paths, revisions: revisions, launchFlags: flags).check(candidates)
            }.value
            guard let self else { return }
            self.libraryResults = results.sorted { a, b in
                let ra = ImportWizardModel.rank(a.level)
                let rb = ImportWizardModel.rank(b.level)
                if ra != rb { return ra > rb }
                return a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
            }
            self.isCheckingLibrary = false
        }
    }

    var visibleLibraryResults: [GameReadiness] {
        switch libraryFilter {
        case .all: return libraryResults
        case .needsAttention: return libraryResults.filter { $0.level != .green }
        }
    }

    private static func rank(_ level: ReadinessLevel) -> Int {
        switch level {
        case .red: return 3
        case .yellow: return 2
        case .unknown: return 1
        case .green: return 0
        }
    }

    /// Jumps from the library report into the wizard for one game.
    func fix(_ result: GameReadiness) {
        gameID = result.gameID
        sources = []
        identification = nil
        readiness = nil
        plan = nil
        executionReport = nil
        finalReadiness = nil
        target = .library
        step = .choose
        tab = .addFiles
    }
}
