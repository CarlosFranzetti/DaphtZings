import Testing
import Foundation
@testable import DaphtZingsCore

@Suite(.serialized) struct CoreTests {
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

    @Test func testCatalogDecodesRealData() throws {
        let catalog = try loadCatalog()
        #expect(catalog.schemaVersion == 1)
        #expect(catalog.games.count > 100)
        let lair = try #require(catalog.games.first { $0.id == "lair" })
        #expect(lair.workId == "dragons-lair")
        #expect(lair.engine == .daphne)
        #expect(lair.category == .arcadeOriginal)
        #expect(lair.year == 1983)
        #expect(lair.launch?.rom == "lair.zip")
        #expect(lair.launch?.zlua == nil)
        #expect(lair.status == nil)
        #expect(catalog.games.contains { $0.launch == nil })
        let ids = Set(catalog.games.map { $0.id })
        #expect(ids.count == catalog.games.count)
        // Round trip.
        let data = try JSONEncoder().encode(catalog)
        let again = try JSONDecoder().decode(Catalog.self, from: data)
        #expect(again.games == catalog.games)
    }

    @Test func testCatalogStoreMergesUserOverlay() throws {
        let dir = try makeTempDir()
        let userURL = dir.appendingPathComponent("catalog.user.json")
        try write("""
        {"schemaVersion":1,"games":[
          {"id":"lair","title":"Dragon's Lair (mine)","launch":{"extraArgs":["-noissues"]}},
          {"id":"custom","title":"Custom Disc","engine":"singe","category":"homebrew"}
        ]}
        """, to: userURL)
        let store = CatalogStore(bundledCatalogURL: fixture("catalog.json"), historyDirectoryURL: dir, userCatalogURL: userURL)
        let lair = try #require(store.game(id: "lair"))
        #expect(lair.title == "Dragon's Lair (mine)")
        #expect(lair.launch?.gameType == "lair")
        #expect(lair.launch?.extraArgs == ["-noissues"])
        #expect(store.game(id: "custom") != nil)
        #expect(!(store.versions(of: "dragons-lair").isEmpty))

        try store.addUserGame(Game(id: "another", title: "Another"))
        #expect(store.game(id: "another") != nil)
    }

    // MARK: Framefile

    @Test func testFramefileParsesRealFiles() throws {
        let tron = try FramefileParser.parse(url: fixture("Tron.txt"))
        #expect(tron.mediaDirectory == "Video/")
        #expect(tron.entries == [Framefile.Entry(frame: 0, file: "tron.m2v")])

        let cp = try FramefileParser.parse(url: fixture("crimepatrol.txt"))
        #expect(cp.mediaDirectory == "./")
        #expect(cp.entries.count > 3)
        #expect(cp.entries[0].frame == 0)
        #expect(cp.entries[0].file == "cdrom/a_cpintro.m2v")
        #expect(cp.entries[1].frame == 1235)
    }

    @Test func testFramefileLeadingZerosAndNoDirectoryLine() {
        let ff = FramefileParser.parse("Video\n\n0 a.m2v\n08300  b c.m2v\n")
        #expect(ff.mediaDirectory == "Video")
        #expect(ff.entries.last == Framefile.Entry(frame: 8300, file: "b c.m2v"))
    }

    // MARK: History

    @Test func testHistoryParser() throws {
        let text = try String(contentsOf: fixture("history-sample.md"), encoding: .utf8)
        let doc = HistoryParser.parse(text)
        #expect(doc.frontMatter["workId"] == "dragons-lair")
        #expect(doc.frontMatter["year"] == "1983")
        #expect(doc.confidence == "high")
        #expect(doc.sources.count == 2)
        #expect(doc.sources[0].label == "Dragon's Lair Project – Dragon's Lair")
        #expect(doc.sources[1].url == "https://example.com/a?b=c")
        #expect(doc.markdown.hasPrefix("## Overview"))
        #expect(doc.markdown.contains("Body text."))
    }

    @Test func testHistoryParserWithoutFrontMatter() {
        let doc = HistoryParser.parse("# Just markdown\n")
        #expect(doc.frontMatter.isEmpty)
        #expect(doc.markdown == "# Just markdown")
    }

    // MARK: gamelist + thumbnails

    @Test func testGamelistParser() throws {
        let entries = try GamelistParser.parse(url: fixture("gamelist.xml"))
        #expect(entries.count == 2)
        #expect(entries[0].path == "./lair.daphne")
        #expect(entries[0].name == "Dragon's Lair")
        #expect(entries[0].desc == "A cartoon & more")
        #expect(entries[0].thumbnail == "./media/box/lair.png")
        #expect(entries[0].video == "./media/videos/lair.mp4")
        #expect(entries[0].players == "1")
        #expect(entries[1].name == "Space Ace")
        #expect(entries[1].image == nil)
    }

