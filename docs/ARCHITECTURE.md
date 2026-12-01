# DaphtZings Architecture & Contracts

This is the contract every part of the codebase builds against. If code and this doc disagree, fix one of them in the same change.

```
DaphtZings/
├── PRD.md · ROADMAP.md · README.md · LICENSE
├── data/
│   ├── catalog.json            ← schema v1 (below), shared by mac + web
│   ├── history/<workId>.md     ← one archive page per work
│   └── research/*.json         ← research agents' fact corrections + sources
├── docs/ARCHITECTURE.md · docs/FORMATS.md · docs/LEGAL.md
├── tools/                      ← python: scan frame files, rebuild catalog
├── apple/                      ← Swift package (macOS 14+, arm64)
│   ├── Package.swift
│   ├── Sources/DaphtZingsCore/ ← pure Foundation logic, no UI (unit-tested)
│   ├── Sources/DaphtZings/     ← SwiftUI app (executable target)
│   │   ├── App/ Theme/ Views/ (List, Flip, Detail, Settings, Import, Sidebar)
│   │   └── Arcade3D/           ← SceneKit walkthrough
│   ├── Tests/DaphtZingsCoreTests/
│   └── scripts/ build-app.sh · build-hypseus.sh
└── web/                        ← Vite + React + TS + Tailwind + react-three-fiber
```

## 1. Catalog schema v1 (`data/catalog.json`)

```jsonc
{
  "schemaVersion": 1,
  "generated": "2026-12-01",
  "hypseusVersion": "v3.0.2",
  "games": [{
    "id": "lair",                       // unique slug, stable
    "workId": "dragons-lair",           // groups versions of one work; history file key
    "title": "Dragon's Lair",
    "sortTitle": "Dragon's Lair",
    "engine": "daphne" | "singe" | "singe2" | "none",
    "category": "arcade-original" | "singe-port" | "lightgun" | "remaster" | "fan-made" | "homebrew" | "history-only",
    "year": 1983 | null,
    "maker": "Cinematronics" | null,
    "summary": "short note",
    "overview": "first paragraph of the history page (≤320 chars), filled by tools/apply_research.py" | null,
    "origin": "free text" | null,
    "launch": null | {
      "gameType": "lair" | "singe",     // first Hypseus argument
      "alternateTypes": ["lair_a", ...],
      "rom": "lair.zip" | null,          // Daphne board ROM zip, in roms/
      "vldpFolder": "lair",              // folder under vldp/ holding frame file + media
      "framefile": "lair.txt",           // file name inside vldpFolder
      "zlua": "timegal.zip" | null,      // Singe zip ROM in roms/ (‑zlua)
      "script": "singe/x/x.singe" | null,// Singe folder install (‑script), relative to Hypseus home
      "usealt": null | "bluethunder",   // multi-game zip startup file (‑usealt)
      "extraArgs": ["-manymouse"]
    },
    "media": { "dir": "Video/" | "." | null, "files": ["tron.m2v"] }, // expected .m2v (each needs same-name .ogg)
    "scriptPackage": "Tron.zip" | "MadDog_McCree_MP_rompack.zip" | null,
    "controls": "joystick" | "lightgun" | "keyboard",
    "players": 1,
    "bezel": "lair.png" | null,         // Bezel Project file name
    "mameSet": "dlair" | null,
    "historyFile": "history/dragons-lair.md",
    "links": [{ "label": "…", "url": "https://…" }],
    "tags": [],
    "status": null | "Not emulated",    // only for history-only
    "launchbox": null | { "launchboxId": 33536, "developer": "…", "publisher": "…", "genres": ["Action"], "maxPlayers": 2, "releaseDate": "1983-06-19" }  // facts only, from LaunchBox Games DB
  }]
}
```

User overlay: `~/Library/Application Support/DaphtZings/catalog.user.json` has the same shape. Entries with an existing `id` override fields; new ids are appended.

## 2. History file format (`data/history/<workId>.md`)

