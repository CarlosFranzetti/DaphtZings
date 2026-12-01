import Foundation

// MARK: - Requirement model

public enum RequirementStatus: String, Hashable, Sendable, CaseIterable {
    case ok
    case missing
    case wrongPlace
    case wrongFormat
    case mismatch
    /// The check couldn't reach an answer (for example no video to look at). Not a problem.
    case unknown

    public var isOK: Bool { self == .ok || self == .unknown }

    public var label: String {
        switch self {
        case .ok: return "OK"
        case .missing: return "Missing"
        case .wrongPlace: return "Wrong place"
        case .wrongFormat: return "Wrong format"
        case .mismatch: return "Doesn't match"
        case .unknown: return "Can't tell"
        }
    }
}

public enum RequirementKind: String, Hashable, Sendable, CaseIterable {
    case boardROM, scriptZip, singeScript, framework, framefile, mediaDirectory, video, audio
    /// The ROM and disc revision check. Never blocks.
    case revision

    public var displayName: String {
        switch self {
        case .boardROM: return "Board ROM"
        case .scriptZip: return "Singe script zip"
        case .singeScript: return "Singe script"
        case .framework: return "Singe 2 Framework"
        case .framefile: return "Frame file"
        case .mediaDirectory: return "Media folder"
        case .video: return "Video"
        case .audio: return "Audio"
        case .revision: return "Revisions"
        }
    }
}

public enum ReadinessLevel: String, Hashable, Sendable {
    case green, yellow, red, unknown
}

/// What would fix a requirement. Everything except `provideFile` can run without asking the user for more files.
public enum FixAction: Hashable, Sendable {
    /// The user has to supply this file (nothing on disk can fix it).
    case provideFile(name: String, folder: String)
    case moveFile(from: URL, to: URL)
    case copyFile(from: URL, to: URL)
    case renameFile(from: URL, to: URL)
    case extractFromArchive(archive: URL, entry: String, to: URL)
    case writeFramefile(at: URL, mediaDirectory: String, entries: [Framefile.Entry])
    case convert(ConversionJob)

    public var isAutomatic: Bool {
        if case .provideFile = self { return false }
        return true
    }

    public var needsFFmpeg: Bool {
        if case .convert = self { return true }
        return false
    }

    /// The path the fix would create or change.
    public var destination: URL? {
        switch self {
        case .provideFile: return nil
        case .moveFile(_, let to), .copyFile(_, let to), .renameFile(_, let to): return to
        case .extractFromArchive(_, _, let to): return to
        case .writeFramefile(let at, _, _): return at
        case .convert(let job): return job.videoOutput ?? job.audioOutput
        }
    }
}

public struct ReadinessRequirement: Identifiable, Hashable, Sendable {
    public var id: String
    public var kind: RequirementKind
    public var title: String
    public var status: RequirementStatus
    public var message: String
    /// When false the game still runs (for example a missing audio track, or a letter-case difference).
    public var blocking: Bool
    public var fix: FixAction?
    /// Short button text for `fix`.
    public var fixLabel: String?
    /// Where the file was found, when it was found somewhere.
    public var foundAt: URL?
    /// True when `foundAt` is inside the files the user picked (so placing them solves it).
    public var fromSelection: Bool
    /// A copy-and-paste Terminal command, for conversions.
    public var ffmpegExample: String?

    public init(id: String, kind: RequirementKind, title: String, status: RequirementStatus, message: String,
                blocking: Bool = true, fix: FixAction? = nil, fixLabel: String? = nil, foundAt: URL? = nil,
                fromSelection: Bool = false, ffmpegExample: String? = nil) {
        self.id = id
        self.kind = kind
        self.title = title
        self.status = status
        self.message = message
        self.blocking = blocking
        self.fix = fix
        self.fixLabel = fixLabel
        self.foundAt = foundAt
        self.fromSelection = fromSelection
        self.ffmpegExample = ffmpegExample
    }

    public var level: ReadinessLevel {
        if status == .ok { return .green }
        if status == .unknown { return .unknown }
        if fromSelection, let fix = fix, fix.isAutomatic { return .yellow }
        return blocking ? .red : .yellow
    }

    /// A fix that only touches files already in the library, so it is safe to apply without asking.
    public var isSafeAutoRepair: Bool {
        guard !fromSelection, status != .ok, let fix = fix else { return false }
        switch fix {
        case .writeFramefile, .renameFile, .moveFile, .extractFromArchive: return true
        case .provideFile, .copyFile, .convert: return false
        }
    }
}

public struct GameReadiness: Identifiable, Hashable, Sendable {
    public var gameID: String
    public var title: String
    public var engine: Engine
    public var requirements: [ReadinessRequirement]
    /// Extra remarks that are not tied to one requirement.
    public var notes: [String]
    /// False for history-only entries that have nothing to install.
    public var isApplicable: Bool
    /// The ROM and disc revision report, when the checker was given a revision database and the game has one.
    public var revision: RevisionReport?

    public var id: String { gameID }

    public init(gameID: String, title: String, engine: Engine, requirements: [ReadinessRequirement] = [],
                notes: [String] = [], isApplicable: Bool = true, revision: RevisionReport? = nil) {
        self.gameID = gameID
        self.title = title
        self.engine = engine
        self.requirements = requirements
        self.notes = notes
        self.isApplicable = isApplicable
        self.revision = revision
    }

    public static func notApplicable(for game: Game) -> GameReadiness {
        return GameReadiness(gameID: game.id, title: game.title, engine: game.engine,
                             notes: ["This is an archive entry. Hypseus can't run it."], isApplicable: false)
    }

    /// Nothing blocking is left.
    public var isReady: Bool {
        guard isApplicable else { return false }
        return !requirements.contains { !$0.status.isOK && $0.blocking }
    }

    public var level: ReadinessLevel {
        guard isApplicable else { return .unknown }
        let levels = requirements.map { $0.level }
        if levels.contains(.red) { return .red }
        if levels.contains(.yellow) { return .yellow }
        return .green
    }

    public var problems: [ReadinessRequirement] { requirements.filter { !$0.status.isOK } }
    public var blockingProblems: [ReadinessRequirement] { problems.filter { $0.blocking } }
    public var automaticFixes: [ReadinessRequirement] { problems.filter { $0.fix?.isAutomatic == true } }

