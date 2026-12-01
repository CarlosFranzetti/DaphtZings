import Testing
import Foundation
@testable import LaserCadeCore

// MARK: - Helpers

private enum RevDisk {
    static func tempDir() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("revision-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func write(_ bytes: [UInt8], to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(bytes).write(to: url)
    }

    static func write(_ text: String, to url: URL) throws {
        try write(Array(text.utf8), to: url)
    }

    private static func le16(_ v: Int) -> [UInt8] {
        return [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF)]
    }

    private static func le32(_ v: UInt32) -> [UInt8] {
        return [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8((v >> 24) & 0xFF)]
    }

    /// A hand-built zip. `method` 0 is stored; any other value only changes the header (the reader never
    /// decompresses), with a made-up smaller compressed size so stored and deflated entries look different.
    static func zipBytes(_ entries: [(name: String, content: String)], method: Int = 0) -> [UInt8] {
        var out: [UInt8] = []
        var central: [UInt8] = []
        for entry in entries {
            let name = Array(entry.name.utf8)
            let data = Array(entry.content.utf8)
            let offset = UInt32(out.count)
            let crc = CRC32.checksum(data)
            let packed = method == 0 ? data.count : max(1, data.count / 2)
            out += le32(0x0403_4B50)
            out += le16(20)
            out += le16(0)
            out += le16(method)
            out += le16(0)
            out += le16(0x21)
            out += le32(crc)
            out += le32(UInt32(packed))
            out += le32(UInt32(data.count))
            out += le16(name.count)
            out += le16(0)
            out += name
            out += data.prefix(packed)

            central += le32(0x0201_4B50)
            central += le16(20)
            central += le16(20)
            central += le16(0)
            central += le16(method)
            central += le16(0)
            central += le16(0x21)
            central += le32(crc)
            central += le32(UInt32(packed))
            central += le32(UInt32(data.count))
            central += le16(name.count)
            central += le16(0)
            central += le16(0)
            central += le16(0)
            central += le16(0)
            central += le32(0)
            central += le32(offset)
            central += name
        }
        let centralOffset = UInt32(out.count)
        out += central
        out += le32(0x0605_4B50)
        out += le16(0)
        out += le16(0)
        out += le16(entries.count)
        out += le16(entries.count)
        out += le32(UInt32(central.count))
        out += le32(centralOffset)
        out += le16(0)
        return out
    }

    static func zip(_ entries: [(name: String, content: String)], to url: URL) throws {
        try write(zipBytes(entries), to: url)
    }
}

/// The first bytes of an MPEG-2 video stream: sequence header, then a sequence extension.
private func mpeg2Header(width: Int, height: Int, rateCode: Int, progressive: Bool = true) -> [UInt8] {
    var bytes: [UInt8] = [0x00, 0x00, 0x01, 0xB3]
    bytes.append(UInt8((width >> 4) & 0xFF))
    bytes.append(UInt8(((width & 0x0F) << 4) | ((height >> 8) & 0x0F)))
    bytes.append(UInt8(height & 0xFF))
    bytes.append(UInt8((2 << 4) | (rateCode & 0x0F)))     // aspect ratio code 2 (4:3)
    bytes += [0x12, 0x34, 0x56, 0x78]                      // bit rate, marker, VBV, flags
    bytes += [0x00, 0x00, 0x01, 0xB5, 0x14, progressive ? 0x8A : 0x82, 0x00, 0x01, 0x00, 0x00]
    bytes += [0x00, 0x00, 0x01, 0xB8, 0x00, 0x08, 0x00, 0x40]
    return bytes
}

private func bytes(_ text: String) -> [UInt8] { Array(text.utf8) }

// MARK: - Fixture database

/// Two tiny ROM sets of one family that share a file, and two discs.
private enum Fixture {
    static let alphaOne = "alpha-one"
    static let alphaTwo = "alpha-two"
    static let betaOne = "beta-one"
    static let betaThree = "beta-three"

