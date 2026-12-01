import SwiftUI
import AppKit
import DaphtZingsCore

// MARK: - Categories

enum BBCategory: CaseIterable, Identifiable, Hashable {
    case all, arcade, singe, lightgun, remaster, fanMade, homebrew

    var id: Self { self }

    var title: String {
        switch self {
        case .all: return "All"
        case .arcade: return "Arcade Originals"
        case .singe: return "Singe"
        case .lightgun: return "Light Gun"
        case .remaster: return "Remasters"
        case .fanMade: return "Fan-Made"
        case .homebrew: return "Homebrew"
        }
    }

    var gameCategory: GameCategory? {
        switch self {
        case .all: return nil
        case .arcade: return .arcadeOriginal
        case .singe: return .singePort
        case .lightgun: return .lightgun
        case .remaster: return .remaster
        case .fanMade: return .fanMade
        case .homebrew: return .homebrew
        }
    }

    var color: Color {
        gameCategory?.themeColor ?? Color(red: 0.55, green: 0.48, blue: 1.0)
    }

    func matches(_ game: Game) -> Bool {
        guard let c = gameCategory else { return true }
        return game.category == c
    }
}

// MARK: - Markdown blocks for the info overlay

struct BBBlock: Identifiable {
    enum Kind { case heading, paragraph, bullet }
    let id: Int
    let kind: Kind
    let text: String
}

enum BBMarkdown {
    static func parse(_ markdown: String) -> [BBBlock] {
        var blocks: [BBBlock] = []
        var paragraph: [String] = []

        func flush() {
            guard !paragraph.isEmpty else { return }
            blocks.append(BBBlock(id: blocks.count, kind: .paragraph, text: paragraph.joined(separator: " ")))
            paragraph = []
        }

        let normalized = markdown.replacingOccurrences(of: "\r\n", with: "\n")
        for raw in normalized.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                flush()
            } else if line.hasPrefix("#") {
                flush()
                let text = line.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces)
                if !text.isEmpty { blocks.append(BBBlock(id: blocks.count, kind: .heading, text: text)) }
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
                flush()
                blocks.append(BBBlock(id: blocks.count, kind: .bullet, text: String(line.dropFirst(2))))
            } else {
                paragraph.append(line)
            }
        }
        flush()
        return blocks
    }

    static func inline(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
}

// MARK: - Model

@MainActor
final class BigBoxModel: ObservableObject {
    let app: AppModel
    let video = BBVideoController()
    private let controllers = BBControllerHub()
    private let exitHandler: () -> Void

    @Published private(set) var list: [Game] = []
    @Published private(set) var categoryIndex = 0
    @Published private(set) var index = 0
    @Published private(set) var showSplash = true
    @Published private(set) var showInfo = false
    @Published private(set) var infoBlocks: [BBBlock] = []
    @Published private(set) var infoCursor = 0
    @Published private(set) var isAttract = false
    @Published private(set) var attractSeed = 0
    @Published private(set) var toast: String?
    @Published private(set) var controllerName: String?

    var soundsEnabled = true

    private var started = false
    private var artCache: [String: BBArt] = [:]
    private var lastIDByCategory: [Int: String] = [:]
    private var keyMonitor: Any?
    private var lastInput = Date()
    private var lastTick = Date.distantPast
    private var splashTask: Task<Void, Never>?
    private var idleTask: Task<Void, Never>?
    private var attractTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private let tickSound = NSSound(named: NSSound.Name("Tink"))

    private enum Keys {
        static let lastGame = "bigBoxLastGame"
        static let category = "bigBoxCategory"
    }

    init(app: AppModel, onExit: @escaping () -> Void) {
        self.app = app
        self.exitHandler = onExit
    }

    // MARK: Derived

    var category: BBCategory { BBCategory.allCases[categoryIndex] }

    var selected: Game? {
        list.indices.contains(index) ? list[index] : nil
    }

    var selectedArt: BBArt? { selected.map { art(for: $0) } }

    func art(for game: Game) -> BBArt {
        if let hit = artCache[game.id] { return hit }
        let resolved = BBArt(app.assets(for: game))
        artCache[game.id] = resolved
        return resolved
    }

    var canPlaySelected: Bool {
        guard let g = selected else { return false }
        return app.availability(for: g).isPlayable
    }

    var selectedAvailabilityLabel: String {
        guard let g = selected else { return "" }
        return app.availability(for: g).label
    }

    func availabilityLabel(for game: Game) -> (text: String, playable: Bool) {
        let a = app.availability(for: game)
        return (a.label, a.isPlayable)
    }

    func history(for game: Game) -> HistoryDocument? {
        app.history(for: game)
    }

    // MARK: Lifecycle

