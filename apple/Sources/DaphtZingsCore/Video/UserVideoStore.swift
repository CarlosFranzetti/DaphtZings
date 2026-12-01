import Foundation

/// A YouTube link a person pasted for a game.
public struct UserVideo: Codable, Hashable, Sendable, Identifiable {
    public var youtubeId: String
    public var startSeconds: Int?
    public var title: String?
    public var added: Date

    public var id: String { youtubeId }

    public init(youtubeId: String, startSeconds: Int? = nil, title: String? = nil, added: Date = Date()) {
        self.youtubeId = youtubeId
        self.startSeconds = startSeconds
        self.title = title
        self.added = added
    }

    public var link: YouTubeLink? { YouTubeLink(id: youtubeId, startSeconds: startSeconds) }
}

/// Persists user-pasted links per game id to `~/DaphtZings/videos.json` (see `LibraryPaths.root`).
/// Only IDs and titles are stored; no media is downloaded or cached.
public final class UserVideoStore: @unchecked Sendable {
    public static let fileName = "videos.json"

    public let fileURL: URL
    private let lock = NSLock()
    private var games: [String: [UserVideo]] = [:]
    private var loadFailed = false

    private struct FileModel: Codable {
        var version: Int
        var games: [String: [UserVideo]]
    }

    public init(fileURL: URL) {
        self.fileURL = fileURL
        load()
    }

    public convenience init(paths: LibraryPaths) {
        self.init(fileURL: UserVideoStore.fileURL(for: paths))
    }

    public static func fileURL(for paths: LibraryPaths) -> URL {
        return paths.root.appendingPathComponent(fileName)
    }

    // MARK: Reading

    public func videos(for gameID: String) -> [UserVideo] {
        lock.lock()
        defer { lock.unlock() }
        return games[gameID] ?? []
    }

    // MARK: Mutating

    /// Adds a link to a game. If the same video is already there, its start time (and title, when given)
    /// is updated in place and its position is kept. Returns the stored entry.
    @discardableResult
    public func add(_ link: YouTubeLink, title: String? = nil, to gameID: String) throws -> UserVideo {
        lock.lock()
        defer { lock.unlock() }
        var list = games[gameID] ?? []
        let entry: UserVideo
        if let index = list.firstIndex(where: { $0.youtubeId == link.id }) {
            var existing = list[index]
            existing.startSeconds = link.startSeconds ?? existing.startSeconds
            if let title, !title.isEmpty { existing.title = title }
            list[index] = existing
            entry = existing
        } else {
            entry = UserVideo(youtubeId: link.id, startSeconds: link.startSeconds,
                              title: (title?.isEmpty == false) ? title : nil)
            list.append(entry)
        }
        games[gameID] = list
        try saveLocked()
        return entry
    }

    public func remove(youtubeId: String, from gameID: String) throws {
        lock.lock()
        defer { lock.unlock() }
        guard var list = games[gameID] else { return }
        list.removeAll { $0.youtubeId == youtubeId }
        games[gameID] = list.isEmpty ? nil : list
        try saveLocked()
    }

    /// Sets the display title (e.g. learned from the player after load). No-op if unchanged or unknown.
    public func setTitle(_ title: String, youtubeId: String, for gameID: String) throws {
        lock.lock()
        defer { lock.unlock() }
        guard var list = games[gameID],
              let index = list.firstIndex(where: { $0.youtubeId == youtubeId }),
              list[index].title != title else { return }
        list[index].title = title
        games[gameID] = list
        try saveLocked()
    }

    /// Moves the entry at `source` so it ends up at `destination` (an index into the final array,
    /// clamped to range).
    public func move(from source: Int, to destination: Int, in gameID: String) throws {
        lock.lock()
        defer { lock.unlock() }
        guard var list = games[gameID], list.indices.contains(source) else { return }
        let item = list.remove(at: source)
        let clamped = max(0, min(destination, list.count))
        list.insert(item, at: clamped)
        games[gameID] = list
        try saveLocked()
    }

    /// Reorders a game's links to match `ids`; IDs not mentioned keep their relative order at the end.
    public func reorder(_ ids: [String], in gameID: String) throws {
        lock.lock()
        defer { lock.unlock() }
        guard let list = games[gameID] else { return }
        var remaining = list
        var ordered: [UserVideo] = []
        for id in ids {
            if let index = remaining.firstIndex(where: { $0.youtubeId == id }) {
                ordered.append(remaining.remove(at: index))
            }
        }
        games[gameID] = ordered + remaining
        try saveLocked()
    }

    // MARK: Persistence

    private func load() {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        guard let data = try? Data(contentsOf: fileURL) else { loadFailed = true; return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let model = try? decoder.decode(FileModel.self, from: data) {
            games = model.games.mapValues { list in
                var seen = Set<String>()
                return list.filter { YouTubeLink.isValidID($0.youtubeId) && seen.insert($0.youtubeId).inserted }
            }.filter { !$0.value.isEmpty }
        } else {
            loadFailed = true
        }
    }

    /// Caller must hold `lock`.
    private func saveLocked() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if loadFailed {
            // Keep an unreadable file around instead of silently overwriting it.
            let backup = fileURL.deletingLastPathComponent().appendingPathComponent(fileURL.lastPathComponent + ".bak")
            try? fm.removeItem(at: backup)
            try? fm.copyItem(at: fileURL, to: backup)
            loadFailed = false
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(FileModel(version: 1, games: games))
        try data.write(to: fileURL, options: .atomic)
    }
}
