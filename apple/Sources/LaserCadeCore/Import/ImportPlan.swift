import Foundation

public struct PlanStep: Identifiable, Hashable, Sendable {
    public enum Role: String, Hashable, Sendable {
        case boardROM, scriptZip, singeScript, framework, framefile, video, audio, mediaDirectory

        var order: Int {
            switch self {
            case .boardROM: return 0
            case .scriptZip: return 1
            case .singeScript: return 2
            case .framework: return 3
            case .framefile: return 4
            case .video: return 5
            case .audio: return 6
            case .mediaDirectory: return 7
            }
        }
    }

    public enum Operation: Hashable, Sendable {
        case transfer(source: URL, mode: ImportService.Mode)
        case extract(archive: URL, entry: String)
        case writeFramefile(mediaDirectory: String, entries: [Framefile.Entry])
        case convert(ConversionJob)
    }

    public var id: String
    public var role: Role
    public var operation: Operation
    public var destination: URL
    /// Replace what is already at `destination` instead of skipping it.
    public var replacesExisting: Bool
    public var destinationExists: Bool
    public var title: String
    public var detail: String
    public var sizeBytes: Int64

    public init(id: String, role: Role, operation: Operation, destination: URL, replacesExisting: Bool,
                destinationExists: Bool, title: String, detail: String, sizeBytes: Int64) {
        self.id = id
        self.role = role
        self.operation = operation
        self.destination = destination
        self.replacesExisting = replacesExisting
        self.destinationExists = destinationExists
        self.title = title
        self.detail = detail
        self.sizeBytes = sizeBytes
    }

    public var willSkip: Bool { destinationExists && !replacesExisting }

    public var needsFFmpeg: Bool {
        if case .convert = operation { return true }
        return false
    }
}

public struct ImportPlan: Hashable, Sendable {
    public var gameID: String
    public var target: PlacementTarget
    public var mode: ImportService.Mode
    public var steps: [PlanStep]
    /// Requirements that still need files from the user after this plan runs.
    public var unresolved: [ReadinessRequirement]
    public var warnings: [String]

    public init(gameID: String, target: PlacementTarget, mode: ImportService.Mode, steps: [PlanStep] = [],
                unresolved: [ReadinessRequirement] = [], warnings: [String] = []) {
        self.gameID = gameID
        self.target = target
        self.mode = mode
        self.steps = steps
        self.unresolved = unresolved
        self.warnings = warnings
    }

    public var activeSteps: [PlanStep] { steps.filter { !$0.willSkip } }
    public var isEmpty: Bool { activeSteps.isEmpty }
    public var needsFFmpeg: Bool { activeSteps.contains { $0.needsFFmpeg } }
    public var totalBytes: Int64 { activeSteps.reduce(0) { $0 + $1.sizeBytes } }
}

/// Turns a readiness report (computed with the user's files as `sourceRoots`) into concrete steps.
public struct ImportPlanner: Sendable {
    public let paths: LibraryPaths
    public let mode: ImportService.Mode
    public let sourceRoots: [URL]
    public let overwrite: Bool

    public init(paths: LibraryPaths, mode: ImportService.Mode = .copy, sourceRoots: [URL] = [], overwrite: Bool = false) {
        self.paths = paths
        self.mode = mode
        self.sourceRoots = sourceRoots
        self.overwrite = overwrite
    }

    private func isSelection(_ url: URL) -> Bool {
        return sourceRoots.contains { ImportFS.isUnder(url, $0) }
    }

    private func display(_ url: URL) -> String {
        let p = ImportFS.std(url)
        let root = ImportFS.std(paths.root)
        if p.hasPrefix(root + "/") { return paths.root.lastPathComponent + "/" + String(p.dropFirst(root.count + 1)) }
        let home = NSHomeDirectory()
        if p.hasPrefix(home + "/") { return "~/" + String(p.dropFirst(home.count + 1)) }
        return p
    }

    private func role(for kind: RequirementKind) -> PlanStep.Role {
        switch kind {
        case .boardROM: return .boardROM
        case .scriptZip: return .scriptZip
        case .singeScript: return .singeScript
        case .framework: return .framework
        case .framefile: return .framefile
        case .mediaDirectory: return .mediaDirectory
        case .video: return .video
        case .audio: return .audio
        case .revision: return .mediaDirectory   // never planned: revision rows have no fix
        }
    }

    private func exists(_ url: URL, source: URL?, mode: ImportService.Mode?) -> Bool {
        // A case-only rename on a case-insensitive disk sees its own destination.
        if let source = source, mode == .move,
           ImportFS.std(source).lowercased() == ImportFS.std(url).lowercased(),
           ImportFS.std(source) != ImportFS.std(url) {
            return false
        }
        return ImportFS.existsOrIsLink(url)
    }

    private func bytes(_ url: URL) -> Int64 {
        if ImportFS.isDirectory(url) { return 0 }
        return ImportFS.fileSize(url)
    }

    /// All fixes that move, copy, extract, write or convert, in a sensible order.
    public func plan(for readiness: GameReadiness, target: PlacementTarget = .library) -> ImportPlan {
        return build(from: readiness.problems, gameID: readiness.gameID, target: target, safeOnly: false)
    }

    /// Only fixes inside the library (rename, repoint a frame file, tidy a stray file). Never touches
    /// the user's own files and never runs ffmpeg.
    public func repairPlan(for readiness: GameReadiness, target: PlacementTarget = .library) -> ImportPlan {
        return build(from: readiness.problems.filter { $0.isSafeAutoRepair }, gameID: readiness.gameID,
                     target: target, safeOnly: true)
    }

