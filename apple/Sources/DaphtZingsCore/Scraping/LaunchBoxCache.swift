import Foundation

/// Downloads/refreshes the LaunchBox metadata dump and turns it into a compact JSON index.
///
/// Layout under `paths.root/cache/launchbox/`:
///   Metadata.zip   (downloaded once, refreshed when older than 30 days)
///   index.json     (compact `LaunchBoxIndex`, rebuilt after every download and whenever its format
///                   `version` is older than `LaunchBoxIndex.currentVersion`, without re-downloading the zip)
struct LaunchBoxCache: Sendable {
    static let metadataURL = URL(string: "https://gamesdb.launchbox-app.com/Metadata.zip")!
    static let maxAge: TimeInterval = 30 * 24 * 3600

    let paths: LibraryPaths
    let session: URLSession

    var directory: URL {
        return paths.root.appendingPathComponent("cache", isDirectory: true)
            .appendingPathComponent("launchbox", isDirectory: true)
    }
    var zipURL: URL { directory.appendingPathComponent("Metadata.zip") }
    var indexURL: URL { directory.appendingPathComponent("index.json") }

    /// Returns a matcher (nil when no index could be produced) and any warnings to put in the report.
    func prepare() async -> (matcher: LaunchBoxMatcher?, messages: [String]) {
        let fm = FileManager.default
        var messages: [String] = []
        do {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            return (nil, ["LaunchBox cache folder could not be created: \(error.localizedDescription)"])
        }

        let zipDate = modificationDate(zipURL)
        let fresh = zipDate.map { Date().timeIntervalSince($0) < Self.maxAge } ?? false
        if fresh, let matcher = await loadMatcher() {
            return (matcher, messages)
        }

        do {
            if !fresh {
                try await downloadArchive()
            }
            try await buildIndex()
            if let matcher = await loadMatcher() {
                return (matcher, messages)
            }
            messages.append("LaunchBox index could not be read after building it")
        } catch {
            messages.append("LaunchBox metadata refresh failed: \(error.localizedDescription)")
        }
        // Fall back to a stale (or older-format) index when there is one.
        if let matcher = await loadMatcher(allowOutdated: true) {
            messages.append("Using the older cached LaunchBox index")
            return (matcher, messages)
        }
        return (nil, messages)
    }

    private func modificationDate(_ url: URL) -> Date? {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        return attributes?[.modificationDate] as? Date
    }

    private func loadMatcher(allowOutdated: Bool = false) async -> LaunchBoxMatcher? {
        return await LaunchBoxMatcherCache.shared.matcher(for: indexURL, allowOutdated: allowOutdated)
    }

    private func downloadArchive() async throws {
        let (tempURL, response) = try await session.download(for: ScrapeHTTP.request(Self.metadataURL, timeout: 600))
        defer { try? FileManager.default.removeItem(at: tempURL) }
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw ArtworkScrapeError.http(http.statusCode)
        }
        let size = (try? FileManager.default.attributesOfItem(atPath: tempURL.path)[.size] as? Int) ?? 0
        guard size > 1024 else {
            throw ArtworkScrapeError.message("Metadata.zip download was empty")
        }
        let fm = FileManager.default
        if fm.fileExists(atPath: zipURL.path) { try fm.removeItem(at: zipURL) }
        try fm.moveItem(at: tempURL, to: zipURL)
    }

    private func buildIndex() async throws {
        let fm = FileManager.default
        let extractDir = directory.appendingPathComponent("extract", isDirectory: true)
        if fm.fileExists(atPath: extractDir.path) { try fm.removeItem(at: extractDir) }
        try fm.createDirectory(at: extractDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: extractDir) }

        try await Self.runDitto(["-x", "-k", zipURL.path, extractDir.path])

        guard let xmlURL = Self.findMetadataXML(in: extractDir) else {
            throw ArtworkScrapeError.message("Metadata.xml not found inside Metadata.zip")
        }
        let index = try await scrapeRunBlocking { try LaunchBoxMetadataParser.parse(fileAt: xmlURL) }
        guard !index.entries.isEmpty else {
            throw ArtworkScrapeError.message("Metadata.xml contained no usable games")
        }
        let data = try JSONEncoder().encode(index)
        try data.write(to: indexURL, options: .atomic)
        await LaunchBoxMatcherCache.shared.invalidate()
    }

    static func findMetadataXML(in directory: URL) -> URL? {
        let direct = directory.appendingPathComponent("Metadata.xml")
        if FileManager.default.fileExists(atPath: direct.path) { return direct }
        guard let walker = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil) else { return nil }
        for case let url as URL in walker where url.lastPathComponent.lowercased() == "metadata.xml" {
            return url
        }
        return nil
    }

    /// `/usr/bin/ditto -x -k <zip> <dest>`
    static func runDitto(_ arguments: [String]) async throws {
        try await scrapeRunBlocking { () throws -> Void in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            process.arguments = arguments
            let errorPipe = Pipe()
            process.standardError = errorPipe
            process.standardOutput = FileHandle.nullDevice
            try process.run()
            let errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            if process.terminationStatus != 0 {
                let text = String(data: errorData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                throw ArtworkScrapeError.message("ditto failed (\(process.terminationStatus)) \(text)")
            }
        }
    }
}

/// Keeps the decoded index in memory so repeated `scrape(game:)` calls do not re-read the JSON.
actor LaunchBoxMatcherCache {
    static let shared = LaunchBoxMatcherCache()

    private var path: String?
    private var stamp: Date?
    private var cached: LaunchBoxMatcher?

    func invalidate() {
        path = nil
        stamp = nil
        cached = nil
    }

    /// Returns nil for an index older than `LaunchBoxIndex.currentVersion` unless `allowOutdated`.
    func matcher(for indexURL: URL, allowOutdated: Bool = false) async -> LaunchBoxMatcher? {
        let attributes = try? FileManager.default.attributesOfItem(atPath: indexURL.path)
        guard let date = attributes?[.modificationDate] as? Date else { return nil }
        if let cached = cached, path == indexURL.path, stamp == date {
            return (allowOutdated || cached.index.version >= LaunchBoxIndex.currentVersion) ? cached : nil
        }
        guard let data = try? Data(contentsOf: indexURL, options: .mappedIfSafe) else { return nil }
        let decoded: LaunchBoxIndex? = try? JSONDecoder().decode(LaunchBoxIndex.self, from: data)
        guard let index = decoded, !index.entries.isEmpty else { return nil }
        let matcher = LaunchBoxMatcher(index: index)
        cached = matcher
        path = indexURL.path
        stamp = date
        return (allowOutdated || index.version >= LaunchBoxIndex.currentVersion) ? matcher : nil
    }
}