    static func file(_ name: String, _ content: String, zip: String? = nil) -> RevisionRomFile {
        return RevisionRomFile(name: name, size: content.utf8.count, crc32: CRC32.checksum(bytes(content)), zip: zip)
    }

    static let database = RevisionDatabase(
        version: 1, source: "fixture",
        games: [
            RevisionGameType(type: "alpha", title: "Alpha", romZip: "alpha.zip", family: "fx", label: "Alpha NTSC (rev A)",
                             revision: "rev A",
                             files: [file("a1.bin", alphaOne), file("a2.bin", alphaTwo)],
                             discID: "ntsc-disc", discLabel: "Alpha NTSC disc"),
            RevisionGameType(type: "beta", title: "Beta", romZip: "beta.zip", family: "fx", label: "Alpha PAL (rev B)",
                             revision: "rev B",
                             files: [file("a1.bin", betaOne), file("a2.bin", alphaTwo), file("b3.bin", betaThree)],
                             discID: "pal-disc", discLabel: "Alpha PAL disc"),
            RevisionGameType(type: "alphaalias", title: "Alpha", romZip: "alpha.zip", family: "fx",
                             label: "Alpha NTSC (alias of alpha)", files: [file("a1.bin", alphaOne), file("a2.bin", alphaTwo)],
                             discID: "ntsc-disc", discLabel: "Alpha NTSC disc", aliasOf: "alpha"),
            RevisionGameType(type: "child", title: "Child", romZip: "child.zip", family: "fx2", label: "Child set",
                             files: [file("c1.bin", "child-one"), file("a2.bin", alphaTwo, zip: "alpha")],
                             discID: "ntsc-disc", discLabel: "Alpha NTSC disc")
        ],
        discs: [
            RevisionDisc(id: "ntsc-disc", label: "Alpha NTSC disc", system: .ntsc, fps: 29.97, frames: nil,
                         minFrames: 1000, confidence: .approximate, romTypes: ["alpha", "alphaalias", "child"]),
            RevisionDisc(id: "pal-disc", label: "Alpha PAL disc", system: .pal, fps: 25, frames: nil,
                         confidence: .unknown, romTypes: ["beta"])
        ])

    static let alphaFiles: [(name: String, content: String)] = [("a1.bin", alphaOne), ("a2.bin", alphaTwo)]
    static let betaFiles: [(name: String, content: String)] = [("a1.bin", betaOne), ("a2.bin", alphaTwo), ("b3.bin", betaThree)]
}

// MARK: - CRC and zip reader

@Suite struct ZipReaderTests {
    @Test func crcMatchesTheStandardCheckValue() {
        #expect(CRC32.checksum(Array("123456789".utf8)) == 0xCBF4_3926)
        #expect(CRC32.hex(0x0000_00AB) == "000000ab")
        #expect(CRC32.hex(0xCBF4_3926) == "cbf43926")
    }

    @Test func readsNamesSizesAndChecksumsOfAStoredZip() throws {
        let data = Data(RevDisk.zipBytes([("one.bin", "hello"), ("sub/two.bin", "world!!")]))
        let entries = try #require(ZipCentralDirectory.entries(in: data))
        #expect(entries.count == 2)
        #expect(entries[0].name == "one.bin")
        #expect(entries[0].size == 5)
        #expect(entries[0].crc32 == CRC32.checksum(Array("hello".utf8)))
        #expect(entries[1].name == "sub/two.bin")
        #expect(entries[1].leafName == "two.bin")
        #expect(entries[1].size == 7)
        #expect(entries[1].crc32 == CRC32.checksum(Array("world!!".utf8)))
        #expect(!entries[0].isDirectory)
    }

    @Test func readsAZipFromDisk() throws {
        let dir = try RevDisk.tempDir()
        let url = dir.appendingPathComponent("set.zip")
        try RevDisk.zip([("a.rom", "abc")], to: url)
        let entries = try #require(ZipCentralDirectory.entries(at: url))
        #expect(entries.map { $0.name } == ["a.rom"])
        #expect(entries[0].crc32 == CRC32.checksum(Array("abc".utf8)))
    }

