import Foundation

/// Per-game personal data (LaunchBox-style favorites, play stats, rating, notes).
public struct GameUserData: Codable, Hashable, Sendable {
    public var favorite = false
    public var completed = false
    public var hidden = false
    public var playCount = 0
    public var lastPlayed: Date? = nil
    public var totalPlaySeconds: Double = 0
    public var userRating: Int? = nil   // 1-5
    public var notes = ""

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case favorite, completed, hidden, playCount, lastPlayed, totalPlaySeconds, userRating, notes
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        favorite = try c.decodeIfPresent(Bool.self, forKey: .favorite) ?? false
        completed = try c.decodeIfPresent(Bool.self, forKey: .completed) ?? false
        hidden = try c.decodeIfPresent(Bool.self, forKey: .hidden) ?? false
        playCount = try c.decodeIfPresent(Int.self, forKey: .playCount) ?? 0
        lastPlayed = try c.decodeIfPresent(Date.self, forKey: .lastPlayed)
        totalPlaySeconds = try c.decodeIfPresent(Double.self, forKey: .totalPlaySeconds) ?? 0
        userRating = try c.decodeIfPresent(Int.self, forKey: .userRating)
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
    }
}

/// Rule behind a smart playlist.
public enum SmartRule: Codable, Hashable, Sendable {
    case category(GameCategory), genre(String), maker(String), decade(Int), engine(Engine)
    case favorites, completed, recentlyPlayed(days: Int), mostPlayed(limit: Int), neverPlayed, playable, lightgun
}

public struct Playlist: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var symbol: String          // SF Symbol name
    public var gameIDs: [String]
    public var smartRule: SmartRule?

    public init(id: String, name: String, symbol: String, gameIDs: [String] = [], smartRule: SmartRule? = nil) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.gameIDs = gameIDs
        self.smartRule = smartRule
    }

    public var isSmart: Bool { smartRule != nil }
}

/// JSON-backed user library at `<directory>/userlibrary.json`. Thread-safe; writes are atomic.
public final class UserLibraryStore: @unchecked Sendable {
    private struct Stored: Codable {
        var version = 1
        var games: [String: GameUserData] = [:]
        var playlists: [Playlist] = []
    }

    public let fileURL: URL
    private let lock = NSLock()
    private var games: [String: GameUserData] = [:]
    private var userPlaylists: [Playlist] = []

    public init(directory: URL) {
        self.fileURL = directory.appendingPathComponent("userlibrary.json")
        if let data = try? Data(contentsOf: fileURL) {
            if let stored = try? JSONDecoder().decode(Stored.self, from: data) {
                games = stored.games
                userPlaylists = stored.playlists
            } else {
                // Unreadable file: keep it for inspection rather than silently overwriting it.
                let backup = directory.appendingPathComponent("userlibrary.corrupt.json")
                try? FileManager.default.removeItem(at: backup)
                try? FileManager.default.copyItem(at: fileURL, to: backup)
            }
        }
    }

    // MARK: Per-game data

    public func data(for gameID: String) -> GameUserData {
        lock.lock()
        defer { lock.unlock() }
        return games[gameID] ?? GameUserData()
    }

    public func update(_ gameID: String, _ mutate: (inout GameUserData) -> Void) throws {
        lock.lock()
        defer { lock.unlock() }
        let previous = games[gameID]
        var value = previous ?? GameUserData()
        mutate(&value)
        if let rating = value.userRating { value.userRating = min(max(rating, 1), 5) }
        games[gameID] = value == GameUserData() ? nil : value
        do {
            try persistLocked()
        } catch {
            games[gameID] = previous
            throw error
        }
    }

    /// `playCount += 1`, `lastPlayed = end`, `totalPlaySeconds += end - start` (never negative).
    public func recordSession(gameID: String, start: Date, end: Date) throws {
        let seconds = max(0, end.timeIntervalSince(start))
        try update(gameID) { value in
            value.playCount += 1
            value.lastPlayed = end
            value.totalPlaySeconds += seconds
        }
    }

    // MARK: Playlists

    /// Default smart playlists (minus any the user saved under the same id), then user playlists in saved order.
    public var playlists: [Playlist] {
        lock.lock()
        let user = userPlaylists
        lock.unlock()
        let userIDs = Set(user.map { $0.id })
        return Self.defaultSmartPlaylists().filter { !userIDs.contains($0.id) } + user
    }

    public func savePlaylist(_ p: Playlist) throws {
        lock.lock()
        defer { lock.unlock() }
        let previous = userPlaylists
        if let index = userPlaylists.firstIndex(where: { $0.id == p.id }) {
            userPlaylists[index] = p
        } else {
            userPlaylists.append(p)
        }
        do {
            try persistLocked()
        } catch {
            userPlaylists = previous
            throw error
        }
    }

