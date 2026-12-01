import XCTest
@testable import DaphtZingsCore

final class DaphtZingsCoreTests: XCTestCase {
    // MARK: Helpers

    private func fixture(_ name: String) -> URL {
        return Bundle.module.resourceURL!.appendingPathComponent("Fixtures").appendingPathComponent(name)
    }

    private func makeTempDir(_ label: String = "dz") throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(label)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    private func loadCatalog() throws -> Catalog {
        let data = try Data(contentsOf: fixture("catalog.json"))
        return try JSONDecoder().decode(Catalog.self, from: data)
    }

    // MARK: Catalog

    func testCatalogDecodesRealData() throws {
        let catalog = try loadCatalog()
        XCTAssertEqual(catalog.schemaVersion, 1)
        XCTAssertGreaterThan(catalog.games.count, 100)
        let lair = try XCTUnwrap(catalog.games.first { $0.id == "lair" })
        XCTAssertEqual(lair.workId, "dragons-lair")
        XCTAssertEqual(lair.engine, .daphne)
        XCTAssertEqual(lair.category, .arcadeOriginal)
        XCTAssertEqual(lair.year, 1983)
        XCTAssertEqual(lair.launch?.rom, "lair.zip")
        XCTAssertNil(lair.launch?.zlua)
        XCTAssertNil(lair.status)
        XCTAssertTrue(catalog.games.contains { $0.launch == nil })
        let ids = Set(catalog.games.map { $0.id })
        XCTAssertEqual(ids.count, catalog.games.count)
        // Round trip.
        let data = try JSONEncoder().encode(catalog)
        let again = try JSONDecoder().decode(Catalog.self, from: data)
        XCTAssertEqual(again.games, catalog.games)
    }

    func testCatalogStoreMergesUserOverlay() throws {
        let dir = try makeTempDir()
        let userURL = dir.appendingPathComponent("catalog.user.json")
        try write("""
        {"schemaVersion":1,"games":[
          {"id":"lair","title":"Dragon's Lair (mine)","launch":{"extraArgs":["-noissues"]}},
          {"id":"custom","title":"Custom Disc","engine":"singe","category":"homebrew"}
        ]}
        """, to: userURL)
        let store = CatalogStore(bundledCatalogURL: fixture("catalog.json"), historyDirectoryURL: dir, userCatalogURL: userURL)
        let lair = try XCTUnwrap(store.game(id: "lair"))
        XCTAssertEqual(lair.title, "Dragon's Lair (mine)")
        XCTAssertEqual(lair.launch?.gameType, "lair")
        XCTAssertEqual(lair.launch?.extraArgs, ["-noissues"])
        XCTAssertNotNil(store.game(id: "custom"))
        XCTAssertFalse(store.versions(of: "dragons-lair").isEmpty)

        try store.addUserGame(Game(id: "another", title: "Another"))
        XCTAssertNotNil(store.game(id: "another"))
    }

    // MARK: Framefile

    func testFramefileParsesRealFiles() throws {
        let tron = try FramefileParser.parse(url: fixture("Tron.txt"))
        XCTAssertEqual(tron.mediaDirectory, "Video/")
        XCTAssertEqual(tron.entries, [Framefile.Entry(frame: 0, file: "tron.m2v")])

        let cp = try FramefileParser.parse(url: fixture("crimepatrol.txt"))
        XCTAssertEqual(cp.mediaDirectory, "./")
        XCTAssertGreaterThan(cp.entries.count, 3)
        XCTAssertEqual(cp.entries[0].frame, 0)
        XCTAssertEqual(cp.entries[0].file, "cdrom/a_cpintro.m2v")
        XCTAssertEqual(cp.entries[1].frame, 1235)
    }

    func testFramefileLeadingZerosAndNoDirectoryLine() {
        let ff = FramefileParser.parse("Video\n\n0 a.m2v\n08300  b c.m2v\n")
        XCTAssertEqual(ff.mediaDirectory, "Video")
        XCTAssertEqual(ff.entries.last, Framefile.Entry(frame: 8300, file: "b c.m2v"))
    }

    // MARK: History

    func testHistoryParser() throws {
        let text = try String(contentsOf: fixture("history-sample.md"), encoding: .utf8)
        let doc = HistoryParser.parse(text)
        XCTAssertEqual(doc.frontMatter["workId"], "dragons-lair")
        XCTAssertEqual(doc.frontMatter["year"], "1983")
        XCTAssertEqual(doc.confidence, "high")
        XCTAssertEqual(doc.sources.count, 2)
        XCTAssertEqual(doc.sources[0].label, "Dragon's Lair Project – Dragon's Lair")
        XCTAssertEqual(doc.sources[1].url, "https://example.com/a?b=c")
        XCTAssertTrue(doc.markdown.hasPrefix("## Overview"))
        XCTAssertTrue(doc.markdown.contains("Body text."))
    }

