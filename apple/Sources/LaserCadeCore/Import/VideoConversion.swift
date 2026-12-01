import Foundation

/// One ffmpeg job: turns a video in some other container into `.m2v`, and/or an audio source into `.ogg`.
public struct ConversionJob: Hashable, Sendable {
    public var source: URL
    public var videoOutput: URL?
    public var audioOutput: URL?

    public init(source: URL, videoOutput: URL? = nil, audioOutput: URL? = nil) {
        self.source = source
        self.videoOutput = videoOutput
        self.audioOutput = audioOutput
    }
}

public enum FFmpegCommands {
    /// ffmpeg arguments (without the executable) that write an MPEG-2 elementary stream.
    public static func videoArguments(source: URL, output: URL) -> [String] {
        var args: [String] = ["-y", "-i", source.path, "-an"]
        if MediaFormats.mpeg2Containers.contains(source.pathExtension.lowercased()) {
            args += ["-c:v", "copy"]
        } else {
            args += ["-c:v", "mpeg2video", "-q:v", "2"]
        }
        args += ["-f", "mpeg2video", output.path]
        return args
    }

    /// ffmpeg arguments (without the executable) that write an Ogg Vorbis audio file.
    public static func audioArguments(source: URL, output: URL) -> [String] {
        return ["-y", "-i", source.path, "-vn", "-c:a", "libvorbis", "-q:a", "5", "-f", "ogg", output.path]
    }

    /// Copy-and-paste Terminal example for a job (one command per output).
    public static func shellExample(for job: ConversionJob) -> String {
        var lines: [String] = []
        if let video = job.videoOutput {
            lines.append((["ffmpeg"] + videoArguments(source: job.source, output: video)).map(quote).joined(separator: " "))
        }
        if let audio = job.audioOutput {
            lines.append((["ffmpeg"] + audioArguments(source: job.source, output: audio)).map(quote).joined(separator: " "))
        }
        return lines.joined(separator: "\n")
    }

    static func quote(_ s: String) -> String {
        let safe = s.unicodeScalars.allSatisfy { scalar in
            (scalar.value >= 48 && scalar.value <= 57) || (scalar.value >= 65 && scalar.value <= 90)
                || (scalar.value >= 97 && scalar.value <= 122) || "/._-:=+,".unicodeScalars.contains(scalar)
        }
        if safe && !s.isEmpty { return s }
        return "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
}

public enum FFmpegLocator {
    /// Looks for an ffmpeg binary in the usual places and on `PATH`. Returns nil when there is none.
    public static func find(extraDirectories: [String] = []) -> URL? {
        var dirs = extraDirectories + ["/opt/homebrew/bin", "/usr/local/bin", "/opt/local/bin", "/usr/bin"]
        if let path = ProcessInfo.processInfo.environment["PATH"] {
            dirs += path.split(separator: ":").map(String.init)
        }
        var seen = Set<String>()
        for dir in dirs where !dir.isEmpty && !seen.contains(dir) {
            seen.insert(dir)
            let candidate = (dir as NSString).appendingPathComponent("ffmpeg")
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: candidate, isDirectory: &isDir), !isDir.boolValue,
               FileManager.default.isExecutableFile(atPath: candidate) {
                return URL(fileURLWithPath: candidate)
            }
        }
        return nil
    }
}

/// Thread-safe cancel switch shared between the UI and a background import/convert run.
public final class OperationCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    private var process: Process?

    public init() {}

    public var isCancelled: Bool {
        lock.lock(); defer { lock.unlock() }
        return cancelled
    }

    public func cancel() {
        lock.lock()
        cancelled = true
        let running = process
        lock.unlock()
        if let running = running, running.isRunning { running.terminate() }
    }

    func attach(_ p: Process) {
        lock.lock()
        process = p
        lock.unlock()
    }

    func detach() {
        lock.lock()
        process = nil
        lock.unlock()
    }
}

public struct ConversionProgress: Sendable, Hashable {
    /// 0...1 when ffmpeg reported a duration, otherwise nil.
    public var fraction: Double?
    public var label: String

    public init(fraction: Double?, label: String) {
        self.fraction = fraction
        self.label = label
    }
}

public enum ConversionError: Error, LocalizedError, Sendable {
    case cancelled
    case failed(String)

    public var errorDescription: String? {
        switch self {
        case .cancelled: return "Conversion cancelled."
        case .failed(let tail): return "ffmpeg failed: \(tail)"
        }
    }
}

/// Runs ffmpeg through `Process`. Blocking: call it from a background task.
public struct FFmpegRunner: Sendable {
    public let executable: URL

    public init(executable: URL) {
        self.executable = executable
    }

