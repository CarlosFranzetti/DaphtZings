import Foundation

public enum Engine: String, Codable, Sendable, CaseIterable {
    case daphne, singe, singe2, none
}

public enum GameCategory: String, Codable, Sendable, CaseIterable {
    case arcadeOriginal = "arcade-original"
    case singePort = "singe-port"
    case lightgun
    case remaster
    case fanMade = "fan-made"
    case homebrew
    case historyOnly = "history-only"

    public var displayName: String {
        switch self {
        case .arcadeOriginal: return "Arcade Original"
        case .singePort: return "Singe Port"
        case .lightgun: return "Lightgun"
        case .remaster: return "Remaster"
        case .fanMade: return "Fan-Made"
        case .homebrew: return "Homebrew"
        case .historyOnly: return "History Only"
        }
    }
}

public struct GameLink: Codable, Hashable, Sendable {
    public var label: String
    public var url: String

    public init(label: String, url: String) {
        self.label = label
        self.url = url
    }
}

public struct LaunchSpec: Codable, Hashable, Sendable {
    public var gameType: String
    public var alternateTypes: [String]
    public var rom: String?
    public var vldpFolder: String
    public var framefile: String
    public var zlua: String?
    public var script: String?
    public var usealt: String?
    public var extraArgs: [String]

    public init(
        gameType: String,
        alternateTypes: [String] = [],
        rom: String? = nil,
        vldpFolder: String,
        framefile: String,
        zlua: String? = nil,
        script: String? = nil,
        usealt: String? = nil,
        extraArgs: [String] = []
    ) {
        self.gameType = gameType
        self.alternateTypes = alternateTypes
        self.rom = rom
        self.vldpFolder = vldpFolder
        self.framefile = framefile
        self.zlua = zlua
        self.script = script
        self.usealt = usealt
        self.extraArgs = extraArgs
    }

    private enum CodingKeys: String, CodingKey {
        case gameType, alternateTypes, rom, vldpFolder, framefile, zlua, script, usealt, extraArgs
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.gameType = try c.decode(String.self, forKey: .gameType)
        self.alternateTypes = try c.decodeIfPresent([String].self, forKey: .alternateTypes) ?? []
        self.rom = try c.decodeIfPresent(String.self, forKey: .rom)
        self.vldpFolder = try c.decodeIfPresent(String.self, forKey: .vldpFolder) ?? self.gameType
        self.framefile = try c.decodeIfPresent(String.self, forKey: .framefile) ?? (self.vldpFolder + ".txt")
        self.zlua = try c.decodeIfPresent(String.self, forKey: .zlua)
        self.script = try c.decodeIfPresent(String.self, forKey: .script)
        self.usealt = try c.decodeIfPresent(String.self, forKey: .usealt)
        self.extraArgs = try c.decodeIfPresent([String].self, forKey: .extraArgs) ?? []
    }
}

public struct MediaSpec: Codable, Hashable, Sendable {
    public var dir: String?
    public var files: [String]

    public init(dir: String? = nil, files: [String] = []) {
        self.dir = dir
        self.files = files
    }

    private enum CodingKeys: String, CodingKey {
        case dir, files
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.dir = try c.decodeIfPresent(String.self, forKey: .dir)
        self.files = try c.decodeIfPresent([String].self, forKey: .files) ?? []
    }
}