```markdown
---
workId: dragons-lair
title: Dragon's Lair
maker: Cinematronics (animation: Don Bluth Productions; design: Advanced Microcomputer Systems)
year: 1983
platform: Arcade laserdisc
confidence: high | medium | low
sources:
  - label: Dragon's Lair Project – Dragon's Lair
    url: https://www.dragons-lair-project.com/games/pages/dl.asp
---
## Overview
2–4 sentence summary.

## History
Original prose. 150–500 words for major titles, 80–200 for fan games. No copied sentences.

## Gameplay
How it plays, controls, notable mechanics.

## Legacy & versions
Ports, remasters, the Hypseus/Singe versions in this catalog and how they differ.

## Did you know?
- 1–3 verified trivia bullets (optional; omit if unsure)
```

## 3. Library on disk

Default root `~/DaphtZings/` (changeable):
```
~/DaphtZings/
├── hypseus/            ← Hypseus home (-homedir): roms/ vldp/ singe/ bezels/ ram/ fonts/ pics/ sound/ midi/
├── artwork/<id>/       ← boxart|marquee|snap|title|fanart|logo|bezel .png/.jpg, preview.mp4
├── scripts/            ← synced hypseus_singe_data release (unzipped)
├── bin/hypseus         ← optional built binary
└── external.json       ← extra library roots (EmuELEC/Batocera/RetroPie paths)
```

## 4. `DaphtZingsCore` public API (Swift, Foundation only)

All types are `public`; models are `Codable, Hashable, Sendable`.

```swift
// Models.swift
public enum Engine: String, Codable, Sendable, CaseIterable { case daphne, singe, singe2, none }
public enum GameCategory: String, Codable, Sendable, CaseIterable {
  case arcadeOriginal = "arcade-original", singePort = "singe-port", lightgun, remaster,
       fanMade = "fan-made", homebrew, historyOnly = "history-only"
  public var displayName: String { get }
}
public struct GameLink: Codable, Hashable, Sendable { public var label: String; public var url: String }
public struct LaunchSpec: Codable, Hashable, Sendable {
  public var gameType: String; public var alternateTypes: [String]; public var rom: String?
  public var vldpFolder: String; public var framefile: String; public var zlua: String?
  public var script: String?; public var usealt: String?; public var extraArgs: [String]
}
public struct MediaSpec: Codable, Hashable, Sendable { public var dir: String?; public var files: [String] }
public struct Game: Codable, Hashable, Sendable, Identifiable {
  public var id: String; public var workId: String; public var title: String; public var sortTitle: String
  public var engine: Engine; public var category: GameCategory; public var year: Int?; public var maker: String?
  public var summary: String; public var overview: String?; public var origin: String?; public var launch: LaunchSpec?; public var media: MediaSpec
  public var scriptPackage: String?; public var controls: String; public var players: Int
  public var bezel: String?; public var mameSet: String?; public var historyFile: String?
  public var links: [GameLink]; public var tags: [String]; public var status: String?
}
public struct Catalog: Codable, Sendable { public var schemaVersion: Int; public var generated: String?; public var hypseusVersion: String?; public var games: [Game] }

// History.swift
public struct HistoryDocument: Sendable { public var frontMatter: [String: String]; public var sources: [GameLink]; public var markdown: String; public var confidence: String? }
public enum HistoryParser { public static func parse(_ text: String) -> HistoryDocument }

// CatalogStore.swift
public final class CatalogStore: @unchecked Sendable {
  public init(bundledCatalogURL: URL, historyDirectoryURL: URL, userCatalogURL: URL?)
  public private(set) var games: [Game]               // merged, sorted by sortTitle
  public func reload() throws
  public func game(id: String) -> Game?
  public func versions(of workId: String) -> [Game]
  public func history(for game: Game) -> HistoryDocument?
  public func addUserGame(_ game: Game) throws       // persists to user catalog
}

// LibraryPaths.swift
public struct LibraryPaths: Codable, Hashable, Sendable {
  public var root: URL
  public var hypseusHome: URL { get }  // root/hypseus
  public var roms: URL { get }; public var vldp: URL { get }; public var singe: URL { get }; public var bezels: URL { get }
  public var artwork: URL { get }; public var scripts: URL { get }; public var bin: URL { get }
  public var externalRoots: [URL]
  public static var `default`: LibraryPaths { get }  // ~/DaphtZings
  public func createDirectories() throws
}

// Framefile.swift
public struct Framefile: Hashable, Sendable { public var mediaDirectory: String; public var entries: [Entry]
  public struct Entry: Hashable, Sendable { public var frame: Int; public var file: String } }
public enum FramefileParser { public static func parse(_ text: String) -> Framefile; public static func parse(url: URL) throws -> Framefile }

// LibraryScanner.swift
public enum InstallSource: Hashable, Sendable { case hypseusHome, emulationStation(root: URL), userPath }
public enum Availability: Hashable, Sendable {
  case playable, missingMedia([String]), missingRom(String), missingScript, missingFramefile, historyOnly, notInstalled
  public var isPlayable: Bool { get }; public var label: String { get }
}
public struct GameInstall: Hashable, Sendable {
  public var gameID: String; public var availability: Availability; public var source: InstallSource
  public var homeDir: URL?          // value for -homedir
  public var framefileURL: URL?; public var romURL: URL?; public var zluaURL: URL?; public var scriptURL: URL?
  public var mediaDirectoryURL: URL?
}
public struct LibraryScanner: Sendable {
  public init(paths: LibraryPaths)
  public func scan(games: [Game]) -> [String: GameInstall]   // keyed by game id
}
// EmuELEC/Batocera layout: <root>/daphne/<name>.daphne/{<name>.txt,.m2v,.ogg,.commands}, <root>/daphne/roms/<name>.zip,
// <root>/singe/<name>.daphne/ (Singe folder game: <name>.singe inside) or zip + txt.

// ImportService.swift
public struct ImportReport: Sendable { public var imported: [(gameID: String?, file: String)]; public var unmatched: [String]; public var messages: [String] }
public struct ImportService: Sendable {
  public enum Mode: Sendable { case copy, move, symlink }
  public init(paths: LibraryPaths, games: [Game])
  public func importItems(_ urls: [URL], mode: Mode) throws -> ImportReport
}

// Assets.swift
public struct GameAssets: Hashable, Sendable { public var boxart, marquee, snap, title, fanart, logo, bezel, previewVideo, controlPanel, cabinet: URL? }  // init params all default nil; bezel = artwork/<id>/bezel.* else paths.bezels; controlPanel/cabinet = artwork/<id>/cpanel.*, cabinet.*
public struct AssetResolver: Sendable {
  public init(paths: LibraryPaths)
  public func assets(for game: Game) -> GameAssets   // order: overrides → gamelist.xml → libretro thumbnails → bezels
}
public struct ESGameEntry: Hashable, Sendable { public var path, name, desc, image, marquee, thumbnail, video, fanart, developer, publisher, genre, releasedate, players: String? }
public enum GamelistParser { public static func parse(url: URL) throws -> [ESGameEntry] }   // XMLParser
public enum LibretroThumbnails { public static func sanitize(_ title: String) -> String }  // &*/:`<>?\| → "_"

