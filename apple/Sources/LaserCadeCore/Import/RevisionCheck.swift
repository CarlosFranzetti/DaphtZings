import Foundation

// The "ROM and disc revision check".
//
// Hypseus loads a game's ROM files from `<game type>.zip` and only warns when a file's CRC-32 is not the one it
// expects, so a ROM set that is named right but holds another revision runs without complaint and plays the wrong
// game code. Laserdiscs differ in system (NTSC 23.976 / 29.97 fps, PAL 25 fps) and in content (Space Ace '83 versus
// '91). This file works out which ROM revision and which disc a library holds, and whether they belong together.
//
// Everything is read-only and offline: zip central directories, the first bytes of an `.m2v`, and the `.dat` index
// that Hypseus writes next to each `.m2v`.

// MARK: - CRC-32

public enum CRC32 {
    private static let table: [UInt32] = (0..<256).map { index -> UInt32 in
        var c = UInt32(index)
        for _ in 0..<8 {
            c = (c & 1) != 0 ? (0xEDB8_8320 ^ (c >> 1)) : (c >> 1)
        }
        return c
    }

    public static func checksum(_ bytes: [UInt8]) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in bytes {
            crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
        }
        return ~crc
    }

    public static func checksum(_ data: Data) -> UInt32 {
        return checksum([UInt8](data))
    }

    /// Eight lowercase hex digits, the way `revisions.json` spells a checksum.
    public static func hex(_ value: UInt32) -> String {
        let digits = String(value, radix: 16)
        return String(repeating: "0", count: max(0, 8 - digits.count)) + digits
    }
}

// MARK: - Zip central directory

public struct ZipEntryInfo: Hashable, Sendable {
    public var name: String
    public var size: UInt64
    public var compressedSize: UInt64
    public var crc32: UInt32

    public init(name: String, size: UInt64, compressedSize: UInt64, crc32: UInt32) {
        self.name = name
        self.size = size
        self.compressedSize = compressedSize
        self.crc32 = crc32
    }

    public var isDirectory: Bool { name.hasSuffix("/") }
    public var leafName: String { (name as NSString).lastPathComponent }
}

/// Reads entry names, sizes and CRC-32s from a zip's central directory without decompressing anything. Stored and
/// deflated entries look the same here. Zip64 archives are not supported (a ROM set is a few hundred kilobytes).
public enum ZipCentralDirectory {
    public static func entries(at url: URL) -> [ZipEntryInfo]? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        do {
            let size = try handle.seekToEnd()
            if size < 22 { return nil }
            let tailLength = min(size, 65_557)
            try handle.seek(toOffset: size - tailLength)
            guard let tail = try handle.read(upToCount: Int(tailLength)) else { return nil }
            guard let record = endRecord(in: [UInt8](tail)) else { return nil }
            if record.count == 0 { return [] }
            if record.directoryOffset + record.directorySize > size { return nil }
            try handle.seek(toOffset: record.directoryOffset)
            guard let directory = try handle.read(upToCount: Int(record.directorySize)) else { return nil }
            return parse(directory: [UInt8](directory), count: record.count)
        } catch {
            return nil
        }
    }

    /// Reads a whole zip held in memory (used for small archives and in tests).
    public static func entries(in data: Data) -> [ZipEntryInfo]? {
        let bytes = [UInt8](data)
        if bytes.count < 22 { return nil }
        guard let record = endRecord(in: bytes) else { return nil }
        if record.count == 0 { return [] }
        let start = Int(record.directoryOffset)
        let end = start + Int(record.directorySize)
        if end > bytes.count { return nil }
        return parse(directory: Array(bytes[start..<end]), count: record.count)
    }

    private struct EndRecord {
        var count: Int
        var directorySize: UInt64
        var directoryOffset: UInt64
    }

    private static func endRecord(in bytes: [UInt8]) -> EndRecord? {
        var i = bytes.count - 22
        while i >= 0 {
            if bytes[i] == 0x50 && bytes[i + 1] == 0x4B && bytes[i + 2] == 0x05 && bytes[i + 3] == 0x06 {
                let count = Int(le16(bytes, i + 10))
                let size = UInt64(le32(bytes, i + 12))
                let offset = UInt64(le32(bytes, i + 16))
                if size == 0xFFFF_FFFF || offset == 0xFFFF_FFFF { return nil }   // zip64
                return EndRecord(count: count, directorySize: size, directoryOffset: offset)
            }
            i -= 1
        }
        return nil
    }

    private static func parse(directory cd: [UInt8], count: Int) -> [ZipEntryInfo] {
        var entries: [ZipEntryInfo] = []
        var p = 0
        var read = 0
        while p + 46 <= cd.count && read < count {
            if !(cd[p] == 0x50 && cd[p + 1] == 0x4B && cd[p + 2] == 0x01 && cd[p + 3] == 0x02) { break }
            let crc = le32(cd, p + 16)
            let compressed = UInt64(le32(cd, p + 20))
            let size = UInt64(le32(cd, p + 24))
            let nameLength = Int(le16(cd, p + 28))
            let extraLength = Int(le16(cd, p + 30))
            let commentLength = Int(le16(cd, p + 32))
            let nameStart = p + 46
            if nameStart + nameLength > cd.count { break }
            let name = String(decoding: cd[nameStart..<(nameStart + nameLength)], as: UTF8.self)
            entries.append(ZipEntryInfo(name: name, size: size, compressedSize: compressed, crc32: crc))
            p = nameStart + nameLength + extraLength + commentLength
            read += 1
        }
        return entries
    }

    private static func le16(_ b: [UInt8], _ o: Int) -> UInt16 {
        return UInt16(b[o]) | (UInt16(b[o + 1]) << 8)
    }

    private static func le32(_ b: [UInt8], _ o: Int) -> UInt32 {
        return UInt32(b[o]) | (UInt32(b[o + 1]) << 8) | (UInt32(b[o + 2]) << 16) | (UInt32(b[o + 3]) << 24)
    }
}

// MARK: - ROM set identification

public enum RomMatchQuality: Int, Hashable, Sendable, Comparable {
    /// Some files match, others are missing, renamed or have another checksum.
    case partial = 1
    /// Every file of the set matches, and the zip holds other files as well.
    case superset = 2
    /// Every file of the set matches and nothing else is in the zip.
    case exact = 3

    public static func < (lhs: RomMatchQuality, rhs: RomMatchQuality) -> Bool {
        return lhs.rawValue < rhs.rawValue
    }

    public var label: String {
        switch self {
        case .partial: return "partly matches"
        case .superset: return "matches, with extra files"
        case .exact: return "matches exactly"
        }
    }
}

/// A file whose checksum is right but whose name is not the one Hypseus looks for.
public struct RomRename: Hashable, Sendable {
    public var expected: String
    public var found: String

