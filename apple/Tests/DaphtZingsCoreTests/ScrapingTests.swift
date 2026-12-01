import XCTest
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

final class ScrapingTests: XCTestCase {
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

    func testNormalize() {
        XCTAssertEqual(TitleMatcher.normalize("Dragon's Lair (1080p Framework)"), "dragons lair")
        XCTAssertEqual(TitleMatcher.normalize("Dragon’s Lair"), "dragons lair")
        XCTAssertEqual(TitleMatcher.normalize("Mad Dog McCree (2-player)"), "mad dog mccree")
        XCTAssertEqual(TitleMatcher.normalize("Space Ace Enhanced"), "space ace")
        XCTAssertEqual(TitleMatcher.normalize("Cliff Hanger HD"), "cliff hanger")
        XCTAssertEqual(TitleMatcher.normalize("The Last Bounty Hunter (legacy)"), "last bounty hunter")
        XCTAssertEqual(TitleMatcher.normalize("Dragon's Lair 1080p"), "dragons lair")
        XCTAssertEqual(TitleMatcher.normalize("Mad Dog McCree 2 players"), "mad dog mccree")
        XCTAssertEqual(TitleMatcher.normalize("Us vs. Them"), "us vs them")
        XCTAssertEqual(TitleMatcher.normalize("Fire & Ice"), "fire and ice")
        // Roman and arabic numerals compare equal but are not dropped.
        XCTAssertEqual(TitleMatcher.normalize("Dragon's Lair II: Time Warp"), "dragons lair 2 time warp")
        XCTAssertEqual(TitleMatcher.normalize("Dragon's Lair 2: Time Warp"), "dragons lair 2 time warp")
        XCTAssertEqual(TitleMatcher.normalize("Mad Dog II: The Lost Gold (2-player)"), "mad dog 2 lost gold")
        XCTAssertEqual(TitleMatcher.normalize("Café"), "cafe")
    }

    func testSimilarity() {
        XCTAssertEqual(TitleMatcher.similarity("Dragon's Lair (1080p Framework)", "Dragon's Lair"), 1.0)
        XCTAssertEqual(TitleMatcher.similarity("Mad Dog McCree (2-player)", "Mad Dog McCree"), 1.0)
        XCTAssertEqual(TitleMatcher.similarity("Space Ace Enhanced", "Space Ace"), 1.0)
        XCTAssertGreaterThanOrEqual(TitleMatcher.similarity("Spacce Ace", "Space Ace"), TitleMatcher.fuzzyThreshold)
        // A sequel is a different game.
        XCTAssertLessThan(TitleMatcher.similarity("Dragon's Lair II: Time Warp", "Dragon's Lair"), TitleMatcher.fuzzyThreshold)
        XCTAssertLessThan(TitleMatcher.similarity("Mad Dog McCree", "Mad Dog II: The Lost Gold"), TitleMatcher.fuzzyThreshold)
        XCTAssertEqual(TitleMatcher.similarity("", ""), 0)
    }

    // MARK: LaunchBox metadata

    func testParseMetadataFixture() throws {
        let index = try loadFixtureIndex()
        // Games 4 (Nintendo 64, filtered out), 6 (no images) and the orphan image are dropped.
        XCTAssertEqual(index.entries.map { $0.id }, [1, 2, 3, 5])
        let lair = try XCTUnwrap(index.entries.first { $0.id == 1 })
        XCTAssertEqual(lair.name, "Dragon's Lair")
        XCTAssertEqual(lair.platform, "Arcade")
        XCTAssertEqual(lair.year, 1983)
        XCTAssertEqual(lair.alt, ["Dragons Lair Arcade"])
        // "Disc" is not a type we use.
        XCTAssertEqual(lair.images.map { $0.type }, ["Arcade - Marquee", "Arcade - Cabinet", "Advertisement Flyer - Front"])
        XCTAssertEqual(lair.images.first?.region, "World")
        XCTAssertNil(lair.images[1].region)
        let windows = try XCTUnwrap(index.entries.first { $0.id == 2 })
        XCTAssertEqual(windows.year, 2013)
        XCTAssertEqual(windows.images.count, 7)
    }

