import Foundation

public struct ScriptSyncReport: Sendable {
    public var releaseTag: String
    public var installedPackages: [String]
    public var newGames: [Game]

    public init(releaseTag: String, installedPackages: [String] = [], newGames: [Game] = []) {
        self.releaseTag = releaseTag
        self.installedPackages = installedPackages
        self.newGames = newGames
    }
}

public enum ScriptSyncError: Error, LocalizedError, Sendable {
    case httpStatus(Int)
    case badResponse
    case extractionFailed(String)
    case layoutNotFound

    public var errorDescription: String? {
        switch self {
        case .httpStatus(let code): return "GitHub returned HTTP \(code)."
        case .badResponse: return "Unexpected response from GitHub."
        case .extractionFailed(let why): return "Could not unzip the release: \(why)"
        case .layoutNotFound: return "The release does not contain 00-zip-roms folders."
        }
    }
}

public struct ScriptSync: Sendable {
    public static let latestReleaseURL = URL(string: "https://api.github.com/repos/DirtBagXon/hypseus_singe_data/releases/latest")!

    public let paths: LibraryPaths
    private let session: URLSession

    public init(paths: LibraryPaths, session: URLSession = .shared) {
        self.paths = paths
        self.session = session
    }

    private struct Release: Decodable {
        let tagName: String
        let zipballUrl: String?
    }

    private func fetchRelease() async throws -> Release {
        var request = URLRequest(url: ScriptSync.latestReleaseURL)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("DaphtZings", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw ScriptSyncError.badResponse }
        guard (200..<300).contains(http.statusCode) else { throw ScriptSyncError.httpStatus(http.statusCode) }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(Release.self, from: data)
    }

    public func latestReleaseTag() async throws -> String {
        return try await fetchRelease().tagName
    }

    public func sync(knownGames: [Game]) async throws -> ScriptSyncReport {
        let release = try await fetchRelease()
        guard let zipString = release.zipballUrl, let zipURL = URL(string: zipString) else {
            throw ScriptSyncError.badResponse
        }
        let fm = FileManager.default
        try paths.createDirectories()

        // 1. Download the zipball.
        var request = URLRequest(url: zipURL)
        request.setValue("DaphtZings", forHTTPHeaderField: "User-Agent")
        let (tempFile, response) = try await session.download(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw ScriptSyncError.httpStatus(http.statusCode)
        }
        let safeTag = ScriptSync.safeName(release.tagName)
        let zipDestination = paths.scripts.appendingPathComponent("\(safeTag).zip")
        if fm.fileExists(atPath: zipDestination.path) { try fm.removeItem(at: zipDestination) }
        try fm.moveItem(at: tempFile, to: zipDestination)
        defer { try? fm.removeItem(at: zipDestination) }

        // 2. Unzip into scripts/<tag>/.
        let extractDir = paths.scripts.appendingPathComponent(safeTag, isDirectory: true)
        if fm.fileExists(atPath: extractDir.path) { try fm.removeItem(at: extractDir) }
        try fm.createDirectory(at: extractDir, withIntermediateDirectories: true)
        do {
            try runTool("/usr/bin/ditto", ["-x", "-k", zipDestination.path, extractDir.path])
        } catch {
            throw ScriptSyncError.extractionFailed(error.localizedDescription)
        }

        // The zipball wraps everything in one top-level folder.
        let repoRoot = ScriptSync.singleSubfolder(of: extractDir) ?? extractDir
        try? safeTag.write(to: paths.scripts.appendingPathComponent("release.txt"), atomically: true, encoding: .utf8)

        // 3. Install.
        let result = try install(from: repoRoot, knownGames: knownGames, tag: release.tagName)
        return ScriptSyncReport(releaseTag: release.tagName, installedPackages: result.packages, newGames: result.games)
    }

    // MARK: Installation (also usable on an already-unpacked repo, e.g. in tests)

