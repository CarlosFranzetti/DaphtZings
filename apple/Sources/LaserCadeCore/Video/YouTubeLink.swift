import Foundation

/// A parsed reference to a single YouTube video (ID plus optional start offset).
///
/// This type only ever produces URLs for YouTube's official embedded player
/// (`youtube-nocookie.com/embed/<id>`) or the regular watch page. Nothing here
/// downloads, resolves or proxies media.
public struct YouTubeLink: Hashable, Sendable, Codable {
    public let id: String
    /// Start offset in seconds (always > 0 when present).
    public let startSeconds: Int?

    public init?(id: String, startSeconds: Int? = nil) {
        guard YouTubeLink.isValidID(id) else { return nil }
        self.id = id
        if let startSeconds, startSeconds > 0 {
            self.startSeconds = startSeconds
        } else {
            self.startSeconds = nil
        }
    }

    // MARK: Validation

    /// YouTube video IDs are exactly 11 characters of `[A-Za-z0-9_-]`.
    public static func isValidID(_ candidate: String) -> Bool {
        let bytes = candidate.utf8
        guard bytes.count == 11 else { return false }
        for b in bytes {
            let ok = (b >= 48 && b <= 57)      // 0-9
                || (b >= 65 && b <= 90)        // A-Z
                || (b >= 97 && b <= 122)       // a-z
                || b == 45 || b == 95          // - _
            if !ok { return false }
        }
        return true
    }

    // MARK: URLs

    /// `https://www.youtube-nocookie.com/embed/<id>` (with `?start=` when a start time is set).
    public var embedURL: URL {
        var string = "https://www.youtube-nocookie.com/embed/\(id)"
        if let startSeconds { string += "?start=\(startSeconds)" }
        return URL(string: string)!
    }

    /// `https://www.youtube.com/watch?v=<id>` (with `&t=<n>s` when a start time is set).
    public var watchURL: URL {
        var string = "https://www.youtube.com/watch?v=\(id)"
        if let startSeconds { string += "&t=\(startSeconds)s" }
        return URL(string: string)!
    }

    /// Watch-page URL for a bare ID (used for the "Watch on YouTube" fallback). Nil for invalid IDs.
    public static func watchURL(id: String, startSeconds: Int? = nil) -> URL? {
        return YouTubeLink(id: id, startSeconds: startSeconds)?.watchURL
    }

    // MARK: Parsing

    /// Parses anything a person is likely to paste: watch URLs, `youtu.be/` short links, `/shorts/`,
    /// `/embed/`, `/live/`, `/v/`, `m.`/`music.`/`www.` hosts, extra tracking parameters, start times
    /// (`t=90`, `t=1m30s`, `start=90`, `#t=90`) or a bare 11-character ID.
    public static func parse(_ string: String) -> YouTubeLink? {
        var text = string.trimmingCharacters(in: .whitespacesAndNewlines)
        // Tolerate "<url>" and quoted pastes.
        text = text.trimmingCharacters(in: CharacterSet(charactersIn: "<>\"'"))
        guard !text.isEmpty else { return nil }

        if let bare = YouTubeLink(id: text) { return bare }

        if text.contains("://") {
            let lower = text.lowercased()
            guard lower.hasPrefix("http://") || lower.hasPrefix("https://") else { return nil }
        } else {
            text = "https://" + text
        }

        guard let comps = URLComponents(string: text), let rawHost = comps.host?.lowercased(), !rawHost.isEmpty else {
            return nil
        }
        var host = rawHost
        if host.hasPrefix("www.") { host = String(host.dropFirst(4)) }

        let isShortHost = host == "youtu.be"
        let isYouTubeHost = host == "youtube.com" || host.hasSuffix(".youtube.com")
            || host == "youtube-nocookie.com" || host.hasSuffix(".youtube-nocookie.com")
        guard isShortHost || isYouTubeHost else { return nil }

        let segments = comps.path.split(separator: "/").map(String.init)
        let query = comps.queryItems ?? []
        func queryValue(_ name: String) -> String? {
            return query.first(where: { $0.name.lowercased() == name })?.value
        }

        var candidate: String?
        if isShortHost {
            candidate = segments.first
        } else if let first = segments.first?.lowercased() {
            switch first {
            case "shorts", "embed", "live", "v", "e":
                candidate = segments.count > 1 ? segments[1] : nil
            case "watch":
                candidate = queryValue("v")
            default:
                candidate = nil
            }
        } else {
            candidate = queryValue("v")
        }
        guard let idString = candidate, isValidID(idString) else { return nil }

        var start: Int?
        for name in ["t", "start", "time_continue"] {
            if let value = queryValue(name), let seconds = parseTimestamp(value) {
                start = seconds
                break
            }
        }
        if start == nil, let fragment = comps.fragment {
            // "#t=90" or "#t=1m30s"
            if fragment.lowercased().hasPrefix("t="), let seconds = parseTimestamp(String(fragment.dropFirst(2))) {
                start = seconds
            }
        }
        return YouTubeLink(id: idString, startSeconds: start)
    }

    /// Parses `90`, `90s`, `1m30s`, `1h2m3s`, `2m` and `1:30` / `1:02:03` into seconds. Nil when invalid or zero.
    public static func parseTimestamp(_ raw: String) -> Int? {
        let text = raw.trimmingCharacters(in: .whitespaces).lowercased()
        guard !text.isEmpty else { return nil }

        func positive(_ n: Int?) -> Int? {
            guard let n, n > 0 else { return nil }
            return n
        }

        if text.contains(":") {
            let parts = text.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
            guard parts.count >= 2, parts.count <= 3 else { return nil }
            var total = 0
            for part in parts {
                guard !part.isEmpty, part.count <= 6, part.allSatisfy({ $0.isASCII && $0.isNumber }),
                      let n = Int(part) else { return nil }
                total = total * 60 + n
            }
            return positive(total)
        }

        if text.allSatisfy({ $0.isASCII && $0.isNumber }) {
            guard text.count <= 7 else { return nil }
            return positive(Int(text))
        }

        var total = 0
        var digits = ""
        for ch in text {
            if ch.isASCII && ch.isNumber {
                digits.append(ch)
                if digits.count > 7 { return nil }
            } else if ch == "h" || ch == "m" || ch == "s" {
                guard let n = Int(digits) else { return nil }
                digits = ""
                switch ch {
                case "h": total += n * 3600
                case "m": total += n * 60
                default: total += n
                }
            } else {
                return nil
            }
        }
        if !digits.isEmpty {
            // Trailing number without a unit ("1m30") counts as seconds.
            guard let n = Int(digits) else { return nil }
            total += n
        }
        return positive(total)
    }
}
