import Testing
import Foundation
@testable import DaphtZingsCore

// MARK: - Helpers

private enum Disk {
    static func tempDir(_ label: String = "wizard") throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(label)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    static func writeBytes(_ bytes: [UInt8], to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(bytes).write(to: url)
    }

    static func exists(_ url: URL) -> Bool {
        return FileManager.default.fileExists(atPath: url.path)
    }

    static func isLink(_ url: URL) -> Bool {
        return (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil
    }

    // A tiny stored (uncompressed) zip so the scanner and ZipDirectory see a real archive.
    static func zip(_ entries: [(name: String, content: String)], to url: URL) throws {
        var out: [UInt8] = []
        var central: [UInt8] = []
        for entry in entries {
            let name = Array(entry.name.utf8)
            let data = Array(entry.content.utf8)
            let offset = UInt32(out.count)
            let crc = crc32(data)
            out.append(contentsOf: le32(0x0403_4B50))
            out.append(contentsOf: le16(20))
            out.append(contentsOf: le16(0))
            out.append(contentsOf: le16(0))
            out.append(contentsOf: le16(0))
            out.append(contentsOf: le16(0x21))
            out.append(contentsOf: le32(crc))
            out.append(contentsOf: le32(UInt32(data.count)))
            out.append(contentsOf: le32(UInt32(data.count)))
            out.append(contentsOf: le16(name.count))
            out.append(contentsOf: le16(0))
            out.append(contentsOf: name)
            out.append(contentsOf: data)

            central.append(contentsOf: le32(0x0201_4B50))
            central.append(contentsOf: le16(20))
            central.append(contentsOf: le16(20))
            central.append(contentsOf: le16(0))
            central.append(contentsOf: le16(0))
            central.append(contentsOf: le16(0))
            central.append(contentsOf: le16(0x21))
            central.append(contentsOf: le32(crc))
            central.append(contentsOf: le32(UInt32(data.count)))
            central.append(contentsOf: le32(UInt32(data.count)))
            central.append(contentsOf: le16(name.count))
            central.append(contentsOf: le16(0))
            central.append(contentsOf: le16(0))
            central.append(contentsOf: le16(0))
            central.append(contentsOf: le16(0))
            central.append(contentsOf: le32(0))
            central.append(contentsOf: le32(offset))
            central.append(contentsOf: name)
        }
        let centralOffset = UInt32(out.count)
        out.append(contentsOf: central)
        out.append(contentsOf: le32(0x0605_4B50))
        out.append(contentsOf: le16(0))
        out.append(contentsOf: le16(0))
        out.append(contentsOf: le16(entries.count))
        out.append(contentsOf: le16(entries.count))
        out.append(contentsOf: le32(UInt32(central.count)))
        out.append(contentsOf: le32(centralOffset))
        out.append(contentsOf: le16(0))
        try writeBytes(out, to: url)
    }

    private static func crc32(_ data: [UInt8]) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                crc = (crc & 1) != 0 ? (crc >> 1) ^ 0xEDB8_8320 : crc >> 1
            }
        }
        return ~crc
    }

    private static func le16(_ v: Int) -> [UInt8] {
        return [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF)]
    }

    private static func le32(_ v: UInt32) -> [UInt8] {
        return [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8((v >> 24) & 0xFF)]
    }
}

private struct Lab {
    let root: URL
    let paths: LibraryPaths

    init() throws {
        let base = try Disk.tempDir()
        let library = LibraryPaths(root: base.appendingPathComponent("lib", isDirectory: true))
        try library.createDirectories()
        root = base
        paths = library
    }

    var scratch: URL { root.appendingPathComponent("scratch", isDirectory: true) }

    func checker(target: PlacementTarget = .library, sources: [URL] = [], assigned: [AssignedFile] = []) -> ReadinessChecker {
        return ReadinessChecker(paths: paths, target: target, sourceRoots: sources, assigned: assigned)
    }

    func isPlayable(_ game: Game) -> Bool {
        return LibraryScanner(paths: paths).scan(games: [game])[game.id]?.availability.isPlayable == true
    }
}

private let lair = Game(
    id: "lair", title: "Dragon's Lair", engine: .daphne, category: .arcadeOriginal,
    launch: LaunchSpec(gameType: "lair", rom: "lair.zip", vldpFolder: "lair", framefile: "lair.txt"))

private let timegal = Game(
    id: "timegal", title: "Time Gal", engine: .singe, category: .singePort,
    launch: LaunchSpec(gameType: "singe", vldpFolder: "timegal", framefile: "timegal.txt", zlua: "timegal.zip"),
    media: MediaSpec(dir: ".", files: ["timegal.m2v"]))

