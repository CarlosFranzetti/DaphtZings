import Foundation

/// Per-operation directory listing cache with case-insensitive lookups.
/// Not shared across threads: create one per scan / resolve call.
final class DirectoryLister {
    private var cache: [String: [String]] = [:]
    private let fm = FileManager.default

    init() {}

    func contents(_ dir: URL) -> [String] {
        let key = dir.path
        if let hit = cache[key] { return hit }
        let names = (try? fm.contentsOfDirectory(atPath: key)) ?? []
        let sorted = names.sorted()
        cache[key] = sorted
        return sorted
    }

    func invalidate() {
        cache.removeAll()
    }

    func isDirectory(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        return fm.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
    }

    func isFile(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        return fm.fileExists(atPath: url.path, isDirectory: &isDir) && !isDir.boolValue
    }

    func exists(_ url: URL) -> Bool {
        return fm.fileExists(atPath: url.path)
    }

    /// Finds `name` inside `dir`, exact match first, then case-insensitive.
    func find(_ name: String, in dir: URL) -> URL? {
        if name.isEmpty { return nil }
        let exact = dir.appendingPathComponent(name)
        if fm.fileExists(atPath: exact.path) { return exact }
        let lower = name.lowercased()
        for entry in contents(dir) where entry.lowercased() == lower {
            return dir.appendingPathComponent(entry)
        }
        return nil
    }

    /// Resolves a relative path (may contain `/`, `.`, `..`) under `base`, case-insensitively per component.
    func resolve(_ relative: String, under base: URL) -> URL? {
        if relative.hasPrefix("/") {
            let url = URL(fileURLWithPath: relative)
            return fm.fileExists(atPath: url.path) ? url : nil
        }
        var current = base
        for part in relative.split(separator: "/", omittingEmptySubsequences: true) {
            let comp = String(part)
            if comp == "." { continue }
            if comp == ".." {
                current = current.deletingLastPathComponent()
                continue
            }
            guard let next = find(comp, in: current) else { return nil }
            current = next
        }
        return current
    }

    /// First entry of `dir` whose extension (lowercased) is in `extensions`.
    func firstFile(in dir: URL, extensions: Set<String>) -> URL? {
        for entry in contents(dir) {
            let ext = (entry as NSString).pathExtension.lowercased()
            if extensions.contains(ext) {
                let url = dir.appendingPathComponent(entry)
                if isFile(url) { return url }
            }
        }
        return nil
    }
}

enum ToolError: Error, LocalizedError {
    case failed(tool: String, status: Int32, output: String)

    var errorDescription: String? {
        switch self {
        case let .failed(tool, status, output):
            return "\(tool) failed with status \(status): \(output)"
        }
    }
}

/// Runs an executable synchronously, throwing if the exit status is non-zero.
func runTool(_ path: String, _ arguments: [String]) throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = arguments
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = pipe
    try process.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    if process.terminationStatus != 0 {
        let text = String(data: data, encoding: .utf8) ?? ""
        throw ToolError.failed(tool: path, status: process.terminationStatus, output: String(text.suffix(500)))
    }
}

/// Minimal zip central-directory reader, used to list entry names without extracting.
enum ZipDirectory {
    static func entryNames(at url: URL) -> [String]? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        do {
            let size = try handle.seekToEnd()
            if size < 22 { return nil }
            let tailLength = min(size, 65_557)
            try handle.seek(toOffset: size - tailLength)
            guard let tail = try handle.read(upToCount: Int(tailLength)) else { return nil }
            let bytes = [UInt8](tail)
            // Find the End Of Central Directory record (PK\x05\x06), scanning backwards.
            var eocd = -1
            var i = bytes.count - 22
            while i >= 0 {
                if bytes[i] == 0x50 && bytes[i + 1] == 0x4B && bytes[i + 2] == 0x05 && bytes[i + 3] == 0x06 {
                    eocd = i
                    break
                }
                i -= 1
            }
            if eocd < 0 { return nil }
            let count = Int(le16(bytes, eocd + 10))
            let cdSize = UInt64(le32(bytes, eocd + 12))
            let cdOffset = UInt64(le32(bytes, eocd + 16))
            if cdOffset == 0xFFFF_FFFF || cdSize == 0xFFFF_FFFF { return nil }  // zip64: not supported here
            if cdOffset + cdSize > size { return nil }
            try handle.seek(toOffset: cdOffset)
            guard let cdData = try handle.read(upToCount: Int(cdSize)) else { return nil }
            let cd = [UInt8](cdData)
            var names: [String] = []
            var p = 0
            var read = 0
            while p + 46 <= cd.count && read < count {
                if !(cd[p] == 0x50 && cd[p + 1] == 0x4B && cd[p + 2] == 0x01 && cd[p + 3] == 0x02) { break }
                let nameLen = Int(le16(cd, p + 28))
                let extraLen = Int(le16(cd, p + 30))
                let commentLen = Int(le16(cd, p + 32))
                let nameStart = p + 46
                if nameStart + nameLen > cd.count { break }
                let nameBytes = Array(cd[nameStart..<(nameStart + nameLen)])
                names.append(String(decoding: nameBytes, as: UTF8.self))
                p = nameStart + nameLen + extraLen + commentLen
                read += 1
            }
            return names
        } catch {
            return nil
        }
    }

    private static func le16(_ b: [UInt8], _ o: Int) -> UInt16 {
        return UInt16(b[o]) | (UInt16(b[o + 1]) << 8)
    }

    private static func le32(_ b: [UInt8], _ o: Int) -> UInt32 {
        return UInt32(b[o]) | (UInt32(b[o + 1]) << 8) | (UInt32(b[o + 2]) << 16) | (UInt32(b[o + 3]) << 24)
    }
}
