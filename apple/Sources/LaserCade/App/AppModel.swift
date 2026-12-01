import SwiftUI
import AppKit
import LaserCadeCore

// MARK: - Supporting types

enum ViewMode: String, CaseIterable, Identifiable, Sendable {
    case list, arcade, flip

    var id: String { rawValue }

    var title: String {
        switch self {
        case .arcade: return "Arcade"
        case .flip: return "Flip"
        case .list: return "List"
        }
    }

    var systemImage: String {
        switch self {
        case .arcade: return "cube.transparent"
        case .flip: return "rectangle.stack"
        case .list: return "list.bullet.rectangle"
        }
    }
}

enum StatusFilter: String, CaseIterable, Identifiable, Sendable {
    case all, playable, missing, history

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "All"
        case .playable: return "Playable"
        case .missing: return "Missing files"
        case .history: return "History"
        }
    }
}

struct GameFilter: Equatable {
    var category: GameCategory? = nil
    var status: StatusFilter = .all

    var isActive: Bool { category != nil || status != .all }
}

enum ImportModeChoice: String, CaseIterable, Identifiable {
    case copy, move, symlink

    var id: String { rawValue }

    var title: String {
        switch self {
        case .copy: return "Copy into library"
        case .move: return "Move into library"
        case .symlink: return "Link (keep originals in place)"
        }
    }

    var mode: ImportService.Mode {
        switch self {
        case .copy: return .copy
        case .move: return .move
        case .symlink: return .symlink
        }
    }
}

struct ImportReportItem: Identifiable {
    let id = UUID()
    let report: ImportReport
}

/// Asks the root view to show the "Add Your Own Files" wizard.
struct ImportWizardRequest: Identifiable {
    let id = UUID()
    /// Game to start with (nil lets the user pick, or lets the dropped files pick).
    var gameID: String?
    /// Open on the "Check my library" tab.
    var startsInLibraryCheck = false
}

struct PlayFailure: Identifiable {
    let id = UUID()
    let gameTitle: String
    let exitCode: Int32
    let log: String
}

// MARK: - AppModel

@MainActor
final class AppModel: ObservableObject {
    // Catalog + library state
    @Published private(set) var games: [Game] = []
    @Published private(set) var installs: [String: GameInstall] = [:]
    @Published private(set) var paths: LibraryPaths
    @Published private(set) var globalSettings: HypseusSettings
    @Published private(set) var hypseusURL: URL?

    // Selection / navigation
    @Published var selection: String?          // Game.ID of the focused game
    @Published var detailGameID: String?       // game shown in the detail panel
    @Published var viewMode: ViewMode {
        didSet { UserDefaults.standard.set(viewMode.rawValue, forKey: Keys.viewMode) }
    }
    @Published var filter = GameFilter()
    @Published var searchText = ""
    @Published var focusSearchToken = 0
    @Published var contentFocusToken = 0

    // Activity
    @Published private(set) var isScanning = false
    @Published private(set) var isSyncing = false
    @Published private(set) var isImporting = false
    @Published private(set) var runningGameID: String?
    @Published private(set) var lastSyncTag: String?
    @Published var syncMessage: String?
    @Published private(set) var isScrapingArt = false
    @Published private(set) var artProgress: ArtworkScrapeProgress?
    @Published var artMessage: String?
    @Published private(set) var artworkVersion = 0

    // LaunchBox-style library state (7.4)
    /// Bumped whenever user data (favorites, ratings, playlists, play stats) changes so views refresh.
    @Published private(set) var libraryVersion = 0
    /// nil = all games.
    @Published var selectedPlaylistID: String? = nil {
        didSet { if oldValue != selectedPlaylistID { playlistCache.removeAll() } }
    }
    /// Drives the startup overlay shown while Hypseus boots.
    @Published private(set) var launchingGame: Game? = nil
    @Published var sidebarVisible: Bool {
        didSet { UserDefaults.standard.set(sidebarVisible, forKey: Keys.sidebarVisible) }
    }