    func testHistoryParserWithoutFrontMatter() {
        let doc = HistoryParser.parse("# Just markdown\n")
        XCTAssertTrue(doc.frontMatter.isEmpty)
        XCTAssertEqual(doc.markdown, "# Just markdown")
    }

    // MARK: gamelist + thumbnails

    func testGamelistParser() throws {
        let entries = try GamelistParser.parse(url: fixture("gamelist.xml"))
        XCTAssertEqual(entries.count, 2)
        XCTAssertEqual(entries[0].path, "./lair.daphne")
        XCTAssertEqual(entries[0].name, "Dragon's Lair")
        XCTAssertEqual(entries[0].desc, "A cartoon & more")
        XCTAssertEqual(entries[0].thumbnail, "./media/box/lair.png")
        XCTAssertEqual(entries[0].video, "./media/videos/lair.mp4")
        XCTAssertEqual(entries[0].players, "1")
        XCTAssertEqual(entries[1].name, "Space Ace")
        XCTAssertNil(entries[1].image)
    }

    func testThumbnailSanitize() {
        XCTAssertEqual(LibretroThumbnails.sanitize("Dragon's Lair II: Time Warp"), "Dragon's Lair II_ Time Warp")
        XCTAssertEqual(LibretroThumbnails.sanitize("A&B*C/D:E`F<G>H?I\\J|K"), "A_B_C_D_E_F_G_H_I_J_K")
    }

    func testAssetResolverUsesOverridesAndGamelist() throws {
        let root = try makeTempDir()
        let ext = try makeTempDir()
        var paths = LibraryPaths(root: root, externalRoots: [ext])
        paths.externalRoots = [ext]
        try write("x", to: paths.artwork.appendingPathComponent("lair/boxart.png"))
        try write("x", to: paths.artwork.appendingPathComponent("lair/preview.mp4"))
        try write("x", to: paths.bezels.appendingPathComponent("lair.png"))
        try FileManager.default.createDirectory(at: ext.appendingPathComponent("daphne"), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: fixture("gamelist.xml"), to: ext.appendingPathComponent("daphne/gamelist.xml"))
        try write("x", to: ext.appendingPathComponent("daphne/media/marquees/lair.png"))

        let lair = try XCTUnwrap(loadCatalog().games.first { $0.id == "lair" })
        let assets = AssetResolver(paths: paths).assets(for: lair)
        XCTAssertEqual(assets.boxart?.lastPathComponent, "boxart.png")
        XCTAssertEqual(assets.previewVideo?.lastPathComponent, "preview.mp4")
        XCTAssertEqual(assets.marquee?.lastPathComponent, "lair.png")
        XCTAssertEqual(assets.bezel?.lastPathComponent, "lair.png")
        XCTAssertNil(assets.snap)  // listed in gamelist but file doesn't exist
    }

    // MARK: Scanner + launch

    private func makeHome(_ paths: LibraryPaths) throws {
        try paths.createDirectories()
    }

    func testScannerHypseusHomeAndEmuELEC() throws {
        let root = try makeTempDir()
        let ext = try makeTempDir()
        let paths = LibraryPaths(root: root, externalRoots: [ext])
        try makeHome(paths)
        let games = try loadCatalog().games

        // Daphne game in Hypseus home: lair.
        try write("x", to: paths.roms.appendingPathComponent("lair.zip"))
        try write("Video/\n\n0 lair.m2v\n", to: paths.vldp.appendingPathComponent("lair/lair.txt"))
        try write("x", to: paths.vldp.appendingPathComponent("lair/Video/lair.m2v"))

        // Singe zip game with missing media: tron.
        try write("x", to: paths.roms.appendingPathComponent("Tron.zip"))
        try write("Video/\n\n0 tron.m2v\n", to: paths.vldp.appendingPathComponent("Tron/Tron.txt"))

        // Space Ace via EmuELEC root.
        try write("x", to: ext.appendingPathComponent("daphne/roms/ace.zip"))
        try write("Video/\n\n0 ace.m2v\n", to: ext.appendingPathComponent("daphne/ace.daphne/ace.txt"))
        try write("x", to: ext.appendingPathComponent("daphne/ace.daphne/Video/ace.m2v"))
        try write("x", to: ext.appendingPathComponent("daphne/ace.daphne/Video/ace.ogg"))

        let installs = LibraryScanner(paths: paths).scan(games: games)

        let lair = try XCTUnwrap(installs["lair"])
        XCTAssertEqual(lair.availability, .playable)
        XCTAssertEqual(lair.source, .hypseusHome)
        XCTAssertEqual(lair.homeDir?.path, paths.hypseusHome.path)
        XCTAssertFalse(lair.warnings.isEmpty)  // no .ogg

        let tron = try XCTUnwrap(installs["tron"])
        XCTAssertEqual(tron.availability, .missingMedia(["tron.m2v"]))
        XCTAssertNotNil(tron.zluaURL)

        let ace = try XCTUnwrap(installs["ace"])
        XCTAssertEqual(ace.availability, .playable)
        XCTAssertEqual(ace.source, .emulationStation(root: ext))
        XCTAssertEqual(ace.homeDir?.lastPathComponent, "daphne")
        XCTAssertNotNil(ace.romURL)

        XCTAssertEqual(installs["lair2"]?.availability, .notInstalled)
        let historyOnly = try XCTUnwrap(games.first { $0.engine == .none })
        XCTAssertEqual(installs[historyOnly.id]?.availability, .historyOnly)
    }

