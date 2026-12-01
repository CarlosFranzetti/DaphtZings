import Foundation

/// Magic-byte image detection (provider error pages must never be saved as artwork).
enum ArtworkImageSniffer {
    /// "png", "jpg", "webp", "gif" or nil when the bytes are not a known image.
    static func fileExtension(for data: Data) -> String? {
        let b = [UInt8](data.prefix(12))
        if b.count >= 8, b[0] == 0x89, b[1] == 0x50, b[2] == 0x4E, b[3] == 0x47 { return "png" }
        if b.count >= 3, b[0] == 0xFF, b[1] == 0xD8, b[2] == 0xFF { return "jpg" }
        if b.count >= 12, b[0] == 0x52, b[1] == 0x49, b[2] == 0x46, b[3] == 0x46,
           b[8] == 0x57, b[9] == 0x45, b[10] == 0x42, b[11] == 0x50 { return "webp" }
        if b.count >= 4, b[0] == 0x47, b[1] == 0x49, b[2] == 0x46, b[3] == 0x38 { return "gif" }
        return nil
    }
}

/// Reads and writes `paths.artwork/<game.id>/`.
struct ArtworkStore: Sendable {
    let paths: LibraryPaths

    func directory(for gameID: String) -> URL {
        return paths.artwork.appendingPathComponent(gameID, isDirectory: true)
    }

    /// Existing non-empty file for `kind` (any allowed extension).
    func existingFile(kind: ArtworkKind, in directory: URL) -> URL? {
        let fm = FileManager.default
        for ext in kind.allowedExtensions {
            let url = directory.appendingPathComponent("\(kind.rawValue).\(ext)")
            if let attributes = try? fm.attributesOfItem(atPath: url.path),
               let size = attributes[.size] as? NSNumber, size.intValue > 0 {
                return url
            }
        }
        return nil
    }

    /// Atomic write; removes the same kind stored under another extension.
    func write(_ data: Data, kind: ArtworkKind, ext: String, in directory: URL) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = directory.appendingPathComponent("\(kind.rawValue).\(ext)")
        try data.write(to: destination, options: .atomic)
        for other in kind.allowedExtensions where other != ext {
            let stale = directory.appendingPathComponent("\(kind.rawValue).\(other)")
            if fm.fileExists(atPath: stale.path) { try? fm.removeItem(at: stale) }
        }
        return destination
    }

    /// Merges `entries` into `sources.json` (entries for untouched kinds are preserved).
    func mergeSources(gameID: String, entries: [ArtworkKind: ArtworkSources.Entry], in directory: URL) throws {
        if entries.isEmpty { return }
        var sources = ArtworkSources.load(from: directory) ?? ArtworkSources(gameID: gameID)
        sources.gameID = gameID
        sources.updated = ISO8601DateFormatter().string(from: Date())
        for (kind, entry) in entries {
            sources.files[kind.rawValue] = entry
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(sources)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: directory.appendingPathComponent("sources.json"), options: .atomic)
    }
}