    // Presentation
    @Published var lastError: String?
    @Published var importReportItem: ImportReportItem?
    @Published var importWizardRequest: ImportWizardRequest?
    @Published var playFailure: PlayFailure?
    @Published var showHypseusMissing = false

    // Preferences
    @Published var importMode: ImportModeChoice {
        didSet { UserDefaults.standard.set(importMode.rawValue, forKey: Keys.importMode) }
    }

    // Internals
    let supportDirectory: URL
    private let store: CatalogStore
    private var settingsStore: SettingsStore
    private var runner: HypseusRunner?
    private var scanTask: Task<Void, Never>?
    private var assetCache: [String: GameAssets] = [:]
    private var historyCache: [String: HistoryDocument] = [:]
    private let userLibrary: UserLibraryStore
    private var metadataCache: [String: GameMetadata] = [:]
    private var metadataMisses = Set<String>()
    private var playlistCache: [String: [Game]] = [:]
    private var launchTask: Task<Void, Never>?

    private enum Keys {
        static let sidebarVisible = "sidebarVisible"
        static let viewMode = "viewMode"
        static let paths = "libraryRoot"
        static let importMode = "importMode"
        static let customHypseus = "customHypseusPath"
        static let lastSyncTag = "lastSyncTag"
        static let autoSync = "autoSyncOnLaunch"
    }

    // MARK: Init

    init() {
        let fm = FileManager.default
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        let support = appSupport.appendingPathComponent("LaserCade", isDirectory: true)
        try? fm.createDirectory(at: support, withIntermediateDirectories: true)
        supportDirectory = support

        let defaults = UserDefaults.standard
        let savedRoot = defaults.string(forKey: Keys.paths).map { URL(fileURLWithPath: $0, isDirectory: true) }
        // External roots live in <root>/external.json (owned by LaserCadeCore).
        paths = LibraryPaths.load(root: savedRoot ?? LibraryPaths.default.root)

        let settings = SettingsStore(directory: support)
        settingsStore = settings
        globalSettings = settings.global()

        viewMode = ViewMode(rawValue: defaults.string(forKey: Keys.viewMode) ?? "") ?? .list
        importMode = ImportModeChoice(rawValue: defaults.string(forKey: Keys.importMode) ?? "") ?? .copy
        lastSyncTag = defaults.string(forKey: Keys.lastSyncTag)
        sidebarVisible = defaults.object(forKey: Keys.sidebarVisible) as? Bool ?? true
        userLibrary = UserLibraryStore(directory: support)

        let bundle = Bundle.module
        let catalogURL = bundle.url(forResource: "catalog", withExtension: "json", subdirectory: "data")
            ?? support.appendingPathComponent("missing-catalog.json")
        let historyURL = (bundle.resourceURL ?? support).appendingPathComponent("data/history", isDirectory: true)
        store = CatalogStore(bundledCatalogURL: catalogURL,
                             historyDirectoryURL: historyURL,
                             userCatalogURL: support.appendingPathComponent("catalog.user.json"))

        // Everything is initialised; safe to call methods now.
        try? paths.createDirectories()
        reloadCatalog()
        refreshHypseus()
        rescan()

        if defaults.bool(forKey: Keys.autoSync) {
            Task { [weak self] in await self?.syncScripts() }
        }
    }

    // MARK: Catalog

    func reloadCatalog() {
        do {
            try store.reload()
        } catch {
            lastError = "Couldn’t load the game catalog: \(error.localizedDescription)"
        }
        games = store.games
        historyCache.removeAll()
        playlistCache.removeAll()
        if let id = selection, game(id: id) == nil { selection = nil }
    }

    func game(id: String) -> Game? {
        games.first { $0.id == id }
    }

    func versions(of game: Game) -> [Game] {
        games.filter { $0.workId == game.workId && $0.id != game.id }
    }

    func history(for game: Game) -> HistoryDocument? {
        if let cached = historyCache[game.workId] { return cached }
        guard let doc = store.history(for: game) else { return nil }
        historyCache[game.workId] = doc
        return doc
    }

    func assets(for game: Game) -> GameAssets {
        if let cached = assetCache[game.id] { return cached }
        let resolved = AssetResolver(paths: paths).assets(for: game)
        assetCache[game.id] = resolved
        return resolved
    }