    func testLaunchArgumentsDaphne() throws {
        let root = try makeTempDir()
        let paths = LibraryPaths(root: root)
        try makeHome(paths)
        let games = try loadCatalog().games
        try write("x", to: paths.roms.appendingPathComponent("lair.zip"))
        try write("Video/\n\n0 lair.m2v\n", to: paths.vldp.appendingPathComponent("lair/lair.txt"))
        try write("x", to: paths.vldp.appendingPathComponent("lair/Video/lair.m2v"))
        try write("x", to: paths.bezels.appendingPathComponent("lair.png"))
        let lair = try XCTUnwrap(games.first { $0.id == "lair" })
        let install = try XCTUnwrap(LibraryScanner(paths: paths).scan(games: [lair])["lair"])

        var settings = HypseusSettings()
        settings.scanlines = true
        settings.scaleFactor = 80
        settings.aspect = .force43
        settings.vsync = false
        settings.volumeVLDP = 32
        settings.extraArguments = ["-noissues"]
        let args = try LaunchCommandBuilder(paths: paths).arguments(for: lair, install: install, settings: settings)

        XCTAssertEqual(Array(args.prefix(6)), ["lair", "vldp", "-framefile", install.framefileURL!.path, "-homedir", paths.hypseusHome.path])
        XCTAssertTrue(args.contains("-fullscreen"))
        XCTAssertTrue(args.contains("-linear_scale"))
        XCTAssertTrue(args.contains("-scanlines"))
        XCTAssertTrue(args.contains("-force_aspect_ratio"))
        XCTAssertTrue(args.contains("-novsync"))
        XCTAssertTrue(args.contains("-gamepad"))
        XCTAssertFalse(args.contains("-romdir"))
        XCTAssertEqual(args[args.firstIndex(of: "-scalefactor")! + 1], "80")
        XCTAssertEqual(args[args.firstIndex(of: "-volume_vldp")! + 1], "32")
        XCTAssertEqual(args[args.firstIndex(of: "-bezel")! + 1], "lair.png")
        XCTAssertEqual(args[args.firstIndex(of: "-bezeldir")! + 1], paths.bezels.standardizedFileURL.path)
        XCTAssertEqual(args.last, "-noissues")
    }

    func testLaunchArgumentsSingeZip() throws {
        let root = try makeTempDir()
        let paths = LibraryPaths(root: root)
        try makeHome(paths)
        let games = try loadCatalog().games
        try write("x", to: paths.roms.appendingPathComponent("Tron.zip"))
        try write("Video/\n\n0 tron.m2v\n", to: paths.vldp.appendingPathComponent("Tron/Tron.txt"))
        try write("x", to: paths.vldp.appendingPathComponent("Tron/Video/tron.m2v"))
        let tron = try XCTUnwrap(games.first { $0.id == "tron" })
        let install = try XCTUnwrap(LibraryScanner(paths: paths).scan(games: [tron])["tron"])
        XCTAssertEqual(install.availability, .playable)

        var settings = HypseusSettings()
        settings.fullscreen = false
        settings.windowWidth = 1280
        settings.windowHeight = 720
        settings.manyMouse = true
        settings.sindenBorder = 4
        let args = try LaunchCommandBuilder(paths: paths).arguments(for: tron, install: install, settings: settings)

        XCTAssertEqual(Array(args.prefix(4)), ["singe", "vldp", "-zlua", install.zluaURL!.path])
        XCTAssertEqual(args[4], "-framefile")
        XCTAssertFalse(args.contains("-fullscreen"))
        XCTAssertEqual(args[args.firstIndex(of: "-x")! + 1], "1280")
        XCTAssertEqual(args[args.firstIndex(of: "-y")! + 1], "720")
        XCTAssertTrue(args.contains("-manymouse"))
        let border = args.firstIndex(of: "-border")!
        XCTAssertEqual(Array(args[border...(border + 2)]), ["-border", "4", "w"])
    }

