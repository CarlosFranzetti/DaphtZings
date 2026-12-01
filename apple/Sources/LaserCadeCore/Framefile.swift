import Foundation

public struct Framefile: Hashable, Sendable {
    public var mediaDirectory: String
    public var entries: [Entry]

    public struct Entry: Hashable, Sendable {
        public var frame: Int
        public var file: String

        public init(frame: Int, file: String) {
            self.frame = frame
            self.file = file
        }
    }

    public init(mediaDirectory: String = ".", entries: [Entry] = []) {
        self.mediaDirectory = mediaDirectory
        self.entries = entries
    }

    /// Distinct file names, in first-seen order.
    public var uniqueFiles: [String] {
        var seen = Set<String>()
        var out: [String] = []
        for entry in entries where !seen.contains(entry.file) {
            seen.insert(entry.file)
            out.append(entry.file)
        }
        return out
    }
}

/// Hypseus/VLDP frame file: first line is the media directory (relative to the frame file),
/// then `<frame> <file.m2v>` lines.
public enum FramefileParser {
    public static func parse(_ text: String) -> Framefile {
        var lines = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
        if let first = lines.first, first.hasPrefix("\u{FEFF}") {
            lines[0] = String(first.dropFirst())
        }

        var mediaDirectory = "."
        var entries: [Framefile.Entry] = []
        var firstLineConsumed = false

        for raw in lines {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if !firstLineConsumed {
                firstLineConsumed = true
                // A first line that already looks like a frame entry means "no directory line".
                if parseEntry(line) == nil {
                    mediaDirectory = line.isEmpty ? "." : line
                    continue
                }
            }
            if line.isEmpty || line.hasPrefix("#") { continue }
            if let entry = parseEntry(line) {
                entries.append(entry)
            }
        }
        return Framefile(mediaDirectory: mediaDirectory, entries: entries)
    }

    public static func parse(url: URL) throws -> Framefile {
        let data = try Data(contentsOf: url)
        let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
        return parse(text)
    }

    /// True when line 1 already looks like a `<frame> <file>` entry. Hypseus treats line 1 as the media
    /// folder, so such a file would be read wrongly even though `parse` is forgiving about it.
    public static func firstLineIsEntry(_ text: String) -> Bool {
        var body = text
        if body.hasPrefix("\u{FEFF}") { body = String(body.dropFirst()) }
        let first = body
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
            .first ?? ""
        return parseEntry(first) != nil
    }

    private static func parseEntry(_ line: String) -> Framefile.Entry? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard let split = trimmed.firstIndex(where: { $0 == " " || $0 == "\t" }) else { return nil }
        let head = String(trimmed[trimmed.startIndex..<split])
        guard let frame = Int(head) else { return nil }
        let file = String(trimmed[split...]).trimmingCharacters(in: .whitespaces)
        if file.isEmpty { return nil }
        return Framefile.Entry(frame: frame, file: file)
    }
}

extension Framefile {
    /// Text of a Hypseus frame file: the media directory on line 1, then one `<frame> <file>` line each.
    public func rendered() -> String {
        var lines: [String] = [mediaDirectory]
        for entry in entries {
            lines.append("\(entry.frame) \(entry.file)")
        }
        return lines.joined(separator: "\n") + "\n"
    }
}