    public init(expected: String, found: String) {
        self.expected = expected
        self.found = found
    }
}

/// How well one zip (or folder) fits one game type's own ROM files.
public struct RomSetMatch: Hashable, Sendable, Identifiable {
    public var gameType: String
    public var label: String
    public var quality: RomMatchQuality
    /// Files found under the right name with the right CRC-32.
    public var matched: [String]
    /// Files found under the right name but with another CRC-32 (often another revision's file).
    public var mismatched: [String]
    /// Files whose CRC-32 is right but whose name is wrong.
    public var renamed: [RomRename]
    public var missing: [String]
    /// Files in the zip that this game type does not use.
    public var extra: [String]
    /// How many files the game type keeps in its own zip.
    public var ownCount: Int
    public var score: Double

    public var id: String { gameType }
    public var isComplete: Bool { quality == .exact || quality == .superset }

    public init(gameType: String, label: String, quality: RomMatchQuality, matched: [String] = [],
                mismatched: [String] = [], renamed: [RomRename] = [], missing: [String] = [], extra: [String] = [],
                ownCount: Int, score: Double) {
        self.gameType = gameType
        self.label = label
        self.quality = quality
        self.matched = matched
        self.mismatched = mismatched
        self.renamed = renamed
        self.missing = missing
        self.extra = extra
        self.ownCount = ownCount
        self.score = score
    }

    /// "missing a, b; c has another checksum; d is named e" in plain words, empty for a complete set.
    public var problemSummary: String {
        var parts: [String] = []
        if !missing.isEmpty { parts.append("missing " + missing.joined(separator: ", ")) }
        if !mismatched.isEmpty {
            parts.append(mismatched.joined(separator: ", ") + (mismatched.count == 1 ? " has" : " have")
                         + " another checksum (a different revision's file?)")
        }
        for rename in renamed { parts.append("\(rename.found) should be named \(rename.expected)") }
        return parts.joined(separator: "; ")
    }
}

public struct RomSetIdentification: Hashable, Sendable {
    public var name: String
    public var url: URL?
    public var readable: Bool
    public var entryCount: Int
    /// Best match first.
    public var matches: [RomSetMatch]

    public var best: RomSetMatch? { matches.first }

    public init(name: String, url: URL? = nil, readable: Bool, entryCount: Int = 0, matches: [RomSetMatch] = []) {
        self.name = name
        self.url = url
        self.readable = readable
        self.entryCount = entryCount
        self.matches = matches
    }
}

/// Scores a ROM zip (or a folder of ROM files) against every known game type's own files.
public struct RomSetIdentifier: Sendable {
    public let database: RevisionDatabase
    /// Only game types of this family are considered (nil: all of them).
    public let family: String?

    public init(database: RevisionDatabase, family: String? = nil) {
        self.database = database
        self.family = family
    }

    public func identify(zip url: URL) -> RomSetIdentification {
        guard let entries = ZipCentralDirectory.entries(at: url) else {
            return RomSetIdentification(name: url.lastPathComponent, url: url, readable: false)
        }
        return identify(entries: entries, name: url.lastPathComponent, url: url)
    }

    /// A folder of loose ROM files (Hypseus accepts those too). Files over 1 MiB are not ROM chips and are skipped.
    public func identify(folder url: URL) -> RomSetIdentification {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: url.path) else {
            return RomSetIdentification(name: url.lastPathComponent, url: url, readable: false)
        }
        var entries: [ZipEntryInfo] = []
        for name in names.sorted() where !name.hasPrefix(".") {
            let file = url.appendingPathComponent(name)
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: file.path, isDirectory: &isDir), !isDir.boolValue else { continue }
            let size = ImportFS.fileSize(file)
            if size > 1_048_576 { continue }
            guard let data = try? Data(contentsOf: file) else { continue }
            entries.append(ZipEntryInfo(name: name, size: UInt64(data.count), compressedSize: UInt64(data.count),
                                        crc32: CRC32.checksum(data)))
        }
        return identify(entries: entries, name: url.lastPathComponent, url: url)
    }

    public func identify(entries all: [ZipEntryInfo], name: String, url: URL? = nil) -> RomSetIdentification {
        let files = all.filter { entry in
            if entry.isDirectory { return false }
            if entry.name.hasPrefix("__MACOSX/") { return false }
            let leaf = entry.leafName
            return leaf != ".DS_Store" && !leaf.hasPrefix("._")
        }
        var byName: [String: [ZipEntryInfo]] = [:]
        var byCRC: [UInt32: [ZipEntryInfo]] = [:]
        for entry in files {
            byName[entry.leafName.lowercased(), default: []].append(entry)
            byCRC[entry.crc32, default: []].append(entry)
        }

        let candidates = family.map { database.types(inFamily: $0) } ?? database.canonicalTypes
        var matches: [RomSetMatch] = []
        for type in candidates {
            let own = type.ownFiles
            if own.isEmpty { continue }
            var matched: [String] = []
            var mismatched: [String] = []
            var renamed: [RomRename] = []
            var missing: [String] = []
            var used = Set<String>()
            for file in own {
                let key = file.name.lowercased()
                if let hits = byName[key] {
                    if hits.contains(where: { $0.crc32 == file.crc32 }) {
                        matched.append(file.name)
                    } else {
                        mismatched.append(file.name)
                    }
                    used.insert(key)
                } else if let hit = byCRC[file.crc32]?.first(where: { !used.contains($0.leafName.lowercased()) }) {
                    renamed.append(RomRename(expected: file.name, found: hit.leafName))
                    used.insert(hit.leafName.lowercased())
                } else {
                    missing.append(file.name)
                }
            }
            let hits = matched.count + renamed.count
            if hits == 0 && (mismatched.isEmpty || mismatched.count * 2 < own.count) { continue }

            let extra = files.map { $0.leafName }.filter { !used.contains($0.lowercased()) }
            let complete = missing.isEmpty && mismatched.isEmpty && renamed.isEmpty
            let quality: RomMatchQuality = complete ? (extra.isEmpty ? .exact : .superset) : .partial
            var score = (Double(matched.count) + 0.8 * Double(renamed.count) + 0.25 * Double(mismatched.count))
                / Double(own.count)
            if complete { score += 1 }
            score -= min(0.2, 0.01 * Double(extra.count))
            matches.append(RomSetMatch(gameType: type.type, label: type.label, quality: quality, matched: matched,
                                       mismatched: mismatched, renamed: renamed, missing: missing, extra: extra,
                                       ownCount: own.count, score: score))
        }
        matches.sort { a, b in
            if a.quality != b.quality { return a.quality > b.quality }
            if a.score != b.score { return a.score > b.score }
            if a.ownCount != b.ownCount { return a.ownCount > b.ownCount }
            return a.gameType < b.gameType
        }
        return RomSetIdentification(name: name, url: url, readable: true, entryCount: files.count,
                                    matches: Array(matches.prefix(8)))
    }
}

