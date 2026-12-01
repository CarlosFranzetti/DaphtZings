import Testing
import Foundation
@testable import DaphtZingsCore

/// Serves canned responses so the scraper can run offline.
final class StubURLProtocol: URLProtocol {
    nonisolated(unsafe) static var handler: (@Sendable (URLRequest) -> (Int, Data))?
    nonisolated(unsafe) static var requestedURLs: [String] = []
    nonisolated(unsafe) static var userAgents: [String] = []

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    nonisolated(unsafe) static let lock = NSLock()

    override func startLoading() {
        Self.lock.lock()
        Self.requestedURLs.append(request.url?.absoluteString ?? "")
        Self.userAgents.append(request.value(forHTTPHeaderField: "User-Agent") ?? "")
        Self.lock.unlock()
        let (status, body) = Self.handler?(request) ?? (404, Data())
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@Suite(.serialized) struct ScrapingTests {
    private func fixture(_ name: String) -> URL {
        return Bundle.module.resourceURL!
            .appendingPathComponent("Fixtures").appendingPathComponent("scraping").appendingPathComponent(name)
    }

    private func makeTempDir() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("scrape-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func loadFixtureIndex() throws -> LaunchBoxIndex {
        return try LaunchBoxMetadataParser.parse(fileAt: fixture("Metadata.xml"))
    }

    private static let pngBytes = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 0, 0, 0])
    private static let jpgBytes = Data([0xFF, 0xD8, 0xFF, 0xE0, 0, 0x10, 0x4A, 0x46, 0x49, 0x46, 0, 0])

    // MARK: TitleMatcher

    @Test func testNormalize() {
        #expect(TitleMatcher.normalize("Dragon's Lair (1080p Framework)") == "dragons lair")
        #expect(TitleMatcher.normalize("Dragon’s Lair") == "dragons lair")
        #expect(TitleMatcher.normalize("Mad Dog McCree (2-player)") == "mad dog mccree")
        #expect(TitleMatcher.normalize("Space Ace Enhanced") == "space ace")
        #expect(TitleMatcher.normalize("Cliff Hanger HD") == "cliff hanger")
        #expect(TitleMatcher.normalize("The Last Bounty Hunter (legacy)") == "last bounty hunter")
        #expect(TitleMatcher.normalize("Dragon's Lair 1080p") == "dragons lair")
        #expect(TitleMatcher.normalize("Mad Dog McCree 2 players") == "mad dog mccree")
        #expect(TitleMatcher.normalize("Us vs. Them") == "us vs them")
        #expect(TitleMatcher.normalize("Fire & Ice") == "fire and ice")
        // Roman and arabic numerals compare equal but are not dropped.
        #expect(TitleMatcher.normalize("Dragon's Lair II: Time Warp") == "dragons lair 2 time warp")
        #expect(TitleMatcher.normalize("Dragon's Lair 2: Time Warp") == "dragons lair 2 time warp")
        #expect(TitleMatcher.normalize("Mad Dog II: The Lost Gold (2-player)") == "mad dog 2 lost gold")
        #expect(TitleMatcher.normalize("Café") == "cafe")
    }

    @Test func testSimilarity() {
        #expect(TitleMatcher.similarity("Dragon's Lair (1080p Framework)", "Dragon's Lair") == 1.0)
        #expect(TitleMatcher.similarity("Mad Dog McCree (2-player)", "Mad Dog McCree") == 1.0)
        #expect(TitleMatcher.similarity("Space Ace Enhanced", "Space Ace") == 1.0)
        #expect(TitleMatcher.similarity("Spacce Ace", "Space Ace") >= TitleMatcher.fuzzyThreshold)
        // A sequel is a different game.
        #expect(TitleMatcher.similarity("Dragon's Lair II: Time Warp", "Dragon's Lair") < TitleMatcher.fuzzyThreshold)
        #expect(TitleMatcher.similarity("Mad Dog McCree", "Mad Dog II: The Lost Gold") < TitleMatcher.fuzzyThreshold)
        #expect(TitleMatcher.similarity("", "") == 0)
    }

    // MARK: LaunchBox metadata