    private func build(from problems: [ReadinessRequirement], gameID: String, target: PlacementTarget,
                       safeOnly: Bool) -> ImportPlan {
        var steps: [PlanStep] = []
        var unresolved: [ReadinessRequirement] = []
        var seen = Set<String>()
        var conversions: [String: (job: ConversionJob, role: PlanStep.Role)] = [:]
        var conversionOrder: [String] = []

        func append(_ step: PlanStep) {
            let key = step.id.lowercased()
            if seen.contains(key) { return }
            seen.insert(key)
            steps.append(step)
        }

        for requirement in problems where requirement.kind != .revision {
            guard let fix = requirement.fix else {
                unresolved.append(requirement)
                continue
            }
            let stepRole = role(for: requirement.kind)
            switch fix {
            case .provideFile:
                unresolved.append(requirement)

            case .moveFile(let from, let to):
                let fromUser = isSelection(from)
                let useMode: ImportService.Mode = fromUser ? mode : .move
                append(transferStep(role: stepRole, from: from, to: to, mode: useMode))

            case .copyFile(let from, let to):
                append(transferStep(role: stepRole, from: from, to: to, mode: .copy))

            case .renameFile(let from, let to):
                append(transferStep(role: stepRole, from: from, to: to, mode: .move, renaming: true))

            case .extractFromArchive(let archive, let entry, let to):
                let skip = ImportFS.existsOrIsLink(to)
                append(PlanStep(id: "extract:" + ImportFS.std(to), role: stepRole,
                                operation: .extract(archive: archive, entry: entry), destination: to,
                                replacesExisting: overwrite, destinationExists: skip,
                                title: "Extract \(to.lastPathComponent)",
                                detail: "\(archive.lastPathComponent) → \(display(to))", sizeBytes: bytes(archive)))

            case .writeFramefile(let at, let mediaDirectory, let entries):
                append(PlanStep(id: "write:" + ImportFS.std(at), role: stepRole == .framefile ? .framefile : .mediaDirectory,
                                operation: .writeFramefile(mediaDirectory: mediaDirectory, entries: entries),
                                destination: at, replacesExisting: true,
                                destinationExists: ImportFS.existsOrIsLink(at),
                                title: ImportFS.existsOrIsLink(at) ? "Update \(at.lastPathComponent)" : "Write \(at.lastPathComponent)",
                                detail: "Media folder: \(mediaDirectory)", sizeBytes: 0))

            case .convert(let job):
                let key = ImportFS.std(job.source)
                if var existing = conversions[key] {
                    if existing.job.videoOutput == nil { existing.job.videoOutput = job.videoOutput }
                    if existing.job.audioOutput == nil { existing.job.audioOutput = job.audioOutput }
                    conversions[key] = existing
                } else {
                    conversions[key] = (job: job, role: stepRole)
                    conversionOrder.append(key)
                }
            }
        }

        for key in conversionOrder {
            guard let entry = conversions[key] else { continue }
            let job = entry.job
            let outputs = [job.videoOutput, job.audioOutput].compactMap { $0 }
            guard let first = outputs.first else { continue }
            let allExist = outputs.allSatisfy { ImportFS.existsOrIsLink($0) }
            let names = outputs.map { $0.lastPathComponent }.joined(separator: " + ")
            append(PlanStep(id: "convert:" + key, role: entry.role == .audio ? .audio : .video,
                            operation: .convert(job), destination: first, replacesExisting: overwrite,
                            destinationExists: allExist, title: "Convert \(job.source.lastPathComponent)",
                            detail: "→ \(names)", sizeBytes: bytes(job.source)))
        }

        steps.sort { a, b in
            if a.role.order != b.role.order { return a.role.order < b.role.order }
            return a.destination.path < b.destination.path
        }

        var warnings: [String] = []
        let activeTransfers = steps.filter { step in
            if case .transfer(let source, _) = step.operation { return isSelection(source) }
            return false
        }
        if !activeTransfers.isEmpty {
            if mode == .move && !safeOnly {
                warnings.append("Move takes your originals out of the folders they're in now.")
            }
            if mode == .symlink && target.isExternal {
                warnings.append("Links only work on this Mac. For a console or another computer, copy the files instead.")
            }
        }
        return ImportPlan(gameID: gameID, target: target, mode: mode, steps: steps, unresolved: unresolved, warnings: warnings)
    }

    private func transferStep(role: PlanStep.Role, from: URL, to: URL, mode useMode: ImportService.Mode,
                              renaming: Bool = false) -> PlanStep {
        let verb: String
        switch useMode {
        case .copy: verb = "Copy"
        case .move: verb = renaming ? "Rename" : "Move"
        case .symlink: verb = "Link"
        }
        let skip = exists(to, source: from, mode: useMode)
        let size = useMode == .move ? 0 : bytes(from)
        return PlanStep(id: "transfer:" + ImportFS.std(to), role: role,
                        operation: .transfer(source: from, mode: useMode), destination: to,
                        replacesExisting: overwrite, destinationExists: skip,
                        title: "\(verb) \(from.lastPathComponent)",
                        detail: renaming ? "→ \(to.lastPathComponent)" : "\(display(from)) → \(display(to))",
                        sizeBytes: size)
    }
}