// MARK: - MPEG-2 sequence header

/// The first sequence header of an MPEG video stream (`00 00 01 B3`): picture size and frame rate.
public struct Mpeg2SequenceHeader: Hashable, Sendable {
    public var width: Int
    public var height: Int
    public var aspectCode: Int
    public var frameRateCode: Int
    /// True when a sequence extension follows (MPEG-2); false for MPEG-1.
    public var isMPEG2: Bool
    public var progressive: Bool?

    public init(width: Int, height: Int, aspectCode: Int, frameRateCode: Int, isMPEG2: Bool, progressive: Bool?) {
        self.width = width
        self.height = height
        self.aspectCode = aspectCode
        self.frameRateCode = frameRateCode
        self.isMPEG2 = isMPEG2
        self.progressive = progressive
    }

    /// Frames per second for a frame_rate_code (Hypseus' `ivldp_set_framerate` uses the same table).
    public static func rate(forCode code: Int) -> Double? {
        switch code {
        case 1: return 24_000.0 / 1001.0
        case 2: return 24.0
        case 3: return 25.0
        case 4: return 30_000.0 / 1001.0
        case 5: return 30.0
        case 6: return 50.0
        case 7: return 60_000.0 / 1001.0
        case 8: return 60.0
        default: return nil
        }
    }

    public var frameRate: Double? { Mpeg2SequenceHeader.rate(forCode: frameRateCode) }

    /// 25 and 50 fps are PAL; the 24 / 30 / 60 families are NTSC.
    public var system: DiscSystem {
        switch frameRateCode {
        case 3, 6: return .pal
        case 1, 2, 4, 5, 7, 8: return .ntsc
        default: return .unknown
        }
    }

    /// Finds the first sequence header in `bytes` and reads it. Layout after the start code: 12 bits width,
    /// 12 bits height, 4 bits aspect ratio code, 4 bits frame rate code.
    public static func parse(_ bytes: [UInt8]) -> Mpeg2SequenceHeader? {
        if bytes.count < 12 { return nil }
        var i = 0
        while i + 11 < bytes.count {
            if bytes[i] == 0x00 && bytes[i + 1] == 0x00 && bytes[i + 2] == 0x01 && bytes[i + 3] == 0xB3 {
                let b4 = Int(bytes[i + 4])
                let b5 = Int(bytes[i + 5])
                let b6 = Int(bytes[i + 6])
                let b7 = Int(bytes[i + 7])
                let width = (b4 << 4) | (b5 >> 4)
                let height = ((b5 & 0x0F) << 8) | b6
                let aspect = b7 >> 4
                let code = b7 & 0x0F
                if width == 0 || height == 0 { return nil }
                // A sequence extension (start code B5, id 1) follows an MPEG-2 sequence header.
                var isMPEG2 = false
                var progressive: Bool?
                let limit = min(bytes.count - 6, i + 8 + 140)
                var j = i + 8
                while j < limit {
                    if bytes[j] == 0x00 && bytes[j + 1] == 0x00 && bytes[j + 2] == 0x01 && bytes[j + 3] == 0xB5 {
                        if (bytes[j + 4] >> 4) == 0x1 {
                            isMPEG2 = true
                            progressive = (bytes[j + 5] & 0x08) != 0
                        }
                        break
                    }
                    j += 1
                }
                return Mpeg2SequenceHeader(width: width, height: height, aspectCode: aspect, frameRateCode: code,
                                           isMPEG2: isMPEG2, progressive: progressive)
            }
            i += 1
        }
        return nil
    }

    /// Reads the first `maxBytes` of an `.m2v` and parses its sequence header.
    public static func read(from url: URL, maxBytes: Int = 262_144) -> Mpeg2SequenceHeader? {
        let bytes = ImportFS.header(of: url, count: maxBytes)
        if bytes.isEmpty { return nil }
        return parse(bytes)
    }
}

// MARK: - Hypseus .dat index

/// The `.dat` file Hypseus (VLDP) writes next to every `.m2v` the first time it plays it.
///
/// Format (src/vldp/vldp_internal.cpp, `struct dat_header` and `ivldp_parse_mpeg_frame_offsets`):
///   - a header `{ uint8 version (=3); uint8 finished (=1); uint8 uses_fields; uint64 length }` written with its
///     natural alignment: 16 bytes on 64-bit builds (length at offset 8), 12 bytes on 32-bit x86 (offset 4);
///   - then one 8-byte offset per picture (the position of an I frame, or -1 for the others).
/// So the picture count is `(file size - header size) / 8`, and `length` is the size of the `.m2v` the index was
/// built for. Hypseus rebuilds an index whose version, `finished` flag or `length` is off, and so do we: such a
/// file is ignored.
public enum VLDPIndex {
    public struct Info: Hashable, Sendable {
        public var frames: Int
        public var usesFields: Bool
        public var streamLength: UInt64

        public init(frames: Int, usesFields: Bool, streamLength: UInt64) {
            self.frames = frames
            self.usesFields = usesFields
            self.streamLength = streamLength
        }
    }

    /// `video.m2v` becomes `video.dat` (Hypseus overwrites the last three characters).
    public static func indexURL(forStream url: URL) -> URL {
        let path = url.path
        if path.count <= 3 { return url.appendingPathExtension("dat") }
        return URL(fileURLWithPath: String(path.dropLast(3)) + "dat")
    }

    /// `streamLength` is the size of the `.m2v`; when given, an index built for a different size is rejected.
    public static func parse(_ data: Data, streamLength: UInt64?) -> Info? {
        let bytes = [UInt8](data)
        let total = bytes.count
        if total < 12 { return nil }
        let headerSize: Int
        let lengthOffset: Int
        if total % 8 == 0 && total >= 16 {
            headerSize = 16
            lengthOffset = 8
        } else if (total - 12) % 8 == 0 {
            headerSize = 12
            lengthOffset = 4
        } else {
            return nil
        }
        if bytes[0] != 3 || bytes[1] != 1 { return nil }
        var length: UInt64 = 0
        for k in 0..<8 { length |= UInt64(bytes[lengthOffset + k]) << UInt64(8 * k) }
        if let expected = streamLength, expected != length { return nil }
        let frames = (total - headerSize) / 8
        return Info(frames: frames, usesFields: bytes[2] == 1, streamLength: length)
    }

    public static func read(for stream: URL) -> Info? {
        let index = indexURL(forStream: stream)
        guard let data = try? Data(contentsOf: index) else { return nil }
        let size = ImportFS.fileSize(stream)
        return parse(data, streamLength: size > 0 ? UInt64(size) : nil)
    }
}

// MARK: - Disc identification

/// The media files of a game, in frame file order.
public struct DiscSource: Hashable, Sendable {
    public struct Part: Hashable, Sendable {
        public var startFrame: Int
        public var url: URL