    @Test func testThumbnailSanitize() {
        #expect(LibretroThumbnails.sanitize("Dragon's Lair II: Time Warp") == "Dragon's Lair II_ Time Warp")
        #expect(LibretroThumbnails.sanitize("A&B*C/D:E`F<G>H?I\\J|K") == "A_B_C_D_E_F_G_H_I_J_K")
    }

    @Test func testAssetResolverUsesOverridesAndGamelist() throws {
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

        let lair = try #require(loadCatalog().games.first { $0.id == "lair" })
        let assets = AssetResolver(paths: paths).assets(for: lair)
        #expect(assets.boxart?.lastPathComponent == "boxart.png")
        #expect(assets.previewVideo?.lastPathComponent == "preview.mp4")
        #expect(assets.marquee?.lastPathComponent == "lair.png")
        #expect(assets.bezel?.lastPathComponent == "lair.png")
        #expect(assets.snap == nil)  // listed in gamelist but file doesn't exist
    }

    // MARK: Scanner + launch

    private func makeHome(_ paths: LibraryPaths) throws {
        try paths.createDirectories()
    }

    @Test func testScannerHypseusHomeAndEmuELEC() throws {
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

        let lair = try #require(installs["lair"])
        #expect(lair.availability == .playable)
        #expect(lair.source == .hypseusHome)
        #expect(lair.homeDir?.path == paths.hypseusHome.path)
        #expect(!(lair.warnings.isEmpty))  // no .ogg

        let tron = try #require(installs["tron"])
        #expect(tron.availability == .missingMedia(["tron.m2v"]))
        #expect(tron.zluaURL != nil)

        let ace = try #require(installs["ace"])
        #expect(ace.availability == .playable)
        #expect(ace.source == .emulationStation(root: ext))
        #expect(ace.homeDir?.lastPathComponent == "daphne")
        #expect(ace.romURL != nil)

        #expect(installs["lair2"]?.availability == .notInstalled)
        let historyOnly = try #require(games.first { $0.engine == .none })
        #expect(installs[historyOnly.id]?.availability == .historyOnly)
    }

    @Test func testLaunchArgumentsDaphne() throws {
        let root = try makeTempDir()
        let paths = LibraryPaths(root: root)
        try makeHome(paths)
        let games = try loadCatalog().games
        try write("x", to: paths.roms.appendingPathComponent("lair.zip"))
        try write("Video/\n\n0 lair.m2v\n", to: paths.vldp.appendingPathComponent("lair/lair.txt"))
        try write("x", to: paths.vldp.appendingPathComponent("lair/Video/lair.m2v"))
        try write("x", to: paths.bezels.appendingPathComponent("lair.png"))
        let lair = try #require(games.first { $0.id == "lair" })
        let install = try #require(LibraryScanner(paths: paths).scan(games: [lair])["lair"])

        var settings = HypseusSettings()
        settings.scanlines = true
        settings.scaleFactor = 80
        settings.aspect = .force43
        settings.vsync = false
        settings.volumeVLDP = 32
        settings.extraArguments = ["-noissues"]
        let args = try LaunchCommandBuilder(paths: paths).arguments(for: lair, install: install, settings: settings)

        #expect(Array(args.prefix(6)) == ["lair", "vldp", "-framefile", install.framefileURL!.path, "-homedir", paths.hypseusHome.path])
        #expect(args.contains("-fullscreen"))
        #expect(args.contains("-linear_scale"))
        #expect(args.contains("-scanlines"))
        #expect(args.contains("-force_aspect_ratio"))
        #expect(args.contains("-novsync"))
        #expect(args.contains("-gamepad"))
        #expect(!(args.contains("-romdir")))
        #expect(args[args.firstIndex(of: "-scalefactor")! + 1] == "80")
        #expect(args[args.firstIndex(of: "-volume_vldp")! + 1] == "32")
        #expect(args[args.firstIndex(of: "-bezel")! + 1] == "lair.png")
        #expect(args[args.firstIndex(of: "-bezeldir")! + 1] == paths.bezels.standardizedFileURL.path)
        #expect(args.last == "-noissues")
    }