    public func checks(of kind: RequirementKind) -> [ReadinessRequirement] {
        return requirements.filter { $0.kind == kind }
    }

    public var summary: String {
        guard isApplicable else { return "Nothing to install" }
        let blocking = blockingProblems.count
        let other = problems.count - blocking
        if blocking == 0 && other == 0 { return "Ready to play" }
        if blocking == 0 { return other == 1 ? "Playable, 1 thing to tidy" : "Playable, \(other) things to tidy" }
        return blocking == 1 ? "1 thing missing" : "\(blocking) things missing"
    }
}

// MARK: - Checker

/// A file the identifier matched to a game even though its name isn't the one the catalog expects.
public struct AssignedFile: Hashable, Sendable {
    public var url: URL
    public var kind: ImportFileKind

    public init(url: URL, kind: ImportFileKind) {
        self.url = url
        self.kind = kind
    }
}

public struct ReadinessChecker: Sendable {
    public let paths: LibraryPaths
    public let target: PlacementTarget
    /// Files or folders the user picked. Anything found in there counts as "wrong place, will be placed".
    public let sourceRoots: [URL]
    /// Identified files with unexpected names (for example `Dragons Lair.zip`); they are renamed on placement.
    public let assigned: [AssignedFile]
    /// When set, the check also adds the non-blocking "ROM revision", "Disc revision" and "ROM and disc agree" rows.
    public let revisions: RevisionDatabase?
    /// Hypseus options that are switched on (the user's extra arguments), which can change which disc a ROM plays.
    public let launchFlags: [String]

    public init(paths: LibraryPaths, target: PlacementTarget = .library, sourceRoots: [URL] = [],
                assigned: [AssignedFile] = [], revisions: RevisionDatabase? = nil, launchFlags: [String] = []) {
        self.paths = paths
        self.target = target
        self.sourceRoots = sourceRoots
        self.assigned = assigned
        self.revisions = revisions
        self.launchFlags = launchFlags
    }

    public func check(_ game: Game, install: GameInstall? = nil) -> GameReadiness {
        guard game.engine != .none, let launch = game.launch else {
            return GameReadiness.notApplicable(for: game)
        }
        let found = install ?? LibraryScanner(paths: paths).scan(games: [game])[game.id]
        let run = ReadinessRun(paths: paths, game: game, launch: launch, install: found,
                               target: target, sourceRoots: sourceRoots, assigned: assigned,
                               revisions: revisions, launchFlags: launchFlags)
        return run.execute()
    }

    /// Checks many games at once with a single library scan.
    public func check(_ games: [Game]) -> [GameReadiness] {
        let installs = LibraryScanner(paths: paths).scan(games: games)
        return games.map { check($0, install: installs[$0.id]) }
    }
}

// MARK: - Implementation

private enum Located {
    case here(URL)
    case elsewhere(URL, fromSelection: Bool)
    case nested(archive: URL, entry: String, fromSelection: Bool)
    case absent
}

private final class ReadinessRun {
    let paths: LibraryPaths
    let game: Game
    let launch: LaunchSpec
    let install: GameInstall?
    let target: PlacementTarget
    let sourceRoots: [URL]
    let assigned: [AssignedFile]
    let revisions: RevisionDatabase?
    let launchFlags: [String]
    let layout: PlacementLayout
    let lister = DirectoryLister()
    let zipCache = ZipEntryCache()
    var requirements: [ReadinessRequirement] = []
    var notes: [String] = []
    /// Set by `checkFramefileAndMedia` for the revision check.
    var revisionFramefile: Framefile?

    private lazy var sourceIndex: FileIndex = FileIndex(roots: sourceRoots, maxDepth: 8)
    /// Only this game's own folders plus loose files at the top of the library, so another game's files
    /// are never offered as a fix.
    private lazy var libraryIndex: FileIndex = FileIndex(roots: libraryRoots(), maxDepth: 5)
    private lazy var scriptsIndex: FileIndex = FileIndex(roots: [paths.scripts], maxDepth: 5)

    init(paths: LibraryPaths, game: Game, launch: LaunchSpec, install: GameInstall?,
         target: PlacementTarget, sourceRoots: [URL], assigned: [AssignedFile],
         revisions: RevisionDatabase? = nil, launchFlags: [String] = []) {
        self.paths = paths
        self.game = game
        self.launch = launch
        self.install = install
        self.target = target
        self.sourceRoots = sourceRoots
        self.assigned = assigned
        self.revisions = revisions
        self.launchFlags = launchFlags
        self.layout = PlacementLayout(paths: paths, game: game, launch: launch, target: target)
    }

    func execute() -> GameReadiness {
        switch game.engine {
        case .daphne:
            if let rom = launch.rom, !rom.isEmpty { requirements.append(checkBoardROM(rom)) }
        case .singe, .singe2:
            checkSinge()
        case .none:
            break
        }
        checkFramefileAndMedia()
        let report = checkRevisions()
        return GameReadiness(gameID: game.id, title: game.title, engine: game.engine,
                             requirements: requirements, notes: notes, revision: report)
    }

    // MARK: Small helpers

    private func libraryRoots() -> [URL] {
        var roots: [URL] = []
        if let folder = lister.find(launch.vldpFolder, in: paths.vldp), lister.isDirectory(folder) { roots.append(folder) }
        roots.append(layout.framefileDir)
        roots.append(paths.singe)
        for dir in [paths.hypseusHome, paths.roms, paths.vldp] {
            for entry in lister.contents(dir) {
                let url = dir.appendingPathComponent(entry)
                if lister.isFile(url) { roots.append(url) }
            }
        }
        return roots
    }

    private func display(_ url: URL) -> String {
        let p = ImportFS.std(url)
        let root = ImportFS.std(paths.root)
        if p.hasPrefix(root + "/") { return paths.root.lastPathComponent + "/" + String(p.dropFirst(root.count + 1)) }
        let home = NSHomeDirectory()
        if p == home { return "~" }
        if p.hasPrefix(home + "/") { return "~/" + String(p.dropFirst(home.count + 1)) }
        return p
    }

    /// The one identified file of this kind, when there is exactly one.
    private func assignedURL(_ kinds: Set<ImportFileKind>) -> URL? {
        let hits = assigned.filter { kinds.contains($0.kind) }.map { $0.url }
        return hits.count == 1 ? hits[0] : nil
    }

