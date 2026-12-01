import Foundation

/// Where each piece of one game belongs on disk for a given target.
public struct PlacementLayout: Hashable, Sendable {
    public var target: PlacementTarget
    /// Hypseus home for the library; the system folder (`<root>/daphne`) for an external root.
    public var home: URL
    /// Board ROM zips (Daphne).
    public var romsDir: URL
    /// Folder for a Singe script zip.
    public var zipDir: URL
    /// Where the frame file belongs.
    public var framefileURL: URL
    /// Where a loose `.singe` script belongs (nil when the game doesn't use one).
    public var scriptURL: URL?
    /// Where the Singe 2 `Framework` folder belongs.
    public var frameworkDir: URL
    /// Library installs write an absolute media directory when they repair a frame file;
    /// external roots stay relative so the card still works in the console.
    public var mediaLineIsAbsolute: Bool

    public var framefileDir: URL { framefileURL.deletingLastPathComponent() }

    public init(paths: LibraryPaths, game: Game, launch: LaunchSpec, target: PlacementTarget) {
        let lister = DirectoryLister()
        self.target = target
        switch target {
        case .library:
            let home = paths.hypseusHome
            self.home = home
            self.romsDir = paths.roms
            self.zipDir = paths.roms
            let folder = lister.find(launch.vldpFolder, in: paths.vldp)?.lastPathComponent ?? launch.vldpFolder
            if launch.framefile.contains("/") {
                self.framefileURL = lister.resolve(launch.framefile, under: home)?.standardizedFileURL
                    ?? home.appendingPathComponent(launch.framefile).standardizedFileURL
            } else {
                self.framefileURL = paths.vldp
                    .appendingPathComponent(folder, isDirectory: true)
                    .appendingPathComponent(launch.framefile)
            }
            if let script = launch.script, !script.isEmpty {
                self.scriptURL = (lister.resolve(script, under: home) ?? home.appendingPathComponent(script)).standardizedFileURL
            } else {
                self.scriptURL = nil
            }
            self.frameworkDir = lister.find("Framework", in: paths.singe)
                ?? paths.singe.appendingPathComponent("Framework", isDirectory: true)
            self.mediaLineIsAbsolute = true

        case .externalRoot(let root):
            let systemName = game.engine == .daphne ? "daphne" : "singe"
            var system = root.appendingPathComponent(systemName, isDirectory: true)
            if let hit = lister.find(systemName, in: root), lister.isDirectory(hit) { system = hit }
            self.home = system

            // Reuse an existing <name>.daphne style container when there is one.
            var stem = launch.vldpFolder
            var container = system.appendingPathComponent(stem + ".daphne", isDirectory: true)
            for entry in lister.contents(system) {
                let lower = entry.lowercased()
                for suffix in LibraryScanner.containerSuffixes where lower.hasSuffix(suffix) {
                    let candidateStem = String(entry.dropLast(suffix.count))
                    if candidateStem.lowercased() == launch.vldpFolder.lowercased(),
                       lister.isDirectory(system.appendingPathComponent(entry)) {
                        stem = candidateStem
                        container = system.appendingPathComponent(entry, isDirectory: true)
                    }
                    break
                }
            }
            if game.engine == .daphne {
                self.romsDir = lister.find("roms", in: system) ?? system.appendingPathComponent("roms", isDirectory: true)
            } else {
                self.romsDir = container
            }
            self.zipDir = container
            self.framefileURL = container.appendingPathComponent(stem + ".txt")
            if let script = launch.script, !script.isEmpty {
                self.scriptURL = container.appendingPathComponent((script as NSString).lastPathComponent)
            } else {
                self.scriptURL = nil
            }
            self.frameworkDir = system.appendingPathComponent("Framework", isDirectory: true)
            self.mediaLineIsAbsolute = false
        }
    }
}