    func start() {
        guard !started else { return }
        started = true
        lastInput = Date()

        let defaults = UserDefaults.standard
        let savedCategory = defaults.integer(forKey: Keys.category)
        categoryIndex = BBCategory.allCases.indices.contains(savedCategory) ? savedCategory : 0
        let wanted = defaults.string(forKey: Keys.lastGame)
        rebuildList(keeping: wanted)
        if let id = wanted, selected?.id != id {
            // Saved game isn't in the saved category any more: fall back to All.
            categoryIndex = 0
            rebuildList(keeping: id)
        }

        installMonitor()
        controllers.onAction = { [weak self] action in self?.handle(action) }
        controllers.onConnectionChange = { [weak self] name in self?.controllerName = name }
        controllers.start()
        NSCursor.setHiddenUntilMouseMoves(true)

        selectionChanged(sound: false, videoDelay: .milliseconds(1500))

        splashTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1200))
            guard !Task.isCancelled, let self else { return }
            withAnimation(.easeOut(duration: 0.4)) { self.showSplash = false }
            self.lastInput = Date()
        }
        idleTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self else { return }
                self.idleTick()
            }
        }
    }

    func stop() {
        guard started else { return }
        started = false
        splashTask?.cancel(); splashTask = nil
        idleTask?.cancel(); idleTask = nil
        attractTask?.cancel(); attractTask = nil
        toastTask?.cancel(); toastTask = nil
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        controllers.stop()
        controllers.onAction = nil
        controllers.onConnectionChange = nil
        video.stop()
        persist()
        isAttract = false
        showInfo = false
    }

    func gamesChanged() {
        guard started else { return }
        artCache.removeAll()
        rebuildList(keeping: selected?.id)
        selectionChanged(sound: false, videoDelay: .milliseconds(450))
    }

    // MARK: List / selection

    private func rebuildList(keeping keepID: String?) {
        let cat = category
        let filtered = app.games.filter { cat.matches($0) }
        list = filtered.sorted {
            $0.sortTitle.localizedCaseInsensitiveCompare($1.sortTitle) == .orderedAscending
        }
        if let keepID, let i = list.firstIndex(where: { $0.id == keepID }) {
            index = i
        } else {
            index = 0
        }
    }

    private func wrap(_ i: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        return ((i % count) + count) % count
    }

    func game(atOffset offset: Int) -> Game? {
        guard !list.isEmpty else { return nil }
        return list[wrap(index + offset, count: list.count)]
    }

    private func move(by delta: Int) {
        guard list.count > 1 else { return }
        index = wrap(index + delta, count: list.count)
        selectionChanged(sound: true, videoDelay: .milliseconds(400))
    }

    private func changeCategory(by delta: Int) {
        let count = BBCategory.allCases.count
        if let id = selected?.id { lastIDByCategory[categoryIndex] = id }
        withAnimation(Theme.spring) {
            categoryIndex = wrap(categoryIndex + delta, count: count)
            rebuildList(keeping: lastIDByCategory[categoryIndex])
        }
        selectionChanged(sound: true, videoDelay: .milliseconds(400))
    }

    private func selectionChanged(sound: Bool, videoDelay: Duration) {
        if sound { tick() }
        guard let g = selected else {
            video.request(nil, delay: .zero)
            return
        }
        video.request(art(for: g).video, delay: videoDelay)
        prefetch()
        persist()
    }

    private func persist() {
        let defaults = UserDefaults.standard
        defaults.set(categoryIndex, forKey: Keys.category)
        if let id = selected?.id { defaults.set(id, forKey: Keys.lastGame) }
    }

    /// ±3 neighbours, nearest first, decoded off the main thread.
    private func prefetch() {
        guard !list.isEmpty else { return }
        for offset in [0, 1, -1, 2, -2, 3, -3] {
            guard let g = game(atOffset: offset) else { continue }
            let a = art(for: g)
            if let u = a.logo { BBImageCache.shared.prefetch(u, maxPixel: BBSize.logo) }
            if let u = a.backdrop { BBImageCache.shared.prefetch(u, maxPixel: BBSize.backdrop) }
            if offset == 0 || abs(offset) == 1 {
                if let u = a.snap { BBImageCache.shared.prefetch(u, maxPixel: BBSize.snap) }
                if let u = a.box { BBImageCache.shared.prefetch(u, maxPixel: BBSize.box) }
            }
        }
    }

    // MARK: Actions

    func handle(_ action: BBAction) {
        noteInput()
        if showSplash {
            if action == .back { requestExit() }
            return
        }
        if isAttract {
            exitAttract()
            return
        }
        if showInfo {
            handleInfo(action)
            return
        }
        switch action {
        case .up: move(by: -1)
        case .down: move(by: 1)
        case .pageUp: move(by: -5)
        case .pageDown: move(by: 5)
        case .left, .prevCategory: changeCategory(by: -1)
        case .right, .nextCategory: changeCategory(by: 1)
        case .select: playSelected()
        case .info: openInfo()
        case .favorite: showToast("Favorites aren't available yet")
        case .back: requestExit()
        }
    }

    private func handleInfo(_ action: BBAction) {
        let last = max(0, infoBlocks.count - 1)
        switch action {
        case .up: infoCursor = max(0, infoCursor - 1)
        case .down: infoCursor = min(last, infoCursor + 1)
        case .pageUp: infoCursor = max(0, infoCursor - 4)
        case .pageDown: infoCursor = min(last, infoCursor + 4)
        case .select: playSelected()
        case .back, .info: closeInfo()
        case .favorite: openInLibrary()
        case .left, .right, .prevCategory, .nextCategory: break
        }
    }

    func playSelected() {
        guard let g = selected else { return }
        let availability = app.availability(for: g)
        guard availability.isPlayable else {
            showToast("\(g.title): \(availability.label)")
            if !showInfo { openInfo() }
            return
        }
        app.play(g)
    }

    func openInfo() {
        guard let g = selected else { return }
        let text: String
        if let doc = app.history(for: g), !doc.markdown.isEmpty {
            text = doc.markdown
        } else if let overview = g.overview, !overview.isEmpty {
            text = overview
        } else {
            text = g.summary
        }
        infoBlocks = BBMarkdown.parse(text)
        infoCursor = 0
        withAnimation(.easeOut(duration: 0.22)) { showInfo = true }
    }

    func closeInfo() {
        withAnimation(.easeOut(duration: 0.18)) { showInfo = false }
    }

    func openInLibrary() {
        guard let g = selected else { return }
        app.showDetail(g)
        requestExit()
    }

    func requestExit() {
        stop()
        exitHandler()
    }

    func showToast(_ text: String) {
        toastTask?.cancel()
        withAnimation(.easeOut(duration: 0.2)) { toast = text }
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.4))
            guard !Task.isCancelled, let self else { return }
            withAnimation(.easeIn(duration: 0.25)) { self.toast = nil }
        }
    }

    // MARK: Sound

    private func tick() {
        guard soundsEnabled, let s = tickSound else { return }
        let now = Date()
        guard now.timeIntervalSince(lastTick) > 0.045 else { return }
        lastTick = now
        s.stop()
        s.volume = 0.22
        s.play()
    }

    // MARK: Attract mode

    private func noteInput() {
        lastInput = Date()
    }

    private func idleTick() {
        guard started, !isAttract, !showSplash, !showInfo else { return }
        guard NSApp.isActive, list.count > 1 else { return }
        if Date().timeIntervalSince(lastInput) >= 60 { enterAttract() }
    }

    private func enterAttract() {
        withAnimation(.easeInOut(duration: 0.6)) { isAttract = true }
        attractTask?.cancel()
        attractTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                self.attractAdvance()
                try? await Task.sleep(for: .seconds(8))
            }
        }
    }

    private func attractAdvance() {
        guard list.count > 1 else { return }
        var next = Int.random(in: 0..<list.count)
        if next == index { next = (next + 1) % list.count }
        index = next
        attractSeed += 1
        selectionChanged(sound: false, videoDelay: .milliseconds(300))
    }

    private func exitAttract() {
        attractTask?.cancel()
        attractTask = nil
        noteInput()
        withAnimation(.easeInOut(duration: 0.4)) { isAttract = false }
        selectionChanged(sound: false, videoDelay: .milliseconds(400))
    }

    // MARK: Keyboard

    private func installMonitor() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .scrollWheel]) { [weak self] event in
            guard let self else { return event }
            let type = event.type
            let code = event.keyCode
            let mods = event.modifierFlags
            let isRepeat = type == .keyDown ? event.isARepeat : false
            let consumed: Bool = MainActor.assumeIsolated {
                self.handleEvent(type: type, code: code, mods: mods, isRepeat: isRepeat)
            }
            return consumed ? nil : event
        }
    }

    private func handleEvent(type: NSEvent.EventType, code: UInt16, mods: NSEvent.ModifierFlags, isRepeat: Bool) -> Bool {
        guard started else { return false }
        if type != .keyDown {
            noteInput()
            if isAttract {
                exitAttract()
                return type == .leftMouseDown
            }
            return false
        }
        guard mods.intersection([.command, .control, .option]).isEmpty else { return false }

        let action: BBAction?
        switch code {
        case 126: action = .up
        case 125: action = .down
        case 123: action = .left
        case 124: action = .right
        case 36, 76, 49: action = .select
        case 53: action = .back
        case 34: action = .info
        case 3: action = .favorite
        case 116: action = .pageUp
        case 121: action = .pageDown
        case 33: action = .prevCategory
        case 30: action = .nextCategory
        default: action = nil
        }
        guard let action else {
            noteInput()
            if isAttract { exitAttract(); return true }
            return false
        }
        let repeatable: [BBAction] = [.up, .down, .left, .right, .pageUp, .pageDown]
        if isRepeat && !repeatable.contains(action) { return true }
        handle(action)
        return true
    }
}