    private func assignedRequirement(id: String, kind: RequirementKind, title: String, url: URL, expected: URL) -> ReadinessRequirement {
        let folder = display(expected.deletingLastPathComponent())
        return req(id, kind, title, .wrongPlace,
                   "Found in your files as “\(url.lastPathComponent)”. It will be placed in \(folder) as “\(expected.lastPathComponent)”.",
                   fix: .moveFile(from: url, to: expected), fixLabel: "Place as \(expected.lastPathComponent)",
                   foundAt: url, fromSelection: true)
    }

    private func isSelectionFile(_ url: URL) -> Bool {
        return sourceRoots.contains { ImportFS.isUnder(url, $0) }
    }

    private func req(_ id: String, _ kind: RequirementKind, _ title: String, _ status: RequirementStatus,
                     _ message: String, blocking: Bool = true, fix: FixAction? = nil, fixLabel: String? = nil,
                     foundAt: URL? = nil, fromSelection: Bool = false, example: String? = nil) -> ReadinessRequirement {
        return ReadinessRequirement(id: id, kind: kind, title: title, status: status, message: message,
                                    blocking: blocking, fix: fix, fixLabel: fixLabel, foundAt: foundAt,
                                    fromSelection: fromSelection, ffmpegExample: example)
    }

    /// Resolves `relative` under `base` with the real on-disk spelling (case-insensitive per component).
    private func resolveActual(_ relative: String, under base: URL) -> URL? {
        let cleaned = relative.replacingOccurrences(of: "\\", with: "/")
        if cleaned.hasPrefix("/") {
            let url = URL(fileURLWithPath: cleaned)
            return ImportFS.exists(url) ? url : nil
        }
        var current = base
        for part in cleaned.split(separator: "/", omittingEmptySubsequences: true) {
            let comp = String(part)
            if comp == "." { continue }
            if comp == ".." {
                current = current.deletingLastPathComponent()
                continue
            }
            let entries = lister.contents(current)
            if entries.contains(comp) {
                current = current.appendingPathComponent(comp)
                continue
            }
            let lower = comp.lowercased()
            if let hit = entries.first(where: { $0.lowercased() == lower }) {
                current = current.appendingPathComponent(hit)
                continue
            }
            return nil
        }
        return current
    }

    /// The URL spelled the way it is on disk (the scanner hands back the case it was asked for).
    private func actualCase(_ url: URL) -> URL {
        let parent = url.deletingLastPathComponent()
        let name = url.lastPathComponent
        let entries = lister.contents(parent)
        if entries.contains(name) { return url }
        let lower = name.lowercased()
        if let hit = entries.first(where: { $0.lowercased() == lower }) { return parent.appendingPathComponent(hit) }
        return url
    }

    /// Finds `name` where it belongs, else somewhere else (the user's files, then the library), else inside a zip.
    private func locate(_ name: String, expectedDir: URL, installed: URL? = nil,
                        wantDirectory: Bool = false, allowNested: Bool = true) -> Located {
        if let installed = installed, ImportFS.exists(installed) { return .here(actualCase(installed)) }
        if let hit = resolveActual(name, under: expectedDir),
           ImportFS.exists(hit), ImportFS.isDirectory(hit) == wantDirectory {
            return .here(hit)
        }
        let base = (name as NSString).lastPathComponent
        let expectedPath = ImportFS.std(expectedDir.appendingPathComponent(name))

        func pick(_ urls: [URL]) -> URL? {
            return urls.first { ImportFS.std($0).lowercased() != expectedPath.lowercased() }
        }
        if !sourceRoots.isEmpty {
            let hits = wantDirectory ? sourceIndex.directory(named: base) : sourceIndex.file(named: base)
            if let hit = pick(hits) { return .elsewhere(hit, fromSelection: true) }
        }
        let libHits = wantDirectory ? libraryIndex.directory(named: base) : libraryIndex.file(named: base)
        if let hit = pick(libHits) { return .elsewhere(hit, fromSelection: false) }

        if allowNested && !wantDirectory {
            var archives: [(URL, Bool)] = sourceIndex.zips.map { ($0, true) }
            archives += libraryIndex.zips.map { ($0, false) }
            var scanned = 0
            let lowerBase = base.lowercased()
            for (zip, fromSel) in archives {
                if ImportFS.std(zip).lowercased() == expectedPath.lowercased() { continue }
                scanned += 1
                if scanned > 300 { break }
                guard let names = zipCache.names(zip) else { continue }
                if let entry = names.first(where: { !$0.hasSuffix("/") && ($0 as NSString).lastPathComponent.lowercased() == lowerBase }) {
                    return .nested(archive: zip, entry: entry, fromSelection: fromSel)
                }
            }
        }
        return .absent
    }

    /// Common requirement builder for "this file has to be here".
    @discardableResult
    private func fileRequirement(
        id: String, kind: RequirementKind, title: String, name: String, expectedDir: URL,
        installed: URL? = nil, blocking: Bool = true, wantDirectory: Bool = false, allowNested: Bool = true,
        placeFix: ((URL, URL) -> FixAction)? = nil,
        validate: (URL) -> ReadinessRequirement? = { _ in nil },
        absent: () -> ReadinessRequirement? = { nil }
    ) -> (ReadinessRequirement, Located) {
        let baseName = (name as NSString).lastPathComponent
        let expected = expectedDir.appendingPathComponent(name)
        let located = locate(name, expectedDir: expectedDir, installed: installed,
                             wantDirectory: wantDirectory, allowNested: allowNested)
        let folder = display(expected.deletingLastPathComponent())
        switch located {
        case .here(let url):
            if let bad = validate(url) { return (bad, located) }
            if url.lastPathComponent != baseName, url.lastPathComponent.lowercased() == baseName.lowercased() {
                let renamed = url.deletingLastPathComponent().appendingPathComponent(baseName)
                return (req(id, kind, title, .mismatch,
                            "Named “\(url.lastPathComponent)” but Hypseus looks for “\(baseName)”. That works on a case-insensitive disk, but not on every drive.",
                            blocking: false, fix: .renameFile(from: url, to: renamed), fixLabel: "Rename to \(baseName)",
                            foundAt: url), located)
            }
            return (req(id, kind, title, .ok, "Found at \(display(url))", blocking: blocking, foundAt: url), located)

        case .elsewhere(let url, let fromSelection):
            if let bad = validate(url) {
                var changed = bad
                changed.fromSelection = fromSelection
                return (changed, located)
            }
            let fix: FixAction = placeFix?(url, expected) ?? FixAction.moveFile(from: url, to: expected)
            let message = fromSelection
                ? "Found in your files at \(display(url)). It will be placed in \(folder)."
                : "Found at \(display(url)), but Hypseus looks in \(folder)."
            return (req(id, kind, title, .wrongPlace, message, blocking: blocking, fix: fix,
                        fixLabel: fromSelection ? "Place in \(folder)" : "Move to \(folder)",
                        foundAt: url, fromSelection: fromSelection), located)

        case .nested(let archive, let entry, let fromSelection):
            let message = "It's inside \(archive.lastPathComponent) (a zip within a zip) and has to be taken out and placed in \(folder)."
            return (req(id, kind, title, .wrongPlace, message, blocking: blocking,
                        fix: .extractFromArchive(archive: archive, entry: entry, to: expected),
                        fixLabel: "Extract to \(folder)", foundAt: archive, fromSelection: fromSelection), located)

        case .absent:
            if let custom = absent() { return (custom, located) }
            return (req(id, kind, title, .missing, "Not found. It belongs in \(folder).", blocking: blocking,
                        fix: .provideFile(name: baseName, folder: folder), fixLabel: "Add \(baseName)"), located)
        }
    }

