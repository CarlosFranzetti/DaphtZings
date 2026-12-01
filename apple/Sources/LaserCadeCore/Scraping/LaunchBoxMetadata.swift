import Foundation

// LaunchBox Games Database metadata (https://gamesdb.launchbox-app.com/Metadata.zip -> Metadata.xml).
// Root element `<LaunchBox>` holds flat sibling records: `<Game>` (Name, DatabaseID, Platform, ReleaseYear/ReleaseDate, ...),
// `<GameImage>` (DatabaseID, FileName, Type, Region) and `<GameAlternateName>` (AlternateName, DatabaseID, Region).
// `<Game>` children used for metadata: Name, DatabaseID, Platform, Overview, ReleaseDate (ISO date, optionally with time) / ReleaseYear,
// Developer, Publisher, Genres (';'-separated, may be an empty element), MaxPlayers, Cooperative, CommunityRating (0-5),
// CommunityRatingCount, ESRB, WikipediaURL, VideoURL.
// Image `Type` strings are those of LaunchBox's "Image Standards and Requirements" page.
// Image files are served from https://images.launchbox-app.com/<FileName>.

/// Which LaunchBox image `Type` strings feed which of our kinds (first = highest priority).
public enum LaunchBoxImageTypes {
    public static let priority: [ArtworkKind: [String]] = [
        .marquee: ["Arcade - Marquee", "Banner"],
        .cabinet: ["Arcade - Cabinet"],
        .cpanel: ["Arcade - Control Panel"],
        .boxart: ["Advertisement Flyer - Front", "Box - Front"],
        .snap: ["Screenshot - Gameplay"],
        .title: ["Screenshot - Game Title"],
        .logo: ["Clear Logo"],
        .fanart: ["Fanart - Background", "Arcade - Cabinet"],
        .box3d: ["Box - 3D"],
        .banner: ["Banner"],
        .background: ["Fanart - Background"],
        .flyerback: ["Advertisement Flyer - Back"],
        .circuit: ["Arcade - Circuit Board"],
        .controls: ["Arcade - Controls Information"],
        .gallery: galleryTypes
    ]

    /// Types that feed `artwork/<id>/gallery/NN.*` (priority order: gameplay first).
    public static let galleryTypes: [String] = ["Screenshot - Gameplay", "Screenshot - Game Title", "Screenshot - High Scores"]

    /// Maximum number of gallery images kept per game.
    public static let galleryLimit = 8

    /// Every type we keep in the compact index.
    public static let relevantTypes: Set<String> = Set(priority.values.flatMap { $0 })

    public static func types(for kind: ArtworkKind) -> [String] {
        return priority[kind] ?? []
    }

    /// Kinds a LaunchBox type can feed (e.g. "Arcade - Cabinet" -> cabinet and fanart).
    public static func kinds(forType type: String) -> [ArtworkKind] {
        return ArtworkKind.allCases.filter { types(for: $0).contains(type) }
    }
}

public struct LaunchBoxIndex: Codable, Hashable, Sendable {
    public struct Image: Codable, Hashable, Sendable {
        public var file: String
        public var type: String
        public var region: String?
        public init(file: String, type: String, region: String? = nil) {
            self.file = file
            self.type = type
            self.region = region
        }
    }

    public struct Entry: Codable, Hashable, Sendable {
        public var id: Int
        public var name: String
        public var platform: String
        public var year: Int?
        public var alt: [String]
        public var images: [Image]
        /// Descriptive fields (index format version 2+); nil in older caches.
        public var meta: Meta?
        public init(id: Int, name: String, platform: String, year: Int? = nil, alt: [String] = [], images: [Image] = [], meta: Meta? = nil) {
            self.id = id
            self.name = name
            self.platform = platform
            self.year = year
            self.alt = alt
            self.images = images
            self.meta = meta
        }
    }

