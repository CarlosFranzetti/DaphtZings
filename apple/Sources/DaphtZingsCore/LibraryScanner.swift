import Foundation

public enum InstallSource: Hashable, Sendable {
    case hypseusHome
    case emulationStation(root: URL)
    case userPath
}

public enum Availability: Hashable, Sendable {
    case playable
    case missingMedia([String])
    case missingRom(String)
    case missingScript
    case missingFramefile
    case historyOnly
    case notInstalled

    public var isPlayable: Bool {
        if case .playable = self { return true }
        return false
    }

    public var label: String {
        switch self {
        case .playable:
            return "Playable"
        case .missingMedia(let files):
            if files.count == 1 { return "Missing video: \(files[0])" }
            return "Missing \(files.count) video files"
        case .missingRom(let name):
            return "Missing ROM: \(name)"
        case .missingScript:
            return "Missing script"
        case .missingFramefile:
            return "Missing frame file"
        case .historyOnly:
            return "History only"
        case .notInstalled:
            return "Not installed"
        }
    }
}

public struct GameInstall: Hashable, Sendable {
    public var gameID: String
    public var availability: Availability
    public var source: InstallSource
    public var homeDir: URL?          // value for -homedir
    public var framefileURL: URL?
    public var romURL: URL?
    public var zluaURL: URL?
    public var scriptURL: URL?
    public var mediaDirectoryURL: URL?
    /// Non-fatal notes (for example a missing .ogg next to an .m2v).
    public var warnings: [String]

    public init(
        gameID: String,
        availability: Availability,
        source: InstallSource = .hypseusHome,
        homeDir: URL? = nil,
        framefileURL: URL? = nil,
        romURL: URL? = nil,
        zluaURL: URL? = nil,
        scriptURL: URL? = nil,
        mediaDirectoryURL: URL? = nil,
        warnings: [String] = []
    ) {
        self.gameID = gameID
        self.availability = availability
        self.source = source
        self.homeDir = homeDir
        self.framefileURL = framefileURL
        self.romURL = romURL
        self.zluaURL = zluaURL
        self.scriptURL = scriptURL
        self.mediaDirectoryURL = mediaDirectoryURL
        self.warnings = warnings
    }
}

public struct LibraryScanner: Sendable {
    public let paths: LibraryPaths

    public init(paths: LibraryPaths) {
        self.paths = paths
    }

    public func scan(games: [Game]) -> [String: GameInstall] {
        let lister = DirectoryLister()
        var result: [String: GameInstall] = [:]
        for game in games {
            result[game.id] = scanGame(game, lister: lister)
        }
        return result
    }

    // MARK: - Per game

    /// Pieces found on disk for one candidate location.
    private struct Found {
        var framefile: URL?
        var rom: URL?
        var zlua: URL?
        var script: URL?
        var folderExists = false

        var anything: Bool {
            return framefile != nil || rom != nil || zlua != nil || script != nil || folderExists
        }
    }

    private func scanGame(_ game: Game, lister: DirectoryLister) -> GameInstall {
        guard game.engine != .none, let launch = game.launch else {
            return GameInstall(gameID: game.id, availability: .historyOnly, source: .hypseusHome)
        }

        // (a) Hypseus home.
        let homeFound = probeHypseusHome(launch, lister: lister)
        let homeInstall = finish(game: game, launch: launch, found: homeFound,
                                 home: paths.hypseusHome, source: .hypseusHome, lister: lister)
        if homeInstall.availability.isPlayable { return homeInstall }

        var best: GameInstall? = homeFound.anything ? homeInstall : nil

        // (b) External roots.
        for root in paths.externalRoots {
            let (found, home) = probeExternalRoot(root, game: game, launch: launch, lister: lister)
            if !found.anything { continue }
            let install = finish(game: game, launch: launch, found: found, home: home,
                                 source: .emulationStation(root: root), lister: lister)
            if install.availability.isPlayable { return install }
            if best == nil { best = install }
        }

        if let best = best { return best }
        return GameInstall(gameID: game.id, availability: .notInstalled, source: .hypseusHome)
    }

    // MARK: Hypseus home