    // MARK: Zip checks

    private func zipProblem(_ url: URL, id: String, kind: RequirementKind, title: String) -> ReadinessRequirement? {
        if ImportFS.isDirectory(url) {
            return req(id, kind, title, .wrongFormat,
                       "“\(url.lastPathComponent)” is an unzipped folder. Hypseus reads the .zip itself, so put the contents back into a single zip file.",
                       foundAt: url)
        }
        if ImportFS.fileSize(url) == 0 {
            return req(id, kind, title, .wrongFormat, "“\(url.lastPathComponent)” is empty (0 bytes). Copy the file again.", foundAt: url)
        }
        if !ImportFS.hasZipMagic(url) {
            if let other = ImportFS.otherArchiveName(url) {
                return req(id, kind, title, .wrongFormat,
                           "“\(url.lastPathComponent)” is a \(other) archive. Hypseus needs a plain .zip: unpack it and zip it again.",
                           foundAt: url)
            }
            return req(id, kind, title, .wrongFormat,
                       "“\(url.lastPathComponent)” isn't a zip archive. It may be damaged or saved in another format.", foundAt: url)
        }
        return nil
    }

    // MARK: Daphne

    private func checkBoardROM(_ rom: String) -> ReadinessRequirement {
        let id = "rom:" + rom.lowercased()
        let title = "Board ROM: \(rom)"
        let dir = layout.romsDir
        let romStem = (rom as NSString).deletingPathExtension.lowercased()
        let (requirement, _) = fileRequirement(
            id: id, kind: .boardROM, title: title, name: rom, expectedDir: dir, installed: install?.romURL,
            validate: { url in self.zipProblem(url, id: id, kind: .boardROM, title: title) },
            absent: {
                if let url = self.assignedURL([.boardROMZip]) {
                    return self.zipProblem(url, id: id, kind: .boardROM, title: title)
                        ?? self.assignedRequirement(id: id, kind: .boardROM, title: title, url: url, expected: dir.appendingPathComponent(rom))
                }
                // A clone set next to the missing parent zip.
                let alternates = Set(self.launch.alternateTypes.map { $0.lowercased() })
                for entry in self.lister.contents(dir) where entry.lowercased().hasSuffix(".zip") {
                    let stem = (entry as NSString).deletingPathExtension.lowercased()
                    if stem != romStem && (alternates.contains(stem) || stem.hasPrefix(romStem + "_")) {
                        return self.req(id, .boardROM, title, .mismatch,
                                        "Found “\(entry)”, but this game loads “\(rom)”. Clone ROM sets need the parent zip too.",
                                        foundAt: dir.appendingPathComponent(entry))
                    }
                }
                return nil
            })
        return requirement
    }

    // MARK: Singe

    private func zipContentProblem(_ url: URL, id: String, title: String) -> ReadinessRequirement? {
        guard let names = zipCache.names(url), !names.isEmpty else { return nil }
        let stem = ((launch.zlua ?? "") as NSString).deletingPathExtension
        let startup = ((launch.usealt?.isEmpty == false ? launch.usealt! : stem) + ".singe").lowercased()
        let hasStartup = names.contains { entry in
            let lower = entry.lowercased()
            return lower == startup || lower.hasSuffix("/" + startup)
        }
        if !hasStartup && !names.contains(where: { $0.lowercased().hasSuffix(".singe") }) {
            return req(id, .scriptZip, title, .mismatch,
                       "“\(url.lastPathComponent)” has no \(startup) script inside, so it looks like the wrong zip for this game.",
                       foundAt: url)
        }
        if !hasStartup {
            return req(id, .scriptZip, title, .mismatch,
                       "“\(url.lastPathComponent)” has scripts, but none named \(startup), which is the one Hypseus starts. It may belong to another game.",
                       foundAt: url)
        }
        return nil
    }