    /// Installs `00-zip-roms/{00-Elder-Modernized-zip-rom,00-Framework-zip-rom}/*.zip` into `roms/`, their frame
    /// files into `vldp/<stem>/<stem>.txt`, and returns Game entries for frame-file stems that are not known yet.
    public func install(from repoRoot: URL, knownGames: [Game], tag: String) throws -> (packages: [String], games: [Game]) {
        let fm = FileManager.default
        try paths.createDirectories()
        let zipRoms = repoRoot.appendingPathComponent("00-zip-roms", isDirectory: true)
        let folders = [
            zipRoms.appendingPathComponent("00-Elder-Modernized-zip-rom", isDirectory: true),
            zipRoms.appendingPathComponent("00-Framework-zip-rom", isDirectory: true)
        ]
        var anyFolder = false
        var installed: [String] = []
        var frameFiles: [(stem: String, url: URL, zipName: String)] = []

        func isDirectory(_ url: URL) -> Bool {
            var d: ObjCBool = false
            return fm.fileExists(atPath: url.path, isDirectory: &d) && d.boolValue
        }

        // Plain script zips (Framework zips bundle their Framework folder already).
        for folder in folders where isDirectory(folder) {
            anyFolder = true
            let names = ((try? fm.contentsOfDirectory(atPath: folder.path)) ?? []).sorted()
            for name in names where name.lowercased().hasSuffix(".zip") {
                let src = folder.appendingPathComponent(name)
                if name.lowercased().contains("_rompack") {
                    try installRompack(src, installed: &installed, frameFiles: &frameFiles)
                    continue
                }
                let stem = (name as NSString).deletingPathExtension
                if ScriptSync.copyZip(src, to: paths.roms.appendingPathComponent(name)) { installed.append(name) }

                for candidate in names where candidate.lowercased() == stem.lowercased() + ".txt" {
                    let vldpDir = paths.vldp.appendingPathComponent(stem, isDirectory: true)
                    let target = vldpDir.appendingPathComponent(stem + ".txt")
                    try fm.createDirectory(at: vldpDir, withIntermediateDirectories: true)
                    if !fm.fileExists(atPath: target.path) {
                        try fm.copyItem(at: folder.appendingPathComponent(candidate), to: target)
                    }
                    frameFiles.append((stem: stem, url: target, zipName: name))
                    break
                }
            }
        }

        // Rompacks are bundles (inner zip + frame file + sometimes extra media): unpack, never copy to roms/.
        if isDirectory(zipRoms) {
            anyFolder = true
            let names = ((try? fm.contentsOfDirectory(atPath: zipRoms.path)) ?? []).sorted()
            for name in names where name.lowercased().hasSuffix(".zip") && name.lowercased().contains("_rompack") {
                try installRompack(zipRoms.appendingPathComponent(name), installed: &installed, frameFiles: &frameFiles)
            }
        }
        if !anyFolder { throw ScriptSyncError.layoutNotFound }

        let newGames = ScriptSync.makeNewGames(frameFiles: frameFiles, knownGames: knownGames, tag: tag)
        return (installed, newGames)
    }

    /// Unpacks a `*_rompack.zip`: inner zips go to `roms/`, frame files to `vldp/<stem>/<stem>.txt`,
    /// extra .m2v/.ogg next to the frame file. Existing media is never overwritten.
    private func installRompack(
        _ src: URL,
        installed: inout [String],
        frameFiles: inout [(stem: String, url: URL, zipName: String)]
    ) throws {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("daphtzings-sync-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmp) }
        do {
            try runTool("/usr/bin/ditto", ["-x", "-k", src.path, tmp.path])
        } catch {
            throw ScriptSyncError.extractionFailed(error.localizedDescription)
        }

        var zips: [URL] = []
        var txts: [URL] = []
        var media: [URL] = []
        if let walker = fm.enumerator(at: tmp, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) {
            for case let url as URL in walker {
                if url.path.contains("__MACOSX") { continue }
                let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                if isDir == true { continue }
                switch url.pathExtension.lowercased() {
                case "zip": zips.append(url)
                case "txt":
                    if let ff = try? FramefileParser.parse(url: url), ff.entries.contains(where: { $0.file.lowercased().hasSuffix(".m2v") }) {
                        txts.append(url)
                    }
                case "m2v", "ogg": media.append(url)
                default: break
                }
            }
        }

        for zip in zips {
            let name = zip.lastPathComponent
            if ScriptSync.copyZip(zip, to: paths.roms.appendingPathComponent(name)) { installed.append(name) }
        }
        let primaryZip = zips.first?.lastPathComponent
        var primaryFolder: String? = nil
        for txt in txts {
            let stem = (txt.lastPathComponent as NSString).deletingPathExtension
            let vldpDir = paths.vldp.appendingPathComponent(stem, isDirectory: true)
            let target = vldpDir.appendingPathComponent(txt.lastPathComponent)
            try fm.createDirectory(at: vldpDir, withIntermediateDirectories: true)
            if !fm.fileExists(atPath: target.path) { try fm.copyItem(at: txt, to: target) }
            if primaryFolder == nil { primaryFolder = stem }
            let zipName = zips.first(where: { ($0.lastPathComponent as NSString).deletingPathExtension.lowercased() == stem.lowercased() })?.lastPathComponent
                ?? primaryZip ?? (stem + ".zip")
            frameFiles.append((stem: stem, url: target, zipName: zipName))
        }
        if let folder = primaryFolder {
            let vldpDir = paths.vldp.appendingPathComponent(folder, isDirectory: true)
            for file in media {
                let target = vldpDir.appendingPathComponent(file.lastPathComponent)
                if !fm.fileExists(atPath: target.path) { try fm.copyItem(at: file, to: target) }
            }
        }
    }

    // MARK: Helpers

    /// Copies a zip unless an identically sized one is already there. Returns true when something was written.
    private static func copyZip(_ src: URL, to dst: URL) -> Bool {
        let fm = FileManager.default
        do {
            if fm.fileExists(atPath: dst.path) {
                let a = (try? fm.attributesOfItem(atPath: src.path)[.size] as? NSNumber)?.int64Value ?? -1
                let b = (try? fm.attributesOfItem(atPath: dst.path)[.size] as? NSNumber)?.int64Value ?? -2
                if a == b { return false }
                try fm.removeItem(at: dst)
            }
            try fm.copyItem(at: src, to: dst)
            return true
        } catch {
            return false
        }
    }

    private static func safeName(_ s: String) -> String {
        let cleaned = s.map { ch -> Character in
            if ch.isLetter || ch.isNumber || ch == "." || ch == "-" || ch == "_" { return ch }
            return "_"
        }
        let result = String(cleaned)
        return result.isEmpty ? "release" : result
    }

    private static func singleSubfolder(of dir: URL) -> URL? {
        let fm = FileManager.default
        let names = ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? []).filter { !$0.hasPrefix(".") && $0 != "__MACOSX" }
        if names.count != 1 { return nil }
        let url = dir.appendingPathComponent(names[0], isDirectory: true)
        var isDir: ObjCBool = false
        if fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue { return url }
        return nil
    }

