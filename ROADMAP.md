# DaphtZings Roadmap

Legend: ✅ done · 🔨 in progress · ⏳ planned

## v0.1: Foundation (Dec 2026) ✅
- ✅ PRD, roadmap and architecture contract (`docs/ARCHITECTURE.md`)
- ✅ Catalog v1: 130 entries / 90 works, from Hypseus docs + hypseus_singe_data frame files
- ✅ History archive: one Markdown file per work, original text with sources
- ✅ `DaphtZingsCore` (Swift): catalog, frame-file parser, library scanner (Hypseus + EmuELEC/Batocera layouts), importer, asset resolver (overrides → gamelist.xml → libretro thumbnails → bezels → placeholder), launch-argument builder, Hypseus runner, script-repo sync
- ✅ macOS app: EmuELEC-style shell, List, Flip-through, Game detail with history, Settings, drag-and-drop import
- ✅ 3D Arcade (SceneKit): walkable floor, original cabinet models, marquee/screen textures, proximity info, play
- ✅ Web version (Vite/React/R3F) live at https://daphtzings.vercel.app: list, arcade, flip, history pages
- ✅ `scripts/build-hypseus.sh` (native arm64 Hypseus) and `scripts/build-app.sh` (.app bundle)

- ✅ Online artwork downloader (LaunchBox Games DB, Arcade Database, optional ScreenScraper)
- ✅ Arcade v3: concourse + category aisles, ground-plane movement, minimap and Go to aisle, procedural textures, haze/dust/neon, wandering patrons
- ✅ Verified: full build + 30/30 tests on Swift 6.3.3 / macOS 27 arm64; native arm64 Hypseus bundled in the app

## v0.2: Polish & media ⏳
- ✅ LaunchBox-style library: playlists and smart playlists, favorites, ratings, play stats, metadata (developer, publisher, genre, release date)
- ✅ Big Box full-screen mode with gamepad/keyboard navigation
- ✅ More media kinds: bezels, control panels, 3D boxes, banners, backgrounds, flyer backs, circuit boards, galleries
- ✅ Replica cabinets: five silhouettes with real art, palette tinting, seeded weathering, LODs; darker, grittier hall
- Cabinet art check pass on more machines (pale and fan-made palettes)
- Preview clips and title cards generated from the user's video (ffmpeg, VideoToolbox)
- Gamepad navigation in every view (GameController.framework); attract mode when idle
- Sound design: UI clicks, arcade ambience, per-cabinet audio falloff in 3D
- Per-game settings presets (Sinden lightgun, score bezels for Dragon's Lair/Space Ace/Thayer's Quest)
- Watch-folder auto-import; import report UI
- Bundle Hypseus + dylibs inside the app (dylibbundler) for a self-contained build

## v0.3: Game maker ⏳
- MP4 → m2v/ogg converter UI
- Timeline editor: scenes, move windows, success/death branches, hotspots for lightgun games
- Export Singe 2 Lua (Framework template) + frame file → zip ROM → user catalog
- Uses the FrameViewer tool and `Freddy`/`Danmachi` templates from hypseus_singe_data as references

## v0.4: Archive depth ⏳
- Flyer/manual viewer (user-supplied PDFs and scans)
- Timeline of laserdisc gaming (1983–present) in-app and on the web
- Per-maker pages (Cinematronics, Sega, Data East, American Laser Games, Taito…)
- Community fan-game feed: watch hypseus_singe_data commits, with a "new since last sync" shelf

## v1.0: Release-quality personal build ⏳
- Signed/notarized local build script, auto-update for scripts and catalog
- Crash-free on 100+ game library; full accessibility pass (VoiceOver, keyboard)
- Optional OpenEmu-style "core" packaging study (OpenEmu has no laserdisc support; likely stays standalone)

## Research backlog
- Lakka/RetroArch playlist (`.lpl`) import for laserdisc entries
- DirkSimple (libretro) as an alternate engine for Dragon's Lair/Space Ace
- Domesday86 / ld-decode captures as a high-quality video source for owners of original discs