private let tron = Game(
    id: "tron", title: "Tron", engine: .singe2, category: .fanMade,
    launch: LaunchSpec(gameType: "singe", vldpFolder: "Tron", framefile: "vldp/Tron/Tron.txt", zlua: "Tron.zip"),
    media: MediaSpec(dir: "Video/", files: ["tron.m2v"]))

private func installLair(_ lab: Lab, rom: Bool = true, ogg: Bool = true, line: String = ".") throws {
    if rom { try Disk.zip([(name: "lair.rom", content: "rom")], to: lab.paths.roms.appendingPathComponent("lair.zip")) }
    let dir = lab.paths.vldp.appendingPathComponent("lair", isDirectory: true)
    try Disk.write("\(line)\n0 lair.m2v\n", to: dir.appendingPathComponent("lair.txt"))
    try Disk.write("video", to: dir.appendingPathComponent("lair.m2v"))
    if ogg { try Disk.write("audio", to: dir.appendingPathComponent("lair.ogg")) }
}

private func installTimeGal(_ lab: Lab, startup: String = "timegal.singe", framefile: Bool = true) throws {
    try Disk.zip([(name: "singe/timegal/\(startup)", content: "-- script")], to: lab.paths.roms.appendingPathComponent("timegal.zip"))
    let dir = lab.paths.vldp.appendingPathComponent("timegal", isDirectory: true)
    if framefile { try Disk.write(".\n0 timegal.m2v\n", to: dir.appendingPathComponent("timegal.txt")) }
    try Disk.write("video", to: dir.appendingPathComponent("timegal.m2v"))
    try Disk.write("audio", to: dir.appendingPathComponent("timegal.ogg"))
}

private func providedName(_ fix: FixAction?) -> String? {
    if case .provideFile(let name, _)? = fix { return name }
    return nil
}

/// Files the user already has, in a folder outside the library.
private func makeLairSources(_ lab: Lab, frameLine: String = ".") throws -> URL {
    let src = lab.scratch.appendingPathComponent("My Dragon's Lair", isDirectory: true)
    try Disk.zip([(name: "lair.rom", content: "rom")], to: src.appendingPathComponent("lair.zip"))
    try Disk.write("\(frameLine)\n0 lair.m2v\n", to: src.appendingPathComponent("lair.txt"))
    try Disk.write("video", to: src.appendingPathComponent("lair.m2v"))
    try Disk.write("audio", to: src.appendingPathComponent("lair.ogg"))
    return src
}

// MARK: - Readiness: Daphne

@Suite struct GameReadinessDaphneTests {
    @Test func daphneAllPresentIsReadyAndMatchesScanner() throws {
        let lab = try Lab()
        try installLair(lab)
        let readiness = lab.checker().check(lair)
        #expect(readiness.isReady)
        #expect(readiness.level == .green)
        #expect(readiness.problems.isEmpty)
        #expect(readiness.checks(of: .boardROM).count == 1)
        #expect(readiness.checks(of: .framefile).first?.status == .ok)
        #expect(readiness.checks(of: .mediaDirectory).first?.status == .ok)
        #expect(readiness.checks(of: .video).first?.status == .ok)
        #expect(readiness.checks(of: .audio).first?.status == .ok)
        #expect(lab.isPlayable(lair))
    }

    @Test func daphneMissingOggIsNonBlocking() throws {
        let lab = try Lab()
        try installLair(lab, ogg: false)
        let readiness = lab.checker().check(lair)
        #expect(readiness.isReady)
        #expect(readiness.level == .yellow)
        let audio = try #require(readiness.checks(of: .audio).first)
        #expect(audio.status == .missing)
        #expect(audio.blocking == false)
        #expect(providedName(audio.fix) == "lair.ogg")
        #expect(readiness.summary.contains("tidy"))
    }

