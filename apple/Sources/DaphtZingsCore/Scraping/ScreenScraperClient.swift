import Foundation

struct ScreenScraperLimits: Sendable, Equatable {
    var maxThreads: Int?
    var maxPerMinute: Int?
    var maxPerDay: Int?
    var usedToday: Int?
}

/// Throttles ScreenScraper traffic (default 1 request/second) and honours the `ssuser` limits.
actor ScreenScraperGate {
    private var interval: TimeInterval = 1.0
    private var nextSlot = Date.distantPast
    private var exhausted = false

    /// Waits for the next slot. Returns false when the daily quota is used up.
    func waitTurn() async -> Bool {
        if exhausted { return false }
        let now = Date()
        let start = max(now, nextSlot)
        nextSlot = start.addingTimeInterval(interval)
        let delay = start.timeIntervalSince(now)
        if delay > 0 {
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
        }
        return !exhausted
    }

    func update(_ limits: ScreenScraperLimits) {
        if let perMinute = limits.maxPerMinute, perMinute > 0 {
            interval = max(1.0, 60.0 / Double(perMinute))
        }
        if let perDay = limits.maxPerDay, let used = limits.usedToday, perDay > 0, used >= perDay {
            exhausted = true
        }
    }

    func markExhausted() { exhausted = true }
}

/// ScreenScraper API v2 `jeuInfos.php` (Daphne = systemeid 49).
/// Needs developer credentials (devid/devpassword/softname); the user's own ssid/sspassword are optional.
/// Never log or store the URLs it builds: they contain passwords.
final class ScreenScraperClient: Sendable {
    struct Credentials: Sendable {
        var devID: String
        var devPassword: String
        var softName = "DaphtZings"
        var user: String?
        var password: String?
    }

    static let supportedKinds: Set<ArtworkKind> = [.marquee, .logo, .snap, .title, .boxart, .fanart, .preview]

    static let baseURL = "https://api.screenscraper.fr/api2/"
    static let systemID = "49"

    let credentials: Credentials
    let session: URLSession
    let gate = ScreenScraperGate()

    init(credentials: Credentials, session: URLSession) {
        self.credentials = credentials
        self.session = session
    }

    /// Download slot (media downloads count against the same quota).
    func waitForSlot() async -> Bool {
        return await gate.waitTurn()
    }

    func candidates(for game: Game, includeVideo: Bool) async throws -> [ArtworkCandidate] {
        var jeu: [String: Any]? = nil
        if let rom = Self.romName(for: game) {
            let response = try await call("jeuInfos.php", [("romtype", "rom"), ("romnom", rom)])
            jeu = response?["jeu"] as? [String: Any]
        }
        if jeu == nil, let gameID = try await searchGameID(title: game.title) {
            let response = try await call("jeuInfos.php", [("gameid", gameID)])
            jeu = response?["jeu"] as? [String: Any]
        }
        guard let jeu = jeu else { return [] }
        return Self.candidates(fromJeu: jeu, includeVideo: includeVideo, credentials: credentials)
    }

    /// Daphne games are keyed by zip name; every Singe game has `gameType == "singe"`, so those use title search.
    static func romName(for game: Game) -> String? {
        guard let launch = game.launch else { return nil }
        if let rom = launch.rom, !rom.isEmpty { return rom }
        if !launch.gameType.isEmpty, launch.gameType != "singe" { return launch.gameType + ".zip" }
        return nil
    }

    // MARK: Requests

    private func call(_ endpoint: String, _ extra: [(String, String)]) async throws -> [String: Any]? {
        guard await gate.waitTurn() else {
            throw ArtworkScrapeError.message("ScreenScraper daily request quota reached")
        }
        var items: [(String, String)] = [
            ("devid", credentials.devID),
            ("devpassword", credentials.devPassword),
            ("softname", credentials.softName),
            ("output", "json"),
            ("systemeid", Self.systemID)
        ]
        if let user = credentials.user, !user.isEmpty {
            items.append(("ssid", user))
            items.append(("sspassword", credentials.password ?? ""))
        }
        items.append(contentsOf: extra)
        guard let url = URL(string: Self.baseURL + endpoint + "?" + ScrapeHTTP.encodedQuery(items)) else {
            throw ArtworkScrapeError.message("bad ScreenScraper URL")
        }
        let (data, status) = try await ScrapeHTTP.data(session, url)   // errors from URLSession omit the URL text we log
        switch status {
        case 200..<300:
            break
        case 404:
            return nil
        case 401, 403:
            throw ArtworkScrapeError.message("ScreenScraper rejected the credentials (HTTP \(status))")
        case 423, 429, 430, 431:
            await gate.markExhausted()
            throw ArtworkScrapeError.message("ScreenScraper quota or rate limit reached (HTTP \(status))")
        default:
            throw ArtworkScrapeError.http(status)
        }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let response = object["response"] as? [String: Any] else {
            // Errors come back as plain text ("Erreur : Rom/Iso/Dossier non trouvée ...").
            if let text = String(data: data.prefix(300), encoding: .utf8)?.lowercased(), text.contains("quota") {
                await gate.markExhausted()
            }
            return nil
        }
        if let ssuser = response["ssuser"] as? [String: Any] {
            await gate.update(Self.limits(fromSSUser: ssuser))
        }
        return response
    }

