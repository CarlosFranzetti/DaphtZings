import Foundation

public enum CatalogError: Error, LocalizedError, Sendable {
    case noUserCatalog

    public var errorDescription: String? {
        switch self {
        case .noUserCatalog: return "No user catalog location is configured."
        }
    }
}

public final class CatalogStore: @unchecked Sendable {
    private let bundledCatalogURL: URL
    private let historyDirectoryURL: URL
    private let userCatalogURL: URL?
    private let lock = NSLock()
    private var _games: [Game] = []

    public init(bundledCatalogURL: URL, historyDirectoryURL: URL, userCatalogURL: URL?) {
        self.bundledCatalogURL = bundledCatalogURL
        self.historyDirectoryURL = historyDirectoryURL
        self.userCatalogURL = userCatalogURL
        try? reload()
    }

    /// Merged catalog, sorted by `sortTitle`.
    public var games: [Game] {
        lock.lock()
        defer { lock.unlock() }
        return _games
    }

    public func reload() throws {
        let data = try Data(contentsOf: bundledCatalogURL)
        let bundled = try JSONDecoder().decode(Catalog.self, from: data)
        var merged = bundled.games
        var userError: Error? = nil

        if let userURL = userCatalogURL, FileManager.default.fileExists(atPath: userURL.path) {
            do {
                merged = try CatalogStore.applyOverlay(userURL: userURL, to: merged)
            } catch {
                userError = error
            }
        }

        merged.sort { a, b in
            let order = a.sortTitle.localizedCaseInsensitiveCompare(b.sortTitle)
            if order != .orderedSame { return order == .orderedAscending }
            return a.id < b.id
        }
        lock.lock()
        _games = merged
        lock.unlock()
        if let error = userError { throw error }
    }

    public func game(id: String) -> Game? {
        return games.first { $0.id == id }
    }

    public func versions(of workId: String) -> [Game] {
        return games.filter { $0.workId == workId }
    }

    public func history(for game: Game) -> HistoryDocument? {
        var candidates: [URL] = []
        if let file = game.historyFile, !file.isEmpty {
            candidates.append(historyDirectoryURL.appendingPathComponent((file as NSString).lastPathComponent))
        }
        candidates.append(historyDirectoryURL.appendingPathComponent(game.workId + ".md"))
        for url in candidates {
            guard let data = try? Data(contentsOf: url) else { continue }
            let text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
            return HistoryParser.parse(text)
        }
        return nil
    }

    /// Adds or replaces (by id) an entry in the user catalog, then reloads.
    public func addUserGame(_ game: Game) throws {
        guard let userURL = userCatalogURL else { throw CatalogError.noUserCatalog }
        var catalog = Catalog(schemaVersion: 1, generated: nil, hypseusVersion: nil, games: [])
        if let data = try? Data(contentsOf: userURL), let existing = try? JSONDecoder().decode(Catalog.self, from: data) {
            catalog = existing
        }
        if let index = catalog.games.firstIndex(where: { $0.id == game.id }) {
            catalog.games[index] = game
        } else {
            catalog.games.append(game)
        }
        try FileManager.default.createDirectory(at: userURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(catalog).write(to: userURL, options: .atomic)
        try reload()
    }

    // MARK: Overlay merge

    /// Entries with an existing id override fields (deep merge of JSON objects); new ids are appended.
    private static func applyOverlay(userURL: URL, to base: [Game]) throws -> [Game] {
        let data = try Data(contentsOf: userURL)
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let entries = root["games"] as? [[String: Any]] else {
            return base
        }
        var result = base
        var indexByID: [String: Int] = [:]
        for (i, g) in result.enumerated() { indexByID[g.id] = i }

        for entry in entries {
            guard let id = entry["id"] as? String else { continue }
            if let index = indexByID[id] {
                let baseData = try JSONEncoder().encode(result[index])
                let baseObject = (try JSONSerialization.jsonObject(with: baseData) as? [String: Any]) ?? [:]
                let mergedObject = deepMerge(baseObject, entry)
                let mergedData = try JSONSerialization.data(withJSONObject: mergedObject)
                result[index] = try JSONDecoder().decode(Game.self, from: mergedData)
            } else {
                let entryData = try JSONSerialization.data(withJSONObject: entry)
                let game = try JSONDecoder().decode(Game.self, from: entryData)
                indexByID[game.id] = result.count
                result.append(game)
            }
        }
        return result
    }

    private static func deepMerge(_ a: [String: Any], _ b: [String: Any]) -> [String: Any] {
        var out = a
        for (key, value) in b {
            if let newDict = value as? [String: Any], let oldDict = out[key] as? [String: Any] {
                out[key] = deepMerge(oldDict, newDict)
            } else {
                out[key] = value
            }
        }
        return out
    }
}