    func availability(for game: Game) -> Availability {
        if let install = installs[game.id] { return install.availability }
        return game.category == .historyOnly ? .historyOnly : .notInstalled
    }

    // MARK: Filtering

    var filteredGames: [Game] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base: [Game]
        if let id = selectedPlaylistID, let playlist = playlists.first(where: { $0.id == id }) {
            base = gamesInPlaylist(playlist)
        } else {
            base = games
        }
        return base.filter { game in
            if let category = filter.category, game.category != category { return false }
            let availability = availability(for: game)
            switch filter.status {
            case .all: break
            case .playable: if !availability.isPlayable { return false }
            case .missing: if !availability.isMissingFiles { return false }
            case .history:
                if !(game.category == .historyOnly || availability == .historyOnly) { return false }
            }
            if query.isEmpty { return true }
            if game.title.lowercased().contains(query) { return true }
            if let maker = game.maker, maker.lowercased().contains(query) { return true }
            if let year = game.year, String(year).contains(query) { return true }
            if game.category.displayName.lowercased().contains(query) { return true }
            return game.tags.contains { $0.lowercased().contains(query) }
        }
    }

    // MARK: Scanning

    func rescan() {
        scanTask?.cancel()
        let scanner = LibraryScanner(paths: paths)
        let snapshot = games
        isScanning = true
        scanTask = Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                scanner.scan(games: snapshot)
            }.value
            guard !Task.isCancelled, let self else { return }
            self.installs = result
            self.assetCache.removeAll()
            self.bumpLibrary()
            self.isScanning = false
        }
    }

    // MARK: Play

    func play(_ game: Game) {
        guard runningGameID == nil else { return }
        guard let install = installs[game.id], install.availability.isPlayable else {
            lastError = "\(game.title) can’t be played yet: \(availability(for: game).label)."
            return
        }
        refreshHypseus()
        guard let executable = hypseusURL else {
            showHypseusMissing = true
            return
        }
        do {
            let args = try LaunchCommandBuilder(paths: paths)
                .arguments(for: game, install: install, settings: settingsStore.effective(for: game.id))
            let newRunner = HypseusRunner(executable: executable)
            runner = newRunner
            runningGameID = game.id
            let title = game.title
            let gameID = game.id
            let startedAt = Date()
            try newRunner.launch(arguments: args, workingDirectory: install.homeDir ?? paths.hypseusHome) { [weak self] code, log in
                let endedAt = Date()
                Task { @MainActor in
                    self?.playFinished(gameID: gameID, title: title, start: startedAt, end: endedAt, exitCode: code, log: log)
                }
            }
            beginLaunchOverlay(for: game, executable: executable)
        } catch LaunchError.hypseusNotFound {
            runningGameID = nil
            runner = nil
            showHypseusMissing = true
        } catch {
            runningGameID = nil
            runner = nil
            lastError = "Couldn’t start \(game.title): \(error.localizedDescription)"
        }
    }

    func stopPlaying() {
        runner?.terminate()
    }

    private func playFinished(gameID: String, title: String, start: Date, end: Date, exitCode: Int32, log: String) {
        runningGameID = nil
        runner = nil
        dismissLaunchOverlay()
        // A session that crashed straight away shouldn't count as a play.
        if exitCode == 0 || end.timeIntervalSince(start) >= 5 {
            do {
                try userLibrary.recordSession(gameID: gameID, start: start, end: end)
            } catch {
                lastError = "Couldn’t save play statistics: \(error.localizedDescription)"
            }
            bumpLibrary()
        }
        if exitCode != 0 {
            playFailure = PlayFailure(gameTitle: title, exitCode: exitCode, log: log)
        }
    }

    // MARK: Launch overlay

    /// Shows the startup overlay for about 2.5 s, or until Hypseus's window appears (after a short minimum
    /// so the animation always reads).
    private func beginLaunchOverlay(for game: Game, executable: URL) {
        launchTask?.cancel()
        launchingGame = game
        let processName = executable.lastPathComponent.lowercased()
        launchTask = Task { [weak self] in
            let started = Date()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 150_000_000)
                let elapsed = Date().timeIntervalSince(started)
                if elapsed >= 2.5 { break }
                if elapsed >= 1.1, AppModel.hypseusWindowIsVisible(processName: processName) { break }
            }
            guard !Task.isCancelled, let self else { return }
            withAnimation(.easeInOut(duration: 0.5)) { self.launchingGame = nil }
            self.launchTask = nil
        }
    }

    func dismissLaunchOverlay() {
        launchTask?.cancel()
        launchTask = nil
        if launchingGame != nil {
            withAnimation(.easeInOut(duration: 0.35)) { launchingGame = nil }
        }
    }

    nonisolated private static func hypseusWindowIsVisible(processName: String) -> Bool {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return false }
        return list.contains { info in
            guard let owner = (info[kCGWindowOwnerName as String] as? String)?.lowercased() else { return false }
            return owner.contains("hypseus") || owner == processName
        }
    }

    // MARK: Hypseus binary

    var customHypseusPath: String? {
        UserDefaults.standard.string(forKey: Keys.customHypseus)
    }

    func refreshHypseus() {
        if let custom = customHypseusPath, FileManager.default.isExecutableFile(atPath: custom) {
            hypseusURL = URL(fileURLWithPath: custom)
        } else {
            hypseusURL = HypseusRunner.locateExecutable(paths: paths, bundleResources: Bundle.main.resourceURL)
        }
    }

    func chooseHypseusBinary() {
        let panel = NSOpenPanel()
        panel.title = "Choose the Hypseus executable"
        panel.prompt = "Use This Binary"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        UserDefaults.standard.set(url.path, forKey: Keys.customHypseus)
        refreshHypseus()
    }

    func clearCustomHypseus() {
        UserDefaults.standard.removeObject(forKey: Keys.customHypseus)
        refreshHypseus()
    }

    // MARK: Import

    func importDropped(_ urls: [URL]) {
        guard !urls.isEmpty, !isImporting else { return }
        let service = ImportService(paths: paths, games: games)
        let mode = importMode.mode
        isImporting = true
        Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                Result { try service.importItems(urls, mode: mode) }
            }.value
            guard let self else { return }
            self.isImporting = false
            switch result {
            case .success(let report):
                self.importReportItem = ImportReportItem(report: report)
                self.reloadCatalog()
                self.rescan()
            case .failure(let error):
                self.lastError = "Import failed: \(error.localizedDescription)"
            }
        }
    }

    /// Opens the step-by-step "Add Your Own Files" wizard, optionally on one game.
    func openImportWizard(for gameID: String?) {
        importWizardRequest = ImportWizardRequest(gameID: gameID)
    }

    /// Opens the wizard on its "Check my library" tab.
    func openLibraryCheck() {
        importWizardRequest = ImportWizardRequest(gameID: nil, startsInLibraryCheck: true)
    }

    /// Like `rescan()`, but returns once the new results are in place (the wizard needs that before it offers Play).
    func rescanAndWait() async {
        scanTask?.cancel()
        let scanner = LibraryScanner(paths: paths)
        let snapshot = games
        isScanning = true
        let result = await Task.detached(priority: .userInitiated) {
            scanner.scan(games: snapshot)
        }.value
        installs = result
        assetCache.removeAll()
        bumpLibrary()
        isScanning = false
    }

    /// Adds a folder as an extra (EmuELEC / Batocera style) library root without asking again.
    func registerExternalRoot(_ url: URL) {
        guard !paths.externalRoots.contains(url) else { return }
        paths.externalRoots.append(url)
        persistPaths()
    }

    func presentImportPanel() {
        let panel = NSOpenPanel()
        panel.title = "Import discs, ROMs and scripts"
        panel.message = "Choose .zip ROMs, .daphne folders, .m2v/.ogg media, frame files, .singe scripts, or whole folders."
        panel.prompt = "Import"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        importDropped(panel.urls)
    }

    // MARK: Sync

    func syncScripts() async {
        guard !isSyncing else { return }
        isSyncing = true
        syncMessage = nil
        defer { isSyncing = false }
        do {
            let report = try await ScriptSync(paths: paths).sync(knownGames: games)
            for game in report.newGames {
                try? store.addUserGame(game)
            }
            lastSyncTag = report.releaseTag
            UserDefaults.standard.set(report.releaseTag, forKey: Keys.lastSyncTag)
            syncMessage = "Synced \(report.releaseTag): \(report.installedPackages.count) packages, \(report.newGames.count) new games."
            reloadCatalog()
            rescan()
        } catch {
            syncMessage = "Sync failed: \(error.localizedDescription)"
            lastError = syncMessage
        }
    }

    // MARK: Artwork

    var artworkOptions: ArtworkScraperOptions {
        get {
            guard let data = UserDefaults.standard.data(forKey: "artworkOptions"),
                  let opts = try? JSONDecoder().decode(ArtworkScraperOptions.self, from: data) else { return ArtworkScraperOptions() }
            return opts
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) { UserDefaults.standard.set(data, forKey: "artworkOptions") }
            objectWillChange.send()
        }
    }

    /// Downloads marquees, cabinets, flyers, snaps and title screens for the given games
    /// (default: every game in the catalog) into ~/LaserCade/artwork/<id>/.
    func downloadArtwork(for subset: [Game]? = nil) async {
        guard !isScrapingArt else { return }
        isScrapingArt = true
        artMessage = nil
        defer { isScrapingArt = false; artProgress = nil }
        let targets = subset ?? games
        let scraper = ArtworkScraper(paths: paths, options: artworkOptions)
        let report = await scraper.scrape(games: targets) { progress in
            Task { @MainActor [weak self] in self?.artProgress = progress }
        }
        let files = report.downloaded.values.reduce(0) { $0 + $1.count }
        assetCache.removeAll()
        metadataCache.removeAll()
        metadataMisses.removeAll()
        artMessage = "Artwork: \(files) images for \(report.downloaded.count) games · \(report.notFound.count) not found" + (report.errors.isEmpty ? "" : " · \(report.errors.count) errors")
        artworkVersion += 1
        bumpLibrary()
    }

    // MARK: User library (7.4)

    private func bumpLibrary() {
        playlistCache.removeAll()
        libraryVersion += 1
    }

    func userData(for game: Game) -> GameUserData { userLibrary.data(for: game.id) }
    func userData(for gameID: String) -> GameUserData { userLibrary.data(for: gameID) }

    private func mutateUserData(_ gameID: String, _ change: (inout GameUserData) -> Void) {
        do {
            try userLibrary.update(gameID, change)
        } catch {
            lastError = "Couldn’t save your library data: \(error.localizedDescription)"
        }
        bumpLibrary()
    }

    func toggleFavorite(_ game: Game) { toggleFavorite(game.id) }
    func toggleFavorite(_ gameID: String) {
        mutateUserData(gameID) { $0.favorite.toggle() }
    }

    func setFavorite(_ gameID: String, _ favorite: Bool) {
        mutateUserData(gameID) { $0.favorite = favorite }
    }

    func setCompleted(_ game: Game, _ completed: Bool) { setCompleted(game.id, completed) }
    func setCompleted(_ gameID: String, _ completed: Bool) {
        mutateUserData(gameID) { $0.completed = completed }
    }

    /// `nil` or `0` clears the rating; otherwise 1–5.
    func setRating(_ game: Game, _ rating: Int?) { setRating(game.id, rating) }
    func setRating(_ gameID: String, _ rating: Int?) {
        let value: Int? = rating.flatMap { $0 <= 0 ? nil : min($0, 5) }
        mutateUserData(gameID) { $0.userRating = value }
    }

    func setNotes(_ game: Game, _ notes: String) { setNotes(game.id, notes) }
    func setNotes(_ gameID: String, _ notes: String) {
        mutateUserData(gameID) { $0.notes = notes }
    }

    // Metadata (artwork/<id>/metadata.json, cached)

    func metadata(for game: Game) -> GameMetadata? { metadata(for: game.id) }
    func metadata(for gameID: String) -> GameMetadata? {
        if let cached = metadataCache[gameID] { return cached }
        if metadataMisses.contains(gameID) { return nil }
        if let loaded = MetadataStore.load(gameID: gameID, paths: paths) {
            metadataCache[gameID] = loaded
            return loaded
        }
        metadataMisses.insert(gameID)
        return nil
    }

    // Playlists

    var playlists: [Playlist] { userLibrary.playlists }

    func isBuiltInPlaylist(_ playlist: Playlist) -> Bool {
        UserLibraryStore.defaultSmartPlaylists().contains { $0.id == playlist.id }
    }

    func gamesInPlaylist(_ playlist: Playlist) -> [Game] {
        if let cached = playlistCache[playlist.id] { return cached }
        let resolved = userLibrary.resolve(playlist, games: games, installs: installs) { id in
            self.metadata(for: id)
        }
        playlistCache[playlist.id] = resolved
        return resolved
    }

    @discardableResult
    func createPlaylist(named name: String) -> Playlist? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let playlist = Playlist(id: "user-" + UUID().uuidString, name: trimmed, symbol: "list.bullet.rectangle")
        return savePlaylist(playlist) ? playlist : nil
    }

    func renamePlaylist(_ playlist: Playlist, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isBuiltInPlaylist(playlist) else { return }
        var updated = playlists.first(where: { $0.id == playlist.id }) ?? playlist
        updated.name = trimmed
        savePlaylist(updated)
    }

    func deletePlaylist(_ playlist: Playlist) {
        guard !isBuiltInPlaylist(playlist) else { return }
        do { try userLibrary.deletePlaylist(id: playlist.id) } catch {
            lastError = "Couldn’t delete the playlist: \(error.localizedDescription)"
        }
        if selectedPlaylistID == playlist.id { selectedPlaylistID = nil }
        bumpLibrary()
    }

    func add(_ game: Game, to playlist: Playlist) {
        var updated = playlists.first(where: { $0.id == playlist.id }) ?? playlist
        guard !updated.isSmart, !updated.gameIDs.contains(game.id) else { return }
        updated.gameIDs.append(game.id)
        savePlaylist(updated)
    }

    func remove(_ game: Game, from playlist: Playlist) {
        var updated = playlists.first(where: { $0.id == playlist.id }) ?? playlist
        guard !updated.isSmart else { return }
        updated.gameIDs.removeAll { $0 == game.id }
        savePlaylist(updated)
    }

    func contains(_ game: Game, in playlist: Playlist) -> Bool {
        let current = playlists.first(where: { $0.id == playlist.id }) ?? playlist
        return current.gameIDs.contains(game.id)
    }

    @discardableResult
    private func savePlaylist(_ playlist: Playlist) -> Bool {
        defer { bumpLibrary() }
        do {
            try userLibrary.savePlaylist(playlist)
            return true
        } catch {
            lastError = "Couldn’t save the playlist: \(error.localizedDescription)"
            return false
        }
    }

    /// Most recently played games, newest first.
    func recentlyPlayed(limit: Int = 5) -> [Game] {
        let played: [(Game, Date)] = games.compactMap { game in
            guard let date = userLibrary.data(for: game.id).lastPlayed else { return nil }
            return (game, date)
        }
        return played.sorted { $0.1 > $1.1 }.prefix(limit).map { $0.0 }
    }

    // Sidebar selection

    func showAllGames() {
        withAnimation(Theme.quick) {
            selectedPlaylistID = nil
            filter.category = nil
        }
    }

    func showCategory(_ category: GameCategory) {
        withAnimation(Theme.quick) {
            selectedPlaylistID = nil
            filter.category = category
        }
    }

    func showPlaylist(_ playlist: Playlist) {
        withAnimation(Theme.quick) {
            filter.category = nil
            selectedPlaylistID = playlist.id
        }
    }

    // MARK: Settings

    func setGlobalSettings(_ settings: HypseusSettings) {
        globalSettings = settings
        do { try settingsStore.setGlobal(settings) } catch { lastError = "Couldn’t save settings: \(error.localizedDescription)" }
    }

    func override(for gameID: String) -> HypseusSettings? {
        settingsStore.override(for: gameID)
    }

    func setOverride(_ settings: HypseusSettings?, for gameID: String) {
        do { try settingsStore.setOverride(settings, for: gameID) } catch { lastError = "Couldn’t save game settings: \(error.localizedDescription)" }
    }

    // MARK: Library paths

    private func persistPaths() {
        UserDefaults.standard.set(paths.root.path, forKey: Keys.paths)
        try? paths.createDirectories()
        try? paths.saveExternalRoots()
        refreshHypseus()
        rescan()
    }

    func chooseLibraryRoot() {
        let panel = NSOpenPanel()
        panel.title = "Choose the LaserCade library folder"
        panel.prompt = "Use Folder"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        paths.root = url
        persistPaths()
    }

    func resetLibraryRoot() {
        paths.root = LibraryPaths.default.root
        persistPaths()
    }

    func addExternalRoot() {
        let panel = NSOpenPanel()
        panel.title = "Add an EmuELEC, Batocera or RetroPie library"
        panel.message = "Choose the folder that contains daphne/ and singe/ (usually the roms folder)."
        panel.prompt = "Add Library"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        for url in panel.urls where !paths.externalRoots.contains(url) {
            paths.externalRoots.append(url)
        }
        persistPaths()
    }

    func removeExternalRoot(_ url: URL) {
        paths.externalRoots.removeAll { $0 == url }
        persistPaths()
    }

    // MARK: Finder helpers

    func showInFinder(_ game: Game) {
        let fm = FileManager.default
        if let install = installs[game.id] {
            let candidates = [install.framefileURL, install.zluaURL, install.scriptURL, install.romURL,
                              install.mediaDirectoryURL, install.homeDir].compactMap { $0 }
            if let hit = candidates.first(where: { fm.fileExists(atPath: $0.path) }) {
                NSWorkspace.shared.activateFileViewerSelecting([hit])
                return
            }
        }
        NSWorkspace.shared.open(fm.fileExists(atPath: paths.root.path) ? paths.root : paths.root.deletingLastPathComponent())
    }

    /// Opens the folder where the missing files belong, creating it if needed so the user can drop files in.
    func revealMissingFiles(_ game: Game) {
        let fm = FileManager.default
        let folder = installs[game.id]?.mediaDirectoryURL
            ?? paths.vldp.appendingPathComponent(game.launch?.vldpFolder ?? game.id, isDirectory: true)
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(folder)
    }

    // MARK: Navigation

    func showDetail(_ game: Game) {
        selection = game.id
        withAnimation(Theme.slide) { detailGameID = game.id }
    }

    func closeDetail() {
        withAnimation(Theme.slide) { detailGameID = nil }
    }

    // MARK: Revisions

    /// The ROM and disc revision report for one game, or nil when the check doesn't apply (Singe games, unknown types).
    func revisionReport(for game: Game) async -> RevisionReport? {
        let paths = self.paths
        let install = installs[game.id]
        let extra = settingsStore.effective(for: game.id).extraArguments
        return await Task.detached(priority: .userInitiated) {
            RevisionChecker(paths: paths, database: BundledRevisions.database)
                .report(for: game, install: install, extraArguments: extra)
        }.value
    }

    /// The catalog entry that plays Hypseus game type `gameType`, preferring a version of the same work.
    func variant(forGameType gameType: String, near game: Game) -> Game? {
        let wanted = gameType.lowercased()
        let matches = games.filter { $0.id != game.id && $0.launch?.gameType.lowercased() == wanted }
        return matches.first { $0.workId == game.workId } ?? matches.first
    }

    func handle(url: URL) {
        if url.isFileURL {
            importDropped([url])
            return
        }
        guard url.scheme == "lasercade" else { return }
        let id = url.pathComponents.filter { $0 != "/" }.first ?? ""
        guard let target = game(id: id) else {
            lastError = "There’s no game with the id “\(id)” in the catalog."
            return
        }
        switch url.host {
        case "play":
            showDetail(target)
            play(target)
        case "game":
            showDetail(target)
        default:
            break
        }
    }
}
