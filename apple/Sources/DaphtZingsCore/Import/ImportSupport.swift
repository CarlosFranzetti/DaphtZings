import Foundation

// MARK: - File kinds

/// What a file the user hands to the import wizard looks like.
public enum ImportFileKind: String, Hashable, Sendable {
    case boardROMZip      // Daphne board ROM set (roms/<name>.zip)
    case scriptZip        // Singe zip ROM (-zlua)
    case archive          // a zip that holds game files (rompack, nested zips)
    case singeScript      // loose .singe script
    case framefile        // Hypseus frame file (.txt)
    case video            // .m2v
    case audio            // .ogg
    case foreignVideo     // mp4/mkv/vob/... that needs converting
    case supportFile      // any other file inside a game folder (scripts, fonts, images)
    case unknown

    public var displayName: String {
        switch self {
        case .boardROMZip: return "Board ROM"
        case .scriptZip: return "Singe script zip"
        case .archive: return "Archive"
        case .singeScript: return "Singe script"
        case .framefile: return "Frame file"
        case .video: return "Video (.m2v)"
        case .audio: return "Audio (.ogg)"
        case .foreignVideo: return "Video (needs converting)"
        case .supportFile: return "Support file"
        case .unknown: return "Unrecognised"
        }
    }
}

public enum MediaFormats {
    /// Containers Hypseus can't play directly. They can be converted to .m2v with ffmpeg.
    public static let foreignVideoExtensions: Set<String> = [
        "mp4", "mkv", "vob", "avi", "mov", "m4v", "mpg", "mpeg", "ts", "webm", "wmv", "divx", "m2ts"
    ]
    /// Audio formats that can be converted to .ogg.
    public static let foreignAudioExtensions: Set<String> = [
        "wav", "mp3", "flac", "m4a", "aac", "ac3", "mka", "wma", "opus", "aiff"
    ]
    /// Containers that normally already hold MPEG-2 video, so the video stream can be copied.
    static let mpeg2Containers: Set<String> = ["vob", "mpg", "mpeg"]

    public static func isForeignVideo(_ url: URL) -> Bool {
        return foreignVideoExtensions.contains(url.pathExtension.lowercased())
    }

    public static func isForeignAudio(_ url: URL) -> Bool {
        return foreignAudioExtensions.contains(url.pathExtension.lowercased())
    }
}

// MARK: - Placement target

public enum PlacementTarget: Hashable, Sendable {
    /// The DaphtZings library (`~/DaphtZings/hypseus/...`).
    case library
    /// An EmuELEC / Batocera style root: `<root>/daphne/<name>.daphne/...`.
    case externalRoot(URL)

    public var isExternal: Bool {
        if case .externalRoot = self { return true }
        return false
    }

    public var label: String {
        switch self {
        case .library: return "DaphtZings library"
        case .externalRoot(let url): return url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent
        }
    }
}

// MARK: - File system helpers (internal)

enum ImportFS {
    static func isDirectory(_ url: URL) -> Bool {
        var d: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &d) && d.boolValue
    }

    static func exists(_ url: URL) -> Bool {
        return FileManager.default.fileExists(atPath: url.path)
    }

    /// True for anything on disk, including a dangling symlink.
    static func existsOrIsLink(_ url: URL) -> Bool {
        if FileManager.default.fileExists(atPath: url.path) { return true }
        return (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil
    }

    static func fileSize(_ url: URL) -> Int64 {
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.resolvingSymlinksInPath().path)
        if let n = attrs?[.size] as? NSNumber { return n.int64Value }
        return 0
    }

    static func header(of url: URL, count: Int) -> [UInt8] {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return [] }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: count) else { return [] }
        return [UInt8](data)
    }

    static func hasZipMagic(_ url: URL) -> Bool {
        let h = header(of: url, count: 4)
        guard h.count == 4, h[0] == 0x50, h[1] == 0x4B else { return false }
        return (h[2] == 0x03 && h[3] == 0x04) || (h[2] == 0x05 && h[3] == 0x06)
    }

    /// Short name of a recognisable non-zip archive, for friendlier messages.
    static func otherArchiveName(_ url: URL) -> String? {
        let h = header(of: url, count: 4)
        if h.count >= 2, h[0] == 0x37, h[1] == 0x7A { return "7-Zip" }
        if h.count >= 4, h[0] == 0x52, h[1] == 0x61, h[2] == 0x72, h[3] == 0x21 { return "RAR" }
        if h.count >= 2, h[0] == 0x1F, h[1] == 0x8B { return "gzip" }
        return nil
    }

    static func isOggHeader(_ h: [UInt8]) -> Bool {
        return h.count >= 4 && h[0] == 0x4F && h[1] == 0x67 && h[2] == 0x67 && h[3] == 0x53
    }

    static func isMPEGVideoHeader(_ h: [UInt8]) -> Bool {
        return h.count >= 4 && h[0] == 0x00 && h[1] == 0x00 && h[2] == 0x01 && (h[3] == 0xB3 || h[3] == 0xBA)
    }

    static func std(_ url: URL) -> String {
        return url.standardizedFileURL.path
    }

    static func isUnder(_ url: URL, _ root: URL) -> Bool {
        let p = std(url)
        let r = std(root)
        if p == r { return true }
        return p.hasPrefix(r.hasSuffix("/") ? r : r + "/")
    }

    static func readText(_ url: URL) -> String? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
    }
}

// MARK: - Name index

/// Case-insensitive index of file and folder names under some roots (names only, nothing is read).
final class FileIndex {
    private(set) var files: [String: [URL]] = [:]
    private(set) var dirs: [String: [URL]] = [:]
    private(set) var zips: [URL] = []
    private(set) var truncated = false

    init(roots: [URL], maxDepth: Int, cap: Int = 40_000) {
        let fm = FileManager.default
        var count = 0
        for root in roots {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: root.path, isDirectory: &isDir) else { continue }
            if !isDir.boolValue {
                add(file: root)
                continue
            }
            guard let walker = fm.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey],
                                             options: [.skipsHiddenFiles]) else { continue }
            while let object = walker.nextObject() {
                guard let url = object as? URL else { continue }
                if walker.level > maxDepth {
                    walker.skipDescendants()
                    continue
                }
                if url.path.contains("/__MACOSX/") || url.lastPathComponent == "__MACOSX" {
                    walker.skipDescendants()
                    continue
                }
                count += 1
                if count > cap {
                    truncated = true
                    break
                }
                let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? false
                if isDirectory {
                    dirs[url.lastPathComponent.lowercased(), default: []].append(url)
                } else {
                    add(file: url)
                }
            }
        }
        for key in files.keys { files[key]?.sort { $0.path < $1.path } }
        for key in dirs.keys { dirs[key]?.sort { $0.path < $1.path } }
        zips.sort { $0.path < $1.path }
    }

    private func add(file url: URL) {
        files[url.lastPathComponent.lowercased(), default: []].append(url)
        if url.pathExtension.lowercased() == "zip" { zips.append(url) }
    }

    func file(named name: String) -> [URL] {
        return files[name.lowercased()] ?? []
    }

    func directory(named name: String) -> [URL] {
        return dirs[name.lowercased()] ?? []
    }
}

/// Memoises zip central-directory listings.
final class ZipEntryCache {
    private var cache: [String: [String]?] = [:]

    func names(_ url: URL) -> [String]? {
        let key = url.standardizedFileURL.path
        if let hit = cache[key] { return hit }
        let names = ZipDirectory.entryNames(at: url)
        cache[key] = .some(names)
        return names
    }
}