    @Test func testLaunchArgumentsSingeZip() throws {
        let root = try makeTempDir()
        let paths = LibraryPaths(root: root)
        try makeHome(paths)
        let games = try loadCatalog().games
        try write("x", to: paths.roms.appendingPathComponent("Tron.zip"))
        try write("Video/\n\n0 tron.m2v\n", to: paths.vldp.appendingPathComponent("Tron/Tron.txt"))
        try write("x", to: paths.vldp.appendingPathComponent("Tron/Video/tron.m2v"))
        let tron = try #require(games.first { $0.id == "tron" })
        let install = try #require(LibraryScanner(paths: paths).scan(games: [tron])["tron"])
        #expect(install.availability == .playable)

        var settings = HypseusSettings()
        settings.fullscreen = false
        settings.windowWidth = 1280
        settings.windowHeight = 720
        settings.manyMouse = true
        settings.sindenBorder = 4
        let args = try LaunchCommandBuilder(paths: paths).arguments(for: tron, install: install, settings: settings)

        #expect(Array(args.prefix(4)) == ["singe", "vldp", "-zlua", install.zluaURL!.path])
        #expect(args[4] == "-framefile")
        #expect(!(args.contains("-fullscreen")))
        #expect(args[args.firstIndex(of: "-x")! + 1] == "1280")
        #expect(args[args.firstIndex(of: "-y")! + 1] == "720")
        #expect(args.contains("-manymouse"))
        let border = args.firstIndex(of: "-border")!
        #expect(Array(args[border...(border + 2)]) == ["-border", "4", "w"])
    }

    @Test func testLaunchRefusesUnplayable() throws {
        let paths = LibraryPaths(root: try makeTempDir())
        let games = try loadCatalog().games
        let lair = try #require(games.first { $0.id == "lair" })
        let install = GameInstall(gameID: "lair", availability: .missingRom("lair.zip"))
        let builder = LaunchCommandBuilder(paths: paths)
        #expect {
            try builder.arguments(for: lair, install: install, settings: HypseusSettings())
        } throws: { error in
            if case LaunchError.notPlayable = error { return true }
            return false
        }
    }

    // MARK: Settings

    @Test func testSettingsStore() throws {
        let dir = try makeTempDir()
        let store = SettingsStore(directory: dir)
        #expect(store.global().fullscreen)
        var s = HypseusSettings()
        s.fullscreen = false
        s.luma = 4
        try store.setGlobal(s)
        var o = HypseusSettings()
        o.scanlines = true
        try store.setOverride(o, for: "lair")
        #expect(!(store.global().fullscreen))
        #expect(store.global().luma == 4)
        #expect(store.effective(for: "lair").scanlines)
        #expect(!(store.effective(for: "ace").fullscreen))
        try store.setOverride(nil, for: "lair")
        #expect(store.override(for: "lair") == nil)
    }

    // MARK: Import

    @Test func testImportService() throws {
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
        #expect(FileManager.default.fileExists(atPath: paths.roms.appendingPathComponent("lair.zip").path))
        #expect(FileManager.default.fileExists(atPath: paths.vldp.appendingPathComponent("Tron/Tron.txt").path))
        #expect(FileManager.default.fileExists(atPath: paths.vldp.appendingPathComponent("Tron/Video/tron.m2v").path))
        #expect(report.unmatched == ["notes.xyz"])
        #expect(report.imported.contains { $0.gameID == "lair" })

        // Second import never overwrites.
        let again = try service.importItems([src.appendingPathComponent("lair.zip")], mode: .copy)
        #expect(again.imported.isEmpty)
        #expect(!(again.messages.isEmpty))
    }

    @Test func testImportDaphneFolder() throws {
        let root = try makeTempDir()
        let src = try makeTempDir("src")
        let paths = LibraryPaths(root: root)
        let folder = src.appendingPathComponent("lair.daphne")
        try write("Video/\n\n0 lair.m2v\n", to: folder.appendingPathComponent("lair.txt"))
        try write("v", to: folder.appendingPathComponent("Video/lair.m2v"))
        try write("zip", to: folder.appendingPathComponent("roms/lair.zip"))
        let report = try ImportService(paths: paths, games: try loadCatalog().games).importItems([folder], mode: .copy)
        #expect(FileManager.default.fileExists(atPath: paths.vldp.appendingPathComponent("lair/lair.txt").path))
        #expect(FileManager.default.fileExists(atPath: paths.vldp.appendingPathComponent("lair/Video/lair.m2v").path))
        #expect(FileManager.default.fileExists(atPath: paths.roms.appendingPathComponent("lair.zip").path))
        #expect(report.imported.count >= 3)
    }

    // MARK: Runner

    @Test func testLocateExecutable() throws {
        let root = try makeTempDir()
        let paths = LibraryPaths(root: root)
        try paths.createDirectories()
        #expect(HypseusRunner.locateExecutable(paths: paths, bundleResources: nil)
            .flatMap { $0.path.hasPrefix(root.path) ? $0 : nil } == nil)
        let bin = paths.bin.appendingPathComponent("hypseus")
        try write("#!/bin/sh\necho hi\n", to: bin)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin.path)
        #expect(HypseusRunner.locateExecutable(paths: paths, bundleResources: nil)?.path == bin.path)
    }
}
