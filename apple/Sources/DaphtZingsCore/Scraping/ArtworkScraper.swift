import Foundation

/// Downloads artwork for the user's own library into `paths.artwork/<game.id>/`
/// (`marquee`, `boxart`, `snap`, `title`, `logo`, `fanart`, `cabinet`, `box3d`, `banner`, `background`, `flyerback`,
/// `circuit`, `controls`, `gallery/NN.*`, `preview.mp4`) and records provider + URL of every file in `sources.json`.
/// Whenever LaunchBox has the game it also writes `metadata.json` (even when every image already exists).
///
/// Providers, in order, each only asked for the kinds still missing:
/// 1. LaunchBox Games Database (offline index built from Metadata.zip)
/// 2. Arcade Database (games with `mameSet`)
/// 3. ScreenScraper (only with credentials; throttled to the account's limits)
///
/// `scrape` never throws: problems are collected in `ArtworkScrapeReport.errors`.
public struct ArtworkScraper: Sendable {
    public let paths: LibraryPaths
    public let options: ArtworkScraperOptions
    private let session: URLSession

    /// Games processed in parallel; downloads are additionally capped at `maxConcurrentDownloads` overall.
    static let gameConcurrency = 4
    static let maxConcurrentDownloads = 4

    public init(paths: LibraryPaths, options: ArtworkScraperOptions, session: URLSession = .shared) {
        self.paths = paths
        self.options = options
        self.session = session
    }

    // MARK: Public API

    public func scrape(games: [Game], progress: @escaping @Sendable (ArtworkScrapeProgress) -> Void) async -> ArtworkScrapeReport {
        var report = ArtworkScrapeReport()
        let total = games.count
        guard total > 0 else { return report }

        let (context, setupErrors) = await makeContext()
        report.errors.append(contentsOf: setupErrors)

        var completed = 0
        var next = 0
        await withTaskGroup(of: GameOutcome.self) { group in
            while next < min(Self.gameConcurrency, total) {
                let game = games[next]
                next += 1
                group.addTask { await self.scrapeOne(game, context: context) }
            }
            while let outcome = await group.next() {
                completed += 1
                if !outcome.kinds.isEmpty { report.downloaded[outcome.gameID] = outcome.kinds }
                if outcome.notFound { report.notFound.append(outcome.gameID) }
                if outcome.metadataWritten { report.metadataWritten.append(outcome.gameID) }
                report.errors.append(contentsOf: outcome.errors)
                progress(ArtworkScrapeProgress(completed: completed, total: total, currentTitle: outcome.title))
                if next < total && !Task.isCancelled {
                    let game = games[next]
                    next += 1
                    group.addTask { await self.scrapeOne(game, context: context) }
                }
            }
        }
        return report
    }

    /// Scrapes a single game; returns the kinds downloaded (raw values such as "marquee").
    public func scrape(game: Game) async -> [String] {
        let (context, _) = await makeContext()
        return await scrapeOne(game, context: context).kinds
    }

    // MARK: Setup

    struct ScrapeContext: Sendable {
        var launchBox: LaunchBoxMatcher?
        var arcadeDatabase: ArcadeDatabaseClient
        var screenScraper: ScreenScraperClient?
        var bezels: BezelCatalog?
        var limiter: ScrapeDownloadLimiter
    }

    struct GameOutcome: Sendable {
        var gameID: String
        var title: String
        var kinds: [String] = []
        var notFound = false
        var metadataWritten = false
        var errors: [String] = []
    }

