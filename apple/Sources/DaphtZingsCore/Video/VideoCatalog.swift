import Foundation

/// One curated gameplay video from `data/videos.json`. Everything except `youtubeId` is optional in the
/// file; unknown `kind` / `version` strings are kept as-is so newer data never breaks decoding.
public struct CuratedVideo: Codable, Hashable, Sendable, Identifiable {
    public var youtubeId: String
    public var title: String
    public var channel: String
    public var durationSec: Int?
    public var kind: String
    public var complete: Bool
    public var version: String
    public var verified: Bool
    public var source: String
    /// `true`/`false` when known to be embeddable; nil when unknown.
    public var embeddable: Bool?
    /// Free-form note about the video's condition (e.g. "cropped", "low quality").
    public var condition: String?

    public var id: String { youtubeId }

    public init(youtubeId: String, title: String = "", channel: String = "", durationSec: Int? = nil,
                kind: String = "playthrough", complete: Bool = false, version: String = "other",
                verified: Bool = false, source: String = "",
                embeddable: Bool? = nil, condition: String? = nil) {
        self.youtubeId = youtubeId
        self.title = title
        self.channel = channel
        self.durationSec = durationSec
        self.kind = kind
        self.complete = complete
        self.version = version
        self.verified = verified
        self.source = source
        self.embeddable = embeddable
        self.condition = condition
    }

    private enum CodingKeys: String, CodingKey {
        case youtubeId, title, channel, durationSec, kind, complete, version, verified, source, embeddable, condition
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        youtubeId = try c.decode(String.self, forKey: .youtubeId)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        channel = try c.decodeIfPresent(String.self, forKey: .channel) ?? ""
        durationSec = try c.decodeIfPresent(Int.self, forKey: .durationSec)
        kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? "playthrough"
        complete = try c.decodeIfPresent(Bool.self, forKey: .complete) ?? false
        version = try c.decodeIfPresent(String.self, forKey: .version) ?? "other"
        verified = try c.decodeIfPresent(Bool.self, forKey: .verified) ?? false
        source = try c.decodeIfPresent(String.self, forKey: .source) ?? ""
        embeddable = try? c.decodeIfPresent(Bool.self, forKey: .embeddable)
        condition = try? c.decodeIfPresent(String.self, forKey: .condition)
    }

    public var link: YouTubeLink? { YouTubeLink(id: youtubeId) }

    /// Human label for `kind` ("Longplay", "Attract mode", ...).
    public var kindLabel: String {
        switch kind {
        case "longplay": return "Longplay"
        case "playthrough": return "Playthrough"
        case "partial": return "Partial"
        case "attract": return "Attract mode"
        case "documentary": return "Documentary"
        default: return kind.isEmpty ? "Video" : kind.capitalized
        }
    }

    /// Human label for `version` ("Arcade", "DVD", "Sega CD", ...).
    public var versionLabel: String {
        switch version {
        case "arcade": return "Arcade"
        case "dvd": return "DVD"
        case "pc": return "PC"
        case "steam": return "Steam"
        case "sega-cd": return "Sega CD"
        case "fan": return "Fan"
        case "other": return "Other"
        default: return version.isEmpty ? "Other" : version.capitalized
        }
    }
}

/// Curated videos keyed by `workId`. A missing or unreadable file yields an empty catalog.
public struct VideoCatalog: Sendable {
    public var version: Int
    public var generated: String?
    public var note: String?
    public var works: [String: [CuratedVideo]]

    public static let empty = VideoCatalog(works: [:])

    public init(version: Int = 1, generated: String? = nil, note: String? = nil, works: [String: [CuratedVideo]]) {
        self.version = version
        self.generated = generated
        self.note = note
        self.works = works
    }

    /// Videos for a work, in file order. Entries with an invalid YouTube ID and duplicates are dropped.
    public func videos(for workId: String) -> [CuratedVideo] {
        return works[workId] ?? []
    }

    public var isEmpty: Bool { works.values.allSatisfy { $0.isEmpty } }

    // MARK: Loading

    private struct Raw: Decodable {
        var version: Int?
        var generated: String?
        var note: String?
        var works: [String: [CuratedVideo]]?
    }

    public static func decode(_ data: Data) throws -> VideoCatalog {
        let raw = try JSONDecoder().decode(Raw.self, from: data)
        var cleaned: [String: [CuratedVideo]] = [:]
        for (workId, list) in raw.works ?? [:] {
            var seen = Set<String>()
            let kept = list.filter { YouTubeLink.isValidID($0.youtubeId) && seen.insert($0.youtubeId).inserted }
            if !kept.isEmpty { cleaned[workId] = kept }
        }
        return VideoCatalog(version: raw.version ?? 1, generated: raw.generated, note: raw.note, works: cleaned)
    }

    /// Loads `videos.json` from `url`; returns `.empty` if the file is missing or invalid.
    public static func load(from url: URL?) -> VideoCatalog {
        guard let url, let data = try? Data(contentsOf: url), let catalog = try? decode(data) else {
            return .empty
        }
        return catalog
    }
}

public enum VideoFormat {
    /// `83` -> "1:23", `3725` -> "1:02:05". Nil/zero/negative -> nil.
    public static func duration(_ seconds: Int?) -> String? {
        guard let seconds, seconds > 0 else { return nil }
        let h = seconds / 3600
        let m = (seconds % 3600) / 60
        let s = seconds % 60
        if h > 0 { return String(format: "%ld:%02ld:%02ld", h, m, s) }
        return String(format: "%ld:%02ld", m, s)
    }
}
