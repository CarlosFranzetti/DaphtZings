import Foundation

public struct ImportReport: Sendable {
    public var imported: [(gameID: String?, file: String)]
    public var unmatched: [String]
    public var messages: [String]

    public init(
        imported: [(gameID: String?, file: String)] = [],
        unmatched: [String] = [],
        messages: [String] = []
    ) {
        self.imported = imported
        self.unmatched = unmatched
        self.messages = messages
    }
}

public struct ImportService: Sendable {
    public enum Mode: Sendable, Hashable { case copy, move, symlink }

    public let paths: LibraryPaths
    public let games: [Game]

    public init(paths: LibraryPaths, games: [Game]) {
        self.paths = paths
        self.games = games
    }

    public func importItems(_ urls: [URL], mode: Mode) throws -> ImportReport {
        try paths.createDirectories()
        let session = ImportSession(paths: paths, games: games)
        defer { session.cleanup() }
        session.processAll(urls, mode: mode, depth: 0, inRompack: false)
        return ImportReport(imported: session.imported, unmatched: session.unmatched, messages: session.messages)
    }
}

// MARK: - Session (single-threaded, per call)

private final class ImportSession {
    let paths: LibraryPaths
    let games: [Game]
    let fm = FileManager.default

    var imported: [(gameID: String?, file: String)] = []
    var unmatched: [String] = []
    var messages: [String] = []
    private var tempDirs: [URL] = []
    private var mediaIndex: [String: (dst: URL, folder: String)]? = nil

    init(paths: LibraryPaths, games: [Game]) {
        self.paths = paths
        self.games = games
    }

    func cleanup() {
        for dir in tempDirs {
            try? fm.removeItem(at: dir)
        }
        tempDirs.removeAll()
    }

    // MARK: Dispatch

    private func isDir(_ url: URL) -> Bool {
        var d: ObjCBool = false
        return fm.fileExists(atPath: url.path, isDirectory: &d) && d.boolValue
    }

    private func rank(_ url: URL) -> Int {
        if isDir(url) { return 1 }
        switch url.pathExtension.lowercased() {
        case "txt": return 0
        case "zip": return 1
        case "m2v", "ogg": return 3
        default: return 2
        }
    }

    func processAll(_ urls: [URL], mode: ImportService.Mode, depth: Int, inRompack: Bool) {
        let ordered = urls.sorted { a, b in
            let ra = rank(a)
            let rb = rank(b)
            if ra != rb { return ra < rb }
            return a.lastPathComponent < b.lastPathComponent
        }
        for url in ordered {
            process(url, mode: mode, depth: depth, inRompack: inRompack)
        }
    }

