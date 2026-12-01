import Foundation

/// File kinds written into `artwork/<game.id>/`. File names match what `AssetResolver` reads.
public enum ArtworkKind: String, Codable, Sendable, CaseIterable, Hashable {
    case marquee, boxart, snap, title, logo, fanart, cabinet, bezel, cpanel, preview
    /// LaunchBox "Box - 3D", "Banner", "Fanart - Background" (full-screen backdrop), "Advertisement Flyer - Back",
    /// "Arcade - Circuit Board", "Arcade - Controls Information".
    case box3d, banner, background, flyerback, circuit, controls
    /// Several images stored as `gallery/01.png`, `gallery/02.jpg`, ... (not a single file).
    case gallery

    /// Extensions this kind may be stored with (first match wins when looking for existing files).
    public var allowedExtensions: [String] {
        return self == .preview ? ["mp4"] : ["png", "jpg", "jpeg", "webp"]
    }

    /// False for `gallery`, which is a folder of numbered files.
    public var isSingleFile: Bool { self != .gallery }
}

public struct ArtworkScraperOptions: Codable, Hashable, Sendable {
    public var useLaunchBox = true
    public var useArcadeDatabase = true
    public var useScreenScraper = false
    public var screenScraperUser: String? = nil
    public var screenScraperPassword: String? = nil
    public var screenScraperDevID: String? = nil
    public var screenScraperDevPassword: String? = nil
    public var overwriteExisting = false
    public var includeVideo = false
    public init() {}
}

public struct ArtworkScrapeProgress: Sendable {
    public var completed: Int
    public var total: Int
    public var currentTitle: String
    public init(completed: Int, total: Int, currentTitle: String) {
        self.completed = completed
        self.total = total
        self.currentTitle = currentTitle
    }
}

public struct ArtworkScrapeReport: Sendable {
    /// game id -> kinds written (e.g. ["marquee", "snap"]).
    public var downloaded: [String: [String]]
    /// game ids no provider had artwork for (fan-made/homebrew misses are not listed).
    public var notFound: [String]
    public var errors: [String]
    /// Game ids whose `metadata.json` was created or changed in this run.
    public var metadataWritten: [String]
    public init(downloaded: [String: [String]] = [:], notFound: [String] = [], errors: [String] = [], metadataWritten: [String] = []) {
        self.downloaded = downloaded
        self.notFound = notFound
        self.errors = errors
        self.metadataWritten = metadataWritten
    }
}

public enum ArtworkScrapeError: Error, LocalizedError, Sendable {
    case message(String)
    case http(Int)

    public var errorDescription: String? {
        switch self {
        case .message(let text): return text
        case .http(let code): return "HTTP \(code)"
        }
    }
}

/// `artwork/<id>/sources.json`: which provider/URL each file came from, so the app can credit them.
public struct ArtworkSources: Codable, Hashable, Sendable {
    public struct Entry: Codable, Hashable, Sendable {
        public var file: String
        public var url: String
        public var provider: String
        public var downloaded: String
        public init(file: String, url: String, provider: String, downloaded: String) {
            self.file = file
            self.url = url
            self.provider = provider
            self.downloaded = downloaded
        }
    }
    public var gameID: String
    public var updated: String
    /// Keyed by kind raw value ("marquee", "snap", ...).
    public var files: [String: Entry]

    public init(gameID: String, updated: String = "", files: [String: Entry] = [:]) {
        self.gameID = gameID
        self.updated = updated
        self.files = files
    }

    public static func load(from artworkDirectory: URL) -> ArtworkSources? {
        let url = artworkDirectory.appendingPathComponent("sources.json")
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(ArtworkSources.self, from: data)
    }
}

// MARK: - Internal support

enum ScrapeProvider {
    static let launchBox = "LaunchBox Games Database"
    static let arcadeDatabase = "Arcade Database (adb.arcadeitalia.net, by motoschifo)"
    static let screenScraper = "ScreenScraper (screenscraper.fr)"
    static let tovarichtchBezels = "Tovarichtch/hypseus_singe_daphne_bezels (GitHub)"
    static let bezelProject = "The Bezel Project (thebezelproject/bezelprojectSA-Daphne)"
}