    @Test func deflatedEntriesReadTheSameAsStoredOnes() throws {
        let stored = try #require(ZipCentralDirectory.entries(in: Data(RevDisk.zipBytes([("x.bin", "0123456789")]))))
        let deflated = try #require(ZipCentralDirectory.entries(in: Data(RevDisk.zipBytes([("x.bin", "0123456789")], method: 8))))
        #expect(stored[0].size == deflated[0].size)
        #expect(stored[0].crc32 == deflated[0].crc32)
        #expect(deflated[0].compressedSize < deflated[0].size)
    }

    @Test func rejectsNonZipsAndHandlesAnEmptyZip() throws {
        let dir = try RevDisk.tempDir()
        let junk = dir.appendingPathComponent("junk.zip")
        try RevDisk.write("this is not a zip file at all, just text", to: junk)
        #expect(ZipCentralDirectory.entries(at: junk) == nil)
        #expect(ZipCentralDirectory.entries(at: dir.appendingPathComponent("missing.zip")) == nil)
        let empty = try #require(ZipCentralDirectory.entries(in: Data(RevDisk.zipBytes([]))))
        #expect(empty.isEmpty)
    }
}

// MARK: - ROM identification

@Suite struct RomSetIdentifierTests {
    private let identifier = RomSetIdentifier(database: Fixture.database)

    private func entries(_ files: [(name: String, content: String)]) -> [ZipEntryInfo] {
        return files.map {
            ZipEntryInfo(name: $0.name, size: UInt64($0.content.utf8.count),
                         compressedSize: UInt64($0.content.utf8.count), crc32: CRC32.checksum(bytes($0.content)))
        }
    }

    @Test func exactSetIsRankedFirst() {
        let result = identifier.identify(entries: entries(Fixture.alphaFiles), name: "alpha.zip")
        #expect(result.readable)
        let best = result.best
        #expect(best?.gameType == "alpha")
        #expect(best?.quality == .exact)
        #expect(best?.missing.isEmpty == true)
        // Beta shares a2.bin only, so it can show up as a partial match but never above the exact one.
        #expect(result.matches.first?.quality == .exact)
        #expect(result.matches.contains { $0.gameType == "beta" && $0.quality == .partial })
        // Aliases are never offered as a separate set.
        #expect(!result.matches.contains { $0.gameType == "alphaalias" })
    }

    @Test func extraFilesMakeASuperset() {
        let files = Fixture.alphaFiles + [("readme.txt", "notes")]
        let best = identifier.identify(entries: entries(files), name: "alpha.zip").best
        #expect(best?.gameType == "alpha")
        #expect(best?.quality == .superset)
        #expect(best?.isComplete == true)
        #expect(best?.extra == ["readme.txt"])
    }

    @Test func partialSetNamesWhatIsMissingAndWhatDiffers() {
        // a1.bin is the beta revision's file, b3.bin is absent: closest to beta, not complete.
        let files: [(name: String, content: String)] = [("a1.bin", Fixture.betaOne), ("a2.bin", Fixture.alphaTwo)]
        let result = identifier.identify(entries: entries(files), name: "mixed.zip")
        let beta = result.matches.first { $0.gameType == "beta" }
        #expect(beta?.quality == .partial)
        #expect(beta?.missing == ["b3.bin"])
        #expect(beta?.matched.sorted() == ["a1.bin", "a2.bin"])
        let alpha = result.matches.first { $0.gameType == "alpha" }
        #expect(alpha?.quality == .partial)
        #expect(alpha?.mismatched == ["a1.bin"])
        #expect(alpha?.problemSummary.contains("a1.bin") == true)
        #expect(result.best?.gameType == "beta")
    }

