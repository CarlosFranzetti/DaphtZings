import Foundation

/// Arcade Database by motoschifo: https://adb.arcadeitalia.net/service_scraper.php?ajax=query_mame&game_name=<mameSet>
/// Response: `{"release":N,"result":[{ "game_name", "title", "url_image_marquee", "url_image_title",
/// "url_image_ingame", "url_image_cabinet", "url_image_flyer", ... }]}`; an empty string means "no such image".
/// The service asks for one connection at a time and attribution to "Arcade Database by motoschifo".
struct ArcadeDatabaseClient: Sendable {
    /// Kinds this provider can supply (used to avoid pointless requests).
    static let supportedKinds: Set<ArtworkKind> = [.marquee, .title, .snap, .cabinet, .fanart, .boxart, .cpanel]

    static let endpoint = "https://adb.arcadeitalia.net/service_scraper.php"

    let session: URLSession
    let throttle: ScrapeThrottle

    func candidates(mameSet: String) async throws -> [ArtworkCandidate] {
        let query = ScrapeHTTP.encodedQuery([("ajax", "query_mame"), ("game_name", mameSet), ("lang", "en")])
        guard let url = URL(string: "\(Self.endpoint)?\(query)") else {
            throw ArtworkScrapeError.message("bad Arcade Database URL")
        }
        await throttle.wait()
        let (data, status) = try await ScrapeHTTP.data(session, url)
        if status == 404 { return [] }
        guard (200..<300).contains(status) else { throw ArtworkScrapeError.http(status) }
        return Self.candidates(fromJSON: data)
    }

    /// Pure parsing step (unit tested).
    static func candidates(fromJSON data: Data) -> [ArtworkCandidate] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        var record: [String: Any]? = nil
        if let list = object["result"] as? [[String: Any]] {
            record = list.first
        } else if let single = object["result"] as? [String: Any] {
            record = single
        }
        guard let fields = record else { return [] }

        func value(_ key: String) -> String? {
            guard let text = fields[key] as? String, !text.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
            return text
        }

        // (our kind, ADB field)
        let mapping: [(ArtworkKind, String)] = [
            (.marquee, "url_image_marquee"),
            (.title, "url_image_title"),
            (.snap, "url_image_ingame"),
            (.cabinet, "url_image_cabinet"),
            (.fanart, "url_image_cabinet"),
            (.boxart, "url_image_flyer"),
            (.cpanel, "url_image_cpanel")
        ]
        var result: [ArtworkCandidate] = []
        for (kind, field) in mapping {
            guard let raw = value(field) else { continue }
            var urls: [URL] = []
            if let secure = ScrapeHTTP.url(from: raw, upgradeToHTTPS: true) { urls.append(secure) }
            if let original = ScrapeHTTP.url(from: raw), !urls.contains(original) { urls.append(original) }
            guard let first = urls.first else { continue }
            result.append(ArtworkCandidate(kind: kind, urls: urls, provider: ScrapeProvider.arcadeDatabase,
                                           sourceURL: first.absoluteString))
        }
        return result
    }
}