/// One artwork file a provider offered for a game.
struct ArtworkCandidate: Sendable, Hashable {
    var kind: ArtworkKind
    /// Primary URL first, fallbacks after.
    var urls: [URL]
    var provider: String
    /// What goes into sources.json (credentials removed).
    var sourceURL: String
    var usesScreenScraperSlot = false
}

enum ScrapeHTTP {
    static let userAgent = "DaphtZings/0.1 (personal frontend)"

    static func request(_ url: URL, timeout: TimeInterval = 60) -> URLRequest {
        var request = URLRequest(url: url)
        request.timeoutInterval = timeout
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        return request
    }

    /// Returns the body and HTTP status. Does not throw on non-2xx.
    static func data(_ session: URLSession, _ url: URL, timeout: TimeInterval = 60) async throws -> (Data, Int) {
        let (data, response) = try await session.data(for: request(url, timeout: timeout))
        let status = (response as? HTTPURLResponse)?.statusCode ?? 200
        return (data, status)
    }

    /// Downloads to a temp file (for large media), returns its bytes and the HTTP status.
    static func downloadedData(_ session: URLSession, _ url: URL, timeout: TimeInterval = 300) async throws -> (Data, Int) {
        let (tempURL, response) = try await session.download(for: request(url, timeout: timeout))
        defer { try? FileManager.default.removeItem(at: tempURL) }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 200
        let data = try Data(contentsOf: tempURL, options: .mappedIfSafe)
        return (data, status)
    }

    private static let strictAllowed: CharacterSet = {
        var set = CharacterSet.alphanumerics
        set.insert(charactersIn: "-._~")
        return set
    }()

    /// Percent-encodes every non-unreserved character (so "+", "&" and "=" in passwords survive).
    static func encodedQuery(_ items: [(String, String)]) -> String {
        return items.map { name, value in
            let n = name.addingPercentEncoding(withAllowedCharacters: strictAllowed) ?? name
            let v = value.addingPercentEncoding(withAllowedCharacters: strictAllowed) ?? value
            return "\(n)=\(v)"
        }.joined(separator: "&")
    }

    /// Lenient URL builder for URLs found in provider JSON (they may contain spaces).
    static func url(from string: String, upgradeToHTTPS: Bool = false) -> URL? {
        var text = string.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return nil }
        if upgradeToHTTPS, text.lowercased().hasPrefix("http://") {
            text = "https://" + text.dropFirst("http://".count)
        }
        if let url = URL(string: text) { return url }
        var allowed = CharacterSet.urlQueryAllowed
        allowed.insert(charactersIn: "#%")
        if let encoded = text.addingPercentEncoding(withAllowedCharacters: allowed) {
            return URL(string: encoded)
        }
        return nil
    }
}

/// Spaces requests at least `minInterval` seconds apart (shared by all tasks).
actor ScrapeThrottle {
    private var minInterval: TimeInterval
    private var nextSlot = Date.distantPast

    init(minInterval: TimeInterval) { self.minInterval = minInterval }

    func setMinInterval(_ value: TimeInterval) { minInterval = max(value, 0) }

    func wait() async {
        let now = Date()
        let start = max(now, nextSlot)
        nextSlot = start.addingTimeInterval(minInterval)
        let delay = start.timeIntervalSince(now)
        if delay > 0 {
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
        }
    }
}

/// Counting semaphore: at most `limit` concurrent downloads.
actor ScrapeDownloadLimiter {
    private var available: Int
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(limit: Int) { available = max(limit, 1) }

    func acquire() async {
        if available > 0 {
            available -= 1
        } else {
            await withCheckedContinuation { continuation in
                waiters.append(continuation)
            }
        }
    }

    func release() {
        if waiters.isEmpty {
            available += 1
        } else {
            waiters.removeFirst().resume()
        }
    }
}

/// Runs blocking work (XMLParser, Process) off the cooperative thread pool.
func scrapeRunBlocking<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
    return try await withCheckedThrowingContinuation { continuation in
        DispatchQueue.global(qos: .utility).async {
            do {
                continuation.resume(returning: try work())
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }
}