    @Test func aRenamedFileIsRecognisedByItsChecksum() {
        let files: [(name: String, content: String)] = [("first.bin", Fixture.alphaOne), ("a2.bin", Fixture.alphaTwo)]
        let alpha = identifier.identify(entries: entries(files), name: "alpha.zip").matches.first { $0.gameType == "alpha" }
        #expect(alpha?.renamed == [RomRename(expected: "a1.bin", found: "first.bin")])
        #expect(alpha?.quality == .partial)
    }

    @Test func unrelatedZipIsUnknown() {
        let files: [(name: String, content: String)] = [("readme.txt", "hello"), ("pic.png", "not a rom")]
        let result = identifier.identify(entries: entries(files), name: "other.zip")
        #expect(result.readable)
        #expect(result.best == nil)
        #expect(result.matches.isEmpty)
    }

    @Test func identifiesZipAndFolderOnDisk() throws {
        let dir = try RevDisk.tempDir()
        let zip = dir.appendingPathComponent("alpha.zip")
        try RevDisk.zip(Fixture.alphaFiles, to: zip)
        #expect(identifier.identify(zip: zip).best?.quality == .exact)

        let loose = dir.appendingPathComponent("loose", isDirectory: true)
        for file in Fixture.betaFiles { try RevDisk.write(file.content, to: loose.appendingPathComponent(file.name)) }
        let looseResult = identifier.identify(folder: loose)
        #expect(looseResult.best?.gameType == "beta")
        #expect(looseResult.best?.quality == .exact)

        let broken = dir.appendingPathComponent("broken.zip")
        try RevDisk.write("nope", to: broken)
        #expect(identifier.identify(zip: broken).readable == false)
    }

    @Test func familyFilterLimitsTheCandidates() {
        let only = RomSetIdentifier(database: Fixture.database, family: "fx2")
        let result = only.identify(entries: entries(Fixture.alphaFiles), name: "alpha.zip")
        #expect(result.matches.allSatisfy { $0.gameType == "child" })
    }

    @Test func sharedFilesStayOutOfAGameTypesOwnSet() {
        let child = Fixture.database.game("child")
        #expect(child?.ownFiles.map { $0.name } == ["c1.bin"])
        #expect(child?.sharedFiles.map { $0.name } == ["a2.bin"])
        #expect(child?.sharedZipNames == ["alpha.zip"])
    }
}

// MARK: - MPEG-2 header and .dat index

@Suite struct DiscParsingTests {
    @Test func parsesNTSCSequenceHeader() throws {
        let header = try #require(Mpeg2SequenceHeader.parse(mpeg2Header(width: 720, height: 480, rateCode: 4)))
        #expect(header.width == 720)
        #expect(header.height == 480)
        #expect(header.frameRateCode == 4)
        #expect(abs((header.frameRate ?? 0) - 29.97) < 0.001)
        #expect(header.system == .ntsc)
        #expect(header.isMPEG2)
        #expect(header.progressive == true)
        #expect(header.aspectCode == 2)
    }

    @Test func parsesPALSequenceHeaderAfterLeadingJunk() throws {
        let stream = [0xAA, 0xBB, 0xCC] + mpeg2Header(width: 720, height: 576, rateCode: 3, progressive: false)
        let header = try #require(Mpeg2SequenceHeader.parse(stream.map { UInt8($0) }))
        #expect(header.width == 720)
        #expect(header.height == 576)
        #expect(header.frameRate == 25.0)
        #expect(header.system == .pal)
        #expect(header.progressive == false)
    }

    @Test func rateCodeTable() {
        #expect(abs((Mpeg2SequenceHeader.rate(forCode: 1) ?? 0) - 23.976) < 0.001)
        #expect(Mpeg2SequenceHeader.rate(forCode: 3) == 25.0)
        #expect(Mpeg2SequenceHeader.rate(forCode: 5) == 30.0)
        #expect(Mpeg2SequenceHeader.rate(forCode: 0) == nil)
        #expect(Mpeg2SequenceHeader.rate(forCode: 15) == nil)
    }

