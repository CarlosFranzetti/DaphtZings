import Testing
import Foundation
@testable import DaphtZingsCore

private func makeTempDir() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("lib-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

// MARK: - Asset resolution (7.2)

@Suite struct MediaAssetTests {
    private let bytes = Data([0x89, 0x50, 0x4E, 0x47, 0, 0, 0, 0])

    private func touch(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try bytes.write(to: url)
    }

    @Test func existingInitCallsStillCompile() {
        let a = GameAssets(boxart: URL(fileURLWithPath: "/tmp/a.png"), cabinet: nil)
        #expect(a.boxart != nil)
        #expect(a.box3D == nil && a.banner == nil && a.background == nil)
        #expect(a.flyerBack == nil && a.circuitBoard == nil && a.controlsInfo == nil)
        #expect(a.gallery.isEmpty)
        #expect(!a.isEmpty)
        #expect(GameAssets().isEmpty)
        #expect(!GameAssets(gallery: [URL(fileURLWithPath: "/tmp/g.png")]).isEmpty)
        #expect(!GameAssets(circuitBoard: URL(fileURLWithPath: "/tmp/c.png")).isEmpty)
    }

    @Test func resolverReadsNewKindsAndGallery() throws {
        let root = try makeTempDir()
        let paths = LibraryPaths(root: root)
        let dir = paths.artwork.appendingPathComponent("lair", isDirectory: true)
        for name in ["box3d.png", "banner.jpg", "background.jpg", "flyerback.png", "circuit.webp", "controls.png", "fanart.png",
                     "gallery/02.jpg", "gallery/01.png", "gallery/10.png", "gallery/notes.txt", "gallery/.hidden.png"] {
            try touch(dir.appendingPathComponent(name))
        }
        let game = Game(id: "lair", title: "Dragon's Lair")
        let assets = AssetResolver(paths: paths).assets(for: game)
        #expect(assets.box3D?.lastPathComponent == "box3d.png")
        #expect(assets.banner?.lastPathComponent == "banner.jpg")
        #expect(assets.background?.lastPathComponent == "background.jpg")
        #expect(assets.flyerBack?.lastPathComponent == "flyerback.png")
        #expect(assets.circuitBoard?.lastPathComponent == "circuit.webp")
        #expect(assets.controlsInfo?.lastPathComponent == "controls.png")
        #expect(assets.fanart?.lastPathComponent == "fanart.png")
        #expect(assets.gallery.map { $0.lastPathComponent } == ["01.png", "02.jpg", "10.png"])
    }

    @Test func backgroundFallsBackToFanart() throws {
        let root = try makeTempDir()
        let paths = LibraryPaths(root: root)
        try touch(paths.artwork.appendingPathComponent("a/fanart.jpg"))
        let assets = AssetResolver(paths: paths).assets(for: Game(id: "a", title: "A"))
        #expect(assets.background?.lastPathComponent == "fanart.jpg")
        #expect(assets.fanart?.lastPathComponent == "fanart.jpg")

        let none = AssetResolver(paths: paths).assets(for: Game(id: "nothing", title: "Nothing"))
        #expect(none.isEmpty)
    }
}

// MARK: - User library (7.3)

@Suite struct UserLibraryTests {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    private func game(_ id: String, engine: Engine = .daphne, category: GameCategory = .arcadeOriginal,
                      year: Int? = nil, maker: String? = nil, controls: String = "joystick") -> Game {
        return Game(id: id, title: id.capitalized, engine: engine, category: category, year: year, maker: maker, controls: controls)
    }

    private var games: [Game] {
        return [
            game("lair", year: 1983, maker: "Cinematronics"),
            game("ace", year: 1984, maker: "Don Bluth Productions"),
            game("maddog", engine: .singe, category: .lightgun, year: 1990, controls: "lightgun"),
            game("tron", engine: .singe, category: .singePort),
            game("fan", engine: .singe2, category: .fanMade)
        ]
    }

    private func metadataLookup(_ id: String) -> GameMetadata? {
        var m = GameMetadata()
        switch id {
        case "lair":
            m.genres = ["Action", "Adventure"]
            m.developer = "Advanced Microcomputer Systems"
            m.publisher = "Cinematronics"
        case "ace":
            m.genres = ["Action"]
        case "tron":
            m.releaseDate = "1982-07-09"
            m.genres = []
        default:
            return nil
        }
        return m
    }

    private func ids(_ list: [Game]) -> [String] { list.map { $0.id } }

    private func resolve(_ store: UserLibraryStore, _ rule: SmartRule, installs: [String: GameInstall] = [:]) -> [String] {
        let playlist = Playlist(id: "t", name: "T", symbol: "star", smartRule: rule)
        return ids(store.resolve(playlist, games: games, installs: installs, metadata: metadataLookup, now: now))
    }

    // MARK: Per-game data

    @Test func updateAndPersistence() throws {
        let dir = try makeTempDir()
        let store = UserLibraryStore(directory: dir)
        #expect(store.data(for: "lair") == GameUserData())

        try store.update("lair") { $0.favorite = true; $0.notes = "Great"; $0.userRating = 9; $0.completed = true }
        let data = store.data(for: "lair")
        #expect(data.favorite)
        #expect(data.completed)
        #expect(data.notes == "Great")
        #expect(data.userRating == 5)                       // clamped to 1...5
        #expect(!data.hidden)

        #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("userlibrary.json").path))
        let reloaded = UserLibraryStore(directory: dir)
        #expect(reloaded.data(for: "lair") == data)

        // Back to defaults removes the entry.
        try store.update("lair") { $0 = GameUserData() }
        #expect(UserLibraryStore(directory: dir).data(for: "lair") == GameUserData())
    }

    @Test func recordSessionAccumulates() throws {
        let dir = try makeTempDir()
        let store = UserLibraryStore(directory: dir)
        let start = Date(timeIntervalSince1970: 1_700_000_000.25)
        let end = start.addingTimeInterval(90)
        try store.recordSession(gameID: "lair", start: start, end: end)
        var data = store.data(for: "lair")
        #expect(data.playCount == 1)
        #expect(data.lastPlayed == end)
        #expect(data.totalPlaySeconds == 90)

        try store.recordSession(gameID: "lair", start: end, end: end.addingTimeInterval(30))
        // A clock that went backwards never subtracts time.
        try store.recordSession(gameID: "lair", start: end.addingTimeInterval(500), end: end.addingTimeInterval(400))
        data = store.data(for: "lair")
        #expect(data.playCount == 3)
        #expect(data.totalPlaySeconds == 120)

        let again = UserLibraryStore(directory: dir).data(for: "lair")
        #expect(again.playCount == 3)
        #expect(again.totalPlaySeconds == 120)
        #expect(again.lastPlayed == data.lastPlayed)
    }

    @Test func concurrentUpdatesAreSerialized() throws {
        let dir = try makeTempDir()
        let store = UserLibraryStore(directory: dir)
        DispatchQueue.concurrentPerform(iterations: 25) { _ in
            try? store.update("lair") { $0.playCount += 1 }
        }
        #expect(store.data(for: "lair").playCount == 25)
        #expect(UserLibraryStore(directory: dir).data(for: "lair").playCount == 25)
    }

    @Test func corruptFileStartsEmptyAndIsBackedUp() throws {
        let dir = try makeTempDir()
        try Data("not json".utf8).write(to: dir.appendingPathComponent("userlibrary.json"))
        let store = UserLibraryStore(directory: dir)
        #expect(store.data(for: "lair") == GameUserData())
        #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("userlibrary.corrupt.json").path))
        try store.update("lair") { $0.favorite = true }
        #expect(UserLibraryStore(directory: dir).data(for: "lair").favorite)
    }

    // MARK: Playlists

    @Test func defaultSmartPlaylists() {
        let defaults = UserLibraryStore.defaultSmartPlaylists()
        #expect(defaults.map { $0.name } == ["Favorites", "Recently Played", "Most Played", "Playable Now",
                                            "Light Gun", "Laserdisc Originals", "Fan-Made", "Never Played"])
        #expect(Set(defaults.map { $0.id }).count == defaults.count)
        #expect(defaults.allSatisfy { $0.isSmart && !$0.symbol.isEmpty })
        #expect(defaults[0].smartRule == .favorites)
        #expect(defaults[1].smartRule == .recentlyPlayed(days: 30))
        #expect(defaults[5].smartRule == .category(.arcadeOriginal))
        #expect(defaults[6].smartRule == .category(.fanMade))
    }

    @Test func savingAndDeletingPlaylists() throws {
        let dir = try makeTempDir()
        let store = UserLibraryStore(directory: dir)
        let defaultCount = UserLibraryStore.defaultSmartPlaylists().count
        #expect(store.playlists.count == defaultCount)

        let mine = Playlist(id: "mine", name: "Mine", symbol: "star", gameIDs: ["ace", "lair"])
        #expect(!mine.isSmart)
        try store.savePlaylist(mine)
        try store.savePlaylist(Playlist(id: "eighties", name: "80s", symbol: "clock", smartRule: .decade(1980)))
        #expect(store.playlists.count == defaultCount + 2)
        #expect(store.playlists.last?.id == "eighties")

        var renamed = mine
        renamed.name = "Renamed"
        try store.savePlaylist(renamed)
        #expect(store.playlists.count == defaultCount + 2)

        let reloaded = UserLibraryStore(directory: dir)
        #expect(reloaded.playlists.first { $0.id == "mine" }?.name == "Renamed")
        #expect(reloaded.playlists.first { $0.id == "eighties" }?.smartRule == .decade(1980))

        try store.deletePlaylist(id: "mine")
        try store.deletePlaylist(id: "smart.favorites")      // built-ins stay
        try store.deletePlaylist(id: "does-not-exist")
        #expect(store.playlists.contains { $0.id == "smart.favorites" })
        #expect(!store.playlists.contains { $0.id == "mine" })
        #expect(UserLibraryStore(directory: dir).playlists.count == defaultCount + 1)
    }

    @Test func smartRuleCodableRoundTrip() throws {
        let rules: [SmartRule] = [.category(.lightgun), .genre("Action"), .maker("X"), .decade(1980), .engine(.singe2),
                                  .favorites, .completed, .recentlyPlayed(days: 7), .mostPlayed(limit: 5),
                                  .neverPlayed, .playable, .lightgun]
        for rule in rules {
            let playlist = Playlist(id: "p", name: "P", symbol: "star", gameIDs: ["a"], smartRule: rule)
            let data = try JSONEncoder().encode(playlist)
            #expect(try JSONDecoder().decode(Playlist.self, from: data) == playlist)
        }
    }

    // MARK: Resolution

    @Test func resolveManualPlaylistKeepsOrderAndDropsUnknown() throws {
        let store = UserLibraryStore(directory: try makeTempDir())
        let playlist = Playlist(id: "m", name: "M", symbol: "star", gameIDs: ["ace", "gone", "lair"])
        #expect(ids(store.resolve(playlist, games: games, installs: [:], metadata: { _ in nil })) == ["ace", "lair"])
    }

    @Test func resolveStaticRules() throws {
        let store = UserLibraryStore(directory: try makeTempDir())
        #expect(resolve(store, .category(.fanMade)) == ["fan"])
        #expect(resolve(store, .category(.arcadeOriginal)) == ["lair", "ace"])
        #expect(resolve(store, .engine(.singe)) == ["maddog", "tron"])
        #expect(resolve(store, .lightgun) == ["maddog"])
        #expect(resolve(store, .neverPlayed) == ["lair", "ace", "maddog", "tron", "fan"])

        // Genre: case-insensitive, from metadata only.
        #expect(resolve(store, .genre("adventure")) == ["lair"])
        #expect(resolve(store, .genre("ACTION")) == ["lair", "ace"])
        #expect(resolve(store, .genre("Platform")) == [])

        // Maker: metadata developer/publisher first, game.maker when there is no metadata.
        #expect(resolve(store, .maker("advanced microcomputer systems")) == ["lair"])
        #expect(resolve(store, .maker("CINEMATRONICS")) == ["lair"])
        #expect(resolve(store, .maker("don bluth productions")) == ["ace"])
        #expect(resolve(store, .maker("Nobody")) == [])

        // Decade: game.year, else the metadata release year.
        #expect(resolve(store, .decade(1980)) == ["lair", "ace", "tron"])
        #expect(resolve(store, .decade(1990)) == ["maddog"])
        #expect(resolve(store, .decade(2000)) == [])
    }

    @Test func resolveUserDataRules() throws {
        let store = UserLibraryStore(directory: try makeTempDir())
        try store.update("ace") { $0.favorite = true }
        try store.update("tron") { $0.favorite = true; $0.completed = true }
        #expect(resolve(store, .favorites) == ["ace", "tron"])
        #expect(resolve(store, .completed) == ["tron"])

        // Sessions are recorded oldest first (lastPlayed is the end of the last recorded session).
        let day: TimeInterval = 86_400
        func play(_ id: String, daysAgo: Double) throws {
            let end = now.addingTimeInterval(-daysAgo * day)
            try store.recordSession(gameID: id, start: end.addingTimeInterval(-60), end: end)
        }
        try play("lair", daysAgo: 60)
        try play("maddog", daysAgo: 70)
        try play("lair", daysAgo: 50)
        try play("maddog", daysAgo: 40)       // outside the 30 day window
        try play("ace", daysAgo: 10)
        try play("lair", daysAgo: 1)
        // lair played 3 times, maddog twice, ace once.

        // Most recent first.
        #expect(resolve(store, .recentlyPlayed(days: 30)) == ["lair", "ace"])
        #expect(resolve(store, .recentlyPlayed(days: 5)) == ["lair"])
        #expect(resolve(store, .recentlyPlayed(days: 365)) == ["lair", "ace", "maddog"])
        #expect(resolve(store, .recentlyPlayed(days: 0)) == [])

        #expect(resolve(store, .mostPlayed(limit: 2)) == ["lair", "maddog"])
        #expect(resolve(store, .mostPlayed(limit: 10)) == ["lair", "maddog", "ace"])
        #expect(resolve(store, .mostPlayed(limit: 0)) == [])
        #expect(resolve(store, .neverPlayed) == ["tron", "fan"])
    }

    @Test func resolvePlayable() throws {
        let store = UserLibraryStore(directory: try makeTempDir())
        let installs: [String: GameInstall] = [
            "lair": GameInstall(gameID: "lair", availability: .playable),
            "ace": GameInstall(gameID: "ace", availability: .missingRom("ace.zip")),
            "maddog": GameInstall(gameID: "maddog", availability: .playable)
        ]
        #expect(resolve(store, .playable, installs: installs) == ["lair", "maddog"])
        #expect(resolve(store, .playable) == [])
    }

    @Test func defaultPlaylistsResolveEndToEnd() throws {
        let store = UserLibraryStore(directory: try makeTempDir())
        try store.update("lair") { $0.favorite = true }
        let favorites = try #require(store.playlists.first { $0.name == "Favorites" })
        #expect(ids(store.resolve(favorites, games: games, installs: [:], metadata: { _ in nil })) == ["lair"])
        let originals = try #require(store.playlists.first { $0.name == "Laserdisc Originals" })
        #expect(ids(store.resolve(originals, games: games, installs: [:], metadata: { _ in nil })) == ["lair", "ace"])
    }
}