    private func probeHypseusHome(_ launch: LaunchSpec, lister: DirectoryLister) -> Found {
        var found = Found()
        let home = paths.hypseusHome
        let vldpDir = lister.find(launch.vldpFolder, in: paths.vldp)
        found.folderExists = vldpDir.map { lister.isDirectory($0) } ?? false

        // Frame file: a name containing "/" is relative to the Hypseus home (e.g. vldp/x/x.txt).
        if launch.framefile.contains("/") {
            found.framefile = lister.resolve(launch.framefile, under: home)
        }
        if found.framefile == nil, let dir = vldpDir {
            found.framefile = lister.find(launch.framefile, in: dir)
                ?? lister.find((launch.framefile as NSString).lastPathComponent, in: dir)
        }

        if let rom = launch.rom, !rom.isEmpty {
            found.rom = lister.find(rom, in: paths.roms)
        }
        if let zlua = launch.zlua, !zlua.isEmpty {
            found.zlua = lister.find(zlua, in: paths.roms)
        }
        if let script = launch.script, !script.isEmpty {
            found.script = lister.resolve(script, under: home)
        }
        return found
    }

    // MARK: External (EmuELEC / Batocera / AmberELEC / ES-DE) roots

    /// System folders scanned in every external root (plus the root itself, in case the user pointed at one).
    static let systemFolderNames = ["daphne", "singe", "laserdisc"]
    /// Container suffixes: .daphne/.hypseus/.singe/.ld folders and ES-DE style X.zip *directories*.
    static let containerSuffixes = [".daphne", ".hypseus", ".singe", ".zip", ".ld"]

    private func systemDirectories(of root: URL, lister: DirectoryLister) -> [URL] {
        var dirs: [URL] = []
        for name in LibraryScanner.systemFolderNames {
            if let hit = lister.find(name, in: root), lister.isDirectory(hit) { dirs.append(hit) }
        }
        dirs.append(root)
        return dirs
    }

    private func probeExternalRoot(_ root: URL, game: Game, launch: LaunchSpec, lister: DirectoryLister) -> (Found, URL) {
        let isDaphne = game.engine == .daphne
        let sysDirs = systemDirectories(of: root, lister: lister)
        var found = Found()

        let zluaStem = launch.zlua.map { ($0 as NSString).deletingPathExtension } ?? ""
        let framefileStem = ((launch.framefile as NSString).lastPathComponent as NSString).deletingPathExtension

        var names: [String] = [launch.vldpFolder, zluaStem, framefileStem]
        if launch.gameType != "singe" { names.insert(launch.gameType, at: 0) }
        if isDaphne { names += launch.alternateTypes }
        names = names.filter { !$0.isEmpty }.map { $0.lowercased() }

        // Locate the game container: <name>.daphne / .hypseus / .singe / .ld / .zip directory, or a plain folder.
        var container: URL? = nil
        var containerStem = ""
        var containerSys = sysDirs[0]
        search: for name in names {
            for sys in sysDirs {
                for entry in lister.contents(sys) {
                    let lowerEntry = entry.lowercased()
                    var stem = entry
                    for suffix in LibraryScanner.containerSuffixes where lowerEntry.hasSuffix(suffix) {
                        stem = String(entry.dropLast(suffix.count))
                        break
                    }
                    if stem.lowercased() != name { continue }
                    let url = sys.appendingPathComponent(entry)
                    if lister.isDirectory(url) {
                        container = url
                        containerStem = stem
                        containerSys = sys
                        break search
                    }
                }
            }
        }

        if let folder = container {
            found.folderExists = true
            var candidates = [containerStem + ".txt", (launch.framefile as NSString).lastPathComponent, launch.vldpFolder + ".txt"]
            if let usealt = launch.usealt { candidates.insert(usealt + ".txt", at: 0) }
            for c in candidates {
                if let hit = lister.find(c, in: folder), lister.isFile(hit) {
                    found.framefile = hit
                    break
                }
            }
            if found.framefile == nil {
                found.framefile = lister.firstFile(in: folder, extensions: ["txt"])
            }
            if !isDaphne {
                // <name>.zip inside the container is the Singe zip; <name>.singe is a script.
                var zipNames: [String] = []
                if let z = launch.zlua, !z.isEmpty { zipNames.append(z) }
                zipNames.append(containerStem + ".zip")
                for z in zipNames {
                    if let hit = lister.find(z, in: folder), lister.isFile(hit) {
                        found.zlua = hit
                        break
                    }
                }
                let scriptName = launch.script.map { ($0 as NSString).lastPathComponent }
                for c in [scriptName, containerStem + ".singe", launch.vldpFolder + ".singe"] {
                    guard let c = c else { continue }
                    if let hit = lister.find(c, in: folder), lister.isFile(hit) {
                        found.script = hit
                        break
                    }
                }
                if found.script == nil && found.zlua == nil {
                    found.script = lister.firstFile(in: folder, extensions: ["singe"])
                }
            }
        } else if !isDaphne {
            // zip + txt sitting next to each other in a system folder.
            outer: for sys in sysDirs {
                for c in [launch.vldpFolder + ".txt", (launch.framefile as NSString).lastPathComponent] {
                    if let hit = lister.find(c, in: sys), lister.isFile(hit) {
                        found.framefile = hit
                        containerSys = sys
                        break outer
                    }
                }
            }
        }

        // Board ROM (Daphne): <system>/roms/<rom>.zip, then <root>/roms.
        if isDaphne, let rom = launch.rom, !rom.isEmpty {
            var romDirs: [URL] = []
            for sys in sysDirs {
                if let r = lister.find("roms", in: sys), lister.isDirectory(r) { romDirs.append(r) }
            }
            for dir in romDirs {
                if let hit = lister.find(rom, in: dir), lister.isFile(hit) {
                    found.rom = hit
                    break
                }
            }
        }
        // Singe zip ROM outside a container.
        if !isDaphne, found.zlua == nil, let zlua = launch.zlua, !zlua.isEmpty {
            var dirs: [URL] = sysDirs
            for sys in sysDirs {
                if let r = lister.find("roms", in: sys), lister.isDirectory(r) { dirs.append(r) }
            }
            for dir in dirs {
                if let hit = lister.find(zlua, in: dir), lister.isFile(hit) {
                    found.zlua = hit
                    break
                }
            }
        }
        return (found, containerSys)
    }