    private func checkSinge() {
        let zipName = launch.zlua ?? ""
        let scriptRel = launch.script ?? ""
        let wantsZip = !zipName.isEmpty
        let wantsScript = !scriptRel.isEmpty
        var zipReq: ReadinessRequirement?
        var scriptReq: ReadinessRequirement?
        var zipURL: URL?

        if wantsZip {
            let id = "zlua:" + zipName.lowercased()
            let title = "Singe script zip: \(zipName)"
            let (requirement, _) = fileRequirement(
                id: id, kind: .scriptZip, title: title, name: zipName, expectedDir: layout.zipDir,
                installed: install?.zluaURL,
                validate: { url in
                    self.zipProblem(url, id: id, kind: .scriptZip, title: title)
                        ?? self.zipContentProblem(url, id: id, title: title)
                },
                absent: {
                    guard let url = self.assignedURL([.scriptZip]) else { return nil }
                    return self.zipProblem(url, id: id, kind: .scriptZip, title: title)
                        ?? self.assignedRequirement(id: id, kind: .scriptZip, title: title, url: url,
                                                    expected: self.layout.zipDir.appendingPathComponent(zipName))
                })
            zipReq = requirement
            if requirement.status == .ok || requirement.status == .mismatch { zipURL = requirement.foundAt }
        }
        if wantsScript, (!wantsZip || zipReq?.status != .ok) {
            let baseName = (scriptRel as NSString).lastPathComponent
            let expectedURL = layout.scriptURL ?? paths.hypseusHome.appendingPathComponent(scriptRel)
            let id = "script:" + scriptRel.lowercased()
            let title = "Singe script: \(baseName)"
            let (requirement, _) = fileRequirement(
                id: id, kind: .singeScript, title: title, name: baseName,
                expectedDir: expectedURL.deletingLastPathComponent(), installed: install?.scriptURL,
                placeFix: { found, expected in
                    // Move the whole script folder when it only sits in the wrong parent.
                    let foundParent = found.deletingLastPathComponent()
                    let expectedParent = expected.deletingLastPathComponent()
                    let structural: Set<String> = [
                        ImportFS.std(self.paths.hypseusHome), ImportFS.std(self.paths.singe),
                        ImportFS.std(self.paths.vldp), ImportFS.std(self.paths.roms), ImportFS.std(self.paths.root)
                    ]
                    if !structural.contains(ImportFS.std(foundParent)),
                       !ImportFS.exists(expectedParent),
                       !self.isSelectionFile(found) {
                        return .moveFile(from: foundParent, to: expectedParent)
                    }
                    return .moveFile(from: found, to: expected)
                },
                absent: {
                    guard let url = self.assignedURL([.singeScript]) else { return nil }
                    return self.assignedRequirement(id: id, kind: .singeScript, title: title, url: url, expected: expectedURL)
                })
            scriptReq = requirement
        }

        // Prefer whichever route works; report the zip when neither does.
        if let zip = zipReq, let script = scriptReq {
            requirements.append(script.status == .ok ? script : zip)
        } else if let zip = zipReq {
            requirements.append(zip)
        } else if let script = scriptReq {
            requirements.append(script)
        } else {
            // The catalog names neither: any .singe the scanner found will do.
            if let url = install?.scriptURL ?? install?.zluaURL {
                requirements.append(req("script:any", .singeScript, "Singe script", .ok, "Found at \(display(url))", foundAt: url))
            } else {
                requirements.append(req("script:any", .singeScript, "Singe script", .missing,
                                        "No .singe script or script zip was found for this game.",
                                        fix: .provideFile(name: "\(launch.vldpFolder).singe", folder: display(paths.singe)),
                                        fixLabel: "Add the script"))
            }
        }

        if game.engine == .singe2 { checkFramework(zipURL: zipURL) }
    }

    private func checkFramework(zipURL: URL?) {
        let id = "framework"
        let title = "Singe 2 Framework"
        // 1. Bundled in the script zip.
        var zipNames: [String]?
        if let zip = zipURL, ImportFS.hasZipMagic(zip) { zipNames = zipCache.names(zip) }
        if let names = zipNames, names.contains(where: { $0.lowercased().contains("framework") }) {
            requirements.append(req(id, .framework, title, .ok, "Bundled inside \(zipURL?.lastPathComponent ?? "the script zip").", foundAt: zipURL))
            return
        }
        // 2. A shared Framework folder.
        let singeDir = layout.frameworkDir.deletingLastPathComponent()
        for candidate in ["Framework", "FrameworkKimmy"] {
            if let hit = lister.find(candidate, in: singeDir), lister.isDirectory(hit) {
                requirements.append(req(id, .framework, title, .ok, "Found at \(display(hit))", foundAt: hit))
                return
            }
        }
        // 3. Unreadable zip: we can't tell, so don't raise a false alarm.
        if zipURL != nil && zipNames == nil {
            notes.append("Couldn't read the script zip's contents, so the Singe 2 Framework wasn't checked.")
            return
        }
        // 4. A Framework folder somewhere else.
        let folder = display(layout.frameworkDir.deletingLastPathComponent())
        if !sourceRoots.isEmpty, let hit = sourceIndex.directory(named: "Framework").first {
            requirements.append(req(id, .framework, title, .wrongPlace,
                                    "Found in your files at \(display(hit)). It will be placed in \(folder).",
                                    fix: .moveFile(from: hit, to: layout.frameworkDir), fixLabel: "Place in \(folder)",
                                    foundAt: hit, fromSelection: true))
            return
        }
        if let hit = libraryIndex.directory(named: "Framework").first(where: { ImportFS.std($0) != ImportFS.std(layout.frameworkDir) }) {
            requirements.append(req(id, .framework, title, .wrongPlace,
                                    "Found at \(display(hit)), but Singe 2 games look in \(folder).",
                                    fix: .moveFile(from: hit, to: layout.frameworkDir), fixLabel: "Move to \(folder)", foundAt: hit))
            return
        }
        if let hit = scriptsIndex.directory(named: "Framework").first {
            requirements.append(req(id, .framework, title, .wrongPlace,
                                    "Your synced script pack has a Framework at \(display(hit)). It can be copied to \(folder).",
                                    fix: .copyFile(from: hit, to: layout.frameworkDir), fixLabel: "Copy to \(folder)", foundAt: hit))
            return
        }
        requirements.append(req(id, .framework, title, .missing,
                                "Singe 2 games need the Framework folder that comes with the script pack. Add it to \(folder).",
                                fix: .provideFile(name: "Framework", folder: folder), fixLabel: "Add the Framework folder"))
    }

    // MARK: Frame file + media

    private struct FrameState {
        var parsed: Framefile?
        var url: URL?              // the frame file that was parsed
        var inPlace = false        // it sits where Hypseus will read it
        var generated = false
    }

    private func generatedFramefile() -> Framefile? {
        let files = game.media.files.filter { $0.lowercased().hasSuffix(".m2v") }
        guard files.count == 1, game.media.files.count == 1 else { return nil }
        let dir = (game.media.dir?.isEmpty == false ? game.media.dir! : ".")
        return Framefile(mediaDirectory: dir, entries: [Framefile.Entry(frame: 0, file: files[0])])
    }