    /// Raw descriptive fields of a `<Game>` record. Every field is optional so older/partial JSON decodes.
    public struct Meta: Codable, Hashable, Sendable {
        public var overview: String?
        /// "1983-06-19" or a bare year string.
        public var releaseDate: String?
        public var developer: String?
        public var publisher: String?
        /// Raw `<Genres>` text (';'-separated).
        public var genres: String?
        public var maxPlayers: Int?
        public var cooperative: Bool?
        public var communityRating: Double?
        public var communityRatingCount: Int?
        public var esrb: String?
        public var wikipediaURL: String?
        public var videoURL: String?
        public init(overview: String? = nil, releaseDate: String? = nil, developer: String? = nil, publisher: String? = nil,
                    genres: String? = nil, maxPlayers: Int? = nil, cooperative: Bool? = nil,
                    communityRating: Double? = nil, communityRatingCount: Int? = nil, esrb: String? = nil,
                    wikipediaURL: String? = nil, videoURL: String? = nil) {
            self.overview = overview
            self.releaseDate = releaseDate
            self.developer = developer
            self.publisher = publisher
            self.genres = genres
            self.maxPlayers = maxPlayers
            self.cooperative = cooperative
            self.communityRating = communityRating
            self.communityRatingCount = communityRatingCount
            self.esrb = esrb
            self.wikipediaURL = wikipediaURL
            self.videoURL = videoURL
        }

        var isEmpty: Bool { self == Meta() }
    }

    /// Bumped whenever the index layout gains data; caches with a lower version are rebuilt.
    /// 1 = images/alt names only, 2 = adds `meta`, gallery/new image types.
    public static let currentVersion = 2

    public var version: Int
    public var built: String
    public var entries: [Entry]

    public init(version: Int = LaunchBoxIndex.currentVersion, built: String = "", entries: [Entry] = []) {
        self.version = version
        self.built = built
        self.entries = entries
    }
}

public enum LaunchBoxMetadataParser {
    /// Platforms kept in the index (compared case-insensitively).
    public static let defaultPlatforms: [String] = [
        "Arcade", "Daphne", "Windows", "Sega CD", "3DO", "3DO Interactive Multiplayer", "Philips CD-i", "Nintendo Wii"
    ]

    /// Lower rank = preferred. Arcade/Daphne first, then the rest in list order.
    static func platformRank(_ platform: String) -> Int {
        switch platform.lowercased() {
        case "arcade", "daphne": return 0
        case "windows": return 1
        case "sega cd": return 2
        case "3do", "3do interactive multiplayer": return 3
        case "philips cd-i": return 4
        case "nintendo wii": return 5
        default: return 9
        }
    }

    public static func parse(data: Data, platforms: [String]? = nil) throws -> LaunchBoxIndex {
        let parser = XMLParser(data: data)
        return try run(parser, platforms: platforms)
    }

    /// Streams the file (Metadata.xml is several hundred MB, never load it whole).
    public static func parse(fileAt url: URL, platforms: [String]? = nil) throws -> LaunchBoxIndex {
        guard let stream = InputStream(url: url) else {
            throw ArtworkScrapeError.message("Cannot open \(url.lastPathComponent)")
        }
        return try run(XMLParser(stream: stream), platforms: platforms)
    }

    private static func run(_ parser: XMLParser, platforms: [String]?) throws -> LaunchBoxIndex {
        let delegate = LaunchBoxXMLDelegate(platforms: platforms ?? defaultPlatforms)
        parser.delegate = delegate
        parser.shouldProcessNamespaces = false
        parser.shouldResolveExternalEntities = false
        let ok = parser.parse()
        if !ok && delegate.entries.isEmpty {
            throw parser.parserError ?? (ArtworkScrapeError.message("Metadata.xml could not be parsed") as Error)
        }
        // A truncated file still yields what was read so far.
        // Keep games with images, plus Arcade/Daphne games that carry an overview (metadata-only entries).
        let kept = delegate.entries.filter { entry in
            if !entry.images.isEmpty { return true }
            return platformRank(entry.platform) == 0 && !(entry.meta?.overview ?? "").isEmpty
        }
        return LaunchBoxIndex(version: LaunchBoxIndex.currentVersion, built: ISO8601DateFormatter().string(from: Date()), entries: kept)
    }
}

/// SAX-style delegate. depth 1 = root, depth 2 = record, depth 3 = field.
/// Images are only kept for games already seen (Metadata.xml lists all `<Game>` before `<GameImage>`).
final class LaunchBoxXMLDelegate: NSObject, XMLParserDelegate {
    private let platforms: Set<String>
    private(set) var entries: [LaunchBoxIndex.Entry] = []
    private var idToIndex: [Int: Int] = [:]