    @Test func noSequenceHeaderMeansNil() {
        #expect(Mpeg2SequenceHeader.parse([]) == nil)
        #expect(Mpeg2SequenceHeader.parse(Array(repeating: 0x55, count: 64)) == nil)
        // Too short to hold a full header.
        #expect(Mpeg2SequenceHeader.parse([0x00, 0x00, 0x01, 0xB3, 0x2D, 0x01]) == nil)
    }

    private func datBytes(headerSize: Int, lengthOffset: Int, streamLength: UInt64, frames: Int, version: UInt8 = 3,
                          finished: UInt8 = 1) -> [UInt8] {
        var header = [UInt8](repeating: 0, count: headerSize)
        header[0] = version
        header[1] = finished
        header[2] = 1
        for k in 0..<8 { header[lengthOffset + k] = UInt8((streamLength >> UInt64(8 * k)) & 0xFF) }
        return header + [UInt8](repeating: 0, count: frames * 8)
    }

    @Test func countsFramesFromTheIndex() throws {
        let sixtyFour = datBytes(headerSize: 16, lengthOffset: 8, streamLength: 4096, frames: 5)
        let info = try #require(VLDPIndex.parse(Data(sixtyFour), streamLength: 4096))
        #expect(info.frames == 5)
        #expect(info.streamLength == 4096)
        #expect(info.usesFields)

        let thirtyTwo = datBytes(headerSize: 12, lengthOffset: 4, streamLength: 777, frames: 3)
        #expect(VLDPIndex.parse(Data(thirtyTwo), streamLength: 777)?.frames == 3)
    }

    @Test func rejectsAStaleOrUnfinishedIndex() {
        let stale = datBytes(headerSize: 16, lengthOffset: 8, streamLength: 4096, frames: 5)
        #expect(VLDPIndex.parse(Data(stale), streamLength: 9999) == nil)
        let unfinished = datBytes(headerSize: 16, lengthOffset: 8, streamLength: 4096, frames: 5, finished: 0)
        #expect(VLDPIndex.parse(Data(unfinished), streamLength: 4096) == nil)
        let wrongVersion = datBytes(headerSize: 16, lengthOffset: 8, streamLength: 4096, frames: 5, version: 2)
        #expect(VLDPIndex.parse(Data(wrongVersion), streamLength: 4096) == nil)
        #expect(VLDPIndex.parse(Data([3, 1, 0]), streamLength: nil) == nil)
    }

    @Test func indexPathReplacesTheLastThreeCharacters() {
        let url = VLDPIndex.indexURL(forStream: URL(fileURLWithPath: "/tmp/x/lair.m2v"))
        #expect(url.path == "/tmp/x/lair.dat")
    }

    @Test func observesAVideoAndAddsTheFrameCountFromItsIndex() throws {
        let dir = try RevDisk.tempDir()
        let stream = mpeg2Header(width: 720, height: 480, rateCode: 4)
        let video = dir.appendingPathComponent("disc.m2v")
        try RevDisk.write(stream, to: video)
        try RevDisk.write(datBytes(headerSize: 16, lengthOffset: 8, streamLength: UInt64(stream.count), frames: 5),
                          to: dir.appendingPathComponent("disc.dat"))

        let identifier = DiscIdentifier(database: Fixture.database)
        let observed = try #require(identifier.observe(DiscSource(parts: [DiscSource.Part(startFrame: 100, url: video)])))
        #expect(observed.system == .ntsc)
        #expect(observed.width == 720)
        #expect(observed.totalFrames == 105)
        #expect(observed.summary.contains("NTSC"))

        // Without an index the total is unknown, not guessed.
        try FileManager.default.removeItem(at: dir.appendingPathComponent("disc.dat"))
        let noIndex = try #require(identifier.observe(DiscSource(parts: [DiscSource.Part(startFrame: 0, url: video)])))
        #expect(noIndex.totalFrames == nil)
    }