    @Test func daphneFramefileWithWrongMediaDirectoryIsRepaired() throws {
        let lab = try Lab()
        try installLair(lab, line: "Video/")
        let readiness = lab.checker().check(lair)
        #expect(!readiness.isReady)

        let mediaDir = try #require(readiness.checks(of: .mediaDirectory).first)
        #expect(mediaDir.status == .mismatch)
        guard case .writeFramefile(let at, let line, let entries)? = mediaDir.fix else {
            Issue.record("expected a writeFramefile fix")
            return
        }
        let vldpFolder = lab.paths.vldp.appendingPathComponent("lair", isDirectory: true)
        let expectedLine = vldpFolder.standardizedFileURL.path + "/"
        #expect(line == expectedLine)
        #expect(at.lastPathComponent == "lair.txt")
        #expect(entries.map { $0.file } == ["lair.m2v"])
        // The video and audio rows are judged against the folder the fix points at.
        #expect(readiness.checks(of: .video).allSatisfy { $0.status == .ok })

        let plan = ImportPlanner(paths: lab.paths).repairPlan(for: readiness)
        #expect(plan.activeSteps.count == 1)
        let report = ImportExecutor(paths: lab.paths).execute(plan)
        #expect(report.failed.isEmpty)

        let after = lab.checker().check(lair)
        #expect(after.isReady)
        #expect(lab.isPlayable(lair))
        let text = try String(contentsOf: vldpFolder.appendingPathComponent("lair.txt"), encoding: .utf8)
        #expect(text.hasPrefix(expectedLine + "\n"))
        #expect(text.contains("0 lair.m2v"))
    }

    @Test func romInTheWrongFolderCanBeMovedIntoPlace() throws {
        let lab = try Lab()
        try installLair(lab, rom: false)
        let stray = lab.paths.vldp.appendingPathComponent("lair/lair.zip")
        try Disk.zip([(name: "lair.rom", content: "rom")], to: stray)

        let readiness = lab.checker().check(lair)
        let rom = try #require(readiness.checks(of: .boardROM).first)
        #expect(rom.status == .wrongPlace)
        #expect(!readiness.isReady)
        guard case .moveFile(let from, let to)? = rom.fix else {
            Issue.record("expected a moveFile fix")
            return
        }
        #expect(from.lastPathComponent == "lair.zip")
        #expect(to.deletingLastPathComponent().standardizedFileURL.path == lab.paths.roms.standardizedFileURL.path)

        let plan = ImportPlanner(paths: lab.paths).repairPlan(for: readiness)
        let report = ImportExecutor(paths: lab.paths).execute(plan)
        #expect(report.failed.isEmpty)
        #expect(!Disk.exists(stray))
        #expect(lab.checker().check(lair).isReady)
    }

    @Test func unzippedRomFolderIsWrongFormat() throws {
        let lab = try Lab()
        try installLair(lab, rom: false)
        try Disk.write("rom", to: lab.paths.roms.appendingPathComponent("lair.zip/lair.rom"))
        let readiness = lab.checker().check(lair)
        let rom = try #require(readiness.checks(of: .boardROM).first)
        #expect(rom.status == .wrongFormat)
        #expect(rom.message.contains("folder"))
        #expect(!readiness.isReady)
    }

    @Test func fakeZipIsWrongFormat() throws {
        let lab = try Lab()
        try installLair(lab, rom: false)
        try Disk.write("not a zip at all", to: lab.paths.roms.appendingPathComponent("lair.zip"))
        let rom = try #require(lab.checker().check(lair).checks(of: .boardROM).first)
        #expect(rom.status == .wrongFormat)
    }

    @Test func foreignVideoSuggestsFFmpegConversion() throws {
        let lab = try Lab()
        try installLair(lab, ogg: false)
        let dir = lab.paths.vldp.appendingPathComponent("lair", isDirectory: true)
        try FileManager.default.removeItem(at: dir.appendingPathComponent("lair.m2v"))
        try Disk.write("mkv", to: dir.appendingPathComponent("lair.mkv"))

        let readiness = lab.checker().check(lair)
        let video = try #require(readiness.checks(of: .video).first)
        #expect(video.status == .wrongFormat)
        #expect(video.blocking)
        let example = try #require(video.ffmpegExample)
        #expect(example.contains("ffmpeg"))
        #expect(example.contains("mpeg2video"))
        #expect(example.contains("lair.mkv"))
        #expect(video.message.contains("ffmpeg"))

        let audio = try #require(readiness.checks(of: .audio).first)
        #expect(audio.status == .wrongFormat)
        #expect(audio.blocking == false)

        // One ffmpeg step handles the video and the audio from the same source.
        let plan = ImportPlanner(paths: lab.paths).plan(for: readiness)
        let conversions = plan.steps.filter { $0.needsFFmpeg }
        #expect(conversions.count == 1)
        #expect(plan.needsFFmpeg)
        if case .convert(let job) = conversions[0].operation {
            #expect(job.videoOutput?.lastPathComponent == "lair.m2v")
            #expect(job.audioOutput?.lastPathComponent == "lair.ogg")
        } else {
            Issue.record("expected a convert step")
        }

        // Without an ffmpeg binary nothing is run; the Terminal command is offered instead.
        let report = ImportExecutor(paths: lab.paths, ffmpeg: nil).execute(plan)
        #expect(report.skippedForFFmpeg.count == 1)
        #expect(!Disk.exists(dir.appendingPathComponent("lair.m2v")))
    }

