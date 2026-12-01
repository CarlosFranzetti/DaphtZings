import Foundation

// Bezel sources (screen-surround PNGs with a transparent screen hole), both plain GitHub repos:
//  a) https://github.com/Tovarichtch/hypseus_singe_daphne_bezels (branch `main`): Daphne/<gameType>.png,
//     Singe/<name>.png, Kimmy/<name>.png, default.png. Listed once through the GitHub tree API and cached.
//     Raw files: https://raw.githubusercontent.com/Tovarichtch/hypseus_singe_daphne_bezels/main/<path>
//  b) https://github.com/thebezelproject/bezelprojectSA-Daphne (branch `master`):
//     retroarch/overlay/GameBezels/Daphne/<gameType>.png for a fixed set of Daphne games.

enum BezelMatcher {
    /// Lowercased lookup names for a game, best first: launch gameType (unless the generic "singe"),
    /// catalog `bezel` field, zip stems, vldp folder, framefile stem, id.
    static func keys(for game: Game) -> [String] {
        var out: [String] = []
        func add(_ value: String?) {
            guard var text = value?.trimmingCharacters(in: .whitespaces), !text.isEmpty else { return }
            text = (text as NSString).lastPathComponent
            let lower = text.lowercased()
            if !out.contains(lower) { out.append(lower) }
        }
        func stem(_ value: String?) -> String? {
            guard let value = value, !value.isEmpty else { return nil }
            return ((value as NSString).lastPathComponent as NSString).deletingPathExtension
        }
        if let launch = game.launch {
            if launch.gameType != "singe" { add(launch.gameType) }
            add(stem(game.bezel))
            add(stem(launch.rom))
            add(stem(launch.zlua))
            add(launch.vldpFolder)
            add(stem(launch.framefile))
        } else {
            add(stem(game.bezel))
        }
        add(game.id)
        return out
    }

    /// Title with every separator removed, so "Titan A.E." == "titan_ae" and "Fire and Ice" == "fire-and-ice".
    static func squashed(_ text: String) -> String {
        return TitleMatcher.normalize(text.replacingOccurrences(of: "_", with: " ")).replacingOccurrences(of: " ", with: "")
    }

    /// Stem for `paths.bezels/<stem>.png` (must satisfy Hypseus' `[A-Za-z0-9_-/]+.png` rule); nil when none is usable.
    static func hypseusName(for game: Game) -> String? {
        var candidates: [String] = []
        if let bezel = game.bezel, !bezel.isEmpty {
            candidates.append(((bezel as NSString).lastPathComponent as NSString).deletingPathExtension)
        }
        if let launch = game.launch {
            if launch.gameType != "singe" { candidates.append(launch.gameType) }
            if let zlua = launch.zlua, !zlua.isEmpty {
                candidates.append(((zlua as NSString).lastPathComponent as NSString).deletingPathExtension)
            }
            candidates.append(launch.vldpFolder)
        }
        candidates.append(game.id)
        return candidates.first { !$0.isEmpty && LaunchCommandBuilder.isSafeBezelName($0 + ".png") }
    }
}

struct BezelCatalog: Sendable {
    struct Entry: Sendable, Hashable {
        var folder: String      // "Daphne", "Singe", "Kimmy"
        var stem: String        // file name without .png
        var path: String        // "Daphne/lair.png"
    }

    static let tovarichtchRaw = "https://raw.githubusercontent.com/Tovarichtch/hypseus_singe_daphne_bezels/main/"
    static let bezelProjectRaw = "https://raw.githubusercontent.com/thebezelproject/bezelprojectSA-Daphne/master/retroarch/overlay/GameBezels/Daphne/"
    /// File names verified in the Bezel Project repo's Daphne folder.
    static let bezelProjectNames: Set<String> = [
        "ace", "astron", "badlands", "bega", "cliff", "cobraab", "esh", "galaxy", "gpworld",
        "interstellar", "lair", "lair2", "mach3", "roadblaster", "sdq", "timetraveler", "tq", "uvt"
    ]

    var entries: [Entry]

    init(entries: [Entry] = []) { self.entries = entries }

    /// From repo-relative paths such as "Daphne/lair.png" (root files and non-PNGs are ignored).
    init(tovarichtchPaths paths: [String]) {
        var list: [Entry] = []
        for path in paths {
            let parts = path.split(separator: "/").map(String.init)
            guard parts.count == 2, parts[1].lowercased().hasSuffix(".png") else { continue }
            list.append(Entry(folder: parts[0], stem: String(parts[1].dropLast(4)), path: path))
        }
        self.entries = list
    }