    /// Removes a user playlist. Built-in smart playlists cannot be deleted (a saved override of one can).
    public func deletePlaylist(id: String) throws {
        lock.lock()
        defer { lock.unlock() }
        let previous = userPlaylists
        userPlaylists.removeAll { $0.id == id }
        if userPlaylists == previous { return }
        do {
            try persistLocked()
        } catch {
            userPlaylists = previous
            throw error
        }
    }

    /// Games in the playlist. Manual playlists keep `gameIDs` order (unknown ids dropped); smart playlists
    /// follow the order of `games` unless the rule sorts. Hidden games are NOT filtered here.
    public func resolve(
        _ p: Playlist,
        games: [Game],
        installs: [String: GameInstall],
        metadata: (String) -> GameMetadata?,
        now: Date = Date()
    ) -> [Game] {
        guard let rule = p.smartRule else {
            var byID: [String: Game] = [:]
            for game in games where byID[game.id] == nil { byID[game.id] = game }
            return p.gameIDs.compactMap { byID[$0] }
        }

        lock.lock()
        let user = self.games
        lock.unlock()
        func userData(_ game: Game) -> GameUserData { user[game.id] ?? GameUserData() }

        switch rule {
        case .category(let category):
            return games.filter { $0.category == category }
        case .engine(let engine):
            return games.filter { $0.engine == engine }
        case .genre(let genre):
            let wanted = Self.fold(genre)
            return games.filter { game in
                (metadata(game.id)?.genres ?? []).contains { Self.fold($0) == wanted }
            }
        case .maker(let maker):
            let wanted = Self.fold(maker)
            return games.filter { game in
                var names: [String] = []
                if let meta = metadata(game.id) {
                    names = [meta.developer, meta.publisher].compactMap { $0 }
                }
                if names.isEmpty, let fallback = game.maker { names = [fallback] }
                return names.contains { Self.fold($0) == wanted }
            }
        case .decade(let decade):
            return games.filter { game in
                guard let year = game.year ?? metadata(game.id)?.releaseYear else { return false }
                return (year / 10) * 10 == decade
            }
        case .favorites:
            return games.filter { userData($0).favorite }
        case .completed:
            return games.filter { userData($0).completed }
        case .recentlyPlayed(let days):
            let cutoff = now.addingTimeInterval(-Double(max(days, 0)) * 86_400)
            let recent = games.filter { game in
                guard let last = userData(game).lastPlayed else { return false }
                return last >= cutoff
            }
            return recent.sorted { a, b in
                let la = userData(a).lastPlayed ?? .distantPast
                let lb = userData(b).lastPlayed ?? .distantPast
                if la != lb { return la > lb }
                return a.sortTitle < b.sortTitle
            }
        case .mostPlayed(let limit):
            let played = games.filter { userData($0).playCount > 0 }.sorted { a, b in
                let ca = userData(a).playCount
                let cb = userData(b).playCount
                if ca != cb { return ca > cb }
                return a.sortTitle < b.sortTitle
            }
            return Array(played.prefix(max(limit, 0)))
        case .neverPlayed:
            return games.filter { userData($0).playCount == 0 }
        case .playable:
            return games.filter { installs[$0.id]?.availability.isPlayable == true }
        case .lightgun:
            return games.filter { $0.controls == "lightgun" }
        }
    }

    public static func defaultSmartPlaylists() -> [Playlist] {
        return [
            Playlist(id: "smart.favorites", name: "Favorites", symbol: "heart.fill", smartRule: .favorites),
            Playlist(id: "smart.recent", name: "Recently Played", symbol: "clock.arrow.circlepath", smartRule: .recentlyPlayed(days: 30)),
            Playlist(id: "smart.most-played", name: "Most Played", symbol: "flame.fill", smartRule: .mostPlayed(limit: 20)),
            Playlist(id: "smart.playable", name: "Playable Now", symbol: "play.circle.fill", smartRule: .playable),
            Playlist(id: "smart.lightgun", name: "Light Gun", symbol: "scope", smartRule: .lightgun),
            Playlist(id: "smart.laserdisc-originals", name: "Laserdisc Originals", symbol: "opticaldisc.fill", smartRule: .category(.arcadeOriginal)),
            Playlist(id: "smart.fan-made", name: "Fan-Made", symbol: "hammer.fill", smartRule: .category(.fanMade)),
            Playlist(id: "smart.never-played", name: "Never Played", symbol: "sparkles", smartRule: .neverPlayed)
        ]
    }

    // MARK: Persistence

    private static func fold(_ text: String) -> String {
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// Caller holds `lock`.
    private func persistLocked() throws {
        var stored = Stored()
        stored.games = games
        stored.playlists = userPlaylists
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(stored)
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: fileURL, options: .atomic)
    }
}