    @Test func caseMismatchIsAWarningAndRenamesCleanly() throws {
        let lab = try Lab()
        try installLair(lab, rom: false)
        try Disk.zip([(name: "lair.rom", content: "rom")], to: lab.paths.roms.appendingPathComponent("Lair.zip"))

        let readiness = lab.checker().check(lair)
        let rom = try #require(readiness.checks(of: .boardROM).first)
        #expect(rom.status == .mismatch)
        #expect(rom.blocking == false)
        #expect(readiness.isReady)

        let plan = ImportPlanner(paths: lab.paths).repairPlan(for: readiness)
        #expect(plan.activeSteps.count == 1)
        let report = ImportExecutor(paths: lab.paths).execute(plan)
        #expect(report.failed.isEmpty)
        let names = try FileManager.default.contentsOfDirectory(atPath: lab.paths.roms.path)
        #expect(names.contains("lair.zip"))
        #expect(!names.contains("Lair.zip"))
        #expect(lab.checker().check(lair).level == .green)
    }

    @Test func swappedVideoNameIsDetectedAsMixedUp() throws {
        let lab = try Lab()
        try installLair(lab)
        let dir = lab.paths.vldp.appendingPathComponent("lair", isDirectory: true)
        try FileManager.default.moveItem(at: dir.appendingPathComponent("lair.m2v"), to: dir.appendingPathComponent("movie.m2v"))

        let readiness = lab.checker().check(lair)
        let video = try #require(readiness.checks(of: .video).first)
        #expect(video.status == .mismatch)
        guard case .renameFile(let from, let to)? = video.fix else {
            Issue.record("expected a rename fix")
            return
        }
        #expect(from.lastPathComponent == "movie.m2v")
        #expect(to.lastPathComponent == "lair.m2v")

        let plan = ImportPlanner(paths: lab.paths).repairPlan(for: readiness)
        _ = ImportExecutor(paths: lab.paths).execute(plan)
        #expect(lab.checker().check(lair).isReady)
    }

    @Test func oggFileNamedAsVideoIsFlagged() throws {
        let lab = try Lab()
        try installLair(lab)
        let dir = lab.paths.vldp.appendingPathComponent("lair", isDirectory: true)
        try Disk.writeBytes([0x4F, 0x67, 0x67, 0x53, 0, 0, 0, 0], to: dir.appendingPathComponent("lair.m2v"))
        let video = try #require(lab.checker().check(lair).checks(of: .video).first)
        #expect(video.status == .mismatch)
        #expect(video.blocking)
    }

    @Test func historyOnlyGameHasNothingToCheck() {
        let game = Game(id: "x", title: "X", engine: .none, category: .historyOnly)
        let readiness = ReadinessChecker(paths: LibraryPaths(root: FileManager.default.temporaryDirectory)).check(game)
        #expect(!readiness.isApplicable)
        #expect(!readiness.isReady)
        #expect(readiness.level == .unknown)
    }

    @Test func checkingManyGamesReturnsOneReportEach() throws {
        let lab = try Lab()
        try installLair(lab)
        let reports = lab.checker().check([lair, timegal])
        #expect(reports.map { $0.gameID } == ["lair", "timegal"])
        #expect(reports[0].isReady)
        #expect(!reports[1].isReady)
    }
}

// MARK: - Readiness: Singe

@Suite struct GameReadinessSingeTests {
    @Test func singeZipGameAllPresent() throws {
        let lab = try Lab()
        try installTimeGal(lab)
        let readiness = lab.checker().check(timegal)
        #expect(readiness.isReady)
        #expect(readiness.level == .green)
        #expect(readiness.checks(of: .scriptZip).first?.status == .ok)
        #expect(readiness.checks(of: .framework).isEmpty)
        #expect(lab.isPlayable(timegal))
    }

    @Test func singeZipWithoutItsStartupScriptDoesNotMatch() throws {
        let lab = try Lab()
        try installTimeGal(lab, startup: "othergame.singe")
        let readiness = lab.checker().check(timegal)
        let zip = try #require(readiness.checks(of: .scriptZip).first)
        #expect(zip.status == .mismatch)
        #expect(zip.message.contains("timegal.singe"))
        #expect(!readiness.isReady)
    }