    private func makeContext() async -> (ScrapeContext, [String]) {
        var errors: [String] = []

        var matcher: LaunchBoxMatcher? = nil
        if options.useLaunchBox {
            let cache = LaunchBoxCache(paths: paths, session: session)
            let prepared = await cache.prepare()
            matcher = prepared.matcher
            errors.append(contentsOf: prepared.messages)
        }

        var screenScraper: ScreenScraperClient? = nil
        if options.useScreenScraper {
            let devID = options.screenScraperDevID?.trimmingCharacters(in: .whitespaces) ?? ""
            let devPassword = options.screenScraperDevPassword ?? ""
            if devID.isEmpty || devPassword.isEmpty {
                errors.append("ScreenScraper needs developer credentials (devid/devpassword); skipping ScreenScraper")
            } else {
                let credentials = ScreenScraperClient.Credentials(
                    devID: devID, devPassword: devPassword,
                    user: options.screenScraperUser, password: options.screenScraperPassword)
                screenScraper = ScreenScraperClient(credentials: credentials, session: session)
            }
        }

        let bezelLoad = await BezelCatalogLoader(paths: paths, session: session).load()
        errors.append(contentsOf: bezelLoad.messages)

        let context = ScrapeContext(
            launchBox: matcher,
            arcadeDatabase: ArcadeDatabaseClient(session: session, throttle: ScrapeThrottle(minInterval: 0.5)),
            screenScraper: screenScraper,
            bezels: bezelLoad.catalog,
            limiter: ScrapeDownloadLimiter(limit: Self.maxConcurrentDownloads))
        return (context, errors)
    }

    // MARK: One game