    @Test func matchesTheDiscByFrameRateFamily() throws {
        let identifier = DiscIdentifier(database: Fixture.database)
        let ntsc = DiscObservation(mediaFile: "a.m2v", width: 720, height: 480, frameRate: 30_000.0 / 1001.0,
                                   frameRateCode: 4, system: .ntsc)
        #expect(identifier.candidates(for: ntsc, family: "fx").map { $0.discID } == ["ntsc-disc"])
        let pal = DiscObservation(mediaFile: "a.m2v", width: 720, height: 576, frameRate: 25, frameRateCode: 3, system: .pal)
        #expect(identifier.candidates(for: pal, family: "fx").map { $0.discID } == ["pal-disc"])
        // A frame count below the disc's known landmark is flagged, not silently accepted.
        let short = DiscObservation(mediaFile: "a.m2v", width: 720, height: 480, frameRate: 30_000.0 / 1001.0,
                                    frameRateCode: 4, system: .ntsc, totalFrames: 300)
        let match = try #require(identifier.candidates(for: short, family: "fx").first)
        #expect(match.notes.contains { $0.contains("300") })
    }
}

// MARK: - Report verdicts

@Suite struct RevisionReportTests {
    private struct Rig {
        let root: URL
        let roms: URL

        init() throws {
            root = try RevDisk.tempDir()
            roms = root.appendingPathComponent("roms", isDirectory: true)
            try FileManager.default.createDirectory(at: roms, withIntermediateDirectories: true)
        }

        func installROM(_ name: String, _ files: [(name: String, content: String)]) throws -> URL {
            let url = roms.appendingPathComponent(name)
            try RevDisk.zip(files, to: url)
            return url
        }

        func installVideo(rateCode: Int, height: Int) throws -> DiscSource {
            let url = root.appendingPathComponent("video-\(rateCode).m2v")
            try RevDisk.write(mpeg2Header(width: 720, height: height, rateCode: rateCode), to: url)
            return DiscSource(parts: [DiscSource.Part(startFrame: 0, url: url)])
        }

        func inputs(type: String, rom: URL?, disc: DiscSource?, flags: [String] = []) -> RevisionInputs {
            return RevisionInputs(expectedType: type, launchFlags: flags,
                                  romCandidates: rom.map { [RevisionInputs.RomCandidate(url: $0)] } ?? [],
                                  romDirectories: [roms], disc: disc)
        }
    }

    private let analyzer = RevisionAnalyzer(database: Fixture.database)

