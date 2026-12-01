import Foundation

public struct LibraryPaths: Codable, Hashable, Sendable {
    public var root: URL
    public var externalRoots: [URL]

    public init(root: URL, externalRoots: [URL] = []) {
        self.root = root
        self.externalRoots = externalRoots
    }

    /// Hypseus home (`-homedir`): `roms/ vldp/ singe/ bezels/ ram/ fonts/ pics/ sound/ midi/`.
    public var hypseusHome: URL { root.appendingPathComponent("hypseus", isDirectory: true) }
    public var roms: URL { hypseusHome.appendingPathComponent("roms", isDirectory: true) }
    public var vldp: URL { hypseusHome.appendingPathComponent("vldp", isDirectory: true) }
    public var singe: URL { hypseusHome.appendingPathComponent("singe", isDirectory: true) }
    public var bezels: URL { hypseusHome.appendingPathComponent("bezels", isDirectory: true) }
    public var artwork: URL { root.appendingPathComponent("artwork", isDirectory: true) }
    public var scripts: URL { root.appendingPathComponent("scripts", isDirectory: true) }
    public var bin: URL { root.appendingPathComponent("bin", isDirectory: true) }

    /// `~/DaphtZings/external.json`: a JSON array of folder paths (extra library roots).
    public var externalConfigURL: URL { root.appendingPathComponent("external.json") }

    public static var `default`: LibraryPaths {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return LibraryPaths(root: home.appendingPathComponent("DaphtZings", isDirectory: true))
    }

    public func createDirectories() throws {
        let fm = FileManager.default
        let home = hypseusHome
        var dirs: [URL] = [root, home, roms, vldp, singe, bezels, artwork, scripts, bin]
        for name in ["ram", "fonts", "pics", "sound", "midi"] {
            dirs.append(home.appendingPathComponent(name, isDirectory: true))
        }
        for dir in dirs {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }

    // MARK: - Additions (not part of the original contract)

    /// Loads `root/external.json` (array of path strings, or `{"roots": [...]}`) into `externalRoots`.
    public static func load(root: URL) -> LibraryPaths {
        var paths = LibraryPaths(root: root)
        guard let data = try? Data(contentsOf: paths.externalConfigURL),
              let object = try? JSONSerialization.jsonObject(with: data) else {
            return paths
        }
        var strings: [String] = []
        if let array = object as? [String] {
            strings = array
        } else if let dict = object as? [String: Any], let array = dict["roots"] as? [String] {
            strings = array
        }
        paths.externalRoots = strings.map { raw in
            let expanded = (raw as NSString).expandingTildeInPath
            return URL(fileURLWithPath: expanded, isDirectory: true)
        }
        return paths
    }

    /// Writes `externalRoots` to `external.json`.
    public func saveExternalRoots() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let strings = externalRoots.map { $0.path }
        let data = try JSONSerialization.data(withJSONObject: strings, options: [.prettyPrinted])
        try data.write(to: externalConfigURL, options: .atomic)
    }
}
