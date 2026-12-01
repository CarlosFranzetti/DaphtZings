# DaphtZings: Product Requirements

**Owner:** Carlos "Los" Franzetti · **Status:** v0.1 in build · **Updated:** 2026-12-01

## 1. What it is

DaphtZings is a **native Apple Silicon macOS app** for playing and preserving laserdisc arcade games: Daphne originals, Singe 1, Singe 2 and fan-made laserdisc games. It's a launcher, a library manager and an **archive**. Every title has its history, artwork, details and links, and you can browse in three ways:

1. **3D Arcade:** walk a virtual arcade floor full of cabinets and play the one you're standing at.
2. **Flip-through:** a big animated carousel, EmuELEC-style, with preview video and marquee art.
3. **List:** a fast, searchable, sortable table for big libraries.

Games run on **[Hypseus Singe](https://github.com/DirtBagXon/hypseus-singe)** (GPL-3), launched as a separate process. A **web version** on Vercel shares the same catalog and history archive so it can be browsed anywhere. Playing is Mac-only.

## 2. Why

- There's no polished, native, Apple Silicon front end for laserdisc games. OpenEmu has never supported them (see [OpenEmu issue #3608](https://github.com/OpenEmu/OpenEmu/issues/3608)).
- EmuELEC, Batocera and Lakka users already have libraries in standard layouts. DaphtZings should read those without converting anything.
- Fan-made Singe games keep arriving. The library should pick them up automatically.
- The history of these games is scattered across wikis and fan sites. DaphtZings gathers it in one place, written in our own words and with sources.

## 3. Users

Personal use first: a collector with a Mac, a game controller or Sinden lightgun, and a library of laserdisc games they own or ripped themselves.

## 4. Goals

| # | Goal | Measure |
|---|---|---|
| G1 | Play any Daphne, Singe 1 or Singe 2 game Hypseus supports, from the app | Launch → game window → clean return, for every installed game |
| G2 | Zero-config library detection | Point at a folder (Hypseus home, EmuELEC `roms/daphne` / `roms/singe`, Batocera, RetroPie) and installed games appear with their status |
| G3 | Easy to add discs and ROMs | Drag files or folders onto the window and they're filed in the right place, matched to the catalog, with missing pieces explained |
| G4 | Auto-update the fan-made library | One click (or on launch) syncs the official [hypseus_singe_data](https://github.com/DirtBagXon/hypseus_singe_data) release; new games show up in the catalog |
| G5 | An archive for every title | History, summary, maker and year, controls, links and sources for all ~90 works and ~130 catalog entries |
| G6 | Looks good | EmuELEC-grade visuals: big art, motion, sound, smooth at 120 Hz on Apple Silicon |
| G7 | Flexible | Per-game and global video/audio/input settings; custom catalog entries; artwork overrides; any frame file or ROM variant |

## 5. Non-goals and anti-goals

- **No bundled or auto-downloaded copyrighted ROMs, disc video or commercial artwork.** The app never scrapes download sites for ROMs or video. Users supply their own files. Synced game scripts come only from the official open repo, which contains no video or audio.
- No re-implementation of laserdisc emulation. Hypseus is the engine.
- No reproductions of real cabinet artwork shipped in the repo. 3D cabinets are original models. Real marquees and side art load at runtime from the user's own asset folders or scrapes.
- Not a ROM manager for other systems.

## 6. Features

### 6.1 Library and catalog
- **Bundled catalog** (`data/catalog.json`, schema v1): every known title with how to launch it, the media it expects, category, history file and links.
- **User catalog overlay** for custom or homebrew discs: add a game by pointing at a frame file and a `.singe` file or zip.
- **Scanner** for these layouts:
  - Hypseus home: `roms/`, `vldp/<game>/`, `singe/`.
  - EmuELEC / Batocera / RetroPie: `roms/daphne/<game>.daphne/` + `roms/daphne/roms/<game>.zip`, and `roms/singe/<game>.daphne/`.
  - Singe zip ROMs + frame files anywhere.
- **Status per game:** Playable · missing video (lists the files) · missing ROM · missing script · history only.
- **Script sync:** download the latest hypseus_singe_data release, install the zip ROMs, Frameworks and frame files, and merge new games into the user catalog as fan-made or homebrew.

### 6.2 Adding discs and ROMs
- Drag and drop onto the window or the Dock icon. Accepts `.zip` (ROMs, Singe zips, rompacks), `.daphne` / `.hypseus` folders, `.m2v`, `.ogg`, `.txt` frame files, `.singe`, and whole folders.
- Matches each item to the catalog by name or frame-file contents, copies or links it into the library (user's choice), and reports what's still missing.
- A watch folder (optional) auto-imports new drops.

### 6.3 Artwork and media (EmuELEC/Lakka compatible)
Assets are resolved in this order:
1. User overrides: `artwork/<id>/{boxart,marquee,snap,title,fanart,logo,bezel}.{png,jpg}`, `artwork/<id>/preview.mp4`.
2. EmulationStation `gamelist.xml` media (`image`, `marquee`, `thumbnail`, `video`, `fanart`) and ES-DE `downloaded_media/<system>/…` folders.
3. RetroArch/Lakka thumbnails: `thumbnails/<playlist>/Named_Boxarts|Named_Snaps|Named_Titles|Named_Logos/<title>.png`.
4. Bezel Project PNGs by game type.
5. Optional ScreenScraper scrape with the user's own account (system 49, Daphne).
6. A generated placeholder: an original marquee and title card rendered from the game's title and category colors.

The app can also generate a preview clip and a title card from the user's own disc video with ffmpeg, when installed.

### 6.4 Views
- **3D Arcade (SceneKit):** first-person walk (WASD/arrows/gamepad, mouse look). Rows of original cabinet models grouped by category, each with a glowing marquee, a CRT screen playing the preview (or snap, or attract placeholder), and the bezel art. Walk up to a cabinet to see its info card; Enter/A plays it and I/Y opens history. Neon, ambient arcade sound, adjustable quality.
- **Flip-through:** horizontal 3D cover-flow of marquees/boxart. The focused game plays its preview video with a blurred background, title, year and maker. Controller-friendly. Plays a sound on each flip.
- **List:** sortable columns (title, year, maker, category, engine, status), search, filters, multi-select actions.
- **Game detail:** hero art, history (Markdown), facts, controls, links, sources, files present or missing, per-game settings, Play button.

### 6.5 Play and settings
- Global and per-game Hypseus options: fullscreen, window size, scale factor, shift, rotate, linear scaling, scanlines, deinterlace blend, aspect mode, luma, renderer (Metal-backed default / OpenGL / Vulkan), vsync, bezel on/off, score panel/bezel, disc and game volume, gamepad, ManyMouse/Sinden border, crosshair, seek timing, cheat, DIP banks, and free-form extra arguments.
- Hypseus binary resolution: bundled in the app → `~/DaphtZings/bin/hypseus` → Homebrew path → user-chosen. `scripts/build-hypseus.sh` builds a native arm64 binary.
- The Hypseus log is captured and shown on failure.

### 6.6 Game maker (v0.3)
Turn any video into a Singe 2 game: import an MP4, ffmpeg converts it to `.m2v`/`.ogg`, then on a timeline you mark scenes, move windows (direction/button + frame range) and success/death branches. The app exports `.singe` Lua from the Framework template plus a frame file, as a zip ROM, and adds it to the user catalog.

### 6.7 Web version (Vercel)
- Same catalog and history. List, flip-through and a 3D arcade (react-three-fiber), all browse-only, plus a deep link `daphtzings://play/<id>` to open the game in the Mac app when installed.
- Static build (Vite + React + TypeScript + Tailwind), with no server.

## 7. Platform and technical constraints
- macOS 14+ on Apple Silicon (arm64). SwiftUI, SceneKit, AVFoundation. Swift Package Manager (Swift 5.10+/6) with a script that packages the `.app`.
- Hypseus runs as a child process; we don't link to it.
- Data and history live in the repo as JSON and Markdown, shared by the Mac and web apps.
- No network access is required to play. Sync and scrape are optional.

## 8. Legal and content
- App code: MIT. Hypseus: GPL-3, distributed separately or built locally by script.
- History text is original writing with sources listed. Short factual data (titles, years, makers) only.
- Fan-made games ship as scripts from the official repo. The media they need belongs to its rights holders and is supplied by the user.

## 9. Success for v0.1
- Repo builds: `swift build` for the Mac app, `npm run build` for the web.
- The catalog loads, all three views render, history shows for every work, scanning finds a standard Hypseus home, and Play launches Hypseus with the right arguments.
- The web version is deployed on Vercel.