    private func mediaLine(for dir: URL, relativeTo ffDir: URL) -> String {
        if layout.mediaLineIsAbsolute {
            let path = ImportFS.std(dir)
            return path.hasSuffix("/") ? path : path + "/"
        }
        let d = ImportFS.std(dir)
        let f = ImportFS.std(ffDir)
        if d == f { return "." }
        if d.hasPrefix(f + "/") { return String(d.dropFirst(f.count + 1)) + "/" }
        return "."
    }

    private func checkFramefileAndMedia() {
        let expectedFF = layout.framefileURL
        let ffName = expectedFF.lastPathComponent
        let ffDir = expectedFF.deletingLastPathComponent()
        let ffTitle = "Frame file: \(ffName)"
        let ffID = "framefile"
        var state = FrameState()

        let (ffReq, located) = fileRequirement(
            id: ffID, kind: .framefile, title: ffTitle, name: ffName, expectedDir: ffDir,
            installed: install?.framefileURL,
            validate: { url in
                guard let text = ImportFS.readText(url) else {
                    return self.req(ffID, .framefile, ffTitle, .wrongFormat, "“\(url.lastPathComponent)” can't be read.", foundAt: url)
                }
                let parsed = FramefileParser.parse(text)
                if parsed.entries.isEmpty || !parsed.entries.contains(where: { $0.file.lowercased().hasSuffix(".m2v") }) {
                    return self.req(ffID, .framefile, ffTitle, .wrongFormat,
                                    "“\(url.lastPathComponent)” doesn't look like a frame file. It should start with a media folder line, then lines such as “0 \(self.launch.vldpFolder).m2v”.",
                                    foundAt: url)
                }
                state.parsed = parsed
                state.url = url
                if FramefileParser.firstLineIsEntry(text) {
                    let at = self.isSelectionFile(url) ? expectedFF : url
                    return self.req(ffID, .framefile, ffTitle, .mismatch,
                                    "Line 1 of “\(url.lastPathComponent)” is a frame entry. Hypseus reads line 1 as the media folder, so it has to be added.",
                                    fix: .writeFramefile(at: at, mediaDirectory: ".", entries: parsed.entries),
                                    fixLabel: "Add the media folder line", foundAt: url)
                }
                return nil
            },
            absent: {
                // A frame file the identifier recognised in the user's files under another name.
                if let url = self.assignedURL([.framefile]), let text = ImportFS.readText(url) {
                    let parsed = FramefileParser.parse(text)
                    if parsed.entries.contains(where: { $0.file.lowercased().hasSuffix(".m2v") }) {
                        state.parsed = parsed
                        state.url = url
                        return self.assignedRequirement(id: ffID, kind: .framefile, title: ffTitle, url: url, expected: expectedFF)
                    }
                }
                // A differently named frame file next to where it belongs.
                for entry in self.lister.contents(ffDir) where entry.lowercased().hasSuffix(".txt") {
                    let url = ffDir.appendingPathComponent(entry)
                    guard let text = ImportFS.readText(url) else { continue }
                    let parsed = FramefileParser.parse(text)
                    if parsed.entries.contains(where: { $0.file.lowercased().hasSuffix(".m2v") }) {
                        state.parsed = parsed
                        state.url = url
                        state.inPlace = true
                        return self.req(ffID, .framefile, ffTitle, .mismatch,
                                        "Found “\(entry)”, but Hypseus is told to read “\(ffName)”. Rename it.",
                                        fix: .renameFile(from: url, to: expectedFF), fixLabel: "Rename to \(ffName)", foundAt: url)
                    }
                }
                // A single-video disc can have its frame file written for it.
                if let generated = self.generatedFramefile() {
                    state.parsed = generated
                    state.generated = true
                    return self.req(ffID, .framefile, ffTitle, .missing,
                                    "Not found, but this disc has one video, so the frame file can be written for you.",
                                    fix: .writeFramefile(at: expectedFF, mediaDirectory: generated.mediaDirectory, entries: generated.entries),
                                    fixLabel: "Write \(ffName)")
                }
                return nil
            })
        requirements.append(ffReq)
        var ffFromSelection = false
        switch located {
        case .here:
            state.inPlace = true
        case .elsewhere(_, let fromSelection):
            ffFromSelection = fromSelection
        case .nested(_, _, let fromSelection):
            ffFromSelection = fromSelection
        case .absent:
            break
        }
        if ffReq.fromSelection { ffFromSelection = true }

        // Where do the media files live (or will they live)?
        let parsed = state.parsed
        let line = (parsed?.mediaDirectory ?? game.media.dir ?? ".").replacingOccurrences(of: "\\", with: "/")
        let referenced: [String] = parsed?.uniqueFiles ?? game.media.files.filter { $0.lowercased().hasSuffix(".m2v") }
        var mediaBase: URL

        if let parsed = parsed, state.inPlace, !state.generated, let ffURL = state.url {
            let ffFolder = ffURL.deletingLastPathComponent()
            mediaBase = ffFolder
            let resolved = resolveActual(line, under: ffFolder)
            if let dir = resolved, ImportFS.isDirectory(dir) {
                mediaBase = dir
                requirements.append(req("mediadir", .mediaDirectory, "Media folder", .ok, "Videos are read from \(display(dir))", foundAt: dir))
            } else {
                var candidate: URL?
                if let first = referenced.first {
                    candidate = folderHolding(first, near: ffFolder)
                }
                let newDir = candidate ?? ffFolder
                let newLine = mediaLine(for: newDir, relativeTo: ffFolder)
                let why = candidate != nil
                    ? "Your videos are in \(display(newDir))."
                    : "The folder will be created next to the frame file."
                requirements.append(req("mediadir", .mediaDirectory, "Media folder", .mismatch,
                                        "The frame file's first line says “\(parsed.mediaDirectory)”, which doesn't exist here. \(why)",
                                        fix: .writeFramefile(at: ffURL, mediaDirectory: newLine, entries: parsed.entries),
                                        fixLabel: "Point the frame file at \(newLine)", foundAt: ffURL))
                mediaBase = newDir
            }
        } else if let parsed = parsed, !state.generated {
            // The frame file is still in the user's files; it will land next to `expectedFF`.
            mediaBase = ffDir
            let escapes = line.hasPrefix("/") || line.hasPrefix("~") || line.split(separator: "/").contains("..")
            if escapes {
                let newLine = mediaLine(for: ffDir, relativeTo: ffDir)
                requirements.append(req("mediadir", .mediaDirectory, "Media folder", .mismatch,
                                        "The frame file's first line says “\(parsed.mediaDirectory)”, which only works on the computer it came from. It will be rewritten to point at \(display(ffDir)).",
                                        fix: .writeFramefile(at: expectedFF, mediaDirectory: newLine, entries: parsed.entries),
                                        fixLabel: "Rewrite the media folder line", foundAt: state.url, fromSelection: ffFromSelection))
            } else {
                mediaBase = resolveActual(line, under: ffDir) ?? ffDir.appendingPathComponent(line)
                requirements.append(req("mediadir", .mediaDirectory, "Media folder", .ok,
                                        "Videos will go in \(display(mediaBase)), as the frame file says.", foundAt: mediaBase))
            }
        } else {
            mediaBase = resolveActual(line, under: ffDir) ?? ffDir.appendingPathComponent(line)
            if parsed == nil {
                notes.append("Which videos this game needs isn't known until its frame file is in place.")
            }
        }

        revisionFramefile = parsed
        checkMedia(files: referenced, base: mediaBase)
    }