// Settings.swift
public enum AspectMode: String, Codable, Sendable, CaseIterable { case original, force43, preserve, ignore }
public enum Renderer: String, Codable, Sendable, CaseIterable { case automatic, opengl, vulkan }
public struct HypseusSettings: Codable, Hashable, Sendable {
  public var fullscreen = true; public var windowWidth: Int? = nil; public var windowHeight: Int? = nil
  public var scaleFactor = 100; public var shiftX = 0; public var shiftY = 0; public var rotate = 0
  public var linearScale = true; public var scanlines = false; public var blend = false; public var luma: Int? = nil
  public var aspect: AspectMode = .original; public var renderer: Renderer = .automatic; public var vsync = true
  public var useBezel = true; public var scorePanel = false; public var scoreBezel = false
  public var volumeVLDP = 64; public var volumeNonVLDP = 64; public var startSilent = false
  public var gamepad = true; public var manyMouse = false; public var sindenBorder: Int? = nil; public var noCrosshair = false
  public var seekFramesPerMs: Double? = nil; public var minSeekDelay: Int? = nil; public var blankSearches = false
  public var cheat = false; public var fastboot = false; public var extraArguments: [String] = []
  public init()
}
public struct SettingsStore: Sendable {   // JSON at ~/Library/Application Support/DaphtZings/settings.json
  public init(directory: URL)
  public func global() -> HypseusSettings; public func setGlobal(_ s: HypseusSettings) throws
  public func override(for gameID: String) -> HypseusSettings?; public func setOverride(_ s: HypseusSettings?, for gameID: String) throws
  public func effective(for gameID: String) -> HypseusSettings
}