    func scrapeOne(_ game: Game, context: ScrapeContext) async -> GameOutcome {
        var outcome = GameOutcome(gameID: game.id, title: game.title)
        if game.id.isEmpty || game.id.contains("/") || game.id.hasPrefix(".") {
            outcome.errors.append("\(game.title): unusable game id for an artwork folder")
            return outcome
        }
        if Task.isCancelled { return outcome }

        let store = ArtworkStore(paths: paths)
        let directory = store.directory(for: game.id)
        // Fan-made/homebrew discs are rarely in any database: only try the free local index, and miss quietly.
        let quiet = game.category == .fanMade || game.category == .homebrew

        // LaunchBox match, used for metadata.json (always) and for images (below).
        var launchBoxEntries: [LaunchBoxIndex.Entry] = []
        if options.useLaunchBox, let matcher = context.launchBox {
            launchBoxEntries = matcher.match(title: game.title, year: game.year)
            if let metadata = LaunchBoxMatcher.metadata(from: launchBoxEntries) {
                do {
                    if MetadataStore.load(gameID: game.id, paths: paths) != metadata {
                        try MetadataStore.save(metadata, gameID: game.id, paths: paths)
                        outcome.metadataWritten = true
                    }
                } catch {
                    outcome.errors.append("\(game.title): could not write metadata.json: \(error.localizedDescription)")
                }
            }
        }

        var wanted = Set(ArtworkKind.allCases)
        if !(options.includeVideo && context.screenScraper != nil && !quiet) { wanted.remove(.preview) }
        if !options.overwriteExisting {
            for kind in ArtworkKind.allCases where store.existingFile(kind: kind, in: directory) != nil {
                wanted.remove(kind)
            }
        }
        if wanted.isEmpty { return outcome }   // already complete

        var chosen: [ArtworkKind: ArtworkCandidate] = [:]
        func missing(_ supported: Set<ArtworkKind>? = nil) -> Set<ArtworkKind> {
            let left = wanted.subtracting(chosen.keys)
            return supported.map { left.intersection($0) } ?? left
        }

        // Keep Hypseus' bezels folder in step with an artwork bezel the user already has.
        if !wanted.contains(.bezel), let existingBezel = store.existingFile(kind: .bezel, in: directory) {
            installHypseusBezel(from: existingBezel, game: game, overwrite: false)
        }

        // 0. Bezels (GitHub): Tovarichtch Hypseus set, then The Bezel Project
        if wanted.contains(.bezel), let candidate = context.bezels?.candidate(for: game) {
            chosen[.bezel] = candidate
        }

        // 1. LaunchBox
        var galleryImages: [LaunchBoxIndex.Image] = []
        if options.useLaunchBox, context.launchBox != nil {
            let entries = launchBoxEntries
            if !entries.isEmpty {
                if wanted.contains(.gallery) { galleryImages = LaunchBoxMatcher.pickGallery(from: entries) }
                for (kind, image) in LaunchBoxMatcher.pickImages(from: entries) where wanted.contains(kind) {
                    let urls = LaunchBoxMatcher.imageURLs(file: image.file)
                    guard let first = urls.first else { continue }
                    chosen[kind] = ArtworkCandidate(kind: kind, urls: urls, provider: ScrapeProvider.launchBox,
                                                    sourceURL: first.absoluteString)
                }
            }
        }

        // 2. Arcade Database
        if options.useArcadeDatabase, let mameSet = game.mameSet, !mameSet.isEmpty, !missing(ArcadeDatabaseClient.supportedKinds).isEmpty, !Task.isCancelled {
            do {
                for candidate in try await context.arcadeDatabase.candidates(mameSet: mameSet)
                where missing().contains(candidate.kind) {
                    chosen[candidate.kind] = candidate
                }
            } catch {
                outcome.errors.append("\(game.title): Arcade Database: \(error.localizedDescription)")
            }
        }

        // 3. ScreenScraper
        if let screenScraper = context.screenScraper, !quiet, !missing(ScreenScraperClient.supportedKinds).isEmpty, !Task.isCancelled {
            do {
                let found = try await screenScraper.candidates(for: game, includeVideo: options.includeVideo)
                for candidate in found where missing().contains(candidate.kind) {
                    chosen[candidate.kind] = candidate
                }
            } catch {
                outcome.errors.append("\(game.title): ScreenScraper: \(error.localizedDescription)")
            }
        }

        if chosen.isEmpty && galleryImages.isEmpty {
            if !quiet && outcome.errors.isEmpty { outcome.notFound = true }
            return outcome
        }

        // Download (one fetch per distinct URL; "Arcade - Cabinet" can feed both cabinet and fanart).
        var groups: [String: [ArtworkCandidate]] = [:]
        for kind in ArtworkKind.allCases {
            if let candidate = chosen[kind] {
                groups[candidate.urls.first?.absoluteString ?? "", default: []].append(candidate)
            }
        }
        let results: [DownloadResult] = await withTaskGroup(of: DownloadResult.self) { group in
            for (_, candidates) in groups {
                guard let representative = candidates.first else { continue }
                group.addTask { await self.fetch(representative, context: context) }
            }
            var all: [DownloadResult] = []
            for await result in group { all.append(result) }
            return all
        }

        let stamp = ISO8601DateFormatter().string(from: Date())
        var entries: [ArtworkKind: ArtworkSources.Entry] = [:]
        var written: [ArtworkKind] = []
        for result in results {
            let key = result.candidate.urls.first?.absoluteString ?? ""
            guard let data = result.data, let ext = result.ext else {
                outcome.errors.append("\(game.title): \(result.candidate.kind.rawValue) from \(result.candidate.provider): \(result.error ?? "download failed")")
                continue
            }
            for candidate in groups[key] ?? [result.candidate] {
                do {
                    let url = try store.write(data, kind: candidate.kind, ext: ext, in: directory)
                    entries[candidate.kind] = ArtworkSources.Entry(
                        file: url.lastPathComponent, url: candidate.sourceURL,
                        provider: candidate.provider, downloaded: stamp)
                    written.append(candidate.kind)
                    if candidate.kind == .bezel {
                        installHypseusBezel(from: url, game: game, overwrite: options.overwriteExisting)
                    }
                } catch {
                    outcome.errors.append("\(game.title): could not write \(candidate.kind.rawValue): \(error.localizedDescription)")
                }
            }
        }

        // Gallery: numbered files in gallery/, renumbered over the downloads that succeeded.
        var rawEntries: [String: ArtworkSources.Entry] = [:]
        if !galleryImages.isEmpty {
            let candidates: [ArtworkCandidate] = galleryImages.compactMap { image in
                let urls = LaunchBoxMatcher.imageURLs(file: image.file)
                guard let first = urls.first else { return nil }
                return ArtworkCandidate(kind: .gallery, urls: urls, provider: ScrapeProvider.launchBox, sourceURL: first.absoluteString)
            }
            let fetched: [(Int, DownloadResult)] = await withTaskGroup(of: (Int, DownloadResult).self) { group in
                for (index, candidate) in candidates.enumerated() {
                    group.addTask { (index, await self.fetch(candidate, context: context)) }
                }
                var all: [(Int, DownloadResult)] = []
                for await item in group { all.append(item) }
                return all.sorted { $0.0 < $1.0 }
            }
            var good: [(Data, String, ArtworkCandidate)] = []
            for (_, result) in fetched {
                if let data = result.data, let ext = result.ext {
                    good.append((data, ext, result.candidate))
                } else {
                    outcome.errors.append("\(game.title): gallery image from \(result.candidate.provider): \(result.error ?? "download failed")")
                }
            }
            if !good.isEmpty {
                if options.overwriteExisting { store.clearGallery(in: directory) }
                for (offset, item) in good.enumerated() {
                    do {
                        let url = try store.writeGallery(item.0, number: offset + 1, ext: item.1, in: directory)
                        rawEntries["gallery/" + (url.deletingPathExtension().lastPathComponent)] = ArtworkSources.Entry(
                            file: "gallery/" + url.lastPathComponent, url: item.2.sourceURL,
                            provider: item.2.provider, downloaded: stamp)
                        if !written.contains(.gallery) { written.append(.gallery) }
                    } catch {
                        outcome.errors.append("\(game.title): could not write gallery image: \(error.localizedDescription)")
                    }
                }
            }
        }

        do {
            for (kind, entry) in entries { rawEntries[kind.rawValue] = entry }
            try store.mergeSources(gameID: game.id, rawEntries: rawEntries, in: directory)
        } catch {
            outcome.errors.append("\(game.title): could not write sources.json: \(error.localizedDescription)")
        }
        outcome.kinds = ArtworkKind.allCases.filter { written.contains($0) }.map { $0.rawValue }
        return outcome
    }

