import Foundation

/// Descriptive data for a game, written next to its artwork as `artwork/<id>/metadata.json`.
/// Filled from the LaunchBox Games Database by `ArtworkScraper`. `overview` is for the Mac app only
/// (personal library) and is never published to the web.
public struct GameMetadata: Codable, Hashable, Sendable {
    public var source: String                 // "launchbox"
    public var databaseID: Int?
    public var name: String?
    public var overview: String?
    public var releaseDate: String?           // ISO "1983-06-19" or year
    public var developer: String?
    public var publisher: String?
    public var genres: [String]
    public var maxPlayers: Int?
    public var cooperative: Bool?
    public var communityRating: Double?       // 0-5
    public var communityRatingCount: Int?
    public var esrb: String?
    public var wikipediaURL: URL?
    public var videoURL: URL?
    public var alternateNames: [String]

    public init(source: String = "launchbox") {
        self.source = source
        self.databaseID = nil
        self.name = nil
        self.overview = nil
        self.releaseDate = nil
        self.developer = nil
        self.publisher = nil
        self.genres = []
        self.maxPlayers = nil
        self.cooperative = nil
        self.communityRating = nil
        self.communityRatingCount = nil
        self.esrb = nil
        self.wikipediaURL = nil
        self.videoURL = nil
        self.alternateNames = []
    }

    private enum CodingKeys: String, CodingKey {
        case source, databaseID, name, overview, releaseDate, developer, publisher, genres, maxPlayers
        case cooperative, communityRating, communityRatingCount, esrb, wikipediaURL, videoURL, alternateNames
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(source: try c.decodeIfPresent(String.self, forKey: .source) ?? "launchbox")
        databaseID = try c.decodeIfPresent(Int.self, forKey: .databaseID)
        name = try c.decodeIfPresent(String.self, forKey: .name)
        overview = try c.decodeIfPresent(String.self, forKey: .overview)
        releaseDate = try c.decodeIfPresent(String.self, forKey: .releaseDate)
        developer = try c.decodeIfPresent(String.self, forKey: .developer)
        publisher = try c.decodeIfPresent(String.self, forKey: .publisher)
        genres = try c.decodeIfPresent([String].self, forKey: .genres) ?? []
        maxPlayers = try c.decodeIfPresent(Int.self, forKey: .maxPlayers)
        cooperative = try c.decodeIfPresent(Bool.self, forKey: .cooperative)
        communityRating = try c.decodeIfPresent(Double.self, forKey: .communityRating)
        communityRatingCount = try c.decodeIfPresent(Int.self, forKey: .communityRatingCount)
        esrb = try c.decodeIfPresent(String.self, forKey: .esrb)
        wikipediaURL = try c.decodeIfPresent(URL.self, forKey: .wikipediaURL)
        videoURL = try c.decodeIfPresent(URL.self, forKey: .videoURL)
        alternateNames = try c.decodeIfPresent([String].self, forKey: .alternateNames) ?? []
    }

    /// First four digits of `releaseDate`, when it starts with a plausible year.
    public var releaseYear: Int? {
        guard let text = releaseDate, text.count >= 4, let year = Int(text.prefix(4)), year > 0 else { return nil }
        return year
    }
}

/// Reads and writes `artwork/<id>/metadata.json`.
public enum MetadataStore {
    static func fileURL(gameID: String, paths: LibraryPaths) -> URL {
        return paths.artwork.appendingPathComponent(gameID, isDirectory: true).appendingPathComponent("metadata.json")
    }

    private static func isUsable(_ gameID: String) -> Bool {
        return !gameID.isEmpty && !gameID.contains("/") && !gameID.hasPrefix(".")
    }

    public static func load(gameID: String, paths: LibraryPaths) -> GameMetadata? {
        guard isUsable(gameID), let data = try? Data(contentsOf: fileURL(gameID: gameID, paths: paths)) else { return nil }
        return try? JSONDecoder().decode(GameMetadata.self, from: data)
    }

    public static func save(_ m: GameMetadata, gameID: String, paths: LibraryPaths) throws {
        guard isUsable(gameID) else { throw CocoaError(.fileWriteInvalidFileName) }
        let url = fileURL(gameID: gameID, paths: paths)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(m).write(to: url, options: .atomic)
    }
}