    @Test func testParseMetadataFixture() throws {
        let index = try loadFixtureIndex()
        // Games 4 (Nintendo 64, filtered out), 6 (no images, no overview) and the orphan image are dropped;
        // 7 is an Arcade game without images but with an overview, so it is kept.
        #expect(index.entries.map { $0.id } == [1, 2, 3, 5, 7])
        #expect(index.version == LaunchBoxIndex.currentVersion)
        #expect(LaunchBoxIndex.currentVersion >= 2)
        let lair = try #require(index.entries.first { $0.id == 1 })
        #expect(lair.name == "Dragon's Lair")
        #expect(lair.platform == "Arcade")
        #expect(lair.year == 1983)
        #expect(lair.alt == ["Dragons Lair Arcade"])
        // "Disc" is not a type we use.
        #expect(lair.images.map { $0.type } == [
            "Arcade - Marquee", "Arcade - Cabinet", "Advertisement Flyer - Front",
            "Advertisement Flyer - Back", "Arcade - Circuit Board", "Arcade - Controls Information"
        ])
        #expect(lair.images.first?.region == "World")
        #expect(lair.images[1].region == nil)
        let windows = try #require(index.entries.first { $0.id == 2 })
        #expect(windows.year == 2013)
        #expect(windows.images.count == 10)
    }

    @Test func testParseWithPlatformOverrideAndData() throws {
        let data = try Data(contentsOf: fixture("Metadata.xml"))
        let index = try LaunchBoxMetadataParser.parse(data: data, platforms: ["nintendo 64"])
        #expect(index.entries.map { $0.id } == [4])
    }

    @Test func testIndexCodableRoundTrip() throws {
        let index = try loadFixtureIndex()
        let data = try JSONEncoder().encode(index)
        let again = try JSONDecoder().decode(LaunchBoxIndex.self, from: data)
        #expect(again == index)
    }

    @Test func testTypeToKindMapping() {
        #expect(LaunchBoxImageTypes.types(for: .marquee) == ["Arcade - Marquee", "Banner"])
        #expect(LaunchBoxImageTypes.types(for: .boxart) == ["Advertisement Flyer - Front", "Box - Front"])
        #expect(LaunchBoxImageTypes.types(for: .snap) == ["Screenshot - Gameplay"])
        #expect(LaunchBoxImageTypes.types(for: .title) == ["Screenshot - Game Title"])
        #expect(LaunchBoxImageTypes.types(for: .logo) == ["Clear Logo"])
        #expect(LaunchBoxImageTypes.types(for: .fanart) == ["Fanart - Background", "Arcade - Cabinet"])
        #expect(LaunchBoxImageTypes.types(for: .cabinet) == ["Arcade - Cabinet"])
        #expect(Set(LaunchBoxImageTypes.kinds(forType: "Arcade - Cabinet")) == [.cabinet, .fanart])
        #expect(Set(LaunchBoxImageTypes.kinds(forType: "Banner")) == [.marquee, .banner])
        #expect(Set(LaunchBoxImageTypes.kinds(forType: "Fanart - Background")) == [.fanart, .background])
        #expect(LaunchBoxImageTypes.kinds(forType: "Disc") == [])
    }

    @Test func testMatchingAndImageSelection() throws {
        let matcher = LaunchBoxMatcher(index: try loadFixtureIndex())

        // Arcade entry sorts before Windows.
        let lair = matcher.match(title: "Dragon's Lair (1080p Framework)", year: 1983)
        #expect(lair.map { $0.id } == [1, 2])

        #expect(matcher.match(title: "Mad Dog McCree (2-player)").map { $0.id } == [5])
        #expect(matcher.match(title: "Space Ace Enhanced").map { $0.id } == [3])
        // Alternate names are indexed too.
        #expect(matcher.match(title: "Dragons Lair Arcade").first?.id == 1)
        // Fuzzy fallback.
        #expect(matcher.match(title: "Spacce Ace").map { $0.id } == [3])
        // Sequels and unknown titles do not match.
        #expect(matcher.match(title: "Dragon's Lair II: Time Warp").isEmpty)
        #expect(matcher.match(title: "Totally Unrelated Game").isEmpty)

        let picked = LaunchBoxMatcher.pickImages(from: lair)
        #expect(picked[.marquee]?.file == "aaaa-marquee.png")          // Arcade - Marquee beats Banner
        #expect(picked[.cabinet]?.file == "aaaa-cabinet.jpg")
        #expect(picked[.boxart]?.file == "aaaa-flyer.jpg")             // flyer beats Box - Front
        #expect(picked[.snap]?.file == "bbbb-snap.jpg")
        #expect(picked[.title]?.file == "bbbb-title.jpg")
        #expect(picked[.logo]?.file == "bbbb-logo.png")
        #expect(picked[.fanart]?.file == "bbbb-fanart.jpg")            // Fanart - Background beats cabinet
        #expect(picked[.preview] == nil)
        #expect(picked[.gallery] == nil)                                // gallery has its own picker
        #expect(picked[.circuit]?.file == "aaaa-circuit.png")
        #expect(picked[.controls]?.file == "aaaa-controls.png")
        #expect(picked[.flyerback]?.file == "aaaa-flyerback.jpg")
        #expect(picked[.box3d]?.file == "bbbb-box3d.png")
        #expect(picked[.banner]?.file == "bbbb-banner.png")
        #expect(picked[.background]?.file == "bbbb-fanart.jpg")

        // Region preference: World beats Europe.
        let windowsOnly = lair.filter { $0.id == 2 }
        #expect(LaunchBoxMatcher.pickImages(from: windowsOnly)[.boxart]?.file == "bbbb-box-world.png")
        #expect(LaunchBoxMatcher.pickImages(from: windowsOnly)[.marquee]?.file == "bbbb-banner.png")
    }

    @Test func testImageURLs() {
        let urls = LaunchBoxMatcher.imageURLs(file: "abc 123.png")
        #expect(urls.first?.absoluteString == "https://images.launchbox-app.com/abc%20123.png")
        #expect(urls.count == 2)
    }

    // MARK: Other providers (pure parsing)

    @Test func testArcadeDatabaseParsing() {
        let json = """
        {"release":2,"result":[{"index":1,"game_name":"dlair","title":"Dragon's Lair",
          "url_image_marquee":"http://adb.arcadeitalia.net/media/mame.current/marquees/dlair.png",
          "url_image_title":"","url_image_ingame":"http://adb.arcadeitalia.net/media/mame.current/ingames/dlair.png",
          "url_image_cabinet":"http://adb.arcadeitalia.net/media/mame.current/cabinets/dlair.png",
          "url_image_flyer":""}]}
        """
        let candidates = ArcadeDatabaseClient.candidates(fromJSON: Data(json.utf8))
        let kinds = Set(candidates.map { $0.kind })
        #expect(kinds == [.marquee, .snap, .cabinet, .fanart])
        let marquee = candidates.first { $0.kind == .marquee }
        #expect(marquee?.urls.first?.absoluteString == "https://adb.arcadeitalia.net/media/mame.current/marquees/dlair.png")
        #expect(marquee?.provider == ScrapeProvider.arcadeDatabase)
        #expect(ArcadeDatabaseClient.candidates(fromJSON: Data("{\"release\":2,\"result\":[]}".utf8)).isEmpty)
        #expect(ArcadeDatabaseClient.candidates(fromJSON: Data("nope".utf8)).isEmpty)
    }

    @Test func testScreenScraperParsingAndRedaction() throws {
        let credentials = ScreenScraperClient.Credentials(devID: "dev", devPassword: "devpw", user: "me", password: "pw")
        let jeu: [String: Any] = [
            "id": "123",
            "medias": [
                ["type": "ss", "parent": "jeu", "region": "", "url": "https://api.screenscraper.fr/api2/mediaJeu.php?devid=dev&devpassword=devpw&softname=DaphtZings&ssid=me&sspassword=pw&systemeid=49&jeuid=123&media=ss", "format": "png"],
                ["type": "box-2D", "parent": "jeu", "region": "eu", "url": "https://example.test/box-eu.png", "format": "png"],
                ["type": "box-2D", "parent": "jeu", "region": "us", "url": "https://example.test/box-us.png", "format": "png"],
                ["type": "marquee", "parent": "jeu", "region": "wor", "url": "https://example.test/marquee.png"],
                ["type": "screenmarquee", "parent": "jeu", "region": "wor", "url": "https://example.test/screenmarquee.png"],
                ["type": "wheel(us)", "url": "https://example.test/wheel.png"],
                ["type": "video-normalized", "parent": "jeu", "url": "https://example.test/video.mp4"]
            ]
        ]
        let withoutVideo = ScreenScraperClient.candidates(fromJeu: jeu, includeVideo: false, credentials: credentials)
        #expect(withoutVideo.first { $0.kind == .preview } == nil)
        let byKind = Dictionary(uniqueKeysWithValues: withoutVideo.map { ($0.kind, $0) })
        #expect(byKind[.boxart]?.sourceURL == "https://example.test/box-us.png")      // us before eu
        #expect(byKind[.marquee]?.sourceURL == "https://example.test/screenmarquee.png")
        #expect(byKind[.logo]?.sourceURL == "https://example.test/wheel.png")
        // Credentials never reach sources.json.
        let snap = try #require(byKind[.snap])
        #expect(!(snap.sourceURL.contains("devpassword")))
        #expect(!(snap.sourceURL.contains("sspassword")))
        #expect(snap.sourceURL.contains("media=ss"))
        // ...but the download URL gets them when the API omitted them.
        let box = try #require(byKind[.boxart]?.urls.first?.absoluteString)
        #expect(box.contains("devid=dev"))
        #expect(box.contains("ssid=me"))

        let withVideo = ScreenScraperClient.candidates(fromJeu: jeu, includeVideo: true, credentials: credentials)
        #expect(withVideo.first { $0.kind == .preview }?.sourceURL == "https://example.test/video.mp4")

        #expect(ScreenScraperClient.splitType("box-2D(us)").region == "us")
        #expect(ScreenScraperClient.splitType("box-2D(us)").type == "box-2D")
        #expect(ScreenScraperClient.splitType("ss").region == nil)

        let limits = ScreenScraperClient.limits(fromSSUser: ["maxthreads": "2", "maxrequestsperday": 20000, "requeststoday": "15"])
        #expect(limits == ScreenScraperLimits(maxThreads: 2, maxPerMinute: nil, maxPerDay: 20000, usedToday: 15))
    }

    @Test func testScreenScraperRomName() {
        var daphne = Game(id: "lair", title: "Dragon's Lair")
        daphne.launch = LaunchSpec(gameType: "lair", alternateTypes: [], rom: "lair.zip", vldpFolder: "lair", framefile: "lair.txt",
                                   zlua: nil, script: nil, usealt: nil, extraArgs: [])
        #expect(ScreenScraperClient.romName(for: daphne) == "lair.zip")
        var singe = Game(id: "x", title: "X")
        singe.launch = LaunchSpec(gameType: "singe", alternateTypes: [], rom: nil, vldpFolder: "x", framefile: "x.txt",
                                  zlua: nil, script: nil, usealt: nil, extraArgs: [])
        #expect(ScreenScraperClient.romName(for: singe) == nil)
    }

    // MARK: Files

    @Test func testImageSnifferAndStore() throws {
        #expect(ArtworkImageSniffer.fileExtension(for: Self.pngBytes) == "png")
        #expect(ArtworkImageSniffer.fileExtension(for: Self.jpgBytes) == "jpg")
        #expect(ArtworkImageSniffer.fileExtension(for: Data("<html>error</html>".utf8)) == nil)

        let root = try makeTempDir()
        let store = ArtworkStore(paths: LibraryPaths(root: root))
        let dir = store.directory(for: "lair")
        _ = try store.write(Self.jpgBytes, kind: .marquee, ext: "jpg", in: dir)
        #expect(store.existingFile(kind: .marquee, in: dir) != nil)
        _ = try store.write(Self.pngBytes, kind: .marquee, ext: "png", in: dir)
        #expect(!(FileManager.default.fileExists(atPath: dir.appendingPathComponent("marquee.jpg").path)))
        #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("marquee.png").path))

        try store.mergeSources(gameID: "lair", entries: [.marquee: .init(file: "marquee.png", url: "https://a", provider: "P", downloaded: "now")], in: dir)
        try store.mergeSources(gameID: "lair", entries: [.snap: .init(file: "snap.jpg", url: "https://b", provider: "Q", downloaded: "now")], in: dir)
        let sources = try #require(ArtworkSources.load(from: dir))
        #expect(Set(sources.files.keys) == ["marquee", "snap"])
        #expect(sources.files["snap"]?.provider == "Q")
    }

    // MARK: End to end (offline)

    @Test func testScrapeGameEndToEndWithStubbedNetwork() async throws {
        let root = try makeTempDir()
        let paths = LibraryPaths(root: root)

        // Pre-seed a fresh LaunchBox cache so no download/ditto is needed.
        let cacheDir = root.appendingPathComponent("cache/launchbox", isDirectory: true)
        try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        try Data("placeholder".utf8).write(to: cacheDir.appendingPathComponent("Metadata.zip"))
        try JSONEncoder().encode(try loadFixtureIndex()).write(to: cacheDir.appendingPathComponent("index.json"))

        StubURLProtocol.requestedURLs = []
        StubURLProtocol.userAgents = []
        StubURLProtocol.handler = { request in
            let url = request.url?.absoluteString ?? ""
            if url.hasSuffix("aaaa-marquee.png") { return (200, ScrapingTests.pngBytes) }
            if url.contains("bbbb-snap") || url.contains("bbbb-scores") { return (200, ScrapingTests.jpgBytes) }
            if url.contains("aaaa-circuit") { return (200, ScrapingTests.pngBytes) }
            if url.contains("bbbb-logo") { return (404, Data()) }
            if url.contains("aaaa-cabinet") || url.contains("aaaa-flyer") { return (200, Data("<html>nope</html>".utf8)) }
            if url.contains("bbbb-title") { return (200, ScrapingTests.jpgBytes) }
            if url.contains("bbbb-fanart") { return (200, ScrapingTests.jpgBytes) }
            return (404, Data())
        }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        let session = URLSession(configuration: configuration)

        var options = ArtworkScraperOptions()
        options.useArcadeDatabase = false
        let scraper = ArtworkScraper(paths: paths, options: options, session: session)

        let lair = Game(id: "lair", title: "Dragon's Lair (1080p Framework)", category: .remaster, year: 1983)
        let fanGame = Game(id: "fan", title: "Nobody Has Heard Of This", category: .fanMade)
        let missing = Game(id: "nomatch", title: "Totally Unknown Disc", category: .arcadeOriginal)

        // Existing files are kept unless overwriteExisting is set.
        let existing = paths.artwork.appendingPathComponent("lair/title.png")
        try FileManager.default.createDirectory(at: existing.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Self.pngBytes.write(to: existing)

        let box = ProgressBox()
        let report = await scraper.scrape(games: [lair, fanGame, missing]) { box.record($0) }

        #expect(Set(report.downloaded["lair"] ?? []) == ["marquee", "snap", "fanart", "background", "circuit", "gallery"])
        #expect(report.metadataWritten == ["lair"])
        #expect(report.downloaded["fan"] == nil)
        #expect(report.notFound == ["nomatch"])          // fan-made miss is silent
        #expect(box.snapshot().count == 3)
        #expect(box.snapshot().last?.completed == 3)
        #expect(box.snapshot().last?.total == 3)
        // Bad responses (HTML, 404) are reported, not thrown.
        #expect(report.errors.contains { $0.contains("cabinet") })
        #expect(report.errors.contains { $0.contains("logo") })

        let dir = paths.artwork.appendingPathComponent("lair")
        #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("marquee.png").path))
        #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("snap.jpg").path))
        #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("fanart.jpg").path))
        #expect(!(FileManager.default.fileExists(atPath: dir.appendingPathComponent("title.jpg").path)))   // existing title.png wins
        // The title screenshot is fetched once, for the gallery only (title.png already exists).
        #expect(StubURLProtocol.requestedURLs.filter { $0.contains("bbbb-title") }.count == 1)
        #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("background.jpg").path))
        #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("circuit.png").path))
        for name in ["01.jpg", "02.jpg", "03.jpg", "04.jpg"] {
            #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("gallery").appendingPathComponent(name).path))
        }
        #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("gallery/05.jpg").path))
        let metadata = try #require(MetadataStore.load(gameID: "lair", paths: paths))
        #expect(metadata.databaseID == 1)
        #expect(metadata.developer == "Advanced Microcomputer Systems")
        #expect(StubURLProtocol.userAgents.allSatisfy { $0 == "DaphtZings/0.1 (personal frontend)" })

        let sources = try #require(ArtworkSources.load(from: dir))
        #expect(sources.files["marquee"]?.provider == ScrapeProvider.launchBox)
        #expect(sources.files["marquee"]?.url == "https://images.launchbox-app.com/aaaa-marquee.png")
        #expect(sources.files["snap"]?.file == "snap.jpg")
        #expect(sources.files["gallery/01"]?.url == "https://images.launchbox-app.com/bbbb-snap.jpg")
        #expect(sources.files["gallery/01"]?.file == "gallery/01.jpg")
        #expect(sources.files["gallery/04"]?.url == "https://images.launchbox-app.com/bbbb-scores.jpg")

        // Second run only retries what is still missing.
        StubURLProtocol.requestedURLs = []
        let again = await scraper.scrape(game: lair)
        #expect(again == [])
        #expect(!(StubURLProtocol.requestedURLs.contains { $0.contains("aaaa-marquee") }))
    }

    // MARK: Metadata (7.1)

    @Test func testParsedMetaFields() throws {
        let index = try loadFixtureIndex()
        let lair = try #require(index.entries.first { $0.id == 1 }?.meta)
        #expect(lair.overview == "Cinematic laserdisc game & more. Ignored text.")
        #expect(lair.releaseDate == "1983-06-19")                      // time and zone stripped
        #expect(lair.developer == "Advanced Microcomputer Systems")
        #expect(lair.publisher == "Cinematronics")
        #expect(lair.genres == "Action; Adventure")
        #expect(lair.maxPlayers == 2)
        #expect(lair.cooperative == false)
        #expect(lair.communityRating == 4.25)
        #expect(lair.communityRatingCount == 311)
        #expect(lair.esrb == "E - Everyone")
        #expect(lair.wikipediaURL == "https://en.wikipedia.org/wiki/Dragon%27s_Lair")
        #expect(lair.videoURL == "https://www.youtube.com/watch?v=abc123")

        let windows = try #require(index.entries.first { $0.id == 2 }?.meta)
        #expect(windows.genres == nil)                                 // empty <Genres />
        #expect(windows.releaseDate == nil)                            // only ReleaseYear: the entry's year is used later
        #expect(windows.developer == "Digital Leisure")

        let ace = try #require(index.entries.first { $0.id == 3 }?.meta)
        #expect(ace.releaseDate == "1984-04-01")                       // plain date
        #expect(ace.cooperative == true)
        #expect(ace.communityRating == nil)                            // 0 means unrated
        #expect(ace.communityRatingCount == nil)

        #expect(index.entries.first { $0.id == 5 }?.meta == nil)
        let thayer = try #require(index.entries.first { $0.id == 7 })
        #expect(thayer.images.isEmpty)
        #expect(thayer.meta?.overview?.hasPrefix("Metadata-only") == true)
    }

    @Test func testReleaseDateString() {
        #expect(LaunchBoxXMLDelegate.releaseDateString("1983-06-19T00:00:00-05:00", year: nil) == "1983-06-19")
        #expect(LaunchBoxXMLDelegate.releaseDateString("1983-06-19", year: nil) == "1983-06-19")
        #expect(LaunchBoxXMLDelegate.releaseDateString("1983", year: nil) == "1983")
        #expect(LaunchBoxXMLDelegate.releaseDateString(nil, year: 1984) == "1984")
        #expect(LaunchBoxXMLDelegate.releaseDateString("", year: nil) == nil)
        #expect(LaunchBoxXMLDelegate.releaseDateString("garbage", year: nil) == nil)
    }

    @Test func testGameMetadataFromMatch() throws {
        let matcher = LaunchBoxMatcher(index: try loadFixtureIndex())
        let lair = try #require(LaunchBoxMatcher.metadata(from: matcher.match(title: "Dragon's Lair", year: 1983)))
        #expect(lair.source == "launchbox")
        #expect(lair.databaseID == 1)
        #expect(lair.name == "Dragon's Lair")
        #expect(lair.genres == ["Action", "Adventure"])
        #expect(lair.releaseDate == "1983-06-19")
        #expect(lair.releaseYear == 1983)
        #expect(lair.developer == "Advanced Microcomputer Systems")
        #expect(lair.publisher == "Cinematronics")
        #expect(lair.maxPlayers == 2)
        #expect(lair.cooperative == false)
        #expect(lair.communityRating == 4.25)
        #expect(lair.communityRatingCount == 311)
        #expect(lair.esrb == "E - Everyone")
        #expect(lair.wikipediaURL?.absoluteString == "https://en.wikipedia.org/wiki/Dragon%27s_Lair")
        #expect(lair.videoURL?.host == "www.youtube.com")
        #expect(lair.alternateNames == ["Dragons Lair Arcade"])

        // Windows entry alone: the year becomes the release date.
        let windowsOnly = matcher.match(title: "Dragon's Lair", year: 2013).filter { $0.id == 2 }
        let windows = try #require(LaunchBoxMatcher.metadata(from: windowsOnly))
        #expect(windows.releaseDate == "2013")
        #expect(windows.genres == [])
        #expect(LaunchBoxMatcher.metadata(from: []) == nil)
    }

    @Test func testIndexVersionGate() async throws {
        let dir = try makeTempDir()
        let url = dir.appendingPathComponent("index.json")
        var old = try loadFixtureIndex()
        old.version = 1
        try JSONEncoder().encode(old).write(to: url)
        #expect(await LaunchBoxMatcherCache.shared.matcher(for: url) == nil)
        #expect(await LaunchBoxMatcherCache.shared.matcher(for: url, allowOutdated: true) != nil)

        // A version 1 file without the `meta` key still decodes.
        let legacy = #"{"version":1,"built":"x","entries":[{"id":9,"name":"Old","platform":"Arcade","alt":[],"images":[]}]}"#
        let decoded = try JSONDecoder().decode(LaunchBoxIndex.self, from: Data(legacy.utf8))
        #expect(decoded.entries.first?.meta == nil)

        let current = dir.appendingPathComponent("current.json")
        try JSONEncoder().encode(try loadFixtureIndex()).write(to: current)
        #expect(await LaunchBoxMatcherCache.shared.matcher(for: current) != nil)
    }

    @Test func testMetadataStoreRoundTrip() throws {
        let paths = LibraryPaths(root: try makeTempDir())
        #expect(MetadataStore.load(gameID: "lair", paths: paths) == nil)

        var m = GameMetadata()
        #expect(m.source == "launchbox")
        m.databaseID = 33536
        m.name = "Dragon's Lair"
        m.overview = "Overview"
        m.releaseDate = "1983-06-19"
        m.developer = "Advanced Microcomputer Systems"
        m.publisher = "Cinematronics"
        m.genres = ["Action"]
        m.maxPlayers = 2
        m.cooperative = false
        m.communityRating = 4.5
        m.communityRatingCount = 100
        m.esrb = "E - Everyone"
        m.wikipediaURL = URL(string: "https://en.wikipedia.org/wiki/Dragon%27s_Lair")
        m.videoURL = URL(string: "https://example.test/v")
        m.alternateNames = ["Dragons Lair"]
        try MetadataStore.save(m, gameID: "lair", paths: paths)
        #expect(FileManager.default.fileExists(atPath: paths.artwork.appendingPathComponent("lair/metadata.json").path))
        #expect(MetadataStore.load(gameID: "lair", paths: paths) == m)

        // Missing keys fall back to defaults.
        let sparse = paths.artwork.appendingPathComponent("sparse", isDirectory: true)
        try FileManager.default.createDirectory(at: sparse, withIntermediateDirectories: true)
        try Data(#"{"name":"Sparse"}"#.utf8).write(to: sparse.appendingPathComponent("metadata.json"))
        let loaded = try #require(MetadataStore.load(gameID: "sparse", paths: paths))
        #expect(loaded.name == "Sparse")
        #expect(loaded.source == "launchbox")
        #expect(loaded.genres == [])
        #expect(loaded.alternateNames == [])

        #expect(throws: (any Error).self) { try MetadataStore.save(m, gameID: "../evil", paths: paths) }
        #expect(MetadataStore.load(gameID: "../evil", paths: paths) == nil)
    }

    // MARK: Media kinds (7.2)

    @Test func testNewMediaKindsMapping() {
        #expect(LaunchBoxImageTypes.types(for: .box3d) == ["Box - 3D"])
        #expect(LaunchBoxImageTypes.types(for: .banner) == ["Banner"])
        #expect(LaunchBoxImageTypes.types(for: .background) == ["Fanart - Background"])
        #expect(LaunchBoxImageTypes.types(for: .flyerback) == ["Advertisement Flyer - Back"])
        #expect(LaunchBoxImageTypes.types(for: .circuit) == ["Arcade - Circuit Board"])
        #expect(LaunchBoxImageTypes.types(for: .controls) == ["Arcade - Controls Information"])
        #expect(LaunchBoxImageTypes.types(for: .gallery) == ["Screenshot - Gameplay", "Screenshot - Game Title", "Screenshot - High Scores"])
        #expect(LaunchBoxImageTypes.relevantTypes.isSuperset(of: ["Box - 3D", "Screenshot - High Scores", "Arcade - Circuit Board"]))
        #expect(ArtworkKind.box3d.rawValue == "box3d")
        #expect(ArtworkKind.flyerback.rawValue == "flyerback")
        #expect(ArtworkKind.gallery.isSingleFile == false)
        #expect(ArtworkKind.marquee.isSingleFile)
    }

    @Test func testGalleryPicking() throws {
        let matcher = LaunchBoxMatcher(index: try loadFixtureIndex())
        let lair = matcher.match(title: "Dragon's Lair", year: 1983)
        let all = LaunchBoxMatcher.pickGallery(from: lair)
        #expect(all.map { $0.file } == ["bbbb-snap.jpg", "bbbb-snap2.jpg", "bbbb-title.jpg", "bbbb-scores.jpg"])
        #expect(LaunchBoxMatcher.pickGallery(from: lair, limit: 3).map { $0.file } == ["bbbb-snap.jpg", "bbbb-snap2.jpg", "bbbb-title.jpg"])
        #expect(LaunchBoxMatcher.pickGallery(from: []).isEmpty)
        #expect(LaunchBoxImageTypes.galleryLimit == 8)
    }

    @Test func testGalleryStoreNumbering() throws {
        let root = try makeTempDir()
        let store = ArtworkStore(paths: LibraryPaths(root: root))
        let dir = store.directory(for: "lair")
        #expect(store.existingFile(kind: .gallery, in: dir) == nil)
        _ = try store.writeGallery(Self.jpgBytes, number: 1, ext: "jpg", in: dir)
        _ = try store.writeGallery(Self.pngBytes, number: 2, ext: "png", in: dir)
        _ = try store.writeGallery(Self.pngBytes, number: 1, ext: "png", in: dir)   // replaces 01.jpg
        #expect(store.galleryFiles(in: dir).map { $0.lastPathComponent } == ["01.png", "02.png"])
        #expect(store.existingFile(kind: .gallery, in: dir)?.lastPathComponent == "01.png")
        store.clearGallery(in: dir)
        #expect(store.galleryFiles(in: dir).isEmpty)
    }

    @Test func testMetadataOnlyPassWhenAllImagesExist() async throws {
        let root = try makeTempDir()
        let paths = LibraryPaths(root: root)
        let cacheDir = root.appendingPathComponent("cache/launchbox", isDirectory: true)
        try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        try Data("placeholder".utf8).write(to: cacheDir.appendingPathComponent("Metadata.zip"))
        try JSONEncoder().encode(try loadFixtureIndex()).write(to: cacheDir.appendingPathComponent("index.json"))

        // Every single-file kind (except the optional preview video) plus a gallery already exist.
        let dir = paths.artwork.appendingPathComponent("lair", isDirectory: true)
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("gallery"), withIntermediateDirectories: true)
        for kind in ArtworkKind.allCases where kind.isSingleFile && kind != .preview {
            try Self.pngBytes.write(to: dir.appendingPathComponent("\(kind.rawValue).png"))
        }
        try Self.pngBytes.write(to: dir.appendingPathComponent("gallery/01.png"))

        StubURLProtocol.requestedURLs = []
        StubURLProtocol.handler = { _ in (404, Data()) }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        var options = ArtworkScraperOptions()
        options.useArcadeDatabase = false
        let scraper = ArtworkScraper(paths: paths, options: options, session: URLSession(configuration: configuration))

        let lair = Game(id: "lair", title: "Dragon's Lair", category: .arcadeOriginal, year: 1983)
        let report = await scraper.scrape(games: [lair]) { _ in }
        #expect(report.downloaded.isEmpty)
        #expect(report.metadataWritten == ["lair"])
        #expect(!StubURLProtocol.requestedURLs.contains { $0.contains("launchbox-app.com") })
        let metadata = try #require(MetadataStore.load(gameID: "lair", paths: paths))
        #expect(metadata.databaseID == 1)
        #expect(metadata.genres == ["Action", "Adventure"])

        // Unchanged metadata is not rewritten.
        let again = await scraper.scrape(games: [lair]) { _ in }
        #expect(again.metadataWritten.isEmpty)

        // Unmatched games get no metadata.json.
        let unknown = Game(id: "unknown", title: "Totally Unknown Disc")
        _ = await scraper.scrape(games: [unknown]) { _ in }
        #expect(MetadataStore.load(gameID: "unknown", paths: paths) == nil)
    }

    @Test func testBezelDownloadIsCopiedForHypseus() async throws {
        let root = try makeTempDir()
        let paths = LibraryPaths(root: root)

        // Pre-seed the cached GitHub file list so only the raw bezel file is fetched.
        let treeDir = root.appendingPathComponent("cache/bezels", isDirectory: true)
        try FileManager.default.createDirectory(at: treeDir, withIntermediateDirectories: true)
        let tree = #"{"tree":[{"path":"Daphne","type":"tree"},{"path":"Daphne/lair.png","type":"blob"},{"path":"Singe/tron.png","type":"blob"}]}"#
        try Data(tree.utf8).write(to: treeDir.appendingPathComponent("tovarichtch-tree.json"))

        StubURLProtocol.requestedURLs = []
        StubURLProtocol.handler = { request in
            let url = request.url?.absoluteString ?? ""
            if url.hasSuffix("/Daphne/lair.png") { return (200, ScrapingTests.pngBytes) }
            if url.hasSuffix("/Singe/tron.png") { return (200, ScrapingTests.jpgBytes) }   // not a PNG: rejected
            return (404, Data())
        }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        let session = URLSession(configuration: configuration)

        var options = ArtworkScraperOptions()
        options.useLaunchBox = false
        options.useArcadeDatabase = false
        let scraper = ArtworkScraper(paths: paths, options: options, session: session)

        let launch = LaunchSpec(gameType: "lair", rom: "lair.zip", vldpFolder: "lair", framefile: "lair.txt")
        let lair = Game(id: "lair", title: "Dragon's Lair", engine: .daphne, category: .arcadeOriginal, launch: launch, bezel: "lair.png")
        let kinds = await scraper.scrape(game: lair)
        #expect(kinds == ["bezel"])

        let artwork = paths.artwork.appendingPathComponent("lair/bezel.png")
        #expect(FileManager.default.fileExists(atPath: artwork.path))
        #expect(FileManager.default.fileExists(atPath: paths.bezels.appendingPathComponent("lair.png").path))
        let sources = try #require(ArtworkSources.load(from: paths.artwork.appendingPathComponent("lair")))
        #expect(sources.files["bezel"]?.provider == ScrapeProvider.tovarichtchBezels)
        #expect(sources.files["bezel"]?.url == "https://raw.githubusercontent.com/Tovarichtch/hypseus_singe_daphne_bezels/main/Daphne/lair.png")

        // A non-PNG bezel is never saved.
        let tron = Game(id: "tron", title: "Tron", engine: .singe, category: .fanMade,
                        launch: LaunchSpec(gameType: "singe", vldpFolder: "Tron", framefile: "Tron.txt"))
        let none = await scraper.scrape(game: tron)
        #expect(none == [])
        #expect(!FileManager.default.fileExists(atPath: paths.artwork.appendingPathComponent("tron/bezel.png").path))
        #expect(!FileManager.default.fileExists(atPath: paths.artwork.appendingPathComponent("tron/bezel.jpg").path))
    }
}

/// Thread-safe progress recorder for the @Sendable callback.
final class ProgressBox: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [ArtworkScrapeProgress] = []
    func record(_ value: ArtworkScrapeProgress) {
        lock.lock(); items.append(value); lock.unlock()
    }
    func snapshot() -> [ArtworkScrapeProgress] {
        lock.lock(); defer { lock.unlock() }
        return items
    }
}