// Launch.swift
public enum LaunchError: Error, Sendable { case notPlayable(Availability), hypseusNotFound, missing(String) }
public struct LaunchCommandBuilder: Sendable {
  public init(paths: LibraryPaths)
  public func arguments(for game: Game, install: GameInstall, settings: HypseusSettings) throws -> [String]
  // Daphne: [gameType, "vldp", "-framefile", ff, "-homedir", home, ...]
  // Singe zip: ["singe","vldp","-zlua", zip, ("-usealt", alt)?, "-framefile", ff, "-homedir", home, ...]
  // Singe folder: ["singe","vldp","-script", path, "-framefile", ff, ...]
}
public final class HypseusRunner: @unchecked Sendable {
  public static func locateExecutable(paths: LibraryPaths, bundleResources: URL?) -> URL?
  // bundle Resources/hypseus → paths.bin/hypseus → /opt/homebrew/bin/hypseus → /usr/local/bin/hypseus
  public init(executable: URL)
  public func launch(arguments: [String], workingDirectory: URL, onExit: @escaping @Sendable (Int32, String) -> Void) throws  // String = log tail
  public var isRunning: Bool { get }
  public func terminate()
}

// ScriptSync.swift  (auto-propagate fan games)
public struct ScriptSyncReport: Sendable { public var releaseTag: String; public var installedPackages: [String]; public var newGames: [Game] }
public struct ScriptSync: Sendable {
  public init(paths: LibraryPaths, session: URLSession = .shared)
  public func latestReleaseTag() async throws -> String        // api.github.com/repos/DirtBagXon/hypseus_singe_data/releases/latest
  public func sync(knownGames: [Game]) async throws -> ScriptSyncReport
  // download release zipball → unzip (/usr/bin/ditto -x -k) into paths.scripts → copy 00-zip-roms/**/*.zip to roms/, framefiles into vldp/<stem>/
  // → scan for framefiles whose stem isn't a known launch.zlua/vldpFolder → create Game(category: .fanMade, engine: .singe2/.singe)
}
```

## 5. App layer (`Sources/DaphtZings`)

- `AppModel` (`@MainActor final class: ObservableObject`) owns `CatalogStore`, `LibraryPaths`, `[String: GameInstall]`, `SettingsStore`, `AssetResolver`. Publishes `games`, `installs`, `selection`, `viewMode: ViewMode (.arcade, .flip, .list)`, `filter`, `searchText`, `isSyncing`, `runningGameID`, `lastError`.
  Methods: `rescan()`, `play(_ game: Game)`, `importDropped(_ urls: [URL])`, `syncScripts() async`, `assets(for:) -> GameAssets`, `history(for:) -> HistoryDocument?`.
- Resources: `catalog.json` and `history/` are copied into the app bundle (`Bundle.module`) via SPM `resources: [.copy("Resources/data")]`. `scripts/build-app.sh` syncs `../data` into `Sources/DaphtZings/Resources/data` before building.
- Theme: dark EmuELEC-like. Near-black background, a category accent color per `GameCategory`, a large condensed display font (SF Pro Rounded Heavy / system), glow and blur, 0.35 s spring animations.
- `PlaceholderArt.render(title:category:size:) -> NSImage` makes an original marquee/title card from text and category color. Used everywhere art is missing (3D included).

## 6. Web (`web/`)
- `npm run build` → `dist/`. The prebuild script copies `../data/catalog.json` and `../data/history/*.md` into `public/data/`.
- Routes (hash router): `/` flip view, `/list`, `/arcade`, `/game/:id`.
- Vercel: root directory `web`, framework Vite, output `dist`.

## 7. LaunchBox-style features (v0.2 contract)

### 7.1 Core: metadata enrichment (`Sources/DaphtZingsCore/Library/`)
```swift
public struct GameMetadata: Codable, Hashable, Sendable {
  public var source: String                 // "launchbox"
  public var databaseID: Int?
  public var name: String?
  public var overview: String?              // shown in the Mac app only (personal library); never published to web
  public var releaseDate: String?           // ISO "1983-06-19" or year
  public var developer: String?; public var publisher: String?
  public var genres: [String]
  public var maxPlayers: Int?; public var cooperative: Bool?
  public var communityRating: Double?; public var communityRatingCount: Int?   // 0–5
  public var esrb: String?
  public var wikipediaURL: URL?; public var videoURL: URL?
  public var alternateNames: [String]
  public init(source: String = "launchbox")
}
public enum MetadataStore {   // artwork/<id>/metadata.json
  public static func load(gameID: String, paths: LibraryPaths) -> GameMetadata?
  public static func save(_ m: GameMetadata, gameID: String, paths: LibraryPaths) throws
}
```
The `ArtworkScraper` writes `metadata.json` from the LaunchBox index when it matches a game.

### 7.2 Core: more media kinds
New `ArtworkKind`s / files in `artwork/<id>/`: `box3d`, `banner`, `background`, `flyerback`, `circuit`, `controls` (controls information), and `gallery/NN.(png|jpg)` (up to 8 gameplay/title screenshots).
`GameAssets` gains: `box3D, banner, background, flyerBack, circuitBoard, controlsInfo: URL?` and `gallery: [URL]` (init params default nil / []).

### 7.3 Core: user library (`Sources/DaphtZingsCore/Library/UserLibrary.swift`)
```swift
public struct GameUserData: Codable, Hashable, Sendable {
  public var favorite = false; public var completed = false; public var hidden = false
  public var playCount = 0; public var lastPlayed: Date? = nil; public var totalPlaySeconds: Double = 0
  public var userRating: Int? = nil   // 1–5
  public var notes = ""
  public init()
}
public enum SmartRule: Codable, Hashable, Sendable {
  case category(GameCategory), genre(String), maker(String), decade(Int), engine(Engine)
  case favorites, completed, recentlyPlayed(days: Int), mostPlayed(limit: Int), neverPlayed, playable, lightgun
}
public struct Playlist: Codable, Hashable, Sendable, Identifiable {
  public var id: String; public var name: String; public var symbol: String   // SF Symbol name
  public var gameIDs: [String]; public var smartRule: SmartRule?
  public init(id: String, name: String, symbol: String, gameIDs: [String] = [], smartRule: SmartRule? = nil)
  public var isSmart: Bool { get }
}
public final class UserLibraryStore: @unchecked Sendable {   // ~/Library/Application Support/DaphtZings/userlibrary.json
  public init(directory: URL)
  public func data(for gameID: String) -> GameUserData
  public func update(_ gameID: String, _ mutate: (inout GameUserData) -> Void) throws
  public func recordSession(gameID: String, start: Date, end: Date) throws   // playCount += 1, lastPlayed = end, totalPlaySeconds += …
  public var playlists: [Playlist] { get }                 // smart defaults + user playlists
  public func savePlaylist(_ p: Playlist) throws
  public func deletePlaylist(id: String) throws
  public func resolve(_ p: Playlist, games: [Game], installs: [String: GameInstall], metadata: (String) -> GameMetadata?) -> [Game]
  public static func defaultSmartPlaylists() -> [Playlist]  // Favorites, Recently Played, Most Played, Playable Now, Light Gun, Laserdisc Originals, Fan-Made, Never Played
}
```

### 7.4 App layer additions (AppModel)
`userData(for:) -> GameUserData`, `toggleFavorite(_:)`, `setCompleted(_:_:)`, `setRating(_:_:)`, `setNotes(_:_:)`, `metadata(for:) -> GameMetadata?`, `playlists`, `selectedPlaylistID: String?` (nil = all games), and `play()` records a session when Hypseus exits. `launchingGame: Game?` drives the startup overlay.

### 7.5 Big Box mode (`Sources/DaphtZings/BigBox/`)
`struct BigBoxView: View { init(model: AppModel, onExit: @escaping () -> Void) }`: a fullscreen, controller-first TV interface. The app opens it in a borderless fullscreen window via **View → Big Box Mode** (⇧⌘F).