    @Test func missingSingeFramefileIsWrittenForOneVideoDiscs() throws {
        let lab = try Lab()
        try installTimeGal(lab, framefile: false)
        let readiness = lab.checker().check(timegal)
        let frame = try #require(readiness.checks(of: .framefile).first)
        #expect(frame.status == .missing)
        guard case .writeFramefile(_, let line, let entries)? = frame.fix else {
            Issue.record("expected a writeFramefile fix")
            return
        }
        #expect(line == ".")
        #expect(entries == [Framefile.Entry(frame: 0, file: "timegal.m2v")])

        let plan = ImportPlanner(paths: lab.paths).repairPlan(for: readiness)
        let report = ImportExecutor(paths: lab.paths).execute(plan)
        #expect(report.failed.isEmpty)
        #expect(lab.checker().check(timegal).isReady)
        #expect(lab.isPlayable(timegal))
    }

    @Test func singe2NeedsTheFrameworkUnlessTheZipBundlesIt() throws {
        let lab = try Lab()
        let zipURL = lab.paths.roms.appendingPathComponent("Tron.zip")
        let dir = lab.paths.vldp.appendingPathComponent("Tron", isDirectory: true)
        try Disk.write("Video/\n0 tron.m2v\n", to: dir.appendingPathComponent("Tron.txt"))
        try Disk.write("video", to: dir.appendingPathComponent("Video/tron.m2v"))
        try Disk.write("audio", to: dir.appendingPathComponent("Video/tron.ogg"))

        try Disk.zip([(name: "singe/Tron/Tron.singe", content: "-- script")], to: zipURL)
        let without = lab.checker().check(tron)
        let framework = try #require(without.checks(of: .framework).first)
        #expect(framework.status == .missing)
        #expect(framework.blocking)
        #expect(!without.isReady)
        #expect(without.checks(of: .framefile).first?.status == .ok)

        try FileManager.default.removeItem(at: zipURL)
        try Disk.zip([(name: "singe/Tron/Tron.singe", content: "-- script"),
                      (name: "singe/Framework/globals.singe", content: "-- framework")], to: zipURL)
        let with = lab.checker().check(tron)
        #expect(with.checks(of: .framework).first?.status == .ok)
        #expect(with.isReady)
        #expect(lab.isPlayable(tron))
    }

    @Test func singe2AcceptsASharedFrameworkFolder() throws {
        let lab = try Lab()
        try Disk.zip([(name: "singe/Tron/Tron.singe", content: "-- script")], to: lab.paths.roms.appendingPathComponent("Tron.zip"))
        let dir = lab.paths.vldp.appendingPathComponent("Tron", isDirectory: true)
        try Disk.write("Video/\n0 tron.m2v\n", to: dir.appendingPathComponent("Tron.txt"))
        try Disk.write("video", to: dir.appendingPathComponent("Video/tron.m2v"))
        try Disk.write("audio", to: dir.appendingPathComponent("Video/tron.ogg"))
        try Disk.write("-- framework", to: lab.paths.singe.appendingPathComponent("Framework/globals.singe"))
        #expect(lab.checker().check(tron).isReady)
    }
}

// MARK: - Identification

@Suite struct ImportIdentifierTests {
    @Test func identifiesLooseFilesByTheirNames() throws {
        let lab = try Lab()
        let src = lab.scratch.appendingPathComponent("grab-bag", isDirectory: true)
        try Disk.zip([(name: "lair.rom", content: "rom")], to: src.appendingPathComponent("lair.zip"))
        try Disk.write(".\n0 lair.m2v\n", to: src.appendingPathComponent("lair.txt"))
        try Disk.write("video", to: src.appendingPathComponent("lair.m2v"))
        try Disk.write("pdf", to: src.appendingPathComponent("notes.pdf"))
        try Disk.zip([(name: "readme.txt", content: "hi")], to: src.appendingPathComponent("random.zip"))
        let tronFolder = src.appendingPathComponent("Tron.daphne", isDirectory: true)
        try Disk.write("Video/\n0 tron.m2v\n", to: tronFolder.appendingPathComponent("Tron.txt"))
        try Disk.write("video", to: tronFolder.appendingPathComponent("Video/tron.m2v"))
        try Disk.write("video", to: tronFolder.appendingPathComponent("Video/tron.ogg"))

        let result = ImportIdentifier(games: [lair, timegal, tron]).identify([src])

        let lairGroup = try #require(result.groups.first { $0.gameID == "lair" })
        #expect(lairGroup.items.count == 3)
        let tronGroup = try #require(result.groups.first { $0.gameID == "tron" })
        #expect(tronGroup.items.count == 3)
        #expect(result.groups.first { $0.gameID == "timegal" } == nil)

        let rom = try #require(result.items.first { $0.url.lastPathComponent == "lair.zip" })
        #expect(rom.kind == .boardROMZip)
        #expect(rom.assignedGameID == "lair")
        let frame = try #require(result.items.first { $0.url.lastPathComponent == "Tron.txt" })
        #expect(frame.kind == .framefile)
        #expect(frame.assignedGameID == "tron")
        #expect(frame.containerName == "Tron")

        let unidentified = Set(result.unidentified.map { $0.url.lastPathComponent })
        #expect(unidentified.contains("notes.pdf"))
        #expect(unidentified.contains("random.zip"))
    }