    private func process(_ url: URL, mode: ImportService.Mode, depth: Int, inRompack: Bool) {
        let name = url.lastPathComponent
        if name.hasPrefix(".") || name == "__MACOSX" { return }
        guard fm.fileExists(atPath: url.path) else {
            unmatched.append("\(name) (not found)")
            return
        }
        let ext = url.pathExtension.lowercased()

        if isDir(url) {
            if ext == "daphne" || ext == "hypseus" {
                importGameFolder(url, mode: mode)
                return
            }
            if depth >= 8 {
                messages.append("Folder nested too deeply, skipped: \(name)")
                return
            }
            let children = (try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
            processAll(children, mode: mode, depth: depth + 1, inRompack: inRompack)
            return
        }

        switch ext {
        case "zip": importZip(url, mode: mode, inRompack: inRompack)
        case "txt": importFrameFile(url, mode: mode, inRompack: inRompack)
        case "m2v", "ogg": importMedia(url, mode: mode)
        case "singe": importSingeScript(url, mode: mode)
        default:
            if !inRompack { unmatched.append(name) }
        }
    }

    // MARK: Matching

    private func lower(_ s: String?) -> String { return (s ?? "").lowercased() }

    private func gameForRomZip(_ fileName: String) -> Game? {
        let name = fileName.lowercased()
        let stem = (name as NSString).deletingPathExtension
        for g in games {
            guard let l = g.launch, g.engine == .daphne else { continue }
            if lower(l.gameType) == stem || lower(l.rom) == name { return g }
            if l.alternateTypes.contains(where: { $0.lowercased() == stem }) { return g }
        }
        for g in games {
            guard let l = g.launch else { continue }
            if let z = l.zlua, z.lowercased() == name { return g }
        }
        for g in games {
            if let p = g.scriptPackage, p.lowercased() == name { return g }
        }
        return nil
    }

    private func gameForFrameFile(_ fileName: String) -> Game? {
        let name = fileName.lowercased()
        let stem = (name as NSString).deletingPathExtension
        for g in games {
            guard let l = g.launch else { continue }
            if ((l.framefile as NSString).lastPathComponent).lowercased() == name { return g }
        }
        for g in games {
            guard let l = g.launch else { continue }
            if l.vldpFolder.lowercased() == stem { return g }
        }
        return nil
    }

    private func gameForFolderName(_ folderName: String) -> Game? {
        let name = folderName.lowercased()
        for g in games {
            guard let l = g.launch else { continue }
            if l.vldpFolder.lowercased() == name { return g }
            if g.engine == .daphne && l.gameType.lowercased() == name { return g }
            if let z = l.zlua, (z as NSString).deletingPathExtension.lowercased() == name { return g }
        }
        return nil
    }

    private func gameForVLDPFolder(_ folder: String) -> Game? {
        let name = folder.lowercased()
        for g in games {
            guard let l = g.launch else { continue }
            if l.vldpFolder.lowercased() == name { return g }
        }
        return nil
    }

    // MARK: Zips

    private func importZip(_ url: URL, mode: ImportService.Mode, inRompack: Bool) {
        let name = url.lastPathComponent
        if !inRompack && name.lowercased().contains("_rompack") {
            importRompack(url)
            return
        }
        let dst = paths.roms.appendingPathComponent(name)
        if let game = gameForRomZip(name) {
            transfer(url, to: dst, mode: mode, gameID: game.id)
            return
        }
        if zipLooksLikeSinge(url) || inRompack {
            transfer(url, to: dst, mode: mode, gameID: nil)
            return
        }
        unmatched.append(name)
    }

    private func zipLooksLikeSinge(_ url: URL) -> Bool {
        guard let names = ZipDirectory.entryNames(at: url) else { return false }
        for entry in names {
            let l = entry.lowercased()
            if l.hasPrefix("singe/") || l.contains("/singe/") || l.hasSuffix(".singe") { return true }
        }
        return false
    }

    private func importRompack(_ url: URL) {
        let name = url.lastPathComponent
        let tmp = fm.temporaryDirectory.appendingPathComponent("daphtzings-rompack-\(UUID().uuidString)", isDirectory: true)
        do {
            try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
            tempDirs.append(tmp)
            try runTool("/usr/bin/ditto", ["-x", "-k", url.path, tmp.path])
        } catch {
            messages.append("Could not extract \(name): \(error.localizedDescription)")
            unmatched.append(name)
            return
        }
        messages.append("Extracted rompack \(name)")
        let children = (try? fm.contentsOfDirectory(at: tmp, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        // Extracted files are throwaway, so always move them into the library.
        processAll(children, mode: .move, depth: 1, inRompack: true)
    }

    // MARK: Frame files, media, scripts

    private func looksLikeFrameFile(_ url: URL) -> Bool {
        guard let ff = try? FramefileParser.parse(url: url) else { return false }
        return ff.entries.contains { $0.file.lowercased().hasSuffix(".m2v") }
    }

    private func importFrameFile(_ url: URL, mode: ImportService.Mode, inRompack: Bool) {
        let name = url.lastPathComponent
        guard looksLikeFrameFile(url) else {
            if !inRompack { unmatched.append("\(name) (not a frame file)") }
            return
        }
        let stem = (name as NSString).deletingPathExtension
        var folder = stem
        var gameID: String? = nil
        if let g = gameForFrameFile(name), let l = g.launch {
            folder = l.vldpFolder
            gameID = g.id
        }
        let dst = paths.vldp.appendingPathComponent(folder, isDirectory: true).appendingPathComponent(name)
        transfer(url, to: dst, mode: mode, gameID: gameID)
        mediaIndex = nil
    }

    private func buildMediaIndex() -> [String: (dst: URL, folder: String)] {
        if let index = mediaIndex { return index }
        var index: [String: (dst: URL, folder: String)] = [:]
        let folders = (try? fm.contentsOfDirectory(atPath: paths.vldp.path))?.sorted() ?? []
        for folderName in folders {
            let folderURL = paths.vldp.appendingPathComponent(folderName, isDirectory: true)
            guard isDir(folderURL) else { continue }
            let files = (try? fm.contentsOfDirectory(atPath: folderURL.path))?.sorted() ?? []
            for f in files where f.lowercased().hasSuffix(".txt") {
                let ffURL = folderURL.appendingPathComponent(f)
                guard let parsed = try? FramefileParser.parse(url: ffURL) else { continue }
                let mediaBase = folderURL.appendingPathComponent(parsed.mediaDirectory).standardized
                for file in parsed.uniqueFiles {
                    let dst = mediaBase.appendingPathComponent(file).standardized
                    let key = (file as NSString).lastPathComponent.lowercased()
                    if index[key] == nil { index[key] = (dst: dst, folder: folderName) }
                    let oggName = ((file as NSString).deletingPathExtension) + ".ogg"
                    let oggKey = (oggName as NSString).lastPathComponent.lowercased()
                    if index[oggKey] == nil {
                        index[oggKey] = (dst: mediaBase.appendingPathComponent(oggName).standardized, folder: folderName)
                    }
                }
            }
        }
        mediaIndex = index
        return index
    }

    private func importMedia(_ url: URL, mode: ImportService.Mode) {
        let name = url.lastPathComponent
        let index = buildMediaIndex()
        if let hit = index[name.lowercased()] {
            let gameID = gameForVLDPFolder(hit.folder)?.id
            transfer(url, to: hit.dst, mode: mode, gameID: gameID)
            return
        }
        let stem = (name as NSString).deletingPathExtension
        let dst = paths.vldp.appendingPathComponent(stem, isDirectory: true).appendingPathComponent(name)
        transfer(url, to: dst, mode: mode, gameID: gameForVLDPFolder(stem)?.id)
    }

    private func importSingeScript(_ url: URL, mode: ImportService.Mode) {
        let name = url.lastPathComponent
        for g in games {
            guard let l = g.launch, let script = l.script else { continue }
            if (script as NSString).lastPathComponent.lowercased() == name.lowercased() {
                let dst = paths.hypseusHome.appendingPathComponent(script)
                transfer(url, to: dst, mode: mode, gameID: g.id)
                return
            }
        }
        let stem = (name as NSString).deletingPathExtension
        let dst = paths.singe.appendingPathComponent(stem, isDirectory: true).appendingPathComponent(name)
        transfer(url, to: dst, mode: mode, gameID: nil)
    }

    // MARK: .daphne / .hypseus folders

    private func importGameFolder(_ folder: URL, mode: ImportService.Mode) {
        let name = folder.deletingPathExtension().lastPathComponent
        let game = gameForFolderName(name)
        let gameID = game?.id
        let vldpName = game?.launch?.vldpFolder ?? name
        let vldpDest = paths.vldp.appendingPathComponent(vldpName, isDirectory: true)
        let children = ((try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? [])
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        let hasSingeScript = children.contains { !isDir($0) && $0.pathExtension.lowercased() == "singe" }

        for child in children {
            let childName = child.lastPathComponent
            if isDir(child) && childName.lowercased() == "roms" {
                let romChildren = (try? fm.contentsOfDirectory(at: child, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
                for rc in romChildren {
                    transferTree(rc, to: paths.roms.appendingPathComponent(rc.lastPathComponent), mode: mode, gameID: gameID)
                }
                continue
            }
            if hasSingeScript && belongsToSingeFolder(child) {
                let dst = paths.singe.appendingPathComponent(name, isDirectory: true).appendingPathComponent(childName)
                transferTree(child, to: dst, mode: mode, gameID: gameID)
            } else {
                transferTree(child, to: vldpDest.appendingPathComponent(childName), mode: mode, gameID: gameID)
            }
        }
        mediaIndex = nil
    }

    private func belongsToSingeFolder(_ url: URL) -> Bool {
        if isDir(url) { return !containsMedia(url, depth: 0) }
        let ext = url.pathExtension.lowercased()
        return !["txt", "m2v", "ogg", "commands"].contains(ext)
    }

    private func containsMedia(_ dir: URL, depth: Int) -> Bool {
        if depth > 4 { return false }
        let children = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        for child in children {
            if isDir(child) {
                if containsMedia(child, depth: depth + 1) { return true }
            } else {
                let ext = child.pathExtension.lowercased()
                if ext == "m2v" || ext == "ogg" { return true }
            }
        }
        return false
    }

    // MARK: Transfer

    private func relativeDescription(_ url: URL) -> String {
        let home = paths.hypseusHome.path
        let p = url.path
        if p.hasPrefix(home + "/") { return String(p.dropFirst(home.count + 1)) }
        return url.lastPathComponent
    }

    private func transferTree(_ src: URL, to dst: URL, mode: ImportService.Mode, gameID: String?) {
        if isDir(src) {
            do {
                try fm.createDirectory(at: dst, withIntermediateDirectories: true)
            } catch {
                messages.append("Failed to create \(relativeDescription(dst)): \(error.localizedDescription)")
                return
            }
            let children = (try? fm.contentsOfDirectory(at: src, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
            for child in children {
                transferTree(child, to: dst.appendingPathComponent(child.lastPathComponent), mode: mode, gameID: gameID)
            }
        } else {
            transfer(src, to: dst, mode: mode, gameID: gameID)
        }
    }

    @discardableResult
    private func transfer(_ src: URL, to dst: URL, mode: ImportService.Mode, gameID: String?) -> Bool {
        let srcPath = src.resolvingSymlinksInPath().standardizedFileURL.path
        let dstPath = dst.resolvingSymlinksInPath().standardizedFileURL.path
        if srcPath == dstPath {
            messages.append("Already in library: \(relativeDescription(dst))")
            return false
        }
        let isLink = (try? fm.destinationOfSymbolicLink(atPath: dst.path)) != nil
        if fm.fileExists(atPath: dst.path) || isLink {
            messages.append("Skipped (already exists, not overwritten): \(relativeDescription(dst))")
            return false
        }
        do {
            try fm.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
            switch mode {
            case .copy: try fm.copyItem(at: src, to: dst)
            case .move: try fm.moveItem(at: src, to: dst)
            case .symlink: try fm.createSymbolicLink(at: dst, withDestinationURL: src)
            }
        } catch {
            messages.append("Failed to import \(src.lastPathComponent): \(error.localizedDescription)")
            return false
        }
        imported.append((gameID: gameID, file: relativeDescription(dst)))
        return true
    }
}
