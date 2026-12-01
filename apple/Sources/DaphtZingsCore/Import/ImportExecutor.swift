import Foundation

public struct ExecutionProgress: Sendable, Hashable {
    /// 0...1 over the whole plan.
    public var fraction: Double
    public var stepIndex: Int
    public var stepCount: Int
    public var label: String

    public init(fraction: Double, stepIndex: Int, stepCount: Int, label: String) {
        self.fraction = fraction
        self.stepIndex = stepIndex
        self.stepCount = stepCount
        self.label = label
    }
}

public struct StepResult: Identifiable, Hashable, Sendable {
    public enum Outcome: Hashable, Sendable {
        case done
        case alreadyThere
        case skippedExists
        case skippedNoFFmpeg(example: String)
        case failed(String)
        case cancelled
    }

    public var step: PlanStep
    public var outcome: Outcome
    public var id: String { step.id }

    public init(step: PlanStep, outcome: Outcome) {
        self.step = step
        self.outcome = outcome
    }

    public var isSuccess: Bool {
        switch outcome {
        case .done, .alreadyThere: return true
        default: return false
        }
    }
}

public struct ExecutionReport: Sendable {
    public var results: [StepResult]
    public var wasCancelled: Bool

    public init(results: [StepResult] = [], wasCancelled: Bool = false) {
        self.results = results
        self.wasCancelled = wasCancelled
    }

    public var succeeded: Int { results.filter { $0.isSuccess }.count }
    public var failed: [StepResult] {
        results.filter { result in
            if case .failed = result.outcome { return true }
            return false
        }
    }
    public var skippedForFFmpeg: [StepResult] {
        results.filter { result in
            if case .skippedNoFFmpeg = result.outcome { return true }
            return false
        }
    }
    public var skippedExisting: [StepResult] {
        results.filter { result in
            if case .skippedExists = result.outcome { return true }
            return false
        }
    }
}

/// Runs an `ImportPlan`. Blocking: call it from a background task.
public struct ImportExecutor: Sendable {
    public let paths: LibraryPaths
    public let ffmpeg: URL?

    public init(paths: LibraryPaths, ffmpeg: URL? = nil) {
        self.paths = paths
        self.ffmpeg = ffmpeg
    }

    public func execute(_ plan: ImportPlan,
                        cancellation: OperationCancellation = OperationCancellation(),
                        progress: @escaping @Sendable (ExecutionProgress) -> Void = { _ in }) -> ExecutionReport {
        let steps = plan.steps
        let totalBytes = max(steps.reduce(Int64(0)) { $0 + max($1.sizeBytes, 1) }, 1)
        var doneBytes: Int64 = 0
        var results: [StepResult] = []
        var cancelled = false

        for (index, step) in steps.enumerated() {
            if cancellation.isCancelled {
                cancelled = true
                results.append(StepResult(step: step, outcome: .cancelled))
                continue
            }
            let weight = max(step.sizeBytes, 1)
            let baseBytes = doneBytes
            let report: @Sendable (Double, String) -> Void = { inner, label in
                let value = (Double(baseBytes) + inner * Double(weight)) / Double(totalBytes)
                progress(ExecutionProgress(fraction: min(max(value, 0), 1), stepIndex: index,
                                           stepCount: steps.count, label: label))
            }
            report(0, step.title)
            let outcome = run(step, cancellation: cancellation, report: report)
            if case .cancelled = outcome { cancelled = true }
            results.append(StepResult(step: step, outcome: outcome))
            doneBytes += weight
            report(1, step.title)
        }
        return ExecutionReport(results: results, wasCancelled: cancelled)
    }

    // MARK: Steps