    @Test func fuzzyTitleMatchesAnOddlyNamedZip() throws {
        let lab = try Lab()
        let url = lab.scratch.appendingPathComponent("Dragons Lair.zip")
        try Disk.zip([(name: "whatever.bin", content: "x")], to: url)
        let result = ImportIdentifier(games: [lair, timegal, tron]).identify([url])
        let item = try #require(result.items.first)
        #expect(item.assignedGameID == "lair")
        #expect(item.kind == .archive)
    }

    @Test func singeZipIsRecognisedByWhatIsInsideIt() throws {
        let lab = try Lab()
        let url = lab.scratch.appendingPathComponent("mystery-pack.zip")
        try Disk.zip([(name: "singe/timegal/timegal.singe", content: "-- script")], to: url)
        let result = ImportIdentifier(games: [lair, timegal, tron]).identify([url])
        let item = try #require(result.items.first)
        #expect(item.kind == .scriptZip)
        #expect(item.assignedGameID == "timegal")
    }

    @Test func framefileIsRecognisedByTheVideosItLists() throws {
        let lab = try Lab()
        let fixture = Bundle.module.resourceURL!
            .appendingPathComponent("Fixtures").appendingPathComponent("import").appendingPathComponent("lair-framefile.txt")
        let url = lab.scratch.appendingPathComponent("lair-framefile.txt")
        try FileManager.default.createDirectory(at: lab.scratch, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: fixture, to: url)
        let result = ImportIdentifier(games: [lair, timegal, tron]).identify([url])
        let item = try #require(result.items.first)
        #expect(item.kind == .framefile)
        #expect(item.assignedGameID == "lair")
    }
}

// MARK: - Plans

@Suite struct ImportPlanTests {
    private func lairPlan(_ lab: Lab, mode: ImportService.Mode, target: PlacementTarget = .library, frameLine: String = ".") throws
        -> (src: URL, readiness: GameReadiness, plan: ImportPlan) {
        let src = try makeLairSources(lab, frameLine: frameLine)
        let readiness = lab.checker(target: target, sources: [src]).check(lair)
        let plan = ImportPlanner(paths: lab.paths, mode: mode, sourceRoots: [src]).plan(for: readiness, target: target)
        return (src, readiness, plan)
    }

    @Test func userFilesAreReadyToPlaceNotMissing() throws {
        let lab = try Lab()
        let src = try makeLairSources(lab)
        let readiness = lab.checker(sources: [src]).check(lair)
        #expect(!readiness.isReady)
        #expect(readiness.level == .yellow)
        let problems = readiness.problems
        #expect(problems.count == 4)
        #expect(problems.allSatisfy { $0.status == .wrongPlace && $0.fromSelection })
        #expect(Set(problems.map { $0.kind }) == [.boardROM, .framefile, .video, .audio])
    }

    @Test func copyPlanKeepsOriginalsAndFillsTheLibrary() throws {
        let lab = try Lab()
        let (src, _, plan) = try lairPlan(lab, mode: .copy)
        #expect(plan.steps.count == 4)
        #expect(plan.unresolved.isEmpty)
        #expect(plan.warnings.isEmpty)
        for step in plan.steps {
            if case .transfer(_, let mode) = step.operation {
                #expect(mode == .copy)
            } else {
                Issue.record("expected only transfer steps")
            }
        }
        // Rom first, then the frame file, then media.
        #expect(plan.steps.map { $0.role } == [.boardROM, .framefile, .video, .audio])
        #expect(plan.steps[0].destination.standardizedFileURL.path == lab.paths.roms.appendingPathComponent("lair.zip").standardizedFileURL.path)

        let report = ImportExecutor(paths: lab.paths).execute(plan)
        #expect(report.failed.isEmpty)
        #expect(report.succeeded == 4)
        #expect(Disk.exists(src.appendingPathComponent("lair.zip")))
        #expect(Disk.exists(src.appendingPathComponent("lair.m2v")))
        #expect(Disk.exists(lab.paths.roms.appendingPathComponent("lair.zip")))
        #expect(Disk.exists(lab.paths.vldp.appendingPathComponent("lair/lair.txt")))
        #expect(lab.checker().check(lair).isReady)
        #expect(lab.isPlayable(lair))
    }

