import Foundation

public struct GameMatch: Hashable, Sendable {
    public var gameID: String
    /// 0...1, higher is a surer match.
    public var score: Double
    public var reason: String

    public init(gameID: String, score: Double, reason: String) {
        self.gameID = gameID
        self.score = score
        self.reason = reason
    }
}

public struct IdentifiedItem: Identifiable, Hashable, Sendable {
    public var url: URL
    public var kind: ImportFileKind
    /// Candidate games, best first.
    public var matches: [GameMatch]
    /// Name of the enclosing `.daphne` / `.hypseus` folder, when there is one.
    public var containerName: String?
    /// A single best game was chosen after weighing the other items.
    public var assignedGameID: String?

    public var id: String { url.path }
    public var best: GameMatch? { matches.first }

    /// The top two candidates are different games with nearly the same score.
    public var isAmbiguous: Bool {
        guard matches.count >= 2 else { return false }
        return matches[0].gameID != matches[1].gameID && matches[0].score - matches[1].score < 0.05
    }
}

public struct IdentifiedGroup: Identifiable, Hashable, Sendable {
    public var gameID: String
    public var items: [IdentifiedItem]
    public var id: String { gameID }
    /// Sum of the item scores, used to rank groups.
    public var strength: Double
}

public struct IdentificationResult: Sendable {
    public var items: [IdentifiedItem]
    public var groups: [IdentifiedGroup]
    public var unidentified: [IdentifiedItem]
    /// Folders held more files than were looked at.
    public var truncated: Bool

    public init(items: [IdentifiedItem] = [], groups: [IdentifiedGroup] = [],
                unidentified: [IdentifiedItem] = [], truncated: Bool = false) {
        self.items = items
        self.groups = groups
        self.unidentified = unidentified
        self.truncated = truncated
    }
}

/// Works out which catalog game(s) a pile of loose files belongs to, from file names, folder names,
/// the zip's contents and the frame file's video names. Never reads media or goes online.
public struct ImportIdentifier: Sendable {
    public let games: [Game]

    public init(games: [Game]) {
        self.games = games
    }

    private struct Profile {
        var game: Game
        var romNames: Set<String> = []        // lowercased zip names
        var typeStems: Set<String> = []       // lowercased board names (Daphne only)
        var zipName: String?
        var packageName: String?
        var framefileName: String?
        var vldpFolder: String
        var mediaNames: Set<String> = []      // lowercased file names
        var mediaStems: Set<String> = []
        var scriptName: String?
        var zipStem: String?
        var id: String
    }

    private func profiles() -> [Profile] {
        var out: [Profile] = []
        for game in games {
            guard game.engine != .none, let launch = game.launch else { continue }
            var p = Profile(game: game, vldpFolder: launch.vldpFolder.lowercased(), id: game.id.lowercased())
            if let rom = launch.rom, !rom.isEmpty { p.romNames.insert(rom.lowercased()) }
            if game.engine == .daphne {
                p.typeStems.insert(launch.gameType.lowercased())
                for alt in launch.alternateTypes where !alt.isEmpty && !alt.contains("…") {
                    p.typeStems.insert(alt.lowercased())
                }
            }
            if let z = launch.zlua, !z.isEmpty {
                p.zipName = z.lowercased()
                p.zipStem = (z as NSString).deletingPathExtension.lowercased()
            }
            if let package = game.scriptPackage, !package.isEmpty { p.packageName = package.lowercased() }
            p.framefileName = (launch.framefile as NSString).lastPathComponent.lowercased()
            for file in game.media.files {
                let name = (file as NSString).lastPathComponent.lowercased()
                p.mediaNames.insert(name)
                p.mediaStems.insert((name as NSString).deletingPathExtension)
            }
            if let script = launch.script, !script.isEmpty {
                p.scriptName = (script as NSString).lastPathComponent.lowercased()
            }
            out.append(p)
        }
        return out
    }

    // MARK: Entry point