    // MARK: Availability

    private func finish(game: Game, launch: LaunchSpec, found: Found, home: URL, source: InstallSource, lister: DirectoryLister) -> GameInstall {
        var install = GameInstall(
            gameID: game.id,
            availability: .notInstalled,
            source: source,
            homeDir: home,
            framefileURL: found.framefile,
            romURL: found.rom,
            zluaURL: found.zlua,
            scriptURL: found.script
        )
        if !found.anything {
            install.homeDir = nil
            return install
        }

        // 1. ROM / script.
        if game.engine == .daphne {
            if let rom = launch.rom, !rom.isEmpty, found.rom == nil {
                install.availability = .missingRom(rom)
                return install
            }
        } else {
            let hasScript = found.script != nil
            let hasZip = found.zlua != nil
            let wantsScript = launch.script != nil
            let wantsZip = (launch.zlua?.isEmpty == false)
            if !wantsScript && !wantsZip {
                if !hasScript {
                    install.availability = .missingScript
                    return install
                }
            } else if !((wantsScript && hasScript) || (wantsZip && hasZip)) {
                if wantsZip, !wantsScript, let zip = launch.zlua {
                    install.availability = .missingRom(zip)
                } else {
                    install.availability = .missingScript
                }
                return install
            }
        }

        // 2. Frame file.
        guard let framefile = found.framefile else {
            install.availability = .missingFramefile
            return install
        }

        // 3. Media listed by the frame file.
        let ffDir = framefile.deletingLastPathComponent()
        guard let parsed = try? FramefileParser.parse(url: framefile) else {
            install.availability = .missingFramefile
            return install
        }
        let mediaBase = lister.resolve(parsed.mediaDirectory, under: ffDir)
            ?? ffDir.appendingPathComponent(parsed.mediaDirectory, isDirectory: true)
        install.mediaDirectoryURL = mediaBase.standardizedFileURL

        var missing: [String] = []
        var warnings: [String] = []
        for file in parsed.uniqueFiles {
            if lister.resolve(file, under: mediaBase) == nil {
                missing.append(file)
                continue
            }
            // The .ogg audio track with the same stem is optional (warn only).
            let stem = (file as NSString).deletingPathExtension
            if lister.resolve(stem + ".ogg", under: mediaBase) == nil {
                warnings.append("No audio track: \(stem).ogg")
            }
        }
        if !FileManager.default.isWritableFile(atPath: mediaBase.path) {
            warnings.append("Media folder is read-only: Hypseus cannot write its .dat index files there.")
        }
        install.warnings = warnings
        if !missing.isEmpty {
            install.availability = .missingMedia(missing)
            return install
        }
        install.availability = .playable
        return install
    }
}