    public func run(_ job: ConversionJob,
                    cancellation: OperationCancellation,
                    progress: @escaping @Sendable (ConversionProgress) -> Void) throws {
        let fm = FileManager.default
        if let video = job.videoOutput {
            try fm.createDirectory(at: video.deletingLastPathComponent(), withIntermediateDirectories: true)
            try runOne(FFmpegCommands.videoArguments(source: job.source, output: video), output: video,
                       label: "Converting video: \(job.source.lastPathComponent)",
                       cancellation: cancellation, progress: progress)
        }
        if let audio = job.audioOutput {
            try fm.createDirectory(at: audio.deletingLastPathComponent(), withIntermediateDirectories: true)
            try runOne(FFmpegCommands.audioArguments(source: job.source, output: audio), output: audio,
                       label: "Converting audio: \(job.source.lastPathComponent)",
                       cancellation: cancellation, progress: progress)
        }
    }

    private func runOne(_ arguments: [String], output: URL, label: String,
                        cancellation: OperationCancellation,
                        progress: @escaping @Sendable (ConversionProgress) -> Void) throws {
        if cancellation.isCancelled { throw ConversionError.cancelled }
        let fm = FileManager.default
        // Write to a temporary name so a half-finished file is never mistaken for a good one.
        let partial = output.deletingLastPathComponent().appendingPathComponent(output.lastPathComponent + ".partial")
        try? fm.removeItem(at: partial)
        var args = arguments
        if let last = args.indices.last { args[last] = partial.path }

        let process = Process()
        process.executableURL = executable
        process.arguments = ["-hide_banner", "-nostdin", "-progress", "pipe:1", "-nostats"] + args
        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        let state = FFmpegProgressState()
        errPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            state.consumeError(data)
        }
        outPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            if let fraction = state.consumeOutput(data) {
                progress(ConversionProgress(fraction: fraction, label: label))
            }
        }

        cancellation.attach(process)
        defer { cancellation.detach() }
        progress(ConversionProgress(fraction: nil, label: label))
        do {
            try process.run()
        } catch {
            errPipe.fileHandleForReading.readabilityHandler = nil
            outPipe.fileHandleForReading.readabilityHandler = nil
            throw ConversionError.failed(error.localizedDescription)
        }
        // A cancel that arrived before the process existed.
        if cancellation.isCancelled { process.terminate() }
        process.waitUntilExit()
        errPipe.fileHandleForReading.readabilityHandler = nil
        outPipe.fileHandleForReading.readabilityHandler = nil

        if cancellation.isCancelled {
            try? fm.removeItem(at: partial)
            throw ConversionError.cancelled
        }
        guard process.terminationStatus == 0 else {
            try? fm.removeItem(at: partial)
            throw ConversionError.failed(state.errorTail())
        }
        try? fm.removeItem(at: output)
        try fm.moveItem(at: partial, to: output)
        progress(ConversionProgress(fraction: 1, label: label))
    }
}

/// Parses ffmpeg's `-progress` stream and stderr. Shared between pipe handler threads.
final class FFmpegProgressState: @unchecked Sendable {
    private let lock = NSLock()
    private var duration: Double?
    private var errText = ""
    private var outBuffer = ""

    func consumeError(_ data: Data) {
        let text = String(decoding: data, as: UTF8.self)
        lock.lock()
        errText += text
        if errText.count > 8000 { errText = String(errText.suffix(4000)) }
        if duration == nil, let found = FFmpegProgressState.parseDuration(errText) { duration = found }
        lock.unlock()
    }

    /// Returns a fraction when the chunk held an `out_time_us` line and a duration is known.
    func consumeOutput(_ data: Data) -> Double? {
        let text = String(decoding: data, as: UTF8.self)
        lock.lock()
        defer { lock.unlock() }
        outBuffer += text
        var latest: Double?
        while let newline = outBuffer.firstIndex(of: "\n") {
            let line = String(outBuffer[outBuffer.startIndex..<newline])
            outBuffer.removeSubrange(outBuffer.startIndex...newline)
            if line.hasPrefix("out_time_us="), let micro = Double(line.dropFirst("out_time_us=".count)),
               let total = duration, total > 0 {
                latest = min(max(micro / 1_000_000 / total, 0), 1)
            }
        }
        return latest
    }

    func errorTail() -> String {
        lock.lock(); defer { lock.unlock() }
        return String(errText.suffix(400)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func parseDuration(_ text: String) -> Double? {
        guard let range = text.range(of: "Duration: ") else { return nil }
        let rest = text[range.upperBound...]
        let stamp = rest.prefix(11)   // HH:MM:SS.xx
        let parts = stamp.split(separator: ":")
        guard parts.count == 3, let h = Double(parts[0]), let m = Double(parts[1]), let s = Double(parts[2]) else { return nil }
        return h * 3600 + m * 60 + s
    }
}