    @Test func matchingRomAndDiscAgree() throws {
        let rig = try Rig()
        let rom = try rig.installROM("alpha.zip", Fixture.alphaFiles)
        let report = try #require(analyzer.report(
            gameID: "alpha", inputs: rig.inputs(type: "alpha", rom: rom, disc: try rig.installVideo(rateCode: 4, height: 480))))
        #expect(report.verdict == .match)
        #expect(report.romStatus.level == .ok)
        #expect(report.discStatus.level == .ok)
        #expect(report.expectedType == "alpha")
        #expect(report.romHave.first?.best?.gameType == "alpha")
        #expect(report.romNeed.files.count == 2)
        #expect(report.haveLines.contains { $0.contains("Alpha NTSC (rev A)") })
        #expect(report.needLines.contains { $0.contains("Alpha NTSC disc") })
    }

    @Test func mismatchNamesBothTheDiscYouHaveAndTheOneYouNeed() throws {
        // The beta ROM set is right, but the video is NTSC and beta wants the PAL disc.
        let rig = try Rig()
        let rom = try rig.installROM("beta.zip", Fixture.betaFiles)
        let report = try #require(analyzer.report(
            gameID: "beta", inputs: rig.inputs(type: "beta", rom: rom, disc: try rig.installVideo(rateCode: 4, height: 480))))
        guard case .mismatch(let reason) = report.verdict else {
            Issue.record("expected a mismatch, got \(report.verdict)")
            return
        }
        #expect(reason.contains("Alpha NTSC disc"))
        #expect(reason.contains("Alpha PAL disc"))
        let advice = report.advice.joined(separator: " ")
        #expect(advice.contains("Alpha NTSC disc"))
        #expect(advice.contains("Alpha PAL disc"))
        // It also says which entry suits the disc that was found, and what that entry needs.
        #expect(advice.contains("alpha"))
        #expect(report.discNeed.first?.label == "Alpha PAL disc")
    }

    @Test func aRomSetOfAnotherRevisionIsAMismatchThatNamesBoth() throws {
        // alpha.zip is named for alpha but holds the beta files.
        let rig = try Rig()
        let rom = try rig.installROM("alpha.zip", Fixture.betaFiles)
        let report = try #require(analyzer.report(
            gameID: "alpha", inputs: rig.inputs(type: "alpha", rom: rom, disc: try rig.installVideo(rateCode: 4, height: 480))))
        guard case .mismatch(let reason) = report.verdict else {
            Issue.record("expected a mismatch, got \(report.verdict)")
            return
        }
        #expect(reason.contains("Alpha PAL (rev B)"))
        #expect(reason.contains("Alpha NTSC (rev A)"))
        #expect(report.romStatus.level == .mismatch)
    }

    @Test func missingDiscIsUnknownNotAMismatch() throws {
        let rig = try Rig()
        let rom = try rig.installROM("alpha.zip", Fixture.alphaFiles)
        let report = try #require(analyzer.report(gameID: "alpha", inputs: rig.inputs(type: "alpha", rom: rom, disc: nil)))
        guard case .unknown(let reason) = report.verdict else {
            Issue.record("expected unknown, got \(report.verdict)")
            return
        }
        #expect(reason.contains("video"))
        #expect(report.discStatus.level == .unknown)
        #expect(report.discHave == nil)
    }

    @Test func noRomIsUnknownAndNamesWhatIsNeeded() throws {
        let rig = try Rig()
        let report = try #require(analyzer.report(
            gameID: "alpha", inputs: rig.inputs(type: "alpha", rom: nil, disc: try rig.installVideo(rateCode: 4, height: 480))))
        #expect(report.verdict.level == .unknown)
        #expect(report.romHave.isEmpty)
        #expect(report.romNeed.summary.contains("alpha.zip"))
        #expect(report.romNeed.summary.contains("a1.bin"))
    }

    @Test func offersAnotherGameTypeWhenItsRomIsInstalledAndSuitsTheDisc() throws {
        // The entry expects beta, but the user has the alpha ROM set and an NTSC disc.
        let rig = try Rig()
        _ = try rig.installROM("alpha.zip", Fixture.alphaFiles)
        let rom = try rig.installROM("beta.zip", Fixture.betaFiles)
        let report = try #require(analyzer.report(
            gameID: "beta", inputs: rig.inputs(type: "beta", rom: rom, disc: try rig.installVideo(rateCode: 4, height: 480))))
        #expect(report.verdict.level == .mismatch)
        let suggestion = report.switchSuggestions.first
        #expect(suggestion?.gameType == "alpha")
        #expect(suggestion?.discAgrees == true)
    }

    @Test func unknownGameTypeHasNoReport() throws {
        let rig = try Rig()
        #expect(analyzer.report(gameID: "x", inputs: rig.inputs(type: "nonesuch", rom: nil, disc: nil)) == nil)
    }

    @Test func databaseDecodesTheJSONShape() throws {
        let json = """
        {"version": 1, "source": "test",
         "games": {"alpha": {"title": "Alpha", "romZip": "alpha.zip", "family": "fx", "label": "Alpha",
                             "files": [{"name": "a1.bin", "size": 9, "crc32": "0000ffff"},
                                       {"name": "s.bin", "size": 4, "crc32": "00000001", "zip": "other"}],
                             "disc": {"id": "d", "label": "Disc"}}},
         "discs": {"d": {"label": "Disc", "system": "NTSC", "frames": null, "fps": 29.97,
                         "confidence": "unknown", "notes": "", "romTypes": ["alpha"]}}}
        """
        let database = try RevisionDatabase.decode(Data(json.utf8))
        let game = try #require(database.game("ALPHA"))
        #expect(game.files.count == 2)
        #expect(game.files[0].crc32 == 0xFFFF)
        #expect(game.sharedFiles.first?.zip == "other")
        let disc = try #require(database.disc("d"))
        #expect(disc.system == .ntsc)
        #expect(disc.frames == nil)
        #expect(disc.confidence == .unknown)
    }
}