    func testParseWithPlatformOverrideAndData() throws {
        let data = try Data(contentsOf: fixture("Metadata.xml"))
        let index = try LaunchBoxMetadataParser.parse(data: data, platforms: ["nintendo 64"])
        XCTAssertEqual(index.entries.map { $0.id }, [4])
    }

    func testIndexCodableRoundTrip() throws {
        let index = try loadFixtureIndex()
        let data = try JSONEncoder().encode(index)
        let again = try JSONDecoder().decode(LaunchBoxIndex.self, from: data)
        XCTAssertEqual(again, index)
    }

    func testTypeToKindMapping() {
        XCTAssertEqual(LaunchBoxImageTypes.types(for: .marquee), ["Arcade - Marquee", "Banner"])
        XCTAssertEqual(LaunchBoxImageTypes.types(for: .boxart), ["Advertisement Flyer - Front", "Box - Front"])
        XCTAssertEqual(LaunchBoxImageTypes.types(for: .snap), ["Screenshot - Gameplay"])
        XCTAssertEqual(LaunchBoxImageTypes.types(for: .title), ["Screenshot - Game Title"])
        XCTAssertEqual(LaunchBoxImageTypes.types(for: .logo), ["Clear Logo"])
        XCTAssertEqual(LaunchBoxImageTypes.types(for: .fanart), ["Fanart - Background", "Arcade - Cabinet"])
        XCTAssertEqual(LaunchBoxImageTypes.types(for: .cabinet), ["Arcade - Cabinet"])
        XCTAssertEqual(Set(LaunchBoxImageTypes.kinds(forType: "Arcade - Cabinet")), [.cabinet, .fanart])
        XCTAssertEqual(LaunchBoxImageTypes.kinds(forType: "Banner"), [.marquee])
        XCTAssertEqual(LaunchBoxImageTypes.kinds(forType: "Disc"), [])
    }

    func testMatchingAndImageSelection() throws {
        let matcher = LaunchBoxMatcher(index: try loadFixtureIndex())

        // Arcade entry sorts before Windows.
        let lair = matcher.match(title: "Dragon's Lair (1080p Framework)", year: 1983)
        XCTAssertEqual(lair.map { $0.id }, [1, 2])

        XCTAssertEqual(matcher.match(title: "Mad Dog McCree (2-player)").map { $0.id }, [5])
        XCTAssertEqual(matcher.match(title: "Space Ace Enhanced").map { $0.id }, [3])
        // Alternate names are indexed too.
        XCTAssertEqual(matcher.match(title: "Dragons Lair Arcade").first?.id, 1)
        // Fuzzy fallback.
        XCTAssertEqual(matcher.match(title: "Spacce Ace").map { $0.id }, [3])
        // Sequels and unknown titles do not match.
        XCTAssertTrue(matcher.match(title: "Dragon's Lair II: Time Warp").isEmpty)
        XCTAssertTrue(matcher.match(title: "Totally Unrelated Game").isEmpty)

        let picked = LaunchBoxMatcher.pickImages(from: lair)
        XCTAssertEqual(picked[.marquee]?.file, "aaaa-marquee.png")          // Arcade - Marquee beats Banner
        XCTAssertEqual(picked[.cabinet]?.file, "aaaa-cabinet.jpg")
        XCTAssertEqual(picked[.boxart]?.file, "aaaa-flyer.jpg")             // flyer beats Box - Front
        XCTAssertEqual(picked[.snap]?.file, "bbbb-snap.jpg")
        XCTAssertEqual(picked[.title]?.file, "bbbb-title.jpg")
        XCTAssertEqual(picked[.logo]?.file, "bbbb-logo.png")
        XCTAssertEqual(picked[.fanart]?.file, "bbbb-fanart.jpg")            // Fanart - Background beats cabinet
        XCTAssertNil(picked[.preview])

        // Region preference: World beats Europe.
        let windowsOnly = lair.filter { $0.id == 2 }
        XCTAssertEqual(LaunchBoxMatcher.pickImages(from: windowsOnly)[.boxart]?.file, "bbbb-box-world.png")
        XCTAssertEqual(LaunchBoxMatcher.pickImages(from: windowsOnly)[.marquee]?.file, "bbbb-banner.png")
    }