        public init(startFrame: Int, url: URL) {
            self.startFrame = startFrame
            self.url = url
        }
    }

    public var parts: [Part]

    public init(parts: [Part]) {
        self.parts = parts
    }
}

/// What the video files say about the disc they were made from.
public struct DiscObservation: Hashable, Sendable {
    public var mediaFile: String
    public var width: Int
    public var height: Int
    public var frameRate: Double
    public var frameRateCode: Int
    public var system: DiscSystem
    public var isMPEG2: Bool
    /// Total frames: the last video's start frame plus the frames in its `.dat` index. Nil without an index.
    public var totalFrames: Int?

    public init(mediaFile: String, width: Int, height: Int, frameRate: Double, frameRateCode: Int, system: DiscSystem,
                isMPEG2: Bool = true, totalFrames: Int? = nil) {
        self.mediaFile = mediaFile
        self.width = width
        self.height = height
        self.frameRate = frameRate
        self.frameRateCode = frameRateCode
        self.system = system
        self.isMPEG2 = isMPEG2
        self.totalFrames = totalFrames
    }

    public var rateText: String {
        let text = String(format: "%.3f", frameRate)
        var trimmed = text
        while trimmed.hasSuffix("0") { trimmed.removeLast() }
        if trimmed.hasSuffix(".") { trimmed.removeLast() }
        return trimmed + " fps"
    }

    /// "29.97 fps NTSC, 720x480, 46,350 frames".
    public var summary: String {
        var parts = ["\(rateText) \(system.label)", "\(width)x\(height)"]
        if let frames = totalFrames {
            parts.append(Self.decimal(frames) + " frames")
        }
        return parts.joined(separator: ", ")
    }

    static func decimal(_ value: Int) -> String {
        let digits = String(value)
        var out = ""
        for (offset, char) in digits.reversed().enumerated() {
            if offset > 0 && offset % 3 == 0 { out.append(",") }
            out.append(char)
        }
        return String(out.reversed())
    }
}

public struct DiscMatch: Hashable, Sendable, Identifiable {
    public var discID: String
    public var label: String
    public var score: Double
    /// True when the frame rate is the disc's own rate; false when only the system (NTSC / PAL) agrees.
    public var exactRate: Bool
    public var notes: [String]

    public var id: String { discID }

    public init(discID: String, label: String, score: Double, exactRate: Bool, notes: [String] = []) {
        self.discID = discID
        self.label = label
        self.score = score
        self.exactRate = exactRate
        self.notes = notes
    }
}

/// Works out which laserdisc a set of `.m2v` files was made from: NTSC or PAL by frame rate, the picture size, and
/// the total frame count when the `.dat` index is there to say.
public struct DiscIdentifier: Sendable {
    public let database: RevisionDatabase

    public init(database: RevisionDatabase) {
        self.database = database
    }

    public func observe(_ source: DiscSource) -> DiscObservation? {
        let parts = source.parts.sorted { $0.startFrame < $1.startFrame }
        guard let first = parts.first(where: { ImportFS.exists($0.url) && !ImportFS.isDirectory($0.url) }),
              let header = Mpeg2SequenceHeader.read(from: first.url),
              let rate = header.frameRate else { return nil }
        var total: Int?
        if let last = parts.last, ImportFS.exists(last.url), let info = VLDPIndex.read(for: last.url) {
            total = last.startFrame + info.frames
        }
        return DiscObservation(mediaFile: first.url.lastPathComponent, width: header.width, height: header.height,
                               frameRate: rate, frameRateCode: header.frameRateCode, system: header.system,
                               isMPEG2: header.isMPEG2, totalFrames: total)
    }

    /// Discs of `family` (all discs when nil) that fit the observation, best first.
    public func candidates(for observation: DiscObservation, family: String?) -> [DiscMatch] {
        let pool: [RevisionDisc]
        if let family = family {
            pool = database.discs(inFamily: family)
        } else {
            pool = database.discs.values.sorted { $0.id < $1.id }
        }
        var exact: [DiscMatch] = []
        var weak: [DiscMatch] = []
        for disc in pool {
            if disc.system != .unknown && observation.system != .unknown && disc.system != observation.system { continue }
            var notes: [String] = []
            var score = 1.0
            var isExact = false
            if let fps = disc.fps {
                if abs(fps - observation.frameRate) < 0.02 {
                    isExact = true
                } else {
                    score = 0.3
                    notes.append("The video runs at \(observation.rateText); this disc normally runs at \(Self.rate(fps)) fps.")
                }
            } else {
                score = 0.3
            }
            if let frames = observation.totalFrames {
                if let known = disc.frames {
                    if abs(known - frames) <= 2 { score += 0.5 } else {
                        score -= 0.5
                        notes.append("It has \(frames) frames; this disc has \(known).")
                    }
                } else if let least = disc.minFrames {
                    if frames >= least - 2 {
                        score += 0.2
                    } else if Double(frames) < Double(least) * 0.9 {
                        score -= 0.3
                        notes.append("It has \(frames) frames, fewer than the \(least) this disc is known to reach (a partial rip?).")
                    }
                }
            }
            let match = DiscMatch(discID: disc.id, label: disc.label, score: score, exactRate: isExact, notes: notes)
            if isExact { exact.append(match) } else { weak.append(match) }
        }
        let chosen = exact.isEmpty ? weak : exact
        return chosen.sorted { a, b in
            if a.score != b.score { return a.score > b.score }
            return a.discID < b.discID
        }
    }

    private static func rate(_ fps: Double) -> String {
        var text = String(format: "%.3f", fps)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text
    }
}

// MARK: - Report

public enum RevisionLevel: String, Hashable, Sendable {
    case ok, mismatch, unknown
}

/// One line of the report: a level and the sentence that explains it.
public struct RevisionStatus: Hashable, Sendable {
    public var level: RevisionLevel
    public var message: String

    public init(_ level: RevisionLevel, _ message: String) {
        self.level = level
        self.message = message
    }
}

public enum RevisionVerdict: Hashable, Sendable {
    case match
    case mismatch(String)
    case unknown(String)

    public var level: RevisionLevel {
        switch self {
        case .match: return .ok
        case .mismatch: return .mismatch
        case .unknown: return .unknown
        }
    }

    public var title: String {
        switch self {
        case .match: return "ROM and disc agree"
        case .mismatch: return "ROM and disc don't match"
        case .unknown: return "Can't tell yet"
        }
    }

    public var reason: String {
        switch self {
        case .match: return "The ROM revision and the disc belong together."
        case .mismatch(let text), .unknown(let text): return text
        }
    }
}