    private var depth = 0
    private var recordName = ""
    private var fieldName = ""
    private var text = ""
    private var collecting = false
    private var fields: [String: String] = [:]

    private static let wantedFields: Set<String> = [
        "Name", "DatabaseID", "Platform", "ReleaseYear", "ReleaseDate",
        "FileName", "Type", "Region", "AlternateName",
        "Overview", "Developer", "Publisher", "Genres", "MaxPlayers", "Cooperative",
        "CommunityRating", "CommunityRatingCount", "ESRB", "WikipediaURL", "VideoURL"
    ]
    private static let maxOverviewLength = 4000

    init(platforms: [String]) {
        self.platforms = Set(platforms.map { $0.lowercased() })
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        depth += 1
        if depth == 2 {
            recordName = elementName
            fields.removeAll(keepingCapacity: true)
        } else if depth == 3 {
            fieldName = elementName
            text = ""
            collecting = Self.wantedFields.contains(elementName)
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if collecting && depth == 3 { text += string }
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        if collecting && depth == 3, let string = String(data: CDATABlock, encoding: .utf8) { text += string }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        if depth == 3 {
            if collecting {
                fields[fieldName] = text.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            collecting = false
        } else if depth == 2 {
            finishRecord()
        }
        depth -= 1
    }

    private func nonEmpty(_ key: String) -> String? {
        guard let value = fields[key], !value.isEmpty else { return nil }
        return value
    }

    private func makeMeta() -> LaunchBoxIndex.Meta {
        var meta = LaunchBoxIndex.Meta()
        if var overview = nonEmpty("Overview") {
            if overview.count > Self.maxOverviewLength { overview = String(overview.prefix(Self.maxOverviewLength)) }
            meta.overview = overview
        }
        meta.releaseDate = Self.releaseDateString(fields["ReleaseDate"], year: nil)
        meta.developer = nonEmpty("Developer")
        meta.publisher = nonEmpty("Publisher")
        meta.genres = nonEmpty("Genres")
        if let text = fields["MaxPlayers"], let value = Int(text), value > 0 { meta.maxPlayers = value }
        if let text = fields["Cooperative"]?.lowercased() {
            if text == "true" { meta.cooperative = true } else if text == "false" { meta.cooperative = false }
        }
        let count = fields["CommunityRatingCount"].flatMap { Int($0) }
        if let text = fields["CommunityRating"], let value = Double(text), value > 0 {
            meta.communityRating = value
            meta.communityRatingCount = count
        }
        meta.esrb = nonEmpty("ESRB")
        meta.wikipediaURL = nonEmpty("WikipediaURL")
        meta.videoURL = nonEmpty("VideoURL")
        return meta
    }

    /// "1983-06-19" or "1983-06-19T00:00:00-05:00" -> "1983-06-19"; otherwise the year as text.
    static func releaseDateString(_ raw: String?, year: Int?) -> String? {
        if let raw = raw, raw.count >= 10 {
            let head = Array(raw.prefix(10))
            let digits: Set<Int> = [0, 1, 2, 3, 5, 6, 8, 9]
            var valid = head[4] == "-" && head[7] == "-"
            for i in digits where !head[i].isNumber { valid = false }
            if valid { return String(head) }
        }
        if let raw = raw, raw.count >= 4, let value = Int(raw.prefix(4)), value > 0 { return String(value) }
        if let year = year { return String(year) }
        return nil
    }

    private func finishRecord() {
        switch recordName {
        case "Game":
            guard let idText = fields["DatabaseID"], let id = Int(idText),
                  let name = fields["Name"], !name.isEmpty,
                  let platform = fields["Platform"], platforms.contains(platform.lowercased()) else { return }
            var year: Int? = nil
            if let y = fields["ReleaseYear"], let value = Int(y), value > 0 {
                year = value
            } else if let date = fields["ReleaseDate"], date.count >= 4, let value = Int(date.prefix(4)), value > 0 {
                year = value
            }
            let meta = makeMeta()
            idToIndex[id] = entries.count
            entries.append(LaunchBoxIndex.Entry(id: id, name: name, platform: platform, year: year,
                                                meta: meta.isEmpty ? nil : meta))
        case "GameImage":
            guard let idText = fields["DatabaseID"], let id = Int(idText),
                  let index = idToIndex[id],
                  let type = fields["Type"], LaunchBoxImageTypes.relevantTypes.contains(type),
                  let file = fields["FileName"], !file.isEmpty else { return }
            let region = fields["Region"].flatMap { $0.isEmpty ? nil : $0 }
            entries[index].images.append(LaunchBoxIndex.Image(file: file, type: type, region: region))
        case "GameAlternateName":
            guard let idText = fields["DatabaseID"], let id = Int(idText),
                  let index = idToIndex[id],
                  let alt = fields["AlternateName"], !alt.isEmpty else { return }
            entries[index].alt.append(alt)
        default:
            break
        }
    }
}

/// Title lookup over a `LaunchBoxIndex`.
public struct LaunchBoxMatcher: Sendable {
    public let index: LaunchBoxIndex
    private let byKey: [String: [Int]]
    private let keys: [String]
    private let keyScalars: [[Unicode.Scalar]]

    public init(index: LaunchBoxIndex) {
        self.index = index
        var map: [String: [Int]] = [:]
        for (i, entry) in index.entries.enumerated() {
            for name in [entry.name] + entry.alt {
                let key = TitleMatcher.normalize(name)
                if key.isEmpty { continue }
                if map[key]?.last != i { map[key, default: []].append(i) }
            }
        }
        self.byKey = map
        let sortedKeys = map.keys.sorted()
        self.keys = sortedKeys
        self.keyScalars = sortedKeys.map { Array($0.unicodeScalars) }
    }

    /// Entries for `title`, best first (Arcade/Daphne, then other platforms, then closest year).
    /// Exact normalised match first; otherwise the best fuzzy key with similarity >= 0.88.
    public func match(title: String, year: Int? = nil) -> [LaunchBoxIndex.Entry] {
        let key = TitleMatcher.normalize(title)
        if key.isEmpty { return [] }
        if let exact = byKey[key] {
            return sorted(exact.map { index.entries[$0] }, year: year)
        }
        let target = Array(key.unicodeScalars)
        var bestScore = 0.0
        var bestEntries: [LaunchBoxIndex.Entry] = []
        for (k, scalars) in keyScalars.enumerated() {
            let longest = max(target.count, scalars.count)
            let allowed = Int((1.0 - TitleMatcher.fuzzyThreshold) * Double(longest) + 1e-9)
            if abs(target.count - scalars.count) > allowed { continue }
            let distance = TitleMatcher.levenshtein(target, scalars, limit: allowed)
            if distance > allowed { continue }
            let score = 1 - Double(distance) / Double(longest)
            if score < TitleMatcher.fuzzyThreshold || score < bestScore { continue }
            var group = (byKey[keys[k]] ?? []).map { index.entries[$0] }
            if let year = year {
                group = group.filter { $0.year == nil || abs($0.year! - year) <= 3 }
            }
            if group.isEmpty { continue }
            if score > bestScore {
                bestScore = score
                bestEntries = group
            } else {
                bestEntries.append(contentsOf: group)   // equal score: keep both
            }
        }
        return sorted(bestEntries, year: year)
    }

    private func sorted(_ entries: [LaunchBoxIndex.Entry], year: Int?) -> [LaunchBoxIndex.Entry] {
        return entries.sorted { a, b in
            let ra = LaunchBoxMetadataParser.platformRank(a.platform)
            let rb = LaunchBoxMetadataParser.platformRank(b.platform)
            if ra != rb { return ra < rb }
            if let year = year, let ya = a.year, let yb = b.year, abs(ya - year) != abs(yb - year) {
                return abs(ya - year) < abs(yb - year)
            }
            if a.images.count != b.images.count { return a.images.count > b.images.count }
            return a.id < b.id
        }
    }

    // MARK: Image selection

    private static let regionPreference = ["World", "North America", "United States", "Europe", "United Kingdom", "Japan"]

    private static func regionRank(_ region: String?) -> Int {
        guard let region = region, !region.isEmpty else { return 10 }
        return regionPreference.firstIndex(of: region) ?? 50
    }

    /// Per kind: walk the type priority list; within a type walk `entries` in order (platform preference)
    /// and take the best region.
    public static func pickImages(from entries: [LaunchBoxIndex.Entry]) -> [ArtworkKind: LaunchBoxIndex.Image] {
        var result: [ArtworkKind: LaunchBoxIndex.Image] = [:]
        for kind in ArtworkKind.allCases where kind != .preview && kind != .gallery {
            search: for type in LaunchBoxImageTypes.types(for: kind) {
                for entry in entries {
                    var best: LaunchBoxIndex.Image? = nil
                    for image in entry.images where image.type == type {
                        if best == nil || regionRank(image.region) < regionRank(best?.region) {
                            best = image
                        }
                    }
                    if let best = best {
                        result[kind] = best
                        break search
                    }
                }
            }
        }
        return result
    }

    /// Up to `limit` distinct gallery screenshots: gameplay first, then title, then high scores;
    /// within a type, entries in platform-preference order and best region first.
    public static func pickGallery(from entries: [LaunchBoxIndex.Entry], limit: Int = LaunchBoxImageTypes.galleryLimit) -> [LaunchBoxIndex.Image] {
        var result: [LaunchBoxIndex.Image] = []
        var seen = Set<String>()
        for type in LaunchBoxImageTypes.galleryTypes {
            var candidates: [(rank: Int, order: Int, image: LaunchBoxIndex.Image)] = []
            var order = 0
            for entry in entries {
                for image in entry.images where image.type == type {
                    candidates.append((regionRank(image.region), order, image))
                    order += 1
                }
            }
            candidates.sort { $0.rank != $1.rank ? $0.rank < $1.rank : $0.order < $1.order }
            for candidate in candidates where !seen.contains(candidate.image.file) {
                if result.count >= limit { return result }
                seen.insert(candidate.image.file)
                result.append(candidate.image)
            }
        }
        return result
    }

    /// Descriptive metadata for a match (`entries` best first). The first entry supplies the fields;
    /// overview, genres, links are filled from later entries when missing. Nil when nothing useful is known.
    public static func metadata(from entries: [LaunchBoxIndex.Entry]) -> GameMetadata? {
        guard let primary = entries.first else { return nil }
        var meta = GameMetadata(source: "launchbox")
        meta.databaseID = primary.id
        meta.name = primary.name
        var raw = primary.meta ?? LaunchBoxIndex.Meta()
        for other in entries.dropFirst() {
            guard let extra = other.meta else { continue }
            if raw.overview == nil { raw.overview = extra.overview }
            if raw.genres == nil { raw.genres = extra.genres }
            if raw.wikipediaURL == nil { raw.wikipediaURL = extra.wikipediaURL }
            if raw.videoURL == nil { raw.videoURL = extra.videoURL }
        }
        meta.overview = raw.overview
        meta.releaseDate = raw.releaseDate ?? primary.year.map { String($0) }
        meta.developer = raw.developer
        meta.publisher = raw.publisher
        meta.genres = (raw.genres ?? "").split(separator: ";")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        meta.maxPlayers = raw.maxPlayers
        meta.cooperative = raw.cooperative
        meta.communityRating = raw.communityRating
        meta.communityRatingCount = raw.communityRatingCount
        meta.esrb = raw.esrb
        meta.wikipediaURL = raw.wikipediaURL.flatMap { URL(string: $0) }
        meta.videoURL = raw.videoURL.flatMap { URL(string: $0) }
        var alternates: [String] = []
        for name in primary.alt where name != primary.name && !alternates.contains(name) { alternates.append(name) }
        meta.alternateNames = alternates
        return meta
    }

    /// CDN URLs for an image: `https://images.launchbox-app.com/<FileName>` plus the second host as fallback
    /// (files with an `r2_` prefix were seen on gamesdb-images.launchbox-app.com; unverified, so both are tried).
    public static func imageURLs(file: String) -> [URL] {
        var name = file
        while name.hasPrefix("/") { name.removeFirst() }
        let encoded = name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? name
        var urls: [URL] = []
        if let primary = URL(string: "https://images.launchbox-app.com/\(encoded)") { urls.append(primary) }
        if let second = URL(string: "https://gamesdb-images.launchbox-app.com/\(encoded)") {
            if name.hasPrefix("r2_") { urls.insert(second, at: 0) } else { urls.append(second) }
        }
        return urls
    }
}
