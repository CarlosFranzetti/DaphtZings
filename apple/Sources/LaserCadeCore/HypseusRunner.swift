import Foundation

public enum HypseusRunnerError: Error, LocalizedError, Sendable {
    case alreadyRunning
    case executableNotFound(String)

    public var errorDescription: String? {
        switch self {
        case .alreadyRunning:
            return "Hypseus is already running."
        case .executableNotFound(let path):
            return "Hypseus executable not found at \(path)."
        }
    }
}

public final class HypseusRunner: @unchecked Sendable {
    /// Number of output lines kept for the log tail passed to `onExit`.
    public static let maxLogLines = 200

    private let executable: URL
    private let lock = NSLock()
    private var process: Process? = nil
    private var running = false
    private var lines: [String] = []
    private var partial = ""

    public static func locateExecutable(paths: LibraryPaths, bundleResources: URL?) -> URL? {
        var candidates: [URL] = []
        if let resources = bundleResources {
            candidates.append(resources.appendingPathComponent("hypseus"))
        }
        candidates.append(paths.bin.appendingPathComponent("hypseus"))
        candidates.append(URL(fileURLWithPath: "/opt/homebrew/bin/hypseus"))
        candidates.append(URL(fileURLWithPath: "/usr/local/bin/hypseus"))
        let fm = FileManager.default
        for url in candidates where fm.isExecutableFile(atPath: url.path) {
            return url
        }
        return nil
    }

    public init(executable: URL) {
        self.executable = executable
    }

    public var isRunning: Bool {
        lock.lock()
        defer { lock.unlock() }
        return running
    }

    /// Launches Hypseus. Pass the game's `GameInstall.homeDir` as `workingDirectory`: unpacked Singe scripts and
    /// relative bezel lookups depend on it. `onExit` receives the exit status and the last 200 lines of combined output.
    public func launch(arguments: [String], workingDirectory: URL, onExit: @escaping @Sendable (Int32, String) -> Void) throws {
        lock.lock()
        if running {
            lock.unlock()
            throw HypseusRunnerError.alreadyRunning
        }
        if !FileManager.default.isExecutableFile(atPath: executable.path) {
            lock.unlock()
            throw HypseusRunnerError.executableNotFound(executable.path)
        }
        running = true
        lines.removeAll()
        partial = ""
        lock.unlock()

        let proc = Process()
        proc.executableURL = executable
        proc.arguments = arguments
        proc.currentDirectoryURL = workingDirectory
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe
        proc.standardInput = FileHandle.nullDevice
        let reader = pipe.fileHandleForReading

        reader.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            self?.append(data)
        }

        proc.terminationHandler = { [weak self] finished in
            guard let self = self else { return }
            reader.readabilityHandler = nil
            // Drain whatever is left in the pipe.
            let rest = reader.readDataToEndOfFile()
            if !rest.isEmpty { self.append(rest) }
            let tail = self.finishAndTail()
            let status = finished.terminationStatus
            self.lock.lock()
            self.running = false
            self.process = nil
            self.lock.unlock()
            onExit(status, tail)
        }

        lock.lock()
        process = proc
        lock.unlock()

        do {
            try proc.run()
        } catch {
            reader.readabilityHandler = nil
            lock.lock()
            running = false
            process = nil
            lock.unlock()
            throw error
        }
    }

    /// Asks Hypseus to quit (SIGTERM), escalating to SIGKILL after three seconds.
    public func terminate() {
        lock.lock()
        let proc = process
        lock.unlock()
        guard let p = proc, p.isRunning else { return }
        let pid = p.processIdentifier
        p.terminate()
        DispatchQueue.global().asyncAfter(deadline: .now() + 3.0) { [weak self] in
            guard let self = self, self.isRunning else { return }
            if kill(pid, 0) == 0 {
                kill(pid, SIGKILL)
            }
        }
    }

    // MARK: Output buffering

    private func append(_ data: Data) {
        let text = String(decoding: data, as: UTF8.self)
        lock.lock()
        defer { lock.unlock() }
        partial += text
        var parts = partial.components(separatedBy: "\n")
        partial = parts.removeLast()
        for part in parts {
            lines.append(part.trimmingCharacters(in: CharacterSet(charactersIn: "\r")))
        }
        trimLocked()
    }

    private func finishAndTail() -> String {
        lock.lock()
        defer { lock.unlock() }
        if !partial.isEmpty {
            lines.append(partial)
            partial = ""
        }
        trimLocked()
        return lines.joined(separator: "\n")
    }

    private func trimLocked() {
        let overflow = lines.count - HypseusRunner.maxLogLines
        if overflow > 0 { lines.removeFirst(overflow) }
    }
}
