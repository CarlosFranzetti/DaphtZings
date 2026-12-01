import Foundation

/// Title normalisation and fuzzy matching used to line our catalog titles up with
/// scraper databases ("Dragon's Lair (1080p Framework)" == "Dragon's Lair").
public enum TitleMatcher {
    /// Minimum similarity for the fuzzy fallback.
    public static let fuzzyThreshold = 0.88

    /// Words that only describe our packaging/version, never the game itself.
    private static let noiseTokens: Set<String> = [
        "the", "hd", "enhanced", "1080p", "720p", "4k", "legacy", "framework", "remastered"
    ]

    /// Roman numerals are folded to arabic digits so "II" and "2" compare equal.
    /// ("i", "v" and "x" are left alone: too ambiguous as single letters.)
    private static let romanNumerals: [String: String] = [
        "ii": "2", "iii": "3", "iv": "4", "vi": "6", "vii": "7", "viii": "8", "ix": "9"
    ]

    /// Lowercase, strip diacritics, drop bracketed groups ("(2-player)", "(legacy)", "[x]"),
    /// drop apostrophes, replace other punctuation with spaces, remove "the", "hd", "enhanced",
    /// "1080p", "N-player" style suffixes, and map roman numerals to arabic digits.
    public static func normalize(_ s: String) -> String {
        let folded = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()

        var stripped = ""
        var depth = 0
        for ch in folded {
            switch ch {
            case "(", "[":
                depth += 1
                stripped.append(" ")
            case ")", "]":
                if depth > 0 { depth -= 1 }
                stripped.append(" ")
            case "'", "\u{2019}", "\u{2018}", "`":
                break
            case "&":
                if depth == 0 { stripped.append(" and ") }
            default:
                if depth == 0 { stripped.append(ch) }
            }
        }

        var tokens: [String] = []
        var current = ""
        for ch in stripped {
            if ch.isLetter || ch.isNumber {
                current.append(ch)
            } else if !current.isEmpty {
                tokens.append(current)
                current = ""
            }
        }
        if !current.isEmpty { tokens.append(current) }

        var result: [String] = []
        var i = 0
        while i < tokens.count {
            let token = tokens[i]
            // "2 player" / "2 players"
            if isDigits(token), i + 1 < tokens.count, tokens[i + 1] == "player" || tokens[i + 1] == "players" {
                i += 2
                continue
            }
            // "2player" / "2players"
            if isPlayerCount(token) {
                i += 1
                continue
            }
            let mapped = romanNumerals[token] ?? token
            if !noiseTokens.contains(mapped) {
                result.append(mapped)
            }
            i += 1
        }
        if result.isEmpty { return tokens.joined(separator: " ") }
        return result.joined(separator: " ")
    }

    /// 0...1 similarity of the *normalised* forms (1 - Levenshtein / longest length).
    public static func similarity(_ a: String, _ b: String) -> Double {
        return normalizedSimilarity(normalize(a), normalize(b))
    }

    // MARK: - Internals

    static func normalizedSimilarity(_ x: String, _ y: String) -> Double {
        if x == y { return x.isEmpty ? 0 : 1 }
        let ax = Array(x.unicodeScalars)
        let ay = Array(y.unicodeScalars)
        let longest = max(ax.count, ay.count)
        if longest == 0 { return 0 }
        let distance = levenshtein(ax, ay, limit: nil)
        return 1 - Double(distance) / Double(longest)
    }

    /// Classic two-row Levenshtein. With `limit`, returns `limit + 1` as soon as the
    /// distance is known to exceed it.
    static func levenshtein(_ a: [Unicode.Scalar], _ b: [Unicode.Scalar], limit: Int?) -> Int {
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var previous = Array(0...b.count)
        var current = [Int](repeating: 0, count: b.count + 1)
        for i in 1...a.count {
            current[0] = i
            var rowMin = current[0]
            for j in 1...b.count {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                let value = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + cost)
                current[j] = value
                if value < rowMin { rowMin = value }
            }
            if let limit = limit, rowMin > limit { return limit + 1 }
            swap(&previous, &current)
        }
        return previous[b.count]
    }

    private static func isDigits(_ s: String) -> Bool {
        return !s.isEmpty && s.allSatisfy { $0.isNumber }
    }

    private static func isPlayerCount(_ token: String) -> Bool {
        for suffix in ["players", "player"] where token.hasSuffix(suffix) {
            let prefix = String(token.dropLast(suffix.count))
            return isDigits(prefix)
        }
        return false
    }
}
