import Foundation

// MARK: - Model

public enum DiscSystem: String, Hashable, Sendable {
    case ntsc = "NTSC"
    case pal = "PAL"
    case unknown = "unknown"

    public var label: String {
        switch self {
        case .ntsc: return "NTSC"
        case .pal: return "PAL"
        case .unknown: return "unknown system"
        }
    }

    init(name: String?) {
        switch (name ?? "").uppercased() {
        case "NTSC": self = .ntsc
        case "PAL": self = .pal
        default: self = .unknown
        }
    }
}

public enum DiscConfidence: String, Hashable, Sendable {
    case documented, approximate, unknown

    init(name: String?) {
        self = DiscConfidence(rawValue: (name ?? "").lowercased()) ?? .unknown
    }
}

/// One file of a ROM set, as Hypseus expects it.
public struct RevisionRomFile: Hashable, Sendable {
    public var name: String
    public var size: Int
    public var crc32: UInt32
    /// Base name of the zip that holds the file when it is not in the game's own zip (a shared parent set).
    public var zip: String?

    public init(name: String, size: Int, crc32: UInt32, zip: String? = nil) {
        self.name = name
        self.size = size
        self.crc32 = crc32
        self.zip = zip
    }

    public var crcHex: String { CRC32.hex(crc32) }
}

/// One Hypseus game type (`ace`, `ace_a2`, `lair_f` ...) and the ROM files it loads.
public struct RevisionGameType: Hashable, Sendable, Identifiable {
    public var type: String
    public var title: String
    /// The zip Hypseus opens for this game type (`<m_shortgamename>.zip`).
    public var romZip: String
    /// The catalog work id this game type belongs to (`space-ace`).
    public var family: String
    public var label: String
    public var revision: String
    public var files: [RevisionRomFile]
    public var discID: String?
    public var discLabel: String?
    /// Another game type that loads exactly the same zip and files.
    public var aliasOf: String?

    public var id: String { type }
    public var isAlias: Bool { aliasOf != nil }
    /// Files that live in this game type's own zip.
    public var ownFiles: [RevisionRomFile] { files.filter { $0.zip == nil } }
    /// Files that Hypseus borrows from another game's zip.
    public var sharedFiles: [RevisionRomFile] { files.filter { $0.zip != nil } }
    /// "ace.zip", "lair.zip" ... the parent sets this game type needs next to its own zip.
    public var sharedZipNames: [String] {
        var seen = Set<String>()
        var out: [String] = []
        for file in sharedFiles {
            guard let base = file.zip, !seen.contains(base.lowercased()) else { continue }
            seen.insert(base.lowercased())
            out.append(base + ".zip")
        }
        return out
    }

    public init(type: String, title: String, romZip: String, family: String, label: String, revision: String = "",
                files: [RevisionRomFile], discID: String? = nil, discLabel: String? = nil, aliasOf: String? = nil) {
        self.type = type
        self.title = title
        self.romZip = romZip
        self.family = family
        self.label = label
        self.revision = revision
        self.files = files
        self.discID = discID
        self.discLabel = discLabel
        self.aliasOf = aliasOf
    }
}

public struct RevisionDisc: Hashable, Sendable, Identifiable {
    public var id: String
    public var label: String
    public var system: DiscSystem
    public var fps: Double?
    /// Total frame count; nil unless a source states it.
    public var frames: Int?
    /// The disc is at least this long (the last landmark frame a source names).
    public var minFrames: Int?
    public var confidence: DiscConfidence
    public var notes: String
    /// Game types that play this disc as it is.
    public var romTypes: [String]
    /// A Hypseus option that lets the game types in `flagRomTypes` play this disc (for example `-spaceace91`).
    public var flag: String?
    public var flagRomTypes: [String]

    public init(id: String, label: String, system: DiscSystem = .unknown, fps: Double? = nil, frames: Int? = nil,
                minFrames: Int? = nil, confidence: DiscConfidence = .unknown, notes: String = "",
                romTypes: [String] = [], flag: String? = nil, flagRomTypes: [String] = []) {
        self.id = id
        self.label = label
        self.system = system
        self.fps = fps
        self.frames = frames
        self.minFrames = minFrames
        self.confidence = confidence
        self.notes = notes
        self.romTypes = romTypes
        self.flag = flag
        self.flagRomTypes = flagRomTypes
    }
}

/// A Hypseus option that makes a game type work with a disc it doesn't use by default.
public struct RevisionFlagDisc: Hashable, Sendable {
    public var flag: String
    public var discID: String

    public init(flag: String, discID: String) {
        self.flag = flag
        self.discID = discID
    }
}

// MARK: - Database

/// ROM sets and laserdisc facts, generated from the Hypseus Singe source by `tools/build_revisions.py`.
public struct RevisionDatabase: Hashable, Sendable {
    public var version: Int
    public var source: String
    /// Keyed by the lowercased game type.
    public private(set) var games: [String: RevisionGameType]
    public private(set) var discs: [String: RevisionDisc]

    public init(version: Int = 1, source: String = "", games: [RevisionGameType] = [], discs: [RevisionDisc] = []) {
        self.version = version
        self.source = source
        var gameMap: [String: RevisionGameType] = [:]
        for game in games { gameMap[game.type.lowercased()] = game }
        var discMap: [String: RevisionDisc] = [:]
        for disc in discs { discMap[disc.id] = disc }
        self.games = gameMap
        self.discs = discMap
    }

