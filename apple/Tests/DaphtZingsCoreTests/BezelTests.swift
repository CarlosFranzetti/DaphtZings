import Testing
import Foundation
@testable import DaphtZingsCore

struct BezelTests {
    private static let tovarichtchPaths = [
        "Daphne/ace.png", "Daphne/lair.png", "Daphne/lair2.png", "Daphne/cobra.png", "Daphne/sae.png",
        "Singe/sae.png", "Singe/titan_ae.png", "Singe/fire-and-ice.png", "Singe/tron.png", "Kimmy/bd13.png",
        "default.png", "README.md", "Daphne/notes.txt"
    ]

    private func catalog() -> BezelCatalog { BezelCatalog(tovarichtchPaths: Self.tovarichtchPaths) }

    private func launch(_ gameType: String, vldp: String? = nil, rom: String? = nil, zlua: String? = nil) -> LaunchSpec {
        LaunchSpec(gameType: gameType, rom: rom, vldpFolder: vldp ?? gameType, framefile: (vldp ?? gameType) + ".txt", zlua: zlua)
    }

    private func makeTempDir() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("bezel-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func catalogKeepsOnlyFolderPNGs() {
        let entries = catalog().entries
        #expect(entries.count == 10)
        #expect(entries.contains(BezelCatalog.Entry(folder: "Singe", stem: "titan_ae", path: "Singe/titan_ae.png")))
        #expect(!entries.contains { $0.stem == "default" || $0.stem == "notes" })
    }

    @Test func parsesGitHubTreeJSON() {
        let json = #"{"sha":"x","tree":[{"path":"Daphne","type":"tree"},{"path":"Daphne/lair.png","type":"blob"},{"path":"default.png","type":"blob"}],"truncated":false}"#
        let paths = BezelCatalog.paths(fromTreeJSON: Data(json.utf8))
        #expect(paths == ["Daphne/lair.png", "default.png"])
        #expect(BezelCatalog.paths(fromTreeJSON: Data("nope".utf8)).isEmpty)
    }

    @Test func matchesByGameType() {
        let game = Game(id: "lair", title: "Dragon's Lair", engine: .daphne, launch: launch("lair", rom: "lair.zip"), bezel: "lair.png")
        #expect(catalog().tovarichtchEntry(for: game)?.path == "Daphne/lair.png")
        let sequel = Game(id: "lair2", title: "Dragon's Lair II: Time Warp", engine: .daphne, launch: launch("lair2"))
        #expect(catalog().tovarichtchEntry(for: sequel)?.path == "Daphne/lair2.png")
        let url = catalog().candidate(for: game)?.urls.first?.absoluteString
        #expect(url == "https://raw.githubusercontent.com/Tovarichtch/hypseus_singe_daphne_bezels/main/Daphne/lair.png")
    }

    @Test func singeGamesUseSingeFolderAndSkipGenericGameType() {
        // gameType "singe" is generic, so the vldp folder / id decide.
        let enhanced = Game(id: "sae", title: "Space Ace Enhanced", engine: .singe, launch: launch("singe", vldp: "sae"))
        #expect(catalog().tovarichtchEntry(for: enhanced)?.path == "Singe/sae.png")
        let daphne = Game(id: "sae", title: "Space Ace Enhancement", engine: .daphne, launch: launch("sae"))
        #expect(catalog().tovarichtchEntry(for: daphne)?.path == "Daphne/sae.png")
        // A Singe game must not pick a Daphne-only bezel even when the name matches.
        let singeLair = Game(id: "lair", title: "Dragon's Lair", engine: .singe, launch: launch("singe", vldp: "lair"))
        #expect(catalog().tovarichtchEntry(for: singeLair) == nil)
        #expect(catalog().bezelProjectName(for: singeLair) == nil)
        // Kimmy folder is allowed for Singe engines.
        let bd13 = Game(id: "bd13", title: "Brain Dead 13", engine: .singe, launch: launch("singe", vldp: "bd13"))
        #expect(catalog().tovarichtchEntry(for: bd13)?.path == "Kimmy/bd13.png")
    }

    @Test func fallsBackToNormalisedTitle() {
        let titan = Game(id: "titan-ae", title: "Titan A.E.", engine: .singe, launch: launch("singe", vldp: "TitanAE_folder"))
        #expect(catalog().tovarichtchEntry(for: titan)?.stem == "titan_ae")
        let fire = Game(id: "fire-and-ice", title: "Fire and Ice", engine: .singe)
        #expect(catalog().tovarichtchEntry(for: fire)?.stem == "fire-and-ice")
        let unknown = Game(id: "zzz", title: "Nothing Like It", engine: .singe, launch: launch("singe", vldp: "zzz"))
        #expect(catalog().tovarichtchEntry(for: unknown) == nil)
        #expect(catalog().candidate(for: unknown) == nil)
    }