// MARK: - Readiness hook

@Suite struct RevisionReadinessTests {
    private let game = Game(
        id: "alpha", title: "Alpha", engine: .daphne, category: .arcadeOriginal,
        launch: LaunchSpec(gameType: "alpha", rom: "alpha.zip", vldpFolder: "alpha", framefile: "alpha.txt"))

    private func library(rateCode: Int, height: Int) throws -> LibraryPaths {
        let base = try RevDisk.tempDir()
        let paths = LibraryPaths(root: base.appendingPathComponent("lib", isDirectory: true))
        try paths.createDirectories()
        try RevDisk.zip(Fixture.alphaFiles, to: paths.roms.appendingPathComponent("alpha.zip"))
        let dir = paths.vldp.appendingPathComponent("alpha", isDirectory: true)
        try RevDisk.write(".\n0 alpha.m2v\n", to: dir.appendingPathComponent("alpha.txt"))
        try RevDisk.write(mpeg2Header(width: 720, height: height, rateCode: rateCode), to: dir.appendingPathComponent("alpha.m2v"))
        try RevDisk.write("audio", to: dir.appendingPathComponent("alpha.ogg"))
        return paths
    }

    @Test func offByDefault() throws {
        let paths = try library(rateCode: 4, height: 480)
        let readiness = ReadinessChecker(paths: paths).check(game)
        #expect(readiness.checks(of: .revision).isEmpty)
        #expect(readiness.revision == nil)
        #expect(readiness.isReady)
    }

    @Test func addsThreeNonBlockingRowsThatAgree() throws {
        let paths = try library(rateCode: 4, height: 480)
        let readiness = ReadinessChecker(paths: paths, revisions: Fixture.database).check(game)
        let rows = readiness.checks(of: .revision)
        #expect(rows.map { $0.id } == ["rev:rom", "rev:disc", "rev:agree"])
        #expect(rows.allSatisfy { !$0.blocking })
        #expect(rows.allSatisfy { $0.status == .ok })
        #expect(readiness.revision?.verdict == .match)
        #expect(readiness.isReady)
        #expect(readiness.level == .green)
    }

    @Test func aWrongSystemDiscShowsAMismatchWithoutBlocking() throws {
        // A PAL video under the NTSC ROM set.
        let paths = try library(rateCode: 3, height: 576)
        let readiness = ReadinessChecker(paths: paths, revisions: Fixture.database).check(game)
        let agree = try #require(readiness.checks(of: .revision).first { $0.id == "rev:agree" })
        #expect(agree.status == .mismatch)
        #expect(agree.blocking == false)
        #expect(agree.level == .yellow)
        #expect(readiness.isReady)
        // A revision mismatch never becomes a file operation.
        let plan = ImportPlanner(paths: paths).plan(for: readiness)
        #expect(plan.steps.isEmpty)
    }

    @Test func unknownStatusIsNotAProblem() {
        #expect(RequirementStatus.unknown.isOK)
        let row = ReadinessRequirement(id: "rev:disc", kind: .revision, title: "Disc revision", status: .unknown,
                                       message: "No video yet.", blocking: false)
        #expect(row.level == .unknown)
    }
}
