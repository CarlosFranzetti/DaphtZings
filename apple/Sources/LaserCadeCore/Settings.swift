import Foundation

public enum AspectMode: String, Codable, Sendable, CaseIterable { case original, force43, preserve, ignore }
public enum Renderer: String, Codable, Sendable, CaseIterable { case automatic, opengl, vulkan }

public struct HypseusSettings: Codable, Hashable, Sendable {
    public var fullscreen = true
    public var windowWidth: Int? = nil
    public var windowHeight: Int? = nil
    public var scaleFactor = 100
    public var shiftX = 0
    public var shiftY = 0
    public var rotate = 0
    public var linearScale = true
    public var scanlines = false
    public var blend = false
    public var luma: Int? = nil
    public var aspect: AspectMode = .original
    public var renderer: Renderer = .automatic
    public var vsync = true
    public var useBezel = true
    public var scorePanel = false
    public var scoreBezel = false
    public var volumeVLDP = 64
    public var volumeNonVLDP = 64
    public var startSilent = false
    public var gamepad = true
    public var manyMouse = false
    public var sindenBorder: Int? = nil
    public var noCrosshair = false
    public var seekFramesPerMs: Double? = nil
    public var minSeekDelay: Int? = nil
    public var blankSearches = false
    public var cheat = false
    public var fastboot = false
    public var extraArguments: [String] = []

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case fullscreen, windowWidth, windowHeight, scaleFactor, shiftX, shiftY, rotate, linearScale
        case scanlines, blend, luma, aspect, renderer, vsync, useBezel, scorePanel, scoreBezel
        case volumeVLDP, volumeNonVLDP, startSilent, gamepad, manyMouse, sindenBorder, noCrosshair
        case seekFramesPerMs, minSeekDelay, blankSearches, cheat, fastboot, extraArguments
    }

    /// Lenient decoding: missing keys keep their defaults, so older settings files keep working.
    public init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        fullscreen = try c.decodeIfPresent(Bool.self, forKey: .fullscreen) ?? fullscreen
        windowWidth = try c.decodeIfPresent(Int.self, forKey: .windowWidth)
        windowHeight = try c.decodeIfPresent(Int.self, forKey: .windowHeight)
        scaleFactor = try c.decodeIfPresent(Int.self, forKey: .scaleFactor) ?? scaleFactor
        shiftX = try c.decodeIfPresent(Int.self, forKey: .shiftX) ?? shiftX
        shiftY = try c.decodeIfPresent(Int.self, forKey: .shiftY) ?? shiftY
        rotate = try c.decodeIfPresent(Int.self, forKey: .rotate) ?? rotate
        linearScale = try c.decodeIfPresent(Bool.self, forKey: .linearScale) ?? linearScale
        scanlines = try c.decodeIfPresent(Bool.self, forKey: .scanlines) ?? scanlines
        blend = try c.decodeIfPresent(Bool.self, forKey: .blend) ?? blend
        luma = try c.decodeIfPresent(Int.self, forKey: .luma)
        aspect = try c.decodeIfPresent(AspectMode.self, forKey: .aspect) ?? aspect
        renderer = try c.decodeIfPresent(Renderer.self, forKey: .renderer) ?? renderer
        vsync = try c.decodeIfPresent(Bool.self, forKey: .vsync) ?? vsync
        useBezel = try c.decodeIfPresent(Bool.self, forKey: .useBezel) ?? useBezel
        scorePanel = try c.decodeIfPresent(Bool.self, forKey: .scorePanel) ?? scorePanel
        scoreBezel = try c.decodeIfPresent(Bool.self, forKey: .scoreBezel) ?? scoreBezel
        volumeVLDP = try c.decodeIfPresent(Int.self, forKey: .volumeVLDP) ?? volumeVLDP
        volumeNonVLDP = try c.decodeIfPresent(Int.self, forKey: .volumeNonVLDP) ?? volumeNonVLDP
        startSilent = try c.decodeIfPresent(Bool.self, forKey: .startSilent) ?? startSilent
        gamepad = try c.decodeIfPresent(Bool.self, forKey: .gamepad) ?? gamepad
        manyMouse = try c.decodeIfPresent(Bool.self, forKey: .manyMouse) ?? manyMouse
        sindenBorder = try c.decodeIfPresent(Int.self, forKey: .sindenBorder)
        noCrosshair = try c.decodeIfPresent(Bool.self, forKey: .noCrosshair) ?? noCrosshair
        seekFramesPerMs = try c.decodeIfPresent(Double.self, forKey: .seekFramesPerMs)
        minSeekDelay = try c.decodeIfPresent(Int.self, forKey: .minSeekDelay)
        blankSearches = try c.decodeIfPresent(Bool.self, forKey: .blankSearches) ?? blankSearches
        cheat = try c.decodeIfPresent(Bool.self, forKey: .cheat) ?? cheat
        fastboot = try c.decodeIfPresent(Bool.self, forKey: .fastboot) ?? fastboot
        extraArguments = try c.decodeIfPresent([String].self, forKey: .extraArguments) ?? extraArguments
    }
}

private struct SettingsFile: Codable {
    var global = HypseusSettings()
    var overrides: [String: HypseusSettings] = [:]

    init() {}

    private enum CodingKeys: String, CodingKey { case global, overrides }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        global = try c.decodeIfPresent(HypseusSettings.self, forKey: .global) ?? HypseusSettings()
        overrides = try c.decodeIfPresent([String: HypseusSettings].self, forKey: .overrides) ?? [:]
    }
}

private let settingsFileLock = NSLock()

public struct SettingsStore: Sendable {
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    public var fileURL: URL { directory.appendingPathComponent("settings.json") }

    public func global() -> HypseusSettings {
        return load().global
    }

    public func setGlobal(_ s: HypseusSettings) throws {
        settingsFileLock.lock()
        defer { settingsFileLock.unlock() }
        var file = loadUnlocked()
        file.global = s
        try save(file)
    }

    public func override(for gameID: String) -> HypseusSettings? {
        return load().overrides[gameID]
    }

    public func setOverride(_ s: HypseusSettings?, for gameID: String) throws {
        settingsFileLock.lock()
        defer { settingsFileLock.unlock() }
        var file = loadUnlocked()
        file.overrides[gameID] = s
        try save(file)
    }

    public func effective(for gameID: String) -> HypseusSettings {
        let file = load()
        return file.overrides[gameID] ?? file.global
    }

    // MARK: Storage

    private func load() -> SettingsFile {
        settingsFileLock.lock()
        defer { settingsFileLock.unlock() }
        return loadUnlocked()
    }

    private func loadUnlocked() -> SettingsFile {
        guard let data = try? Data(contentsOf: fileURL),
              let file = try? JSONDecoder().decode(SettingsFile.self, from: data) else {
            return SettingsFile()
        }
        return file
    }

    private func save(_ file: SettingsFile) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(file)
        try data.write(to: fileURL, options: .atomic)
    }
}