/// A ROM zip found for the game, and what it holds.
public struct RomHave: Hashable, Sendable, Identifiable {
    public var fileName: String
    public var url: URL
    public var fromSelection: Bool
    public var readable: Bool
    /// The game type that fits best, if any fits.
    public var best: RomSetMatch?

    public var id: String { url.path }

    public init(fileName: String, url: URL, fromSelection: Bool, readable: Bool, best: RomSetMatch?) {
        self.fileName = fileName
        self.url = url
        self.fromSelection = fromSelection
        self.readable = readable
        self.best = best
    }

    public var summary: String {
        guard readable else { return "\(fileName): can't be read as a zip" }
        guard let best = best else { return "\(fileName): no file matches a known ROM" }
        let detail = best.isComplete ? "" : " (\(best.problemSummary))"
        return "\(fileName): \(best.label) [\(best.gameType)], \(best.quality.label)\(detail)"
    }
}

public struct RomNeed: Hashable, Sendable {
    public var gameType: String
    public var label: String
    public var zipName: String
    /// Every file the game type loads, with the zip each one lives in.
    public var files: [RevisionRomFile]

    public init(gameType: String, label: String, zipName: String, files: [RevisionRomFile]) {
        self.gameType = gameType
        self.label = label
        self.zipName = zipName
        self.files = files
    }

    public var summary: String {
        let own = files.filter { $0.zip == nil }.map { $0.name }
        var text = "\(label) [\(gameType)]: \(zipName) holding \(own.joined(separator: ", "))"
        var seen = Set<String>()
        for file in files {
            guard let base = file.zip, !seen.contains(base.lowercased()) else { continue }
            seen.insert(base.lowercased())
            let names = files.filter { $0.zip?.lowercased() == base.lowercased() }.map { $0.name }
            text += "; plus \(base).zip holding \(names.joined(separator: ", "))"
        }
        return text
    }
}

public struct DiscHave: Hashable, Sendable {
    public var observation: DiscObservation?
    public var matches: [DiscMatch]

    public init(observation: DiscObservation?, matches: [DiscMatch]) {
        self.observation = observation
        self.matches = matches
    }
}

public struct DiscNeedItem: Hashable, Sendable {
    public var discID: String
    public var label: String
    public var detail: String
    /// The Hypseus option that makes the entry play this disc, when it is not the entry's own.
    public var flag: String?

    public init(discID: String, label: String, detail: String, flag: String? = nil) {
        self.discID = discID
        self.label = label
        self.detail = detail
        self.flag = flag
    }
}

public struct RevisionSwitch: Hashable, Sendable, Identifiable {
    public var gameType: String
    public var label: String
    public var reason: String
    /// True when the disc that was found suits this game type; nil when the disc is unknown.
    public var discAgrees: Bool?

    public var id: String { gameType }

    public init(gameType: String, label: String, reason: String, discAgrees: Bool?) {
        self.gameType = gameType
        self.label = label
        self.reason = reason
        self.discAgrees = discAgrees
    }
}

public struct RevisionReport: Hashable, Sendable {
    public var gameID: String
    public var expectedType: String
    public var expectedLabel: String
    public var romHave: [RomHave]
    public var romNeed: RomNeed
    public var romStatus: RevisionStatus
    public var discHave: DiscHave?
    public var discNeed: [DiscNeedItem]
    public var discStatus: RevisionStatus
    public var verdict: RevisionVerdict
    public var advice: [String]
    public var switchSuggestions: [RevisionSwitch]

    public init(gameID: String, expectedType: String, expectedLabel: String, romHave: [RomHave], romNeed: RomNeed,
                romStatus: RevisionStatus, discHave: DiscHave?, discNeed: [DiscNeedItem], discStatus: RevisionStatus,
                verdict: RevisionVerdict, advice: [String], switchSuggestions: [RevisionSwitch]) {
        self.gameID = gameID
        self.expectedType = expectedType
        self.expectedLabel = expectedLabel
        self.romHave = romHave
        self.romNeed = romNeed
        self.romStatus = romStatus
        self.discHave = discHave
        self.discNeed = discNeed
        self.discStatus = discStatus
        self.verdict = verdict
        self.advice = advice
        self.switchSuggestions = switchSuggestions
    }

    /// "You have" lines for the UI: one per ROM zip, then the disc.
    public var haveLines: [String] {
        var lines: [String] = []
        if romHave.isEmpty {
            lines.append("ROM: no zip found")
        } else {
            lines += romHave.map { "ROM: " + $0.summary }
        }
        if let have = discHave, let observation = have.observation {
            if let top = have.matches.first {
                let more = have.matches.count > 1 ? " (or a similar disc)" : ""
                lines.append("Disc: looks like \(top.label)\(more); \(observation.summary)")
            } else {
                lines.append("Disc: \(observation.summary), which matches no disc this app knows for the game")
            }
        } else {
            lines.append("Disc: no video found to look at")
        }
        return lines
    }

    /// "This entry needs" lines for the UI.
    public var needLines: [String] {
        var lines = ["ROM: " + romNeed.summary]
        for item in discNeed {
            let flag = item.flag.map { " (with \($0))" } ?? ""
            lines.append("Disc: \(item.label)\(flag), \(item.detail)")
        }
        return lines
    }
}

// MARK: - Analysis

public struct RevisionInputs: Sendable {
    public struct RomCandidate: Hashable, Sendable {
        public var url: URL
        public var fromSelection: Bool

        public init(url: URL, fromSelection: Bool = false) {
            self.url = url
            self.fromSelection = fromSelection
        }
    }

    /// The game's Hypseus game type, such as `ace`.
    public var expectedType: String
    /// Hypseus options that are switched on for the game (its own extra arguments plus the user's settings).
    public var launchFlags: [String]
    public var romCandidates: [RomCandidate]
    /// Folders that may hold parent ROM sets (the library's `roms` folder first).
    public var romDirectories: [URL]
    public var disc: DiscSource?

    public init(expectedType: String, launchFlags: [String] = [], romCandidates: [RomCandidate] = [],
                romDirectories: [URL] = [], disc: DiscSource? = nil) {
        self.expectedType = expectedType
        self.launchFlags = launchFlags
        self.romCandidates = romCandidates
        self.romDirectories = romDirectories
        self.disc = disc
    }
}

public struct RevisionAnalyzer: Sendable {
    public let database: RevisionDatabase

    public init(database: RevisionDatabase) {
        self.database = database
    }

    private enum RomState {
        case expected(RomHave)
        case expectedPartial(RomHave, RomSetMatch)
        case other(RomHave, RomSetMatch)
        case unrecognised(RomHave)
        case unreadable(RomHave)
        case absent
    }

    private struct Availability {
        var ownComplete: Bool
        var sharedMissing: [RevisionRomFile]
        var zipPresent: Bool
        var isPlayable: Bool { ownComplete && sharedMissing.isEmpty }
    }