    func testImageURLs() {
        let urls = LaunchBoxMatcher.imageURLs(file: "abc 123.png")
        XCTAssertEqual(urls.first?.absoluteString, "https://images.launchbox-app.com/abc%20123.png")
        XCTAssertEqual(urls.count, 2)
    }

    // MARK: Other providers (pure parsing)

    func testArcadeDatabaseParsing() {
        let json = """
        {"release":2,"result":[{"index":1,"game_name":"dlair","title":"Dragon's Lair",
          "url_image_marquee":"http://adb.arcadeitalia.net/media/mame.current/marquees/dlair.png",
          "url_image_title":"","url_image_ingame":"http://adb.arcadeitalia.net/media/mame.current/ingames/dlair.png",
          "url_image_cabinet":"http://adb.arcadeitalia.net/media/mame.current/cabinets/dlair.png",
          "url_image_flyer":""}]}
        """
        let candidates = ArcadeDatabaseClient.candidates(fromJSON: Data(json.utf8))
        let kinds = Set(candidates.map { $0.kind })
        XCTAssertEqual(kinds, [.marquee, .snap, .cabinet, .fanart])
        let marquee = candidates.first { $0.kind == .marquee }
        XCTAssertEqual(marquee?.urls.first?.absoluteString, "https://adb.arcadeitalia.net/media/mame.current/marquees/dlair.png")
        XCTAssertEqual(marquee?.provider, ScrapeProvider.arcadeDatabase)
        XCTAssertTrue(ArcadeDatabaseClient.candidates(fromJSON: Data("{\"release\":2,\"result\":[]}".utf8)).isEmpty)
        XCTAssertTrue(ArcadeDatabaseClient.candidates(fromJSON: Data("nope".utf8)).isEmpty)
    }

    func testScreenScraperParsingAndRedaction() throws {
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
        XCTAssertNil(withoutVideo.first { $0.kind == .preview })
        let byKind = Dictionary(uniqueKeysWithValues: withoutVideo.map { ($0.kind, $0) })
        XCTAssertEqual(byKind[.boxart]?.sourceURL, "https://example.test/box-us.png")      // us before eu
        XCTAssertEqual(byKind[.marquee]?.sourceURL, "https://example.test/screenmarquee.png")
        XCTAssertEqual(byKind[.logo]?.sourceURL, "https://example.test/wheel.png")
        // Credentials never reach sources.json.
        let snap = try XCTUnwrap(byKind[.snap])
        XCTAssertFalse(snap.sourceURL.contains("devpassword"))
        XCTAssertFalse(snap.sourceURL.contains("sspassword"))
        XCTAssertTrue(snap.sourceURL.contains("media=ss"))
        // ...but the download URL gets them when the API omitted them.
        let box = try XCTUnwrap(byKind[.boxart]?.urls.first?.absoluteString)
        XCTAssertTrue(box.contains("devid=dev"))
        XCTAssertTrue(box.contains("ssid=me"))

        let withVideo = ScreenScraperClient.candidates(fromJeu: jeu, includeVideo: true, credentials: credentials)
        XCTAssertEqual(withVideo.first { $0.kind == .preview }?.sourceURL, "https://example.test/video.mp4")

        XCTAssertEqual(ScreenScraperClient.splitType("box-2D(us)").region, "us")
        XCTAssertEqual(ScreenScraperClient.splitType("box-2D(us)").type, "box-2D")
        XCTAssertNil(ScreenScraperClient.splitType("ss").region)

        let limits = ScreenScraperClient.limits(fromSSUser: ["maxthreads": "2", "maxrequestsperday": 20000, "requeststoday": "15"])
        XCTAssertEqual(limits, ScreenScraperLimits(maxThreads: 2, maxPerMinute: nil, maxPerDay: 20000, usedToday: 15))
    }