    func testLaunchRefusesUnplayable() throws {
        let paths = LibraryPaths(root: try makeTempDir())
        let games = try loadCatalog().games
        let lair = try XCTUnwrap(games.first { $0.id == "lair" })
        let install = GameInstall(gameID: "lair", availability: .missingRom("lair.zip"))
        XCTAssertThrowsError(try LaunchCommandBuilder(paths: paths).arguments(for: lair, install: install, settings: HypseusSettings())) { error in
            guard case LaunchError.notPlayable = error else { return XCTFail("wrong error \(error)") }
        }
    }

    // MARK: Settings

    func testSettingsStore() throws {
        let dir = try makeTempDir()
        let store = SettingsStore(directory: dir)
        XCTAssertTrue(store.global().fullscreen)
        var s = HypseusSettings()
        s.fullscreen = false
        s.luma = 4
        try store.setGlobal(s)
        var o = HypseusSettings()
        o.scanlines = true
        try store.setOverride(o, for: "lair")
        XCTAssertFalse(store.global().fullscreen)
        XCTAssertEqual(store.global().luma, 4)
        XCTAssertTrue(store.effective(for: "lair").scanlines)
        XCTAssertFalse(store.effective(for: "ace").fullscreen)
        try store.setOverride(nil, for: "lair")
        XCTAssertNil(store.override(for: "lair"))
    }

    // MARK: Import

    func testImportService() throws {
        let root = try makeTempDir()
        let src = try makeTempDir("src")
        let paths = LibraryPaths(root: root)
        let games = try loadCatalog().games
        try write("zip", to: src.appendingPathComponent("lair.zip"))
        try write("Video/\n\n0 tron.m2v\n", to: src.appendingPathComponent("Tron.txt"))
        try write("v", to: src.appendingPathComponent("tron.m2v"))
        try write("hello", to: src.appendingPathComponent("notes.xyz"))

        let service = ImportService(paths: paths, games: games)
        let report = try service.importItems([src], mode: .copy)
        XCTAssertTrue(FileManager.default.fileExists(atPath: paths.roms.appendingPathComponent("lair.zip").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: paths.vldp.appendingPathComponent("Tron/Tron.txt").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: paths.vldp.appendingPathComponent("Tron/Video/tron.m2v").path))
        XCTAssertEqual(report.unmatched, ["notes.xyz"])
        XCTAssertTrue(report.imported.contains { $0.gameID == "lair" })

        // Second import never overwrites.
        let again = try service.importItems([src.appendingPathComponent("lair.zip")], mode: .copy)
        XCTAssertTrue(again.imported.isEmpty)
        XCTAssertFalse(again.messages.isEmpty)
    }

    func testImportDaphneFolder() throws {
        let root = try makeTempDir()
        let src = try makeTempDir("src")
        let paths = LibraryPaths(root: root)
        let folder = src.appendingPathComponent("lair.daphne")
        try write("Video/\n\n0 lair.m2v\n", to: folder.appendingPathComponent("lair.txt"))
        try write("v", to: folder.appendingPathComponent("Video/lair.m2v"))
        try write("zip", to: folder.appendingPathComponent("roms/lair.zip"))
        let report = try ImportService(paths: paths, games: try loadCatalog().games).importItems([folder], mode: .copy)
        XCTAssertTrue(FileManager.default.fileExists(atPath: paths.vldp.appendingPathComponent("lair/lair.txt").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: paths.vldp.appendingPathComponent("lair/Video/lair.m2v").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: paths.roms.appendingPathComponent("lair.zip").path))
        XCTAssertGreaterThanOrEqual(report.imported.count, 3)
    }

    // MARK: Runner

    func testLocateExecutable() throws {
        let root = try makeTempDir()
        let paths = LibraryPaths(root: root)
        try paths.createDirectories()
        XCTAssertNil(HypseusRunner.locateExecutable(paths: paths, bundleResources: nil)
            .flatMap { $0.path.hasPrefix(root.path) ? $0 : nil })
        let bin = paths.bin.appendingPathComponent("hypseus")
        try write("#!/bin/sh\necho hi\n", to: bin)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin.path)
        XCTAssertEqual(HypseusRunner.locateExecutable(paths: paths, bundleResources: nil)?.path, bin.path)
    }
}