    /// nil when the game type isn't one the database knows (Singe games and unknown types are skipped).
    public func report(gameID: String, inputs: RevisionInputs) -> RevisionReport? {
        guard let declared = database.game(inputs.expectedType) else { return nil }
        let expected = database.canonical(declared)
        let family = expected.family
        let identifier = RomSetIdentifier(database: database, family: family)

        // --- Which zips exist, and what do they hold? -------------------------------------------------------------
        var haves: [RomHave] = []
        var seenPaths = Set<String>()
        for candidate in inputs.romCandidates {
            let path = ImportFS.std(candidate.url)
            if seenPaths.contains(path) { continue }
            seenPaths.insert(path)
            let identification = ImportFS.isDirectory(candidate.url)
                ? identifier.identify(folder: candidate.url)
                : identifier.identify(zip: candidate.url)
            haves.append(RomHave(fileName: candidate.url.lastPathComponent, url: candidate.url,
                                 fromSelection: candidate.fromSelection, readable: identification.readable,
                                 best: identification.best))
        }
        var inventory = Inventory(directories: inputs.romDirectories, candidates: inputs.romCandidates)

        // --- ROM state ----------------------------------------------------------------------------------------------
        let state = romState(expected: expected, haves: haves)
        let expectedAvailability = availability(of: expected, inventory: &inventory)
        let (romStatus, romAdvice) = describe(state, expected: expected, availability: expectedAvailability)

        // --- Disc ---------------------------------------------------------------------------------------------------
        let discIdentifier = DiscIdentifier(database: database)
        var observation: DiscObservation?
        var matches: [DiscMatch] = []
        if let source = inputs.disc {
            observation = discIdentifier.observe(source)
            if let observation = observation {
                matches = discIdentifier.candidates(for: observation, family: family)
            }
        }
        let discHave: DiscHave? = observation.map { DiscHave(observation: $0, matches: matches) }
        let activeFlags = inputs.launchFlags
        let acceptedDiscs = database.discIDs(for: expected.type, activeFlags: activeFlags)
        let discNeed = self.discNeed(for: expected)
        let discStatus = describeDisc(observation: observation, matches: matches)

        // --- Other game types the user could switch to ---------------------------------------------------------------
        var switches: [RevisionSwitch] = []
        for type in database.types(inFamily: family) where type.type != expected.type {
            let avail = availability(of: type, inventory: &inventory)
            guard avail.isPlayable else { continue }
            var agrees: Bool?
            if !matches.isEmpty, let discID = type.discID {
                agrees = matches.contains { $0.discID == discID }
            }
            if agrees == false { continue }
            let reason = agrees == true
                ? "You have its ROM set (\(type.romZip)) and it suits your disc."
                : "You have its ROM set (\(type.romZip))."
            switches.append(RevisionSwitch(gameType: type.type, label: type.label, reason: reason, discAgrees: agrees))
        }
        switches.sort { a, b in
            let ra = a.discAgrees == true ? 0 : 1
            let rb = b.discAgrees == true ? 0 : 1
            if ra != rb { return ra < rb }
            return a.gameType < b.gameType
        }

        // --- Verdict ------------------------------------------------------------------------------------------------
        var advice: [String] = []
        advice += romAdvice
        let verdict = decide(expected: expected, state: state, availability: expectedAvailability, observation: observation,
                             matches: matches, acceptedDiscs: acceptedDiscs, activeFlags: activeFlags,
                             switches: switches, inventory: &inventory, advice: &advice)
        if case .match = verdict, matches.count > 1, let observation = observation {
            let compatible = matches.filter { acceptedDiscs.contains($0.discID) }
            if compatible.count < matches.count {
                advice.append("The video (\(observation.summary)) fits more than one pressing; a frame count in the .dat index would tell them apart.")
            }
        }

        let need = RomNeed(gameType: expected.type, label: expected.label, zipName: expected.romZip, files: expected.files)
        return RevisionReport(gameID: gameID, expectedType: expected.type, expectedLabel: expected.label, romHave: haves,
                              romNeed: need, romStatus: romStatus, discHave: discHave, discNeed: discNeed,
                              discStatus: discStatus, verdict: verdict, advice: advice, switchSuggestions: switches)
    }

    // MARK: ROM

    private func name(_ type: RevisionGameType) -> String {
        return "\(type.label) [\(type.type)]"
    }

    private func name(of match: RomSetMatch) -> String {
        return "\(match.label) [\(match.gameType)]"
    }

    private func romState(expected: RevisionGameType, haves: [RomHave]) -> RomState {
        let wanted = expected.romZip.lowercased()
        if let primary = haves.first(where: { $0.fileName.lowercased() == wanted }) {
            return state(of: primary, expected: expected)
        }
        // Files the user picked under another name: the right set still counts, and will be placed as expected.
        if let right = haves.first(where: { $0.best?.gameType == expected.type && ($0.best?.isComplete ?? false) }) {
            return .expected(right)
        }
        if haves.isEmpty { return .absent }
        // Some other zip(s) exist for the family; report the best of them as "what you have".
        if let other = haves.first(where: { $0.best != nil }), let best = other.best {
            return .other(other, best)
        }
        return .absent
    }

    private func state(of have: RomHave, expected: RevisionGameType) -> RomState {
        if !have.readable { return .unreadable(have) }
        guard let best = have.best else { return .unrecognised(have) }
        if best.gameType == expected.type {
            return best.isComplete ? .expected(have) : .expectedPartial(have, best)
        }
        return .other(have, best)
    }

    private func describe(_ state: RomState, expected: RevisionGameType, availability: Availability)
        -> (RevisionStatus, [String]) {
        switch state {
        case .expected(let have):
            var message = "Your ROM set (\(have.fileName)) is \(name(expected)), the one this entry expects."
            var advice: [String] = []
            if !availability.sharedMissing.isEmpty {
                let missing = sharedProblem(expected: expected, missing: availability.sharedMissing)
                message += " But " + missing
                advice.append(missing.prefix(1).uppercased() + missing.dropFirst())
                return (RevisionStatus(.mismatch, message), advice)
            }
            return (RevisionStatus(.ok, message), advice)

        case .expectedPartial(let have, let match):
            let text = "\(have.fileName) is close to \(name(expected)) but not exact: \(match.problemSummary)."
            return (RevisionStatus(.mismatch, text), [text])

        case .other(let have, let match):
            let quality = match.isComplete ? "holds" : "looks closest to"
            let text = "\(have.fileName) \(quality) \(name(of: match)), but this entry expects \(name(expected))."
            return (RevisionStatus(.mismatch, text), [text])

        case .unrecognised(let have):
            let text = "\(have.fileName) isn't a ROM set this app recognises (no file has a known checksum), so its revision can't be checked. Hypseus will still try it and log a warning for any file whose checksum differs."
            return (RevisionStatus(.unknown, text), [])

        case .unreadable(let have):
            let text = "\(have.fileName) can't be read as a zip, so its revision can't be checked."
            return (RevisionStatus(.unknown, text), [])

        case .absent:
            return (RevisionStatus(.unknown, "No ROM zip to check yet. This entry expects \(name(expected)) as \(expected.romZip)."), [])
        }
    }

