import Foundation

public struct HistoryDocument: Sendable {
    public var frontMatter: [String: String]
    public var sources: [GameLink]
    public var markdown: String
    public var confidence: String?

    public init(frontMatter: [String: String] = [:], sources: [GameLink] = [], markdown: String = "", confidence: String? = nil) {
        self.frontMatter = frontMatter
        self.sources = sources
        self.markdown = markdown
        self.confidence = confidence
    }
}

/// Parses `data/history/<workId>.md`: a simple YAML-subset front matter
/// (`key: value` lines plus one `sources:` list of `- label:` / `url:` pairs) followed by Markdown.
public enum HistoryParser {
    public static func parse(_ text: String) -> HistoryDocument {
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var lines = normalized.components(separatedBy: "\n")

        // Strip a UTF-8 BOM if present.
        if let first = lines.first, first.hasPrefix("\u{FEFF}") {
            lines[0] = String(first.dropFirst())
        }

        // Front matter must open on the first non-empty line with `---`.
        var start = 0
        while start < lines.count && lines[start].trimmingCharacters(in: .whitespaces).isEmpty {
            start += 1
        }
        guard start < lines.count, lines[start].trimmingCharacters(in: .whitespaces) == "---" else {
            return HistoryDocument(markdown: normalized.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        var end: Int? = nil
        var i = start + 1
        while i < lines.count {
            if lines[i].trimmingCharacters(in: .whitespaces) == "---" {
                end = i
                break
            }
            i += 1
        }
        guard let endIndex = end else {
            // Unterminated front matter: treat everything as Markdown.
            return HistoryDocument(markdown: normalized.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        let fmLines = Array(lines[(start + 1)..<endIndex])
        let bodyLines = Array(lines[(endIndex + 1)...])
        let (frontMatter, sources) = parseFrontMatter(fmLines)
        let markdown = bodyLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return HistoryDocument(
            frontMatter: frontMatter,
            sources: sources,
            markdown: markdown,
            confidence: frontMatter["confidence"]
        )
    }

    private static func parseFrontMatter(_ lines: [String]) -> ([String: String], [GameLink]) {
        var front: [String: String] = [:]
        var sources: [GameLink] = []
        var inSources = false
        var currentLabel: String? = nil
        var currentURL: String? = nil

        func flush() {
            if let url = currentURL {
                sources.append(GameLink(label: currentLabel ?? url, url: url))
            } else if let label = currentLabel {
                sources.append(GameLink(label: label, url: ""))
            }
            currentLabel = nil
            currentURL = nil
        }

        func assign(_ pair: (String, String)) {
            switch pair.0 {
            case "label": currentLabel = pair.1
            case "url": currentURL = pair.1
            default: break
            }
        }

        for raw in lines {
            if raw.trimmingCharacters(in: .whitespaces).isEmpty { continue }
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("#") { continue }
            let indented = raw.hasPrefix(" ") || raw.hasPrefix("\t")

            if inSources && (indented || trimmed.hasPrefix("- ") || trimmed == "-") {
                if trimmed.hasPrefix("-") {
                    flush()
                    let rest = String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces)
                    if let pair = splitKeyValue(rest) {
                        assign(pair)
                    }
                } else if let pair = splitKeyValue(trimmed) {
                    assign(pair)
                }
                continue
            }

            // A top-level key ends any sources list.
            if inSources {
                flush()
                inSources = false
            }
            guard let (key, value) = splitKeyValue(trimmed) else { continue }
            if key == "sources" {
                inSources = true
                if !value.isEmpty {
                    front["sources"] = value
                }
                continue
            }
            front[key] = value
        }
        if inSources { flush() }
        return (front, sources)
    }

    /// Splits at the first colon. Returns nil when there is no key.
    private static func splitKeyValue(_ s: String) -> (String, String)? {
        guard let colon = s.firstIndex(of: ":") else { return nil }
        let key = s[s.startIndex..<colon].trimmingCharacters(in: .whitespaces)
        if key.isEmpty { return nil }
        let value = s[s.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        return (key, unquote(value))
    }

    private static func unquote(_ s: String) -> String {
        guard s.count >= 2, let first = s.first, let last = s.last else { return s }
        if (first == "\"" && last == "\"") || (first == "'" && last == "'") {
            return String(s.dropFirst().dropLast())
        }
        return s
    }
}