    /// `jeuRecherche.php?systemeid=49&recherche=<title>`; best name with similarity >= 0.88 wins. (Response shape unverified.)
    private func searchGameID(title: String) async throws -> String? {
        guard let response = try await call("jeuRecherche.php", [("recherche", title)]) else { return nil }
        guard let games = response["jeux"] as? [[String: Any]] else { return nil }
        var best: (id: String, score: Double)? = nil
        for game in games {
            guard let id = Self.string(game["id"]) else { continue }
            var names: [String] = []
            if let list = game["noms"] as? [[String: Any]] {
                names = list.compactMap { $0["text"] as? String }
            } else if let single = game["nom"] as? String {
                names = [single]
            }
            let score = names.map { TitleMatcher.similarity($0, title) }.max() ?? 0
            if score >= TitleMatcher.fuzzyThreshold, score > (best?.score ?? 0) {
                best = (id, score)
            }
        }
        return best?.id
    }

    // MARK: Parsing (pure, unit tested)

    static func string(_ value: Any?) -> String? {
        if let text = value as? String { return text.isEmpty ? nil : text }
        if let number = value as? NSNumber { return number.stringValue }
        return nil
    }

    static func int(_ value: Any?) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        if let text = value as? String { return Int(text.trimmingCharacters(in: .whitespaces)) }
        return nil
    }

    static func limits(fromSSUser ssuser: [String: Any]) -> ScreenScraperLimits {
        return ScreenScraperLimits(
            maxThreads: int(ssuser["maxthreads"]),
            maxPerMinute: int(ssuser["maxrequestspermin"]) ?? int(ssuser["maxrequestsperdmin"]),
            maxPerDay: int(ssuser["maxrequestsperday"]),
            usedToday: int(ssuser["requeststoday"])
        )
    }

    private static let regionPreference = ["wor", "us", "eu", "ss", "uk", "fr", "jp"]

    private static let typePriority: [ArtworkKind: [String]] = [
        .marquee: ["screenmarquee", "marquee"],
        .logo: ["wheel-hd", "wheel"],
        .snap: ["ss"],
        .title: ["sstitle"],
        .boxart: ["box-2D", "flyer"],
        .fanart: ["fanart"],
        .preview: ["video-normalized", "video"]
    ]

    /// Splits `box-2D(us)` into ("box-2D", "us").
    static func splitType(_ raw: String) -> (type: String, region: String?) {
        guard let open = raw.firstIndex(of: "("), raw.hasSuffix(")") else { return (raw, nil) }
        let type = String(raw[raw.startIndex..<open])
        let region = String(raw[raw.index(after: open)..<raw.index(before: raw.endIndex)])
        return (type, region.isEmpty ? nil : region)
    }

    static func candidates(fromJeu jeu: [String: Any], includeVideo: Bool, credentials: Credentials) -> [ArtworkCandidate] {
        guard let medias = jeu["medias"] as? [[String: Any]] else { return [] }

        struct Media { var type: String; var region: String?; var url: String }
        var parsed: [Media] = []
        for media in medias {
            guard let rawType = media["type"] as? String, let url = media["url"] as? String, !url.isEmpty else { continue }
            if let parent = media["parent"] as? String, !parent.isEmpty, parent != "jeu" { continue }
            let split = splitType(rawType)
            var region = (media["region"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            if region == nil { region = split.region }
            parsed.append(Media(type: split.type, region: region, url: url))
        }

        func regionRank(_ region: String?) -> Int {
            guard let region = region else { return 10 }
            return regionPreference.firstIndex(of: region.lowercased()) ?? 50
        }

        var result: [ArtworkCandidate] = []
        for kind in ArtworkKind.allCases {
            guard let types = typePriority[kind] else { continue }
            if kind == .preview && !includeVideo { continue }
            var chosen: Media? = nil
            for type in types {
                for media in parsed where media.type == type {
                    if chosen == nil || (chosen!.type == type && regionRank(media.region) < regionRank(chosen!.region)) {
                        chosen = media
                    }
                }
                if chosen != nil { break }
            }
            guard let media = chosen, var components = URLComponents(string: media.url) else { continue }
            let redacted = redact(components)
            components = withCredentials(components, credentials)
            guard let url = components.url else { continue }
            result.append(ArtworkCandidate(kind: kind, urls: [url], provider: ScrapeProvider.screenScraper,
                                           sourceURL: redacted, usesScreenScraperSlot: true))
        }
        return result
    }

    private static let secretNames: Set<String> = ["devid", "devpassword", "softname", "ssid", "sspassword"]

    /// URL string without any account/developer parameters (safe for sources.json).
    static func redact(_ components: URLComponents) -> String {
        var copy = components
        let kept = (copy.queryItems ?? []).filter { !secretNames.contains($0.name.lowercased()) }
        copy.queryItems = kept.isEmpty ? nil : kept
        return copy.string ?? ""
    }

    /// Media URLs normally arrive with credentials attached; add them when they do not.
    static func withCredentials(_ components: URLComponents, _ credentials: Credentials) -> URLComponents {
        var copy = components
        var items = copy.queryItems ?? []
        let names = Set(items.map { $0.name.lowercased() })
        if !names.contains("devid") {
            items.append(URLQueryItem(name: "devid", value: credentials.devID))
            items.append(URLQueryItem(name: "devpassword", value: credentials.devPassword))
            items.append(URLQueryItem(name: "softname", value: credentials.softName))
        }
        if !names.contains("ssid"), let user = credentials.user, !user.isEmpty {
            items.append(URLQueryItem(name: "ssid", value: user))
            items.append(URLQueryItem(name: "sspassword", value: credentials.password ?? ""))
        }
        copy.queryItems = items
        return copy
    }
}