    private func sharedProblem(expected: RevisionGameType, missing: [RevisionRomFile]) -> String {
        var byZip: [String: [String]] = [:]
        var order: [String] = []
        for file in missing {
            let base = (file.zip ?? "") + ".zip"
            if byZip[base] == nil { order.append(base) }
            byZip[base, default: []].append(file.name)
        }
        let parts = order.map { "\($0) with \((byZip[$0] ?? []).joined(separator: ", "))" }
        return "\(expected.type) also needs " + parts.joined(separator: " and ") + " (the set it shares files with)."
    }

    // MARK: Inventory of zips

    /// Reads each zip's central directory once.
    private struct Inventory {
        let directories: [URL]
        var entries: [String: [ZipEntryInfo]?] = [:]
        var urls: [String: URL] = [:]

        init(directories: [URL], candidates: [RevisionInputs.RomCandidate]) {
            self.directories = directories
            for candidate in candidates where !ImportFS.isDirectory(candidate.url) && !candidate.fromSelection {
                let key = candidate.url.lastPathComponent.lowercased()
                if urls[key] == nil { urls[key] = candidate.url }
            }
        }

        mutating func zipEntries(named name: String) -> [ZipEntryInfo]? {
            let key = name.lowercased()
            if let cached = entries[key] { return cached }
            var found: URL? = urls[key]
            if found == nil {
                let lister = DirectoryLister()
                for dir in directories {
                    if let hit = lister.find(name, in: dir), lister.isFile(hit) {
                        found = hit
                        break
                    }
                }
            }
            let list = found.flatMap { ZipCentralDirectory.entries(at: $0) }
            entries[key] = .some(list)
            return list
        }
    }

    /// Whether a game type's files are all in place, named the way Hypseus looks for them.
    private func availability(of type: RevisionGameType, inventory: inout Inventory) -> Availability {
        let ownEntries = inventory.zipEntries(named: type.romZip)
        var ownComplete = ownEntries != nil
        if let entries = ownEntries {
            for file in type.ownFiles where !contains(entries, file) { ownComplete = false }
        }
        var missing: [RevisionRomFile] = []
        for file in type.sharedFiles {
            guard let base = file.zip else { continue }
            if let entries = inventory.zipEntries(named: base + ".zip"), contains(entries, file) { continue }
            missing.append(file)
        }
        return Availability(ownComplete: ownComplete, sharedMissing: missing, zipPresent: ownEntries != nil)
    }

    private func contains(_ entries: [ZipEntryInfo], _ file: RevisionRomFile) -> Bool {
        let key = file.name.lowercased()
        return entries.contains { $0.leafName.lowercased() == key && $0.crc32 == file.crc32 }
    }

    // MARK: Disc

    private func discNeed(for expected: RevisionGameType) -> [DiscNeedItem] {
        var items: [DiscNeedItem] = []
        if let id = expected.discID, let disc = database.disc(id) {
            items.append(DiscNeedItem(discID: id, label: disc.label, detail: discDetail(disc)))
        }
        for entry in database.flagDiscs(for: expected.type) {
            if let disc = database.disc(entry.discID) {
                items.append(DiscNeedItem(discID: disc.id, label: disc.label, detail: discDetail(disc), flag: entry.flag))
            }
        }
        return items
    }

    private func discDetail(_ disc: RevisionDisc) -> String {
        var parts: [String] = []
        if let fps = disc.fps {
            var text = String(format: "%.3f", fps)
            while text.hasSuffix("0") { text.removeLast() }
            if text.hasSuffix(".") { text.removeLast() }
            parts.append("\(text) fps \(disc.system.label)")
        } else {
            parts.append(disc.system.label)
        }
        if let frames = disc.frames {
            parts.append("\(DiscObservation.decimal(frames)) frames")
        } else if let least = disc.minFrames {
            parts.append("at least \(DiscObservation.decimal(least)) frames")
        }
        return parts.joined(separator: ", ")
    }

    private func describeDisc(observation: DiscObservation?, matches: [DiscMatch]) -> RevisionStatus {
        guard let observation = observation else {
            return RevisionStatus(.unknown, "No readable video was found, so the disc can't be identified yet.")
        }
        if matches.isEmpty {
            return RevisionStatus(.mismatch, "The video (\(observation.summary)) doesn't match any disc this app knows for this game. If it was converted from a disc, check that the frame rate was kept.")
        }
        let top = matches[0]
        let notes = top.notes.isEmpty ? "" : " " + top.notes.joined(separator: " ")
        if matches.count == 1 {
            return RevisionStatus(.ok, "The video (\(observation.summary)) looks like \(top.label).\(notes)")
        }
        let others = matches.dropFirst().map { $0.label }.joined(separator: ", ")
        return RevisionStatus(.ok, "The video (\(observation.summary)) looks like \(top.label), or \(others); the frame rate alone can't tell them apart.\(notes)")
    }

    // MARK: Verdict and advice

    // swiftlint:disable:next function_parameter_count
    private func decide(expected: RevisionGameType, state: RomState, availability: Availability,
                        observation: DiscObservation?, matches: [DiscMatch], acceptedDiscs: [String],
                        activeFlags: [String], switches: [RevisionSwitch], inventory: inout Inventory,
                        advice: inout [String]) -> RevisionVerdict {
        // Disc against the ROM the entry expects.
        let compatible = matches.filter { acceptedDiscs.contains($0.discID) }
        let discKnown = observation != nil && !matches.isEmpty
        let discFits = discKnown && !compatible.isEmpty

        var discProblem: String?
        if discKnown && !discFits, let observation = observation {
            let seen = matches.map { $0.label }.joined(separator: " or ")
            let wanted = acceptedDiscs.compactMap { database.disc($0)?.label }.joined(separator: " or ")
            discProblem = "Your disc looks like \(seen) (\(observation.summary)), but \(expected.type) is for \(wanted.isEmpty ? "another disc" : wanted)."
            advice.append(discProblem ?? "")
            advice += discFixes(expected: expected, matches: matches, switches: switches, inventory: &inventory)
        }

        switch state {
        case .other(_, let match):
            let reason = "The ROM zip holds \(name(of: match)), but this entry expects \(name(expected))."
            if let first = switches.first, first.gameType == match.gameType || switches.contains(where: { $0.gameType == match.gameType }) {
                advice.append("To use the ROM files you have, switch this game to the \(match.gameType) entry.")
            } else if let type = database.game(match.gameType) {
                advice.append("To use the ROM files you have, switch this game to \(name(type)); to keep \(expected.type), you need \(expected.romZip) with the files listed under \"This entry needs\".")
            } else {
                advice.append("Either switch to the entry that matches your ROM, or add the \(expected.type) ROM set.")
            }
            if let problem = discProblem { return .mismatch(reason + " " + problem) }
            return .mismatch(reason)

        case .expectedPartial(_, let match):
            advice.append("Replace the files named above with the ones from the \(expected.type) set (\(match.problemSummary)).")
            return .mismatch("The ROM zip is only partly the \(expected.type) set.")

        case .expected:
            if !availability.sharedMissing.isEmpty {
                return .mismatch("The ROM set needs files from another zip that isn't there.")
            }
            if let problem = discProblem { return .mismatch(problem) }
            if discFits { return .match }
            if observation == nil {
                return .unknown("The ROM revision is right, but there's no readable video yet to compare the disc.")
            }
            return .unknown("The ROM revision is right, but the disc couldn't be identified from the video.")

        case .unrecognised, .unreadable:
            if let problem = discProblem { return .mismatch(problem) }
            return .unknown("The ROM zip couldn't be identified, so it can't be compared with the disc.")

        case .absent:
            if let problem = discProblem { return .mismatch(problem) }
            return .unknown("There's no ROM zip to compare with the disc yet.")
        }
    }