    private static func slug(_ stem: String) -> String {
        var out = ""
        var lastDash = false
        for ch in stem.lowercased() {
            if ch.isLetter || ch.isNumber {
                out.append(ch)
                lastDash = false
            } else if !lastDash && !out.isEmpty {
                out.append("-")
                lastDash = true
            }
        }
        while out.hasSuffix("-") { out.removeLast() }
        return out.isEmpty ? "game" : out
    }

    private static func makeNewGames(
        frameFiles: [(stem: String, url: URL, zipName: String)],
        knownGames: [Game],
        tag: String
    ) -> [Game] {
        var knownStems = Set<String>()
        var knownIDs = Set<String>()
        for g in knownGames {
            knownIDs.insert(g.id.lowercased())
            knownStems.insert(g.id.lowercased())
            if let l = g.launch {
                knownStems.insert(l.vldpFolder.lowercased())
                knownStems.insert(((l.framefile as NSString).lastPathComponent as NSString).deletingPathExtension.lowercased())
                if let z = l.zlua { knownStems.insert((z as NSString).deletingPathExtension.lowercased()) }
            }
        }

        var result: [Game] = []
        for ff in frameFiles {
            let key = ff.stem.lowercased()
            if knownStems.contains(key) { continue }
            knownStems.insert(key)

            var id = slug(ff.stem)
            while knownIDs.contains(id) { id += "-fan" }
            knownIDs.insert(id)

            let title = ff.stem.replacingOccurrences(of: "_", with: " ")
            var mediaDir: String? = nil
            var files: [String] = []
            if let parsed = try? FramefileParser.parse(url: ff.url) {
                mediaDir = parsed.mediaDirectory
                files = parsed.uniqueFiles
            }
            let launch = LaunchSpec(
                gameType: "singe",
                alternateTypes: [],
                rom: nil,
                vldpFolder: ff.stem,
                framefile: ff.stem + ".txt",
                zlua: ff.zipName,
                script: nil,
                usealt: nil,
                extraArgs: []
            )
            let game = Game(
                id: id,
                workId: id,
                title: title,
                sortTitle: title,
                engine: .singe2,
                category: .fanMade,
                year: nil,
                maker: nil,
                summary: "Fan-made Singe game synced from the hypseus_singe_data release \(tag).",
                origin: "hypseus_singe_data \(tag)",
                launch: launch,
                media: MediaSpec(dir: mediaDir, files: files),
                scriptPackage: ff.zipName,
                controls: "joystick",
                players: 1,
                bezel: nil,
                mameSet: nil,
                historyFile: nil,
                links: [GameLink(label: "Game scripts (hypseus_singe_data)", url: "https://github.com/DirtBagXon/hypseus_singe_data")],
                tags: ["synced"],
                status: nil
            )
            result.append(game)
        }
        return result
    }
}