    public func identify(_ urls: [URL]) -> IdentificationResult {
        let profiles = self.profiles()
        var collected: [(url: URL, container: String?, parents: [String])] = []
        var truncated = false
        for url in urls {
            truncated = collect(url, container: nil, parents: [], depth: 0, into: &collected) || truncated
        }

        var items: [IdentifiedItem] = []
        let zipCache = ZipEntryCache()
        for entry in collected {
            let (kind, matches) = classify(entry.url, container: entry.container, parents: entry.parents,
                                           profiles: profiles, zipCache: zipCache)
            items.append(IdentifiedItem(url: entry.url, kind: kind, matches: matches,
                                        containerName: entry.container, assignedGameID: nil))
        }

        // First pass: unambiguous items vote for games.
        var strength: [String: Double] = [:]
        for item in items where !item.matches.isEmpty && !item.isAmbiguous {
            strength[item.matches[0].gameID, default: 0] += item.matches[0].score
        }
        // Second pass: assign, breaking ties toward the game the rest of the files point at.
        for index in items.indices {
            let matches = items[index].matches
            guard let first = matches.first else { continue }
            if !items[index].isAmbiguous {
                items[index].assignedGameID = first.gameID
                continue
            }
            let near = matches.filter { first.score - $0.score < 0.05 }
            let chosen = near.max { (strength[$0.gameID] ?? 0) < (strength[$1.gameID] ?? 0) }
            items[index].assignedGameID = chosen?.gameID ?? first.gameID
        }

        var buckets: [String: [IdentifiedItem]] = [:]
        var unidentified: [IdentifiedItem] = []
        for item in items {
            if let id = item.assignedGameID {
                buckets[id, default: []].append(item)
            } else {
                unidentified.append(item)
            }
        }
        var groups: [IdentifiedGroup] = []
        for (id, list) in buckets {
            let total = list.reduce(0.0) { $0 + ($1.best?.score ?? 0) }
            groups.append(IdentifiedGroup(gameID: id, items: list.sorted { $0.url.path < $1.url.path }, strength: total))
        }
        groups.sort { $0.strength != $1.strength ? $0.strength > $1.strength : $0.gameID < $1.gameID }
        return IdentificationResult(items: items, groups: groups, unidentified: unidentified, truncated: truncated)
    }

    // MARK: Collecting files