    public var isEmpty: Bool { games.isEmpty }

    public func game(_ type: String) -> RevisionGameType? {
        return games[type.lowercased()]
    }

    /// The game type that owns the files (an alias such as `lairalt` resolves to `lair_a`).
    public func canonical(_ game: RevisionGameType) -> RevisionGameType {
        if let target = game.aliasOf, let real = games[target.lowercased()] { return real }
        return game
    }

    public func disc(_ id: String) -> RevisionDisc? {
        return discs[id]
    }

    /// Every real (non-alias) game type of a family, sorted by type name.
    public func types(inFamily family: String) -> [RevisionGameType] {
        return games.values
            .filter { $0.family == family && !$0.isAlias }
            .sorted { $0.type < $1.type }
    }

    public var canonicalTypes: [RevisionGameType] {
        return games.values.filter { !$0.isAlias }.sorted { $0.type < $1.type }
    }

    /// The Hypseus options that let `type` play a disc other than its own.
    public func flagDiscs(for type: String) -> [RevisionFlagDisc] {
        let key = type.lowercased()
        var out: [RevisionFlagDisc] = []
        for disc in discs.values.sorted(by: { $0.id < $1.id }) {
            guard let flag = disc.flag else { continue }
            if disc.flagRomTypes.contains(where: { $0.lowercased() == key }) {
                out.append(RevisionFlagDisc(flag: flag, discID: disc.id))
            }
        }
        return out
    }

    /// The disc ids `type` plays: its own, plus any reachable through a flag that is switched on.
    public func discIDs(for type: String, activeFlags: [String]) -> [String] {
        var ids: [String] = []
        if let own = game(type)?.discID { ids.append(own) }
        let active = Set(activeFlags.map { $0.lowercased() })
        for entry in flagDiscs(for: type) where active.contains(entry.flag.lowercased()) && !ids.contains(entry.discID) {
            ids.append(entry.discID)
        }
        return ids
    }

    /// Discs that some game type of the family plays, directly or through a flag.
    public func discs(inFamily family: String) -> [RevisionDisc] {
        return discs.values.filter { disc in
            let all = disc.romTypes + disc.flagRomTypes
            return all.contains { game($0)?.family == family }
        }.sorted { $0.id < $1.id }
    }

    /// Game types of the family that play `discID` as it is.
    public func types(playing discID: String, inFamily family: String) -> [RevisionGameType] {
        return types(inFamily: family).filter { $0.discID == discID }
    }
}

// MARK: - Loading

private struct RevisionFileRecord: Decodable {
    struct File: Decodable {
        let name: String
        let size: Int?
        let crc32: String
        let zip: String?
    }

    struct DiscRef: Decodable {
        let id: String
        let label: String?
    }

    struct Game: Decodable {
        let title: String?
        let romZip: String?
        let files: [File]?
        let family: String?
        let label: String?
        let revision: String?
        let disc: DiscRef?
        let aliasOf: String?
    }

    struct ViaFlag: Decodable {
        let flag: String
        let romTypes: [String]?
    }

    struct Disc: Decodable {
        let label: String?
        let system: String?
        let fps: Double?
        let frames: Int?
        let minFrames: Int?
        let confidence: String?
        let notes: String?
        let romTypes: [String]?
        let viaFlag: ViaFlag?
    }

    let version: Int?
    let source: String?
    let games: [String: Game]
    let discs: [String: Disc]?
}

extension RevisionDatabase {
    public enum LoadError: Error, Sendable {
        case invalid
    }

    /// Decodes the JSON that `tools/build_revisions.py` writes (`data/revisions.json`).
    public static func decode(_ data: Data) throws -> RevisionDatabase {
        let record = try JSONDecoder().decode(RevisionFileRecord.self, from: data)
        var games: [RevisionGameType] = []
        for (type, game) in record.games {
            var files: [RevisionRomFile] = []
            for file in game.files ?? [] {
                guard let crc = UInt32(file.crc32, radix: 16) else { continue }
                files.append(RevisionRomFile(name: file.name, size: file.size ?? 0, crc32: crc, zip: file.zip))
            }
            games.append(RevisionGameType(
                type: type, title: game.title ?? type, romZip: game.romZip ?? (type + ".zip"),
                family: game.family ?? type, label: game.label ?? type, revision: game.revision ?? "",
                files: files, discID: game.disc?.id, discLabel: game.disc?.label, aliasOf: game.aliasOf))
        }
        var discs: [RevisionDisc] = []
        for (id, disc) in record.discs ?? [:] {
            discs.append(RevisionDisc(
                id: id, label: disc.label ?? id, system: DiscSystem(name: disc.system), fps: disc.fps,
                frames: disc.frames, minFrames: disc.minFrames, confidence: DiscConfidence(name: disc.confidence),
                notes: disc.notes ?? "", romTypes: disc.romTypes ?? [], flag: disc.viaFlag?.flag,
                flagRomTypes: disc.viaFlag?.romTypes ?? []))
        }
        return RevisionDatabase(version: record.version ?? 1, source: record.source ?? "", games: games, discs: discs)
    }

    /// Loads `revisions.json`; nil when the file is missing or damaged (the revision check is then skipped).
    public static func load(contentsOf url: URL) -> RevisionDatabase? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        guard let database = try? decode(data), !database.isEmpty else { return nil }
        return database
    }
}