    /// Plain-words options when the disc is not the one the entry's ROM plays.
    private func discFixes(expected: RevisionGameType, matches: [DiscMatch], switches: [RevisionSwitch],
                           inventory: inout Inventory) -> [String] {
        var lines: [String] = []
        let family = expected.family
        let seenIDs = Set(matches.map { $0.discID })

        // 1. A flag that lets this ROM play the disc.
        for entry in database.flagDiscs(for: expected.type) where seenIDs.contains(entry.discID) {
            if let disc = database.disc(entry.discID) {
                lines.append("\(expected.type) can play \(disc.label) if you add \(entry.flag) to this game's extra arguments in the Hypseus settings.")
            }
        }
        // 2. A game type whose own disc is the one found: switch if the ROM is there, otherwise name what's needed.
        var named = Set<String>()
        for match in matches {
            for type in database.types(playing: match.discID, inFamily: family) where type.type != expected.type {
                if named.contains(type.type) { continue }
                named.insert(type.type)
                if switches.contains(where: { $0.gameType == type.type }) {
                    lines.append("You have the ROM set for \(name(type)); switch this game to \(type.type) to match your disc.")
                } else if named.count <= 3 {
                    lines.append("Use the \(type.type) entry with the \(type.label) ROM set (\(type.romZip), holding \(type.ownFiles.map { $0.name }.joined(separator: ", "))).")
                }
            }
        }
        // 3. The disc the ROM wants.
        let wanted = database.discIDs(for: expected.type, activeFlags: []).compactMap { database.disc($0) }
        if !wanted.isEmpty {
            lines.append("Or use \(wanted.map { $0.label }.joined(separator: " or ")), which is what \(expected.type) is made for.")
        }
        return lines
    }
}

// MARK: - Library probe

/// Builds a revision report for one installed game from what is in the library (no files the user has only
/// picked, no wizard): used by the game details page and the library check.
public struct RevisionChecker: Sendable {
    public let paths: LibraryPaths
    public let database: RevisionDatabase

    public init(paths: LibraryPaths, database: RevisionDatabase) {
        self.paths = paths
        self.database = database
    }

    /// Game types the check applies to: Hypseus board games (not Singe) the database knows.
    public func isApplicable(_ game: Game) -> Bool {
        guard game.engine == .daphne, let launch = game.launch else { return false }
        return database.game(launch.gameType) != nil
    }

    /// `extraArguments` are the Hypseus arguments from the user's settings; the entry's own are added here.
    public func report(for game: Game, install: GameInstall? = nil, extraArguments: [String] = []) -> RevisionReport? {
        guard isApplicable(game), let launch = game.launch, let declared = database.game(launch.gameType) else { return nil }
        let expected = database.canonical(declared)
        let found = install ?? LibraryScanner(paths: paths).scan(games: [game])[game.id]
        let lister = DirectoryLister()

        var romDirs: [URL] = []
        func addDir(_ url: URL) {
            if lister.isDirectory(url), !romDirs.contains(where: { ImportFS.std($0) == ImportFS.std(url) }) { romDirs.append(url) }
        }
        if let rom = found?.romURL { addDir(rom.deletingLastPathComponent()) }
        addDir(paths.roms)
        if let home = found?.homeDir { addDir(home.appendingPathComponent("roms", isDirectory: true)) }

        // Zips named for any game type of the family (what Hypseus could load), plus the one this entry loads.
        let familyZips = Set(database.types(inFamily: expected.family).map { $0.romZip.lowercased() })
        var candidates: [RevisionInputs.RomCandidate] = []
        if let rom = found?.romURL { candidates.append(RevisionInputs.RomCandidate(url: rom)) }
        for dir in romDirs {
            for entry in lister.contents(dir) where familyZips.contains(entry.lowercased()) {
                candidates.append(RevisionInputs.RomCandidate(url: dir.appendingPathComponent(entry)))
            }
        }

        var source: DiscSource?
        if let framefile = found?.framefileURL, let parsed = try? FramefileParser.parse(url: framefile) {
            source = RevisionChecker.discSource(framefile: framefile, parsed: parsed, mediaDirectory: found?.mediaDirectoryURL)
        }
        let inputs = RevisionInputs(expectedType: launch.gameType, launchFlags: launch.extraArgs + extraArguments,
                                    romCandidates: candidates, romDirectories: romDirs, disc: source)
        return RevisionAnalyzer(database: database).report(gameID: game.id, inputs: inputs)
    }

    /// The `.m2v` files a frame file lists, found next to it (case-insensitively) or in the media folder.
    static func discSource(framefile: URL, parsed: Framefile, mediaDirectory: URL?) -> DiscSource? {
        let lister = DirectoryLister()
        let ffDir = framefile.deletingLastPathComponent()
        let base = mediaDirectory
            ?? lister.resolve(parsed.mediaDirectory.replacingOccurrences(of: "\\", with: "/"), under: ffDir)
            ?? ffDir
        var parts: [DiscSource.Part] = []
        var seen = Set<String>()
        for entry in parsed.entries where entry.file.lowercased().hasSuffix(".m2v") {
            let key = entry.file.lowercased()
            if seen.contains(key) { continue }
            seen.insert(key)
            let relative = entry.file.replacingOccurrences(of: "\\", with: "/")
            if let url = lister.resolve(relative, under: base), lister.isFile(url) {
                parts.append(DiscSource.Part(startFrame: entry.frame, url: url))
            }
        }
        return parts.isEmpty ? nil : DiscSource(parts: parts)
    }
}