    @Test func bezelProjectIsTheDaphneFallback() throws {
        // Not in the Tovarichtch list above, but verified in the Bezel Project repo.
        let game = Game(id: "timetraveler", title: "Time Traveler", engine: .daphne, launch: launch("timetraveler"))
        #expect(catalog().tovarichtchEntry(for: game) == nil)
        #expect(catalog().bezelProjectName(for: game) == "timetraveler")
        let candidate = try #require(catalog().candidate(for: game))
        #expect(candidate.provider == ScrapeProvider.bezelProject)
        #expect(candidate.kind == .bezel)
        #expect(candidate.urls.first?.absoluteString ==
            "https://raw.githubusercontent.com/thebezelproject/bezelprojectSA-Daphne/master/retroarch/overlay/GameBezels/Daphne/timetraveler.png")
        // Tovarichtch wins when both have it.
        let lair = Game(id: "lair", title: "Dragon's Lair", engine: .daphne, launch: launch("lair"))
        #expect(catalog().candidate(for: lair)?.provider == ScrapeProvider.tovarichtchBezels)
        // Daphne names only apply to the Daphne engine.
        let other = Game(id: "timetraveler", title: "Time Traveler", engine: .singe, launch: launch("singe", vldp: "timetraveler"))
        #expect(catalog().bezelProjectName(for: other) == nil)
        #expect(BezelCatalog.bezelProjectNames.count == 18)
    }

    @Test func nameKeysAreOrderedAndDeduplicated() {
        let game = Game(id: "x", title: "X", engine: .singe,
                        launch: launch("singe", vldp: "Folder", zlua: "Pack/Zipname.zip"), bezel: "Custom.png")
        #expect(BezelMatcher.keys(for: game) == ["custom", "zipname", "folder", "x"])
        let daphne = Game(id: "lair", title: "L", engine: .daphne, launch: launch("lair", rom: "lair.zip"))
        #expect(BezelMatcher.keys(for: daphne) == ["lair"])
    }

    @Test func hypseusNameMustBeSafe() {
        let daphne = Game(id: "lair", title: "L", launch: launch("lair"), bezel: "lair.png")
        #expect(BezelMatcher.hypseusName(for: daphne) == "lair")
        let singe = Game(id: "my game", title: "G", launch: launch("singe", vldp: "My Game", zlua: "mygame.zip"))
        #expect(BezelMatcher.hypseusName(for: singe) == "mygame")
        let unsafe = Game(id: "a b", title: "G", launch: launch("singe", vldp: "a b"))
        #expect(BezelMatcher.hypseusName(for: unsafe) == nil)
    }

    @Test func controlPanelSources() {
        #expect(LaunchBoxImageTypes.types(for: .cpanel) == ["Arcade - Control Panel"])
        #expect(LaunchBoxImageTypes.kinds(forType: "Arcade - Control Panel") == [.cpanel])
        let entry = LaunchBoxIndex.Entry(id: 1, name: "Game", platform: "Arcade",
                                         images: [.init(file: "cp.jpg", type: "Arcade - Control Panel")])
        #expect(LaunchBoxMatcher.pickImages(from: [entry])[.cpanel]?.file == "cp.jpg")

        let json = #"{"result":[{"game_name":"dlair","url_image_cpanel":"http://adb.arcadeitalia.net/media/mame/machines/dlair/cpanel","url_image_marquee":""}]}"#
        let candidates = ArcadeDatabaseClient.candidates(fromJSON: Data(json.utf8))
        #expect(candidates.map { $0.kind } == [.cpanel])
        #expect(candidates.first?.urls.first?.absoluteString == "https://adb.arcadeitalia.net/media/mame/machines/dlair/cpanel")
        #expect(ArcadeDatabaseClient.supportedKinds.contains(.cpanel))
    }

    @Test func resolverReadsControlPanelCabinetAndBezelOverride() throws {
        let root = try makeTempDir()
        let paths = LibraryPaths(root: root)
        let game = Game(id: "lair", title: "Dragon's Lair", launch: launch("lair"), bezel: "lair.png")
        let png = Data([0x89, 0x50, 0x4E, 0x47])

        // Only the shared Hypseus bezel exists: it is used as the fallback.
        try FileManager.default.createDirectory(at: paths.bezels, withIntermediateDirectories: true)
        try png.write(to: paths.bezels.appendingPathComponent("lair.png"))
        var assets = AssetResolver(paths: paths).assets(for: game)
        #expect(assets.bezel?.path == paths.bezels.appendingPathComponent("lair.png").path)
        #expect(assets.controlPanel == nil)
        #expect(assets.cabinet == nil)
        #expect(assets.isEmpty == false)

        // Per-game artwork wins over paths.bezels.
        let dir = paths.artwork.appendingPathComponent("lair", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try png.write(to: dir.appendingPathComponent("bezel.png"))
        try png.write(to: dir.appendingPathComponent("cpanel.jpg"))
        try png.write(to: dir.appendingPathComponent("cabinet.png"))
        assets = AssetResolver(paths: paths).assets(for: game)
        #expect(assets.bezel?.path == dir.appendingPathComponent("bezel.png").path)
        #expect(assets.controlPanel?.lastPathComponent == "cpanel.jpg")
        #expect(assets.cabinet?.lastPathComponent == "cabinet.png")
    }

    @Test func gameAssetsInitKeepsOldCallsWorking() {
        let url = URL(fileURLWithPath: "/tmp/x.png")
        let old = GameAssets(boxart: url, previewVideo: url)
        #expect(old.controlPanel == nil && old.cabinet == nil)
        #expect(GameAssets().isEmpty)
        #expect(GameAssets(controlPanel: url).isEmpty == false)
        #expect(GameAssets(cabinet: url).isEmpty == false)
    }
}