    @Test func movePlanTakesOriginalsOutOfTheirFolder() throws {
        let lab = try Lab()
        let (src, _, plan) = try lairPlan(lab, mode: .move)
        #expect(plan.warnings.contains { $0.contains("Move") })
        let report = ImportExecutor(paths: lab.paths).execute(plan)
        #expect(report.failed.isEmpty)
        #expect(!Disk.exists(src.appendingPathComponent("lair.zip")))
        #expect(!Disk.exists(src.appendingPathComponent("lair.m2v")))
        #expect(!Disk.exists(src.appendingPathComponent("lair.ogg")))
        #expect(!Disk.exists(src.appendingPathComponent("lair.txt")))
        #expect(lab.checker().check(lair).isReady)
        #expect(lab.isPlayable(lair))
    }

    @Test func linkPlanLeavesFilesWhereTheyAre() throws {
        let lab = try Lab()
        let (src, _, plan) = try lairPlan(lab, mode: .symlink)
        let report = ImportExecutor(paths: lab.paths).execute(plan)
        #expect(report.failed.isEmpty)
        #expect(Disk.exists(src.appendingPathComponent("lair.m2v")))
        #expect(Disk.isLink(lab.paths.vldp.appendingPathComponent("lair/lair.m2v")))
        #expect(Disk.isLink(lab.paths.roms.appendingPathComponent("lair.zip")))
        #expect(lab.checker().check(lair).isReady)
    }

    @Test func nothingToPlaceWhenEverythingIsAlreadyThere() throws {
        let lab = try Lab()
        try installLair(lab)
        let src = try makeLairSources(lab)
        let readiness = lab.checker(sources: [src]).check(lair)
        // Everything is already in place, so the checker finds nothing to do.
        #expect(readiness.isReady)
        #expect(ImportPlanner(paths: lab.paths, mode: .copy, sourceRoots: [src]).plan(for: readiness).isEmpty)
    }

    @Test func absoluteMediaPathFromAnotherComputerIsRewritten() throws {
        let lab = try Lab()
        let (_, readiness, plan) = try lairPlan(lab, mode: .copy, frameLine: "/Users/somebody/Movies/lair/")
        let mediaDir = try #require(readiness.checks(of: .mediaDirectory).first)
        #expect(mediaDir.status == .mismatch)
        #expect(mediaDir.fromSelection)
        #expect(plan.steps.count == 5)
        #expect(plan.steps.last?.role == .mediaDirectory)

        let report = ImportExecutor(paths: lab.paths).execute(plan)
        #expect(report.failed.isEmpty)
        let folder = lab.paths.vldp.appendingPathComponent("lair", isDirectory: true)
        let text = try String(contentsOf: folder.appendingPathComponent("lair.txt"), encoding: .utf8)
        #expect(text.hasPrefix(folder.standardizedFileURL.path + "/\n"))
        #expect(lab.checker().check(lair).isReady)
        #expect(lab.isPlayable(lair))
    }

    @Test func framefileWithAnotherNameIsPlacedUnderTheExpectedName() throws {
        let lab = try Lab()
        let src = try makeLairSources(lab)
        let odd = src.appendingPathComponent("lair-framefile.txt")
        try FileManager.default.moveItem(at: src.appendingPathComponent("lair.txt"), to: odd)

        // Without help the checker can't know the odd name is the frame file.
        let blind = lab.checker(sources: [src]).check(lair)
        #expect(blind.checks(of: .framefile).first?.status == .missing)

        let readiness = lab.checker(sources: [src], assigned: [AssignedFile(url: odd, kind: .framefile)]).check(lair)
        let frame = try #require(readiness.checks(of: .framefile).first)
        #expect(frame.status == .wrongPlace)
        #expect(frame.fromSelection)
        let plan = ImportPlanner(paths: lab.paths, mode: .copy, sourceRoots: [src]).plan(for: readiness)
        let report = ImportExecutor(paths: lab.paths).execute(plan)
        #expect(report.failed.isEmpty)
        #expect(Disk.exists(lab.paths.vldp.appendingPathComponent("lair/lair.txt")))
        #expect(lab.checker().check(lair).isReady)
    }