    func testScreenScraperRomName() {
        var daphne = Game(id: "lair", title: "Dragon's Lair")
        daphne.launch = LaunchSpec(gameType: "lair", alternateTypes: [], rom: "lair.zip", vldpFolder: "lair", framefile: "lair.txt",
                                   zlua: nil, script: nil, usealt: nil, extraArgs: [])
        XCTAssertEqual(ScreenScraperClient.romName(for: daphne), "lair.zip")
        var singe = Game(id: "x", title: "X")
        singe.launch = LaunchSpec(gameType: "singe", alternateTypes: [], rom: nil, vldpFolder: "x", framefile: "x.txt",
                                  zlua: nil, script: nil, usealt: nil, extraArgs: [])
        XCTAssertNil(ScreenScraperClient.romName(for: singe))
    }

    // MARK: Files

    func testImageSnifferAndStore() throws {
        XCTAssertEqual(ArtworkImageSniffer.fileExtension(for: Self.pngBytes), "png")
        XCTAssertEqual(ArtworkImageSniffer.fileExtension(for: Self.jpgBytes), "jpg")
        XCTAssertNil(ArtworkImageSniffer.fileExtension(for: Data("<html>error</html>".utf8)))

        let root = try makeTempDir()
        let store = ArtworkStore(paths: LibraryPaths(root: root))
        let dir = store.directory(for: "lair")
        _ = try store.write(Self.jpgBytes, kind: .marquee, ext: "jpg", in: dir)
        XCTAssertNotNil(store.existingFile(kind: .marquee, in: dir))
        _ = try store.write(Self.pngBytes, kind: .marquee, ext: "png", in: dir)
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("marquee.jpg").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("marquee.png").path))

        try store.mergeSources(gameID: "lair", entries: [.marquee: .init(file: "marquee.png", url: "https://a", provider: "P", downloaded: "now")], in: dir)
        try store.mergeSources(gameID: "lair", entries: [.snap: .init(file: "snap.jpg", url: "https://b", provider: "Q", downloaded: "now")], in: dir)
        let sources = try XCTUnwrap(ArtworkSources.load(from: dir))
        XCTAssertEqual(Set(sources.files.keys), ["marquee", "snap"])
        XCTAssertEqual(sources.files["snap"]?.provider, "Q")
    }

    // MARK: End to end (offline)

    func testScrapeGameEndToEndWithStubbedNetwork() async throws {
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
            if url.contains("bbbb-snap.jpg") { return (200, ScrapingTests.jpgBytes) }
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

        XCTAssertEqual(Set(report.downloaded["lair"] ?? []), ["marquee", "snap", "fanart"])
        XCTAssertNil(report.downloaded["fan"])
        XCTAssertEqual(report.notFound, ["nomatch"])          // fan-made miss is silent
        XCTAssertEqual(box.snapshot().count, 3)
        XCTAssertEqual(box.snapshot().last?.completed, 3)
        XCTAssertEqual(box.snapshot().last?.total, 3)
        // Bad responses (HTML, 404) are reported, not thrown.
        XCTAssertTrue(report.errors.contains { $0.contains("cabinet") })
        XCTAssertTrue(report.errors.contains { $0.contains("logo") })

        let dir = paths.artwork.appendingPathComponent("lair")
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("marquee.png").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("snap.jpg").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("fanart.jpg").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("title.jpg").path))   // existing title.png wins
        XCTAssertFalse(StubURLProtocol.requestedURLs.contains { $0.contains("bbbb-title") })
        XCTAssertTrue(StubURLProtocol.userAgents.allSatisfy { $0 == "DaphtZings/0.1 (personal frontend)" })

        let sources = try XCTUnwrap(ArtworkSources.load(from: dir))
        XCTAssertEqual(sources.files["marquee"]?.provider, ScrapeProvider.launchBox)
        XCTAssertEqual(sources.files["marquee"]?.url, "https://images.launchbox-app.com/aaaa-marquee.png")
        XCTAssertEqual(sources.files["snap"]?.file, "snap.jpg")

        // Second run only retries what is still missing.
        StubURLProtocol.requestedURLs = []
        let again = await scraper.scrape(game: lair)
        XCTAssertEqual(again, [])
        XCTAssertFalse(StubURLProtocol.requestedURLs.contains { $0.contains("aaaa-marquee") })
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