public struct Game: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var workId: String
    public var title: String
    public var sortTitle: String
    public var engine: Engine
    public var category: GameCategory
    public var year: Int?
    public var maker: String?
    public var summary: String
    public var overview: String?
    public var origin: String?
    public var launch: LaunchSpec?
    public var media: MediaSpec
    public var scriptPackage: String?
    public var controls: String
    public var players: Int
    public var bezel: String?
    public var mameSet: String?
    public var historyFile: String?
    public var links: [GameLink]
    public var tags: [String]
    public var status: String?

    public init(
        id: String,
        workId: String? = nil,
        title: String,
        sortTitle: String? = nil,
        engine: Engine = .none,
        category: GameCategory = .homebrew,
        year: Int? = nil,
        maker: String? = nil,
        summary: String = "",
        overview: String? = nil,
        origin: String? = nil,
        launch: LaunchSpec? = nil,
        media: MediaSpec = MediaSpec(),
        scriptPackage: String? = nil,
        controls: String = "joystick",
        players: Int = 1,
        bezel: String? = nil,
        mameSet: String? = nil,
        historyFile: String? = nil,
        links: [GameLink] = [],
        tags: [String] = [],
        status: String? = nil
    ) {
        self.id = id
        self.workId = workId ?? id
        self.title = title
        self.sortTitle = sortTitle ?? title
        self.engine = engine
        self.category = category
        self.year = year
        self.maker = maker
        self.summary = summary
        self.overview = overview
        self.origin = origin
        self.launch = launch
        self.media = media
        self.scriptPackage = scriptPackage
        self.controls = controls
        self.players = players
        self.bezel = bezel
        self.mameSet = mameSet
        self.historyFile = historyFile
        self.links = links
        self.tags = tags
        self.status = status
    }

    private enum CodingKeys: String, CodingKey {
        case id, workId, title, sortTitle, engine, category, year, maker, summary, overview, origin, launch
        case media, scriptPackage, controls, players, bezel, mameSet, historyFile, links, tags, status
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let id = try c.decode(String.self, forKey: .id)
        let title = try c.decodeIfPresent(String.self, forKey: .title) ?? id
        self.id = id
        self.workId = try c.decodeIfPresent(String.self, forKey: .workId) ?? id
        self.title = title
        self.sortTitle = try c.decodeIfPresent(String.self, forKey: .sortTitle) ?? title
        let engineRaw = try c.decodeIfPresent(String.self, forKey: .engine) ?? "none"
        self.engine = Engine(rawValue: engineRaw) ?? .none
        let categoryRaw = try c.decodeIfPresent(String.self, forKey: .category) ?? "homebrew"
        self.category = GameCategory(rawValue: categoryRaw) ?? .homebrew
        self.year = try c.decodeIfPresent(Int.self, forKey: .year)
        self.maker = try c.decodeIfPresent(String.self, forKey: .maker)
        self.summary = try c.decodeIfPresent(String.self, forKey: .summary) ?? ""
        self.overview = try c.decodeIfPresent(String.self, forKey: .overview)
        self.origin = try c.decodeIfPresent(String.self, forKey: .origin)
        self.launch = try c.decodeIfPresent(LaunchSpec.self, forKey: .launch)
        self.media = try c.decodeIfPresent(MediaSpec.self, forKey: .media) ?? MediaSpec()
        self.scriptPackage = try c.decodeIfPresent(String.self, forKey: .scriptPackage)
        self.controls = try c.decodeIfPresent(String.self, forKey: .controls) ?? "joystick"
        self.players = try c.decodeIfPresent(Int.self, forKey: .players) ?? 1
        self.bezel = try c.decodeIfPresent(String.self, forKey: .bezel)
        self.mameSet = try c.decodeIfPresent(String.self, forKey: .mameSet)
        self.historyFile = try c.decodeIfPresent(String.self, forKey: .historyFile)
        self.links = try c.decodeIfPresent([GameLink].self, forKey: .links) ?? []
        self.tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        self.status = try c.decodeIfPresent(String.self, forKey: .status)
    }
}

public struct Catalog: Codable, Sendable {
    public var schemaVersion: Int
    public var generated: String?
    public var hypseusVersion: String?
    public var games: [Game]

    public init(schemaVersion: Int = 1, generated: String? = nil, hypseusVersion: String? = nil, games: [Game] = []) {
        self.schemaVersion = schemaVersion
        self.generated = generated
        self.hypseusVersion = hypseusVersion
        self.games = games
    }
}
