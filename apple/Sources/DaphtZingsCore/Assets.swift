import Foundation

public struct GameAssets: Hashable, Sendable {
    public var boxart: URL?
    public var marquee: URL?
    public var snap: URL?
    public var title: URL?
    public var fanart: URL?
    public var logo: URL?
    public var bezel: URL?
    public var previewVideo: URL?
    /// `artwork/<id>/cpanel.*` (control panel art).
    public var controlPanel: URL?
    /// `artwork/<id>/cabinet.*` (cabinet photo).
    public var cabinet: URL?
    /// `artwork/<id>/box3d.*` (LaunchBox "Box - 3D").
    public var box3D: URL?
    /// `artwork/<id>/banner.*`.
    public var banner: URL?
    /// `artwork/<id>/background.*`, falling back to `fanart`: the full-screen backdrop.
    public var background: URL?
    /// `artwork/<id>/flyerback.*` (back of the advertisement flyer).
    public var flyerBack: URL?
    /// `artwork/<id>/circuit.*` (arcade circuit board).
    public var circuitBoard: URL?
    /// `artwork/<id>/controls.*` (arcade controls information card).
    public var controlsInfo: URL?
    /// `artwork/<id>/gallery/NN.*`, sorted by file name.
    public var gallery: [URL]

    public init(
        boxart: URL? = nil,
        marquee: URL? = nil,
        snap: URL? = nil,
        title: URL? = nil,
        fanart: URL? = nil,
        logo: URL? = nil,
        bezel: URL? = nil,
        previewVideo: URL? = nil,
        controlPanel: URL? = nil,
        cabinet: URL? = nil,
        box3D: URL? = nil,
        banner: URL? = nil,
        background: URL? = nil,
        flyerBack: URL? = nil,
        circuitBoard: URL? = nil,
        controlsInfo: URL? = nil,
        gallery: [URL] = []
    ) {
        self.boxart = boxart
        self.marquee = marquee
        self.snap = snap
        self.title = title
        self.fanart = fanart
        self.logo = logo
        self.bezel = bezel
        self.previewVideo = previewVideo
        self.controlPanel = controlPanel
        self.cabinet = cabinet
        self.box3D = box3D
        self.banner = banner
        self.background = background
        self.flyerBack = flyerBack
        self.circuitBoard = circuitBoard
        self.controlsInfo = controlsInfo
        self.gallery = gallery
    }

    public var isEmpty: Bool {
        return boxart == nil && marquee == nil && snap == nil && title == nil
            && fanart == nil && logo == nil && bezel == nil && previewVideo == nil
            && controlPanel == nil && cabinet == nil
            && box3D == nil && banner == nil && background == nil && flyerBack == nil
            && circuitBoard == nil && controlsInfo == nil && gallery.isEmpty
    }
}

public struct ESGameEntry: Hashable, Sendable {
    public var path: String?
    public var name: String?
    public var desc: String?
    public var image: String?
    public var marquee: String?
    public var thumbnail: String?
    public var video: String?
    public var fanart: String?
    public var developer: String?
    public var publisher: String?
    public var genre: String?
    public var releasedate: String?
    public var players: String?

    public init(
        path: String? = nil, name: String? = nil, desc: String? = nil, image: String? = nil,
        marquee: String? = nil, thumbnail: String? = nil, video: String? = nil, fanart: String? = nil,
        developer: String? = nil, publisher: String? = nil, genre: String? = nil,
        releasedate: String? = nil, players: String? = nil
    ) {
        self.path = path
        self.name = name
        self.desc = desc
        self.image = image
        self.marquee = marquee
        self.thumbnail = thumbnail
        self.video = video
        self.fanart = fanart
        self.developer = developer
        self.publisher = publisher
        self.genre = genre
        self.releasedate = releasedate
        self.players = players
    }
}

// MARK: - gamelist.xml

public enum GamelistParser {
    public static func parse(url: URL) throws -> [ESGameEntry] {
        let data = try Data(contentsOf: url)
        return try parse(data: data)
    }

    public static func parse(data: Data) throws -> [ESGameEntry] {
        let delegate = GamelistXMLDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        if !parser.parse() {
            if let error = parser.parserError { throw error }
            throw GamelistError.invalidXML
        }
        return delegate.entries
    }
}