    // MARK: Revisions

    /// Adds the three non-blocking revision rows. Only for Hypseus board games the database knows, and only when
    /// the checker was given a database.
    private func checkRevisions() -> RevisionReport? {
        guard let database = revisions, game.engine == .daphne else { return nil }
        var familyZips = Set<String>()
        if let declared = database.game(launch.gameType) {
            for type in database.types(inFamily: database.canonical(declared).family) {
                familyZips.insert(type.romZip.lowercased())
            }
        }

        // ROM zips: the one the board ROM check found, files the user picked, and family zips in the library.
        var candidates: [RevisionInputs.RomCandidate] = []
        var seen = Set<String>()
        func add(_ url: URL, fromSelection: Bool) {
            let key = ImportFS.std(url)
            if seen.contains(key) || !ImportFS.exists(url) { return }
            seen.insert(key)
            candidates.append(RevisionInputs.RomCandidate(url: url, fromSelection: fromSelection))
        }
        for requirement in requirements where requirement.kind == .boardROM {
            if let url = requirement.foundAt, url.pathExtension.lowercased() == "zip" {
                add(url, fromSelection: requirement.fromSelection)
            }
        }
        for file in assigned where file.kind == .boardROMZip { add(file.url, fromSelection: true) }
        if !sourceRoots.isEmpty {
            for zip in sourceIndex.zips where familyZips.contains(zip.lastPathComponent.lowercased()) {
                add(zip, fromSelection: true)
            }
        }
        for entry in lister.contents(layout.romsDir) where familyZips.contains(entry.lowercased()) {
            add(layout.romsDir.appendingPathComponent(entry), fromSelection: false)
        }

        // Video files, in frame file order, where the video checks found them.
        var source: DiscSource?
        if let parsed = revisionFramefile {
            var parts: [DiscSource.Part] = []
            var used = Set<String>()
            for entry in parsed.entries where entry.file.lowercased().hasSuffix(".m2v") {
                let rel = entry.file.replacingOccurrences(of: "\\", with: "/")
                if used.contains(rel.lowercased()) { continue }
                used.insert(rel.lowercased())
                if let found = requirements.first(where: { $0.id == "video:" + rel.lowercased() }),
                   let url = found.foundAt, url.pathExtension.lowercased() == "m2v", ImportFS.exists(url) {
                    parts.append(DiscSource.Part(startFrame: entry.frame, url: url))
                }
            }
            if !parts.isEmpty { source = DiscSource(parts: parts) }
        }

        var romDirs: [URL] = [layout.romsDir]
        if !romDirs.contains(where: { ImportFS.std($0) == ImportFS.std(paths.roms) }) { romDirs.append(paths.roms) }
        let inputs = RevisionInputs(expectedType: launch.gameType, launchFlags: launchFlags + launch.extraArgs,
                                    romCandidates: candidates, romDirectories: romDirs, disc: source)
        guard let report = RevisionAnalyzer(database: database).report(gameID: game.id, inputs: inputs) else { return nil }

        func status(_ level: RevisionLevel) -> RequirementStatus {
            switch level {
            case .ok: return .ok
            case .mismatch: return .mismatch
            case .unknown: return .unknown
            }
        }
        requirements.append(req("rev:rom", .revision, "ROM revision", status(report.romStatus.level),
                                report.romStatus.message, blocking: false))
        requirements.append(req("rev:disc", .revision, "Disc revision", status(report.discStatus.level),
                                report.discStatus.message, blocking: false))
        let agreeMessage = report.advice.isEmpty
            ? report.verdict.reason
            : report.verdict.reason + " " + report.advice.joined(separator: " ")
        requirements.append(req("rev:agree", .revision, "ROM and disc agree", status(report.verdict.level),
                                agreeMessage, blocking: false))
        return report
    }

    /// The folder that holds `relative` (a file name, maybe with subfolders), searching near the frame file first.
    private func folderHolding(_ relative: String, near ffFolder: URL) -> URL? {
        let cleaned = relative.replacingOccurrences(of: "\\", with: "/")
        let comps = cleaned.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        guard let base = comps.last else { return nil }
        if let direct = resolveActual(cleaned, under: ffFolder), ImportFS.exists(direct) {
            return ffFolder
        }
        for url in libraryIndex.file(named: base) {
            // Peel the relative sub-folders off the found path to get the media folder.
            var folder = url.deletingLastPathComponent()
            var matches = true
            for comp in comps.dropLast().reversed() {
                if folder.lastPathComponent.lowercased() == comp.lowercased() {
                    folder = folder.deletingLastPathComponent()
                } else {
                    matches = false
                    break
                }
            }
            if matches { return folder }
        }
        return nil
    }