    @Test func nestedZipBecomesAnExtractStep() throws {
        let lab = try Lab()
        let src = lab.scratch.appendingPathComponent("download", isDirectory: true)
        try Disk.zip([(name: "extras/lair.zip", content: "inner rom")], to: src.appendingPathComponent("pack.zip"))
        let readiness = lab.checker(sources: [src]).check(lair)
        let rom = try #require(readiness.checks(of: .boardROM).first)
        #expect(rom.status == .wrongPlace)
        #expect(rom.fromSelection)
        let plan = ImportPlanner(paths: lab.paths, mode: .copy, sourceRoots: [src]).plan(for: readiness)
        let step = try #require(plan.steps.first { $0.role == .boardROM })
        if case .extract(let archive, let entry) = step.operation {
            #expect(archive.lastPathComponent == "pack.zip")
            #expect(entry == "extras/lair.zip")
        } else {
            Issue.record("expected an extract step")
        }
        #expect(step.destination.lastPathComponent == "lair.zip")
        // Frame file and videos are still missing.
        #expect(plan.unresolved.contains { $0.kind == .framefile })
    }

    @Test func externalRootGetsTheEmuELECLayoutAndTheScannerAgrees() throws {
        let lab = try Lab()
        let external = lab.root.appendingPathComponent("roms-card", isDirectory: true)
        try FileManager.default.createDirectory(at: external, withIntermediateDirectories: true)
        let target = PlacementTarget.externalRoot(external)
        let (_, readiness, plan) = try lairPlan(lab, mode: .copy, target: target)
        #expect(readiness.problems.count == 4)
        let report = ImportExecutor(paths: lab.paths).execute(plan)
        #expect(report.failed.isEmpty)
        #expect(Disk.exists(external.appendingPathComponent("daphne/roms/lair.zip")))
        #expect(Disk.exists(external.appendingPathComponent("daphne/lair.daphne/lair.txt")))
        #expect(Disk.exists(external.appendingPathComponent("daphne/lair.daphne/lair.m2v")))

        var withExternal = lab.paths
        withExternal.externalRoots = [external]
        let install = try #require(LibraryScanner(paths: withExternal).scan(games: [lair])["lair"])
        #expect(install.availability.isPlayable)
        #expect(install.source == .emulationStation(root: external))
        // A fresh check against the external target is clean too.
        #expect(ReadinessChecker(paths: withExternal, target: target).check(lair).isReady)
    }

    @Test func linkingToAnExternalRootWarnsAboutPortability() throws {
        let lab = try Lab()
        let external = lab.root.appendingPathComponent("card", isDirectory: true)
        try FileManager.default.createDirectory(at: external, withIntermediateDirectories: true)
        let (_, _, plan) = try lairPlan(lab, mode: .symlink, target: .externalRoot(external))
        #expect(plan.warnings.contains { $0.contains("only work on this Mac") })
    }

    @Test func ffmpegArgumentsCopyMPEG2ContainersAndReencodeOthers() {
        let vob = FFmpegCommands.videoArguments(source: URL(fileURLWithPath: "/tmp/a.vob"), output: URL(fileURLWithPath: "/tmp/a.m2v"))
        #expect(vob.contains("copy"))
        let mkv = FFmpegCommands.videoArguments(source: URL(fileURLWithPath: "/tmp/a.mkv"), output: URL(fileURLWithPath: "/tmp/a.m2v"))
        #expect(mkv.contains("mpeg2video"))
        #expect(mkv.last == "/tmp/a.m2v")
        let audio = FFmpegCommands.audioArguments(source: URL(fileURLWithPath: "/tmp/a.mkv"), output: URL(fileURLWithPath: "/tmp/a.ogg"))
        #expect(audio.contains("libvorbis"))
        let job = ConversionJob(source: URL(fileURLWithPath: "/tmp/My Movie.mkv"), videoOutput: URL(fileURLWithPath: "/tmp/a.m2v"))
        #expect(FFmpegCommands.shellExample(for: job).contains("\"/tmp/My Movie.mkv\""))
    }

    @Test func framefileRenderingRoundTrips() {
        let ff = Framefile(mediaDirectory: "Video/", entries: [Framefile.Entry(frame: 0, file: "a.m2v"), Framefile.Entry(frame: 54000, file: "b.m2v")])
        let text = ff.rendered()
        #expect(text == "Video/\n0 a.m2v\n54000 b.m2v\n")
        #expect(FramefileParser.parse(text) == ff)
        #expect(FramefileParser.firstLineIsEntry("0 a.m2v\n"))
        #expect(!FramefileParser.firstLineIsEntry(text))
    }
}