    /// GitHub `git/trees/<branch>?recursive=1` response -> blob paths.
    static func paths(fromTreeJSON data: Data) -> [String] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tree = object["tree"] as? [[String: Any]] else { return [] }
        return tree.compactMap { item in
            guard (item["type"] as? String) == "blob", let path = item["path"] as? String else { return nil }
            return path
        }
    }

    /// Folders allowed for an engine (the README says Daphne bezels must not be used for Singe versions).
    static func folders(for engine: Engine) -> [String] {
        switch engine {
        case .daphne: return ["Daphne"]
        case .singe, .singe2: return ["Singe", "Kimmy"]
        case .none: return ["Daphne", "Singe", "Kimmy"]
        }
    }

    /// Entry in the Tovarichtch set: by name keys first, then by normalised title.
    func tovarichtchEntry(for game: Game) -> Entry? {
        let keys = BezelMatcher.keys(for: game)
        let folders = Self.folders(for: game.engine)
        for folder in folders {
            for key in keys {
                if let hit = entries.first(where: { $0.folder == folder && $0.stem.lowercased() == key }) { return hit }
            }
        }
        let title = BezelMatcher.squashed(game.title)
        if !title.isEmpty {
            for folder in folders {
                if let hit = entries.first(where: { $0.folder == folder && BezelMatcher.squashed($0.stem) == title }) { return hit }
            }
        }
        return nil
    }

    /// Bezel Project file name (without extension) for a Daphne-engine game.
    func bezelProjectName(for game: Game) -> String? {
        guard game.engine == .daphne else { return nil }
        for key in BezelMatcher.keys(for: game) where Self.bezelProjectNames.contains(key) { return key }
        let title = BezelMatcher.squashed(game.title)
        return Self.bezelProjectNames.first { BezelMatcher.squashed($0) == title }
    }

    func candidate(for game: Game) -> ArtworkCandidate? {
        if let entry = tovarichtchEntry(for: game), let url = Self.url(base: Self.tovarichtchRaw, relativePath: entry.path) {
            return ArtworkCandidate(kind: .bezel, urls: [url], provider: ScrapeProvider.tovarichtchBezels,
                                    sourceURL: url.absoluteString)
        }
        if let name = bezelProjectName(for: game),
           let url = Self.url(base: Self.bezelProjectRaw, relativePath: name + ".png") {
            return ArtworkCandidate(kind: .bezel, urls: [url], provider: ScrapeProvider.bezelProject,
                                    sourceURL: url.absoluteString)
        }
        return nil
    }

    static func url(base: String, relativePath: String) -> URL? {
        let encoded = relativePath.split(separator: "/").map { part in
            String(part).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String(part)
        }.joined(separator: "/")
        return URL(string: base + encoded)
    }
}

/// Fetches (and caches for 30 days) the Tovarichtch repo's file list.
struct BezelCatalogLoader: Sendable {
    static let treeURL = URL(string: "https://api.github.com/repos/Tovarichtch/hypseus_singe_daphne_bezels/git/trees/main?recursive=1")!
    static let maxAge: TimeInterval = 30 * 24 * 3600

    let paths: LibraryPaths
    let session: URLSession

    var cacheURL: URL {
        return paths.root.appendingPathComponent("cache", isDirectory: true)
            .appendingPathComponent("bezels", isDirectory: true)
            .appendingPathComponent("tovarichtch-tree.json")
    }

    func load() async -> (catalog: BezelCatalog, messages: [String]) {
        let fm = FileManager.default
        var cached: [String] = []
        var age = TimeInterval.infinity
        if let data = try? Data(contentsOf: cacheURL) {
            cached = BezelCatalog.paths(fromTreeJSON: data)
            if let date = (try? fm.attributesOfItem(atPath: cacheURL.path))?[.modificationDate] as? Date {
                age = Date().timeIntervalSince(date)
            }
        }
        if !cached.isEmpty && age < Self.maxAge {
            return (BezelCatalog(tovarichtchPaths: cached), [])
        }
        var message: String? = nil
        do {
            var request = ScrapeHTTP.request(Self.treeURL)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            let (data, response) = try await session.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 200
            guard (200..<300).contains(status) else { throw ArtworkScrapeError.http(status) }
            let fresh = BezelCatalog.paths(fromTreeJSON: data)
            guard !fresh.isEmpty else { throw ArtworkScrapeError.message("empty file list") }
            try? fm.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: cacheURL, options: .atomic)
            return (BezelCatalog(tovarichtchPaths: fresh), [])
        } catch {
            message = "Bezel list (Tovarichtch) unavailable: \(error.localizedDescription)"
        }
        // Stale cache beats nothing; the Bezel Project names are built in.
        return (BezelCatalog(tovarichtchPaths: cached), message.map { [$0] } ?? [])
    }
}
