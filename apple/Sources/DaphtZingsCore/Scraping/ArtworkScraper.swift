import Foundation

/// Downloads artwork for the user's own library into `paths.artwork/<game.id>/`
/// (`marquee`, `boxart`, `snap`, `title`, `logo`, `fanart`, `cabinet`, `preview.mp4`) and records
/// provider + URL of every file in `sources.json`.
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
        var limiter: ScrapeDownloadLimiter
    }

    struct GameOutcome: Sendable {
        var gameID: String
        var title: String
        var kinds: [String] = []
        var notFound = false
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

        let context = ScrapeContext(
            launchBox: matcher,
            arcadeDatabase: ArcadeDatabaseClient(session: session, throttle: ScrapeThrottle(minInterval: 0.5)),
            screenScraper: screenScraper,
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

        var wanted = Set(ArtworkKind.allCases)
        if !(options.includeVideo && context.screenScraper != nil && !quiet) { wanted.remove(.preview) }
        if !options.overwriteExisting {
            for kind in ArtworkKind.allCases where store.existingFile(kind: kind, in: directory) != nil {
                wanted.remove(kind)
            }
        }
        if wanted.isEmpty { return outcome }   // already complete

        var chosen: [ArtworkKind: ArtworkCandidate] = [:]
        func missing() -> Set<ArtworkKind> { return wanted.subtracting(chosen.keys) }

        // 1. LaunchBox
        if options.useLaunchBox, let matcher = context.launchBox {
            let entries = matcher.match(title: game.title, year: game.year)
            if !entries.isEmpty {
                for (kind, image) in LaunchBoxMatcher.pickImages(from: entries) where wanted.contains(kind) {
                    let urls = LaunchBoxMatcher.imageURLs(file: image.file)
                    guard let first = urls.first else { continue }
                    chosen[kind] = ArtworkCandidate(kind: kind, urls: urls, provider: ScrapeProvider.launchBox,
                                                    sourceURL: first.absoluteString)
                }
            }
        }

        // 2. Arcade Database
        if options.useArcadeDatabase, let mameSet = game.mameSet, !mameSet.isEmpty, !missing().isEmpty, !Task.isCancelled {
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
        if let screenScraper = context.screenScraper, !quiet, !missing().isEmpty, !Task.isCancelled {
            do {
                let found = try await screenScraper.candidates(for: game, includeVideo: options.includeVideo)
                for candidate in found where missing().contains(candidate.kind) {
                    chosen[candidate.kind] = candidate
                }
            } catch {
                outcome.errors.append("\(game.title): ScreenScraper: \(error.localizedDescription)")
            }
        }

        if chosen.isEmpty {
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
                } catch {
                    outcome.errors.append("\(game.title): could not write \(candidate.kind.rawValue): \(error.localizedDescription)")
                }
            }
        }
        do {
            try store.mergeSources(gameID: game.id, entries: entries, in: directory)
        } catch {
            outcome.errors.append("\(game.title): could not write sources.json: \(error.localizedDescription)")
        }
        outcome.kinds = ArtworkKind.allCases.filter { written.contains($0) }.map { $0.rawValue }
        return outcome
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
                guard let ext = ArtworkImageSniffer.fileExtension(for: fetched.0), ["png", "jpg", "webp"].contains(ext) else {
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