    private func run(_ step: PlanStep, cancellation: OperationCancellation,
                     report: @escaping @Sendable (Double, String) -> Void) -> StepResult.Outcome {
        let fm = FileManager.default
        switch step.operation {
        case .transfer(let source, let mode):
            return transfer(source: source, to: step.destination, mode: mode, replace: step.replacesExisting)

        case .extract(let archive, let entry):
            if ImportFS.existsOrIsLink(step.destination) && !step.replacesExisting { return .skippedExists }
            let temp = fm.temporaryDirectory.appendingPathComponent("daphtzings-extract-\(UUID().uuidString)", isDirectory: true)
            defer { try? fm.removeItem(at: temp) }
            do {
                try fm.createDirectory(at: temp, withIntermediateDirectories: true)
                try runTool("/usr/bin/unzip", ["-o", "-q", archive.path, ImportExecutor.escapeUnzipPattern(entry), "-d", temp.path])
                let extracted = temp.appendingPathComponent(entry)
                guard ImportFS.exists(extracted) else { return .failed("“\(entry)” wasn't in \(archive.lastPathComponent).") }
                try fm.createDirectory(at: step.destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                if ImportFS.existsOrIsLink(step.destination) { try fm.removeItem(at: step.destination) }
                try fm.moveItem(at: extracted, to: step.destination)
                return .done
            } catch {
                return .failed(error.localizedDescription)
            }

        case .writeFramefile(let mediaDirectory, let entries):
            do {
                try fm.createDirectory(at: step.destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                let text = Framefile(mediaDirectory: mediaDirectory, entries: entries).rendered()
                try text.write(to: step.destination, atomically: true, encoding: .utf8)
                return .done
            } catch {
                return .failed("Couldn't write \(step.destination.lastPathComponent): \(error.localizedDescription)")
            }

        case .convert(let job):
            let outputs = [job.videoOutput, job.audioOutput].compactMap { $0 }
            if !step.replacesExisting && outputs.allSatisfy({ ImportFS.existsOrIsLink($0) }) { return .skippedExists }
            guard let ffmpeg = ffmpeg else {
                return .skippedNoFFmpeg(example: FFmpegCommands.shellExample(for: job))
            }
            var pending = job
            if !step.replacesExisting {
                // Don't redo an output that is already there.
                if let v = pending.videoOutput, ImportFS.existsOrIsLink(v) { pending.videoOutput = nil }
                if let a = pending.audioOutput, ImportFS.existsOrIsLink(a) { pending.audioOutput = nil }
            }
            do {
                try FFmpegRunner(executable: ffmpeg).run(pending, cancellation: cancellation) { p in
                    report(p.fraction ?? 0, p.label)
                }
                return .done
            } catch ConversionError.cancelled {
                return .cancelled
            } catch {
                return .failed(error.localizedDescription)
            }
        }
    }

    private func transfer(source: URL, to destination: URL, mode: ImportService.Mode, replace: Bool) -> StepResult.Outcome {
        let fm = FileManager.default
        let src = ImportFS.std(source)
        let dst = ImportFS.std(destination)
        guard ImportFS.existsOrIsLink(source) else { return .failed("“\(source.lastPathComponent)” isn't there any more.") }
        if src == dst { return .alreadyThere }
        do {
            try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)

            // Case-only rename (Lair.zip → lair.zip) on a case-insensitive disk.
            if mode == .move && src.lowercased() == dst.lowercased() {
                let hop = destination.deletingLastPathComponent()
                    .appendingPathComponent(".daphtzings-rename-\(UUID().uuidString)")
                try fm.moveItem(at: source, to: hop)
                do {
                    try fm.moveItem(at: hop, to: destination)
                } catch {
                    try? fm.moveItem(at: hop, to: source)
                    throw error
                }
                return .done
            }

            if ImportFS.existsOrIsLink(destination) {
                if !replace { return .skippedExists }
                try fm.removeItem(at: destination)
            }
            switch mode {
            case .copy: try fm.copyItem(at: source, to: destination)
            case .move: try fm.moveItem(at: source, to: destination)
            case .symlink: try fm.createSymbolicLink(at: destination, withDestinationURL: source)
            }
            return .done
        } catch {
            return .failed("Couldn't place \(source.lastPathComponent): \(error.localizedDescription)")
        }
    }

    /// unzip treats `[ ] * ? \` as wildcards; escape them so the entry is matched literally.
    static func escapeUnzipPattern(_ entry: String) -> String {
        var out = ""
        for ch in entry {
            if "[]*?\\".contains(ch) { out.append("\\") }
            out.append(ch)
        }
        return out
    }
}
