import Foundation

public enum LaunchError: Error, Sendable {
    case notPlayable(Availability)
    case hypseusNotFound
    case missing(String)
}

extension LaunchError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .notPlayable(let availability):
            return "This game can't be played yet: \(availability.label)."
        case .hypseusNotFound:
            return "Hypseus was not found. Build it with scripts/build-hypseus.sh or install it, then try again."
        case .missing(let what):
            return "Missing \(what)."
        }
    }
}

public struct LaunchCommandBuilder: Sendable {
    public let paths: LibraryPaths

    public init(paths: LibraryPaths) {
        self.paths = paths
    }

    /// Builds the Hypseus argument list (without the executable).
    /// Daphne: `[gameType, "vldp", "-framefile", ff, "-homedir", home, ...]`.
    /// Singe zip: `["singe", "vldp", "-zlua", zip, ("-usealt", alt)?, "-framefile", ff, "-homedir", home, ...]`.
    /// Singe folder: `["singe", "vldp", "-script", path, "-framefile", ff, "-homedir", home, ...]`.
    /// -zlua/-script/-framefile are always absolute (Hypseus does not resolve them via -homedir).
    /// Run Hypseus with the working directory set to `install.homeDir` (Singe scripts use a relative BASEDIR).
    public func arguments(for game: Game, install: GameInstall, settings: HypseusSettings) throws -> [String] {
        guard install.availability.isPlayable else {
            throw LaunchError.notPlayable(install.availability)
        }
        guard let launch = game.launch else { throw LaunchError.missing("launch information") }
        guard let framefile = install.framefileURL else { throw LaunchError.missing("frame file") }
        guard let home = install.homeDir else { throw LaunchError.missing("Hypseus home directory") }

        var args: [String] = [launch.gameType, "vldp"]

        let isSinge = game.engine == .singe || game.engine == .singe2 || launch.gameType == "singe"
        if isSinge {
            if launch.script != nil, let script = install.scriptURL {
                args += ["-script", script.path]
            } else if let zlua = install.zluaURL {
                args += ["-zlua", zlua.path]
                if let alt = launch.usealt, !alt.isEmpty {
                    args += ["-usealt", alt]
                }
            } else if let script = install.scriptURL {
                args += ["-script", script.path]
            } else {
                throw LaunchError.missing("Singe script")
            }
        }

        args += ["-framefile", framefile.path]
        args += ["-homedir", home.path]
        // Board ROMs outside <home>/roms (external libraries): point Hypseus at them explicitly.
        if let rom = install.romURL {
            let romDir = rom.deletingLastPathComponent().standardizedFileURL.path
            if romDir != home.appendingPathComponent("roms").standardizedFileURL.path {
                args += ["-romdir", romDir]
            }
        }

        // Settings.
        let extras = launch.extraArgs + settings.extraArguments

        if settings.fullscreen {
            args.append("-fullscreen")
        } else {
            if let w = settings.windowWidth, w > 0 { args += ["-x", String(w)] }
            if let h = settings.windowHeight, h > 0 { args += ["-y", String(h)] }
        }
        if settings.scaleFactor != 100 {
            args += ["-scalefactor", String(clamp(settings.scaleFactor, 25, 100))]
        }
        if settings.shiftX != 0 { args += ["-shiftx", String(clamp(settings.shiftX, -100, 100))] }
        if settings.shiftY != 0 { args += ["-shifty", String(clamp(settings.shiftY, -100, 100))] }
        if settings.rotate != 0 {
            let normalized = ((settings.rotate % 360) + 360) % 360
            if normalized != 0 { args += ["-rotate", String(normalized)] }
        }
        if settings.linearScale { args.append("-linear_scale") }
        if settings.scanlines { args.append("-scanlines") }
        if settings.blend { args.append("-blend") }
        if let luma = settings.luma { args += ["-luma", String(clamp(luma, 0, 8))] }

        switch settings.aspect {
        case .original: break
        case .force43: args.append("-force_aspect_ratio")
        case .preserve: args.append("-preserve_aspect_ratio")
        case .ignore: args.append("-ignore_aspect_ratio")
        }

        switch settings.renderer {
        case .automatic: break
        case .opengl: args.append("-opengl")
        case .vulkan: args.append("-vulkan")
        }
        if !settings.vsync { args.append("-novsync") }

        if settings.useBezel, let bezel = bezelArguments(for: game, launch: launch, home: home) {
            args += bezel
        }
        if settings.scorePanel { args.append("-scorepanel") }
        if settings.scoreBezel { args.append("-scorebezel") }

        // Hypseus defaults both volumes to the maximum (64); only emit when changed.
        if settings.volumeVLDP != 64 { args += ["-volume_vldp", String(clamp(settings.volumeVLDP, 0, 64))] }
        if settings.volumeNonVLDP != 64 { args += ["-volume_nonvldp", String(clamp(settings.volumeNonVLDP, 0, 64))] }
        if settings.startSilent { args.append("-startsilent") }

        if settings.gamepad { args.append("-gamepad") }
        if settings.manyMouse && !extras.contains("-manymouse") { args.append("-manymouse") }
        if let border = settings.sindenBorder {
            // Hypseus reads the colour as a single character: w, r, g, b or x.
            args += ["-border", String(clamp(border, 1, 10)), "w"]
        }
        if settings.noCrosshair { args.append("-nocrosshair") }

        if let seek = settings.seekFramesPerMs {
            args += ["-seek_frames_per_ms", formatDouble(min(max(seek, 12.0), 600.0))]
        }
        if let minSeek = settings.minSeekDelay, minSeek >= 0 {
            args += ["-min_seek_delay", String(minSeek)]
        }
        if settings.blankSearches { args.append("-blank_searches") }
        if settings.cheat { args.append("-cheat") }
        if settings.fastboot { args.append("-fastboot") }

        args += launch.extraArgs
        args += settings.extraArguments
        return args
    }