    private func checkMedia(files: [String], base: URL) {
        var foreignVideoFor: [String: URL] = [:]
        var referencedLower = Set<String>()

        for file in files {
            let rel = file.replacingOccurrences(of: "\\", with: "/")
            let baseName = (rel as NSString).lastPathComponent
            referencedLower.insert(baseName.lowercased())
            let stemRel = (rel as NSString).deletingPathExtension
            let expectedVideo = base.appendingPathComponent(rel)
            let expectedAudio = base.appendingPathComponent(stemRel + ".ogg")
            let videoID = "video:" + rel.lowercased()
            let audioID = "audio:" + rel.lowercased()
            let audioMissing = resolveActual(stemRel + ".ogg", under: base) == nil
            let audioLeaf = ((stemRel + ".ogg") as NSString).lastPathComponent

            // Video
            let (videoReq, _) = fileRequirement(
                id: videoID, kind: .video, title: rel, name: rel, expectedDir: base,
                validate: { url in self.videoProblem(url, id: videoID, title: rel, expectedAudio: expectedAudio) },
                absent: {
                    guard let foreign = self.foreignAlternative(stem: stemRel, base: base, video: true) else { return nil }
                    foreignVideoFor[stemRel.lowercased()] = foreign
                    let job = ConversionJob(source: foreign, videoOutput: expectedVideo, audioOutput: nil)
                    let example = FFmpegCommands.shellExample(for: job)
                    return self.req(videoID, .video, rel, .wrongFormat,
                                    "Found “\(foreign.lastPathComponent)”, but Hypseus plays MPEG-2 elementary streams (.m2v). It can be converted with ffmpeg, for example:\n\(example)",
                                    fix: .convert(job), fixLabel: "Convert to \((rel as NSString).lastPathComponent)",
                                    foundAt: foreign, fromSelection: self.isSelectionFile(foreign), example: example)
                })
            requirements.append(videoReq)

            // Audio (the game plays silently without it, so this never blocks)
            let (audioReq, _) = fileRequirement(
                id: audioID, kind: .audio, title: stemRel + ".ogg", name: stemRel + ".ogg", expectedDir: base,
                blocking: false,
                validate: { url in self.audioProblem(url, id: audioID, title: stemRel + ".ogg") },
                absent: {
                    var source: URL?
                    if let foreign = foreignVideoFor[stemRel.lowercased()] {
                        source = foreign
                    } else if let audioFile = self.foreignAlternative(stem: stemRel, base: base, video: false) {
                        source = audioFile
                    }
                    guard let src = source, audioMissing else { return nil }
                    let job = ConversionJob(source: src, videoOutput: nil, audioOutput: expectedAudio)
                    let example = FFmpegCommands.shellExample(for: job)
                    return self.req(audioID, .audio, stemRel + ".ogg", .wrongFormat,
                                    "No .ogg audio track. It can be made from “\(src.lastPathComponent)” with ffmpeg:\n\(example)",
                                    blocking: false, fix: .convert(job), fixLabel: "Make \(audioLeaf)",
                                    foundAt: src, fromSelection: self.isSelectionFile(src), example: example)
                })
            var audio = audioReq
            if audio.status == .missing {
                audio.message = "No audio track “\(audioLeaf)”. The game will play silently without it."
            }
            requirements.append(audio)
        }

        // Mixed-up names: videos in the folder that nothing refers to.
        let missingVideos = requirements.indices.filter { requirements[$0].kind == .video && requirements[$0].status == .missing }
        if !missingVideos.isEmpty {
            let unreferenced = lister.contents(base).filter {
                $0.lowercased().hasSuffix(".m2v") && !referencedLower.contains($0.lowercased())
            }
            if missingVideos.count == 1 && unreferenced.count == 1 {
                let idx = missingVideos[0]
                let found = base.appendingPathComponent(unreferenced[0])
                let wanted = base.appendingPathComponent(requirements[idx].title)
                requirements[idx].status = .mismatch
                requirements[idx].message = "There's a video called “\(unreferenced[0])” here, but the frame file asks for “\(requirements[idx].title)”. If it's the same disc, rename it."
                requirements[idx].fix = FixAction.renameFile(from: found, to: wanted)
                requirements[idx].fixLabel = "Rename to \(requirements[idx].title)"
                requirements[idx].foundAt = found
            } else if !unreferenced.isEmpty {
                notes.append("These videos aren't named in the frame file: \(unreferenced.joined(separator: ", ")). If they belong to this game, rename them to match.")
            }
        }
    }

    private func videoProblem(_ url: URL, id: String, title: String, expectedAudio: URL) -> ReadinessRequirement? {
        if ImportFS.fileSize(url) == 0 {
            return req(id, .video, title, .wrongFormat, "“\(url.lastPathComponent)” is empty (0 bytes). Copy the file again.", foundAt: url)
        }
        if ImportFS.isOggHeader(ImportFS.header(of: url, count: 4)) {
            let renameOK = !ImportFS.existsOrIsLink(expectedAudio)
            return req(id, .video, title, .mismatch,
                       "“\(url.lastPathComponent)” is actually an audio (Ogg) file with a video name. The video and audio names look mixed up.",
                       fix: renameOK ? FixAction.renameFile(from: url, to: expectedAudio) : nil,
                       fixLabel: renameOK ? "Rename to \(expectedAudio.lastPathComponent)" : nil, foundAt: url)
        }
        return nil
    }

    private func audioProblem(_ url: URL, id: String, title: String) -> ReadinessRequirement? {
        if ImportFS.fileSize(url) == 0 {
            return req(id, .audio, title, .wrongFormat, "“\(url.lastPathComponent)” is empty (0 bytes).", blocking: false, foundAt: url)
        }
        if ImportFS.isMPEGVideoHeader(ImportFS.header(of: url, count: 4)) {
            return req(id, .audio, title, .mismatch,
                       "“\(url.lastPathComponent)” is a video stream with an audio name. The video and audio names look mixed up.",
                       blocking: false, foundAt: url)
        }
        return nil
    }

    /// Same-named video (or audio) in a format Hypseus can't read.
    private func foreignAlternative(stem: String, base: URL, video: Bool) -> URL? {
        let extensions = video ? MediaFormats.foreignVideoExtensions.sorted() : MediaFormats.foreignAudioExtensions.sorted()
        let leaf = (stem as NSString).lastPathComponent
        for ext in extensions {
            if let hit = resolveActual(stem + "." + ext, under: base), ImportFS.exists(hit), !ImportFS.isDirectory(hit) { return hit }
        }
        if !sourceRoots.isEmpty {
            for ext in extensions {
                if let hit = sourceIndex.file(named: leaf + "." + ext).first { return hit }
            }
        }
        for ext in extensions {
            if let hit = libraryIndex.file(named: leaf + "." + ext).first { return hit }
        }
        return nil
    }
}