    /// Returns true when the file cap was hit.
    private func collect(_ url: URL, container: String?, parents: [String], depth: Int,
                         into out: inout [(url: URL, container: String?, parents: [String])]) -> Bool {
        let name = url.lastPathComponent
        if name.hasPrefix(".") || name == "__MACOSX" { return false }
        if out.count >= 5_000 { return true }
        guard ImportFS.isDirectory(url) else {
            out.append((url: url, container: container, parents: parents))
            return false
        }
        if depth >= 8 { return false }
        let ext = url.pathExtension.lowercased()
        var nextContainer = container
        if ext == "daphne" || ext == "hypseus" { nextContainer = url.deletingPathExtension().lastPathComponent }
        let children = ((try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil,
                                                                      options: [.skipsHiddenFiles])) ?? [])
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        var hitCap = false
        for child in children {
            hitCap = collect(child, container: nextContainer, parents: parents + [name], depth: depth + 1, into: &out) || hitCap
        }
        return hitCap
    }

    // MARK: Scoring

    private func classify(_ url: URL, container: String?, parents: [String], profiles: [Profile],
                          zipCache: ZipEntryCache) -> (ImportFileKind, [GameMatch]) {
        let name = url.lastPathComponent
        let lower = name.lowercased()
        let stem = (lower as NSString).deletingPathExtension
        let ext = url.pathExtension.lowercased()
        var kind: ImportFileKind = .unknown
        var scores: [String: GameMatch] = [:]

        func offer(_ profile: Profile, _ score: Double, _ reason: String) {
            let id = profile.game.id
            if let existing = scores[id], existing.score >= score { return }
            scores[id] = GameMatch(gameID: id, score: score, reason: reason)
        }

        switch ext {
        case "zip":
            kind = .archive
            let entries = zipCache.names(url) ?? []
            let entryLeaves = Set(entries.map { ($0 as NSString).lastPathComponent.lowercased() })
            let looksSinge = entries.contains { $0.lowercased().hasSuffix(".singe") }
            for p in profiles {
                if p.romNames.contains(lower) { offer(p, 1.0, "ROM zip name matches"); kind = .boardROMZip }
                if let z = p.zipName, z == lower { offer(p, 1.0, "Singe zip name matches"); kind = .scriptZip }
                if let package = p.packageName, package == lower { offer(p, 0.95, "Script package name matches"); kind = .scriptZip }
                if p.typeStems.contains(stem) { offer(p, 0.9, "Board name matches"); kind = .boardROMZip }
                if p.vldpFolder == stem { offer(p, 0.7, "Name matches the disc folder") }
                if let zs = p.zipStem, entryLeaves.contains(zs + ".singe") {
                    offer(p, 0.9, "Holds \(zs).singe"); kind = .scriptZip
                }
                if let script = p.scriptName, entryLeaves.contains(script) {
                    offer(p, 0.85, "Holds \(script)"); kind = .scriptZip
                }
                for rom in p.romNames where entryLeaves.contains(rom) {
                    offer(p, 0.85, "Holds \(rom)")
                }
                if let z = p.zipName, entryLeaves.contains(z) { offer(p, 0.85, "Holds \(z)") }
            }
            if kind == .archive && looksSinge { kind = .scriptZip }

        case "txt":
            if let ff = try? FramefileParser.parse(url: url),
               ff.entries.contains(where: { $0.file.lowercased().hasSuffix(".m2v") }) {
                kind = .framefile
                let listed = Set(ff.uniqueFiles.map { ($0 as NSString).lastPathComponent.lowercased() })
                for p in profiles {
                    if p.framefileName == lower { offer(p, 0.95, "Frame file name matches") }
                    let shared = listed.intersection(p.mediaNames)
                    if !shared.isEmpty {
                        offer(p, shared.count == listed.count ? 0.92 : 0.85, "Lists \(shared.sorted().first ?? "its") video")
                    }
                    let listedStems = Set(listed.map { ($0 as NSString).deletingPathExtension })
                    if listedStems.contains(p.vldpFolder) { offer(p, 0.8, "Lists \(p.vldpFolder).m2v") }
                    if p.vldpFolder == stem { offer(p, 0.8, "Name matches the disc folder") }
                }
            }

        case "m2v", "ogg":
            kind = ext == "m2v" ? .video : .audio
            for p in profiles {
                if ext == "m2v", p.mediaNames.contains(lower) { offer(p, 0.9, "Video name is in the catalog") }
                if ext == "ogg", p.mediaStems.contains(stem) { offer(p, 0.85, "Audio name matches a catalog video") }
                if p.vldpFolder == stem { offer(p, 0.7, "Name matches the disc folder") }
            }

        case "singe":
            kind = .singeScript
            for p in profiles {
                if let script = p.scriptName, script == lower { offer(p, 1.0, "Script name matches") }
                if let zs = p.zipStem, zs == stem { offer(p, 0.9, "Name matches the script zip") }
                if p.vldpFolder == stem { offer(p, 0.7, "Name matches the disc folder") }
            }

        default:
            if MediaFormats.foreignVideoExtensions.contains(ext) {
                kind = .foreignVideo
                for p in profiles {
                    if p.mediaStems.contains(stem) { offer(p, 0.85, "Video name matches the catalog") }
                    if p.vldpFolder == stem { offer(p, 0.7, "Name matches the disc folder") }
                }
            } else if MediaFormats.foreignAudioExtensions.contains(ext) {
                for p in profiles where p.mediaStems.contains(stem) { offer(p, 0.7, "Audio name matches a catalog video") }
            } else if container != nil {
                kind = .supportFile
            }
        }

        // Folder context: a .daphne folder named for a game, or any parent folder named for one.
        if let container = container?.lowercased() {
            for p in profiles where
                p.vldpFolder == container || p.typeStems.contains(container) || p.zipStem == container || p.id == container {
                offer(p, 0.9, "In the “\(container)” game folder")
            }
        }
        if kind != .unknown || container != nil {
            for parent in parents.map({ $0.lowercased() }) {
                for p in profiles where p.vldpFolder == parent || p.id == parent {
                    offer(p, 0.6, "In a folder named “\(parent)”")
                }
            }
        }

        // Fuzzy title match as a last resort, only for files that have no better lead.
        if scores.isEmpty && kind != .unknown && kind != .supportFile {
            let readable = stem.replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " ")
            if readable.count >= 4 {
                for p in profiles {
                    let sim = TitleMatcher.similarity(readable, p.game.title)
                    if sim >= TitleMatcher.fuzzyThreshold { offer(p, sim * 0.6, "Name is close to “\(p.game.title)”") }
                }
            }
        }

        let ranked = scores.values
            .filter { $0.score >= 0.5 }
            .sorted { $0.score != $1.score ? $0.score > $1.score : $0.gameID < $1.gameID }
        return (kind, Array(ranked.prefix(4)))
    }
}