    // MARK: Helpers

    private func clamp(_ value: Int, _ low: Int, _ high: Int) -> Int {
        return min(max(value, low), high)
    }

    private func formatDouble(_ value: Double) -> String {
        if value == value.rounded() && abs(value) < 1_000_000 {
            return String(Int(value))
        }
        return String(value)
    }

    /// `-bezel <file> -bezeldir <absolute dir>` if the bezel exists. Hypseus looks for -bezel in a cwd-relative
    /// `bezels` folder, so the directory is always passed explicitly. Names must match [A-Za-z0-9_-/]+.png.
    private func bezelArguments(for game: Game, launch: LaunchSpec, home: URL) -> [String]? {
        var name = game.bezel ?? launch.gameType
        if name.isEmpty { return nil }
        if (name as NSString).pathExtension.isEmpty { name += ".png" }
        let lister = DirectoryLister()
        let dirs = [home.appendingPathComponent("bezels", isDirectory: true), paths.bezels]
        for dir in dirs {
            guard let hit = lister.find(name, in: dir), lister.isFile(hit) else { continue }
            let file = hit.lastPathComponent
            guard LaunchCommandBuilder.isSafeBezelName(file),
                  LaunchCommandBuilder.isSafePath(dir.standardizedFileURL.path) else { continue }
            return ["-bezel", file, "-bezeldir", dir.standardizedFileURL.path]
        }
        return nil
    }

    /// [A-Za-z0-9_-/]+ followed by .png (a dot-free stem).
    static func isSafeBezelName(_ name: String) -> Bool {
        guard name.lowercased().hasSuffix(".png") else { return false }
        let stem = String(name.dropLast(4))
        return !stem.isEmpty && stem.unicodeScalars.allSatisfy { isAlnum($0) || $0 == "_" || $0 == "-" || $0 == "/" }
    }

    /// Hypseus' safe_dir(): [A-Za-z0-9/._-] only.
    static func isSafePath(_ path: String) -> Bool {
        return path.unicodeScalars.allSatisfy { isAlnum($0) || $0 == "/" || $0 == "." || $0 == "-" || $0 == "_" }
    }

    private static func isAlnum(_ s: Unicode.Scalar) -> Bool {
        return (s.value >= 48 && s.value <= 57) || (s.value >= 65 && s.value <= 90) || (s.value >= 97 && s.value <= 122)
    }
}