public enum GamelistError: Error, Sendable {
    case invalidXML
}

private final class GamelistXMLDelegate: NSObject, XMLParserDelegate {
    var entries: [ESGameEntry] = []
    private var current: ESGameEntry? = nil
    private var text = ""

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String]) {
        if elementName == "game" {
            current = ESGameEntry()
        }
        text = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        text += String(decoding: CDATABlock, as: UTF8.self)
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?) {
        defer { text = "" }
        guard var entry = current else { return }
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch elementName {
        case "game":
            entries.append(entry)
            current = nil
            return
        case "path": entry.path = value
        case "name": entry.name = value
        case "desc": entry.desc = value
        case "image": entry.image = value
        case "marquee": entry.marquee = value
        case "thumbnail": entry.thumbnail = value
        case "video": entry.video = value
        case "fanart": entry.fanart = value
        case "developer": entry.developer = value
        case "publisher": entry.publisher = value
        case "genre": entry.genre = value
        case "releasedate": entry.releasedate = value
        case "players": entry.players = value
        default: return
        }
        current = entry
    }
}

// MARK: - libretro thumbnails

public enum LibretroThumbnails {
    private static let illegal: Set<Character> = ["&", "*", "/", ":", "`", "<", ">", "?", "\\", "|"]

    /// libretro replaces `&*/:`<>?\|` in playlist titles with `_` when naming thumbnails.
    public static func sanitize(_ title: String) -> String {
        return String(title.map { illegal.contains($0) ? "_" : $0 })
    }
}

// MARK: - Resolver

private final class AssetCache: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String: GameAssets] = [:]

    func get(_ id: String) -> GameAssets? {
        lock.lock()
        defer { lock.unlock() }
        return storage[id]
    }

    func set(_ id: String, _ value: GameAssets) {
        lock.lock()
        defer { lock.unlock() }
        storage[id] = value
    }

    func clear(_ id: String?) {
        lock.lock()
        defer { lock.unlock() }
        if let id = id { storage[id] = nil } else { storage.removeAll() }
    }
}

public struct AssetResolver: Sendable {
    public let paths: LibraryPaths
    private let cache = AssetCache()

    public init(paths: LibraryPaths) {
        self.paths = paths
    }

    /// Order: user overrides, gamelist.xml, ES-DE downloaded_media, libretro thumbnails, bezels.
    /// Results are cached in memory; call `invalidate()` after artwork changes.
    public func assets(for game: Game) -> GameAssets {
        if let hit = cache.get(game.id) { return hit }
        let result = resolve(game)
        cache.set(game.id, result)
        return result
    }

    public func invalidate() { cache.clear(nil) }
    public func invalidate(gameID: String) { cache.clear(gameID) }

    // MARK: Resolution

    private static let imageExtensions = ["png", "jpg", "jpeg", "webp"]
    private static let imageExtensionSet: Set<String> = ["png", "jpg", "jpeg", "webp", "gif"]
    private static let videoExtensions = ["mp4", "mov", "m4v"]
    private static let videoExtensionSet: Set<String> = ["mp4", "mov", "m4v", "mkv", "avi", "webm"]

    private func resolve(_ game: Game) -> GameAssets {
        let lister = DirectoryLister()
        var assets = GameAssets()

        applyOverrides(game, into: &assets, lister: lister)
        let names = candidateNames(for: game)
        for root in paths.externalRoots {
            applyGamelists(root: root, game: game, names: names, into: &assets, lister: lister)
            applyESDEMedia(root: root, names: names, into: &assets, lister: lister)
            applyLibretro(root: root, game: game, into: &assets, lister: lister)
        }
        applyBezel(game, into: &assets, lister: lister)
        if assets.background == nil { assets.background = assets.fanart }
        return assets
    }

    /// Names a game may be filed under in external libraries.
    private func candidateNames(for game: Game) -> [String] {
        var out: [String] = []
        func add(_ s: String?) {
            guard let s = s, !s.isEmpty else { return }
            if !out.contains(where: { $0.lowercased() == s.lowercased() }) { out.append(s) }
        }
        if let l = game.launch {
            if l.gameType != "singe" { add(l.gameType) }
            add(l.vldpFolder)
            if let z = l.zlua { add((z as NSString).deletingPathExtension) }
            add(((l.framefile as NSString).lastPathComponent as NSString).deletingPathExtension)
        }
        add(game.id)
        return out
    }