    /// Copies the artwork bezel to `paths.bezels/<name>.png` so Hypseus can load it with `-bezel`.
    /// An existing file there is only replaced when `overwrite` is true.
    func installHypseusBezel(from source: URL, game: Game, overwrite: Bool) {
        guard let name = BezelMatcher.hypseusName(for: game) else { return }
        let fm = FileManager.default
        let destination = paths.bezels.appendingPathComponent("\(name).png")
        if !overwrite && fm.fileExists(atPath: destination.path) { return }
        guard let data = try? Data(contentsOf: source), !data.isEmpty else { return }
        try? fm.createDirectory(at: paths.bezels, withIntermediateDirectories: true)
        try? data.write(to: destination, options: .atomic)
    }

    // MARK: Download

    struct DownloadResult: Sendable {
        var candidate: ArtworkCandidate
        var data: Data?
        var ext: String?
        var error: String?
    }

    func fetch(_ candidate: ArtworkCandidate, context: ScrapeContext) async -> DownloadResult {
        // ScreenScraper media downloads share the account's request budget.
        if candidate.usesScreenScraperSlot, let screenScraper = context.screenScraper {
            if !(await screenScraper.waitForSlot()) {
                return DownloadResult(candidate: candidate, data: nil, ext: nil, error: "ScreenScraper quota reached")
            }
        }
        await context.limiter.acquire()
        var lastError = "no usable URL"
        for url in candidate.urls {
            if Task.isCancelled { lastError = "cancelled"; break }
            do {
                let fetched: (Data, Int)
                if candidate.kind == .preview {
                    fetched = try await ScrapeHTTP.downloadedData(session, url)
                } else {
                    fetched = try await ScrapeHTTP.data(session, url, timeout: 90)
                }
                guard (200..<300).contains(fetched.1) else {
                    lastError = "HTTP \(fetched.1)"
                    continue
                }
                if candidate.kind == .preview {
                    guard fetched.0.count > 1024 else { lastError = "video too small"; continue }
                    await context.limiter.release()
                    return DownloadResult(candidate: candidate, data: fetched.0, ext: "mp4", error: nil)
                }
                // Bezels need the transparent screen hole, so only PNG is acceptable.
                let allowedExtensions = candidate.kind == .bezel ? ["png"] : ["png", "jpg", "webp"]
                guard let ext = ArtworkImageSniffer.fileExtension(for: fetched.0), allowedExtensions.contains(ext) else {
                    lastError = "response was not a PNG, JPEG or WebP image"
                    continue
                }
                await context.limiter.release()
                return DownloadResult(candidate: candidate, data: fetched.0, ext: ext, error: nil)
            } catch {
                lastError = error.localizedDescription
            }
        }
        await context.limiter.release()
        return DownloadResult(candidate: candidate, data: nil, ext: nil, error: lastError)
    }
}