    private func applyOverrides(_ game: Game, into assets: inout GameAssets, lister: DirectoryLister) {
        let dir = paths.artwork.appendingPathComponent(game.id, isDirectory: true)
        if !lister.isDirectory(dir) { return }
        func image(_ kind: String) -> URL? {
            for ext in AssetResolver.imageExtensions {
                if let hit = lister.find("\(kind).\(ext)", in: dir) { return hit }
            }
            return nil
        }
        assets.boxart = image("boxart")
        assets.marquee = image("marquee")
        assets.snap = image("snap")
        assets.title = image("title")
        assets.fanart = image("fanart")
        assets.logo = image("logo")
        assets.bezel = image("bezel")
        assets.controlPanel = image("cpanel")
        assets.cabinet = image("cabinet")
        assets.box3D = image("box3d")
        assets.banner = image("banner")
        assets.background = image("background")
        assets.flyerBack = image("flyerback")
        assets.circuitBoard = image("circuit")
        assets.controlsInfo = image("controls")
        let galleryDir = dir.appendingPathComponent("gallery", isDirectory: true)
        if lister.isDirectory(galleryDir) {
            assets.gallery = lister.contents(galleryDir).compactMap { name -> URL? in
                let ext = (name as NSString).pathExtension.lowercased()
                guard AssetResolver.imageExtensions.contains(ext), !name.hasPrefix(".") else { return nil }
                let url = galleryDir.appendingPathComponent(name)
                return lister.isFile(url) ? url : nil
            }
        }
        for ext in AssetResolver.videoExtensions {
            if let hit = lister.find("preview.\(ext)", in: dir) {
                assets.previewVideo = hit
                break
            }
        }
    }

    private func applyGamelists(root: URL, game: Game, names: [String], into assets: inout GameAssets, lister: DirectoryLister) {
        let lowerNames = Set(names.map { $0.lowercased() })
        let title = game.title.lowercased()
        let systems = ["daphne", "singe", "laserdisc"]
        // gamelist.xml next to the ROMs (EmuELEC/Batocera) or under ES-DE's gamelists/<system>/ folders.
        var locations: [(xml: URL, base: URL)] = []
        let home = FileManager.default.homeDirectoryForCurrentUser
        for sub in systems {
            let dir = root.appendingPathComponent(sub, isDirectory: true)
            if let xml = lister.find("gamelist.xml", in: dir) { locations.append((xml: xml, base: dir)) }
            let parentList = root.deletingLastPathComponent().appendingPathComponent("gamelists", isDirectory: true)
                .appendingPathComponent(sub, isDirectory: true)
            if let xml = lister.find("gamelist.xml", in: parentList) { locations.append((xml: xml, base: dir)) }
            let homeList = home.appendingPathComponent("ES-DE/gamelists", isDirectory: true)
                .appendingPathComponent(sub, isDirectory: true)
            if let xml = lister.find("gamelist.xml", in: homeList) { locations.append((xml: xml, base: dir)) }
        }
        for location in locations {
            let dir = location.base
            guard let entries = try? GamelistParser.parse(url: location.xml) else { continue }
            let match = entries.first { entry in
                if let path = entry.path {
                    let base = ((path as NSString).lastPathComponent as NSString).deletingPathExtension.lowercased()
                    if lowerNames.contains(base) { return true }
                }
                if let name = entry.name, name.lowercased() == title { return true }
                return false
            }
            guard let entry = match else { continue }

            // ES `image` is the screenshot-style main image, `thumbnail` the cover.
            func file(_ value: String?) -> URL? {
                guard let value = value, !value.isEmpty else { return nil }
                let url: URL
                if value.hasPrefix("~/") {
                    url = URL(fileURLWithPath: (value as NSString).expandingTildeInPath)
                } else if value.hasPrefix("/") {
                    url = URL(fileURLWithPath: value)
                } else {
                    url = dir.appendingPathComponent(value).standardized
                }
                return FileManager.default.fileExists(atPath: url.path) ? url : nil
            }
            if assets.boxart == nil { assets.boxart = file(entry.thumbnail) }
            if assets.snap == nil { assets.snap = file(entry.image) }
            if assets.marquee == nil { assets.marquee = file(entry.marquee) }
            if assets.fanart == nil { assets.fanart = file(entry.fanart) }
            if assets.previewVideo == nil { assets.previewVideo = file(entry.video) }
        }
    }

    private func applyESDEMedia(root: URL, names: [String], into assets: inout GameAssets, lister: DirectoryLister) {
        let media = root.deletingLastPathComponent().appendingPathComponent("downloaded_media", isDirectory: true)
        if !lister.isDirectory(media) { return }
        // ES-DE keeps the container suffix in media names (lair.daphne.png); try those first.
        var lowerNames: [String] = []
        for n in names {
            let l = n.lowercased()
            for suffix in [".daphne", ".singe", ".hypseus", ".ld", ".zip", ""] { lowerNames.append(l + suffix) }
        }

        func find(system: String, folder: String, videos: Bool) -> URL? {
            let dir = media.appendingPathComponent(system, isDirectory: true).appendingPathComponent(folder, isDirectory: true)
            let allowed = videos ? AssetResolver.videoExtensionSet : AssetResolver.imageExtensionSet
            let entries = lister.contents(dir)
            for name in lowerNames {
                for entry in entries {
                    let ns = entry as NSString
                    if ns.deletingPathExtension.lowercased() == name && allowed.contains(ns.pathExtension.lowercased()) {
                        return dir.appendingPathComponent(entry)
                    }
                }
            }
            return nil
        }
        for system in ["daphne", "singe", "laserdisc"] {
            if assets.boxart == nil { assets.boxart = find(system: system, folder: "covers", videos: false) }
            if assets.marquee == nil { assets.marquee = find(system: system, folder: "marquees", videos: false) }
            if assets.snap == nil { assets.snap = find(system: system, folder: "screenshots", videos: false) }
            if assets.title == nil { assets.title = find(system: system, folder: "titlescreens", videos: false) }
            if assets.fanart == nil { assets.fanart = find(system: system, folder: "fanart", videos: false) }
            if assets.previewVideo == nil { assets.previewVideo = find(system: system, folder: "videos", videos: true) }
        }
    }

    private func applyLibretro(root: URL, game: Game, into assets: inout GameAssets, lister: DirectoryLister) {
        let thumbs = root.deletingLastPathComponent().appendingPathComponent("thumbnails", isDirectory: true)
        if !lister.isDirectory(thumbs) { return }
        var playlists = lister.contents(thumbs).filter { lister.isDirectory(thumbs.appendingPathComponent($0)) }
        func preferred(_ s: String) -> Bool {
            let l = s.lowercased()
            return l.contains("laser") || l.contains("daphne") || l.contains("singe") || l.contains("hypseus")
        }
        playlists.sort { a, b in
            let pa = preferred(a)
            let pb = preferred(b)
            if pa != pb { return pa }
            return a < b
        }
        let fileName = LibretroThumbnails.sanitize(game.title)
        func find(_ kindFolder: String) -> URL? {
            for playlist in playlists {
                let dir = thumbs.appendingPathComponent(playlist, isDirectory: true).appendingPathComponent(kindFolder, isDirectory: true)
                for ext in ["png", "jpg", "jpeg"] {
                    if let hit = lister.find("\(fileName).\(ext)", in: dir) { return hit }
                }
            }
            return nil
        }
        if assets.boxart == nil { assets.boxart = find("Named_Boxarts") }
        if assets.snap == nil { assets.snap = find("Named_Snaps") }
        if assets.title == nil { assets.title = find("Named_Titles") }
        if assets.logo == nil { assets.logo = find("Named_Logos") }
    }

    private func applyBezel(_ game: Game, into assets: inout GameAssets, lister: DirectoryLister) {
        if assets.bezel != nil { return }
        var name = game.bezel ?? game.launch?.gameType ?? ""
        if name.isEmpty { return }
        if (name as NSString).pathExtension.isEmpty { name += ".png" }
        if let hit = lister.find(name, in: paths.bezels), lister.isFile(hit) {
            assets.bezel = hit
        }
    }
}
