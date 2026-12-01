<div align="center">

# DaphtZings

**A native Apple Silicon laserdisc arcade, and an archive of every laserdisc game.**

Daphne · Singe · Singe 2 · fan-made laserdisc games, all launched through [Hypseus Singe](https://github.com/DirtBagXon/hypseus-singe).

List · 3D walk-around arcade · EmuELEC-style flip-through · history for every title

**Web archive:** https://daphtzings.vercel.app

<img src="docs/screenshots/mac-arcade.jpg" width="720" alt="DaphtZings 3D arcade on macOS">
<img src="docs/screenshots/mac-cabinet.jpg" width="720" alt="A replica cabinet with its real marquee, screen and side art">
<img src="docs/screenshots/mac-bigbox.jpg" width="720" alt="Big Box mode">

</div>

---

## What it is

DaphtZings is a macOS app (Apple Silicon, macOS 14+) for laserdisc arcade games: *Dragon's Lair*, *Space Ace*, *Cliff Hanger*, *Mad Dog McCree*, *Time Gal* and the whole Singe fan-game scene.

- **Three ways to browse:** a fast sortable **List**; a dim, gritty 3D **Arcade** hall with replica cabinets (five silhouettes dressed in each game's real marquee, bezel and control-panel art, with wear and grime), category aisles, a minimap, posters, smoke and varied wandering patrons, where you walk up and play; and an EmuELEC-style **Flip** carousel with preview video.
- **LaunchBox-style library:** a sidebar with categories and playlists (favorites, recently and most played, smart playlists and your own), star ratings, play counts and time, a media gallery per game, release/developer/publisher/genre metadata, and a full-screen **Big Box** mode for the couch (**⇧⌘F**, gamepad friendly).
- **Real artwork, downloaded for your library:** marquees, cabinet photos, bezels, control panels, flyers (front and back), 3D boxes, banners, backgrounds, title screens, snaps and galleries from the LaunchBox Games DB and Arcade Database, plus ScreenScraper with your own account (**⇧⌘A**).
- **An archive for each game:** original history writing with sources, maker, year, controls, versions and links, for about 90 works and 130 catalog entries.
- **Drop in your files:** drag ROM zips, `.daphne` folders, frame files or `.m2v`/`.ogg` video onto the window. DaphtZings files them correctly and tells you what's still missing.
- **Reads your existing library:** EmuELEC, Batocera, RetroPie, Lakka and ES-DE layouts, including `gamelist.xml` media, RetroArch thumbnails and Bezel Project bezels.
- **Fan games update themselves:** one click (or on launch) syncs the official [hypseus_singe_data](https://github.com/DirtBagXon/hypseus_singe_data) release, and new fan-made games appear on their own.
- **Lots of settings:** every useful Hypseus video, audio, input and laserdisc-timing option, globally or per game.
- **Web companion:** the same catalog and archive in the browser, deployed on Vercel.

> **No ROMs, disc video or commercial artwork are included or downloaded.** You supply files you own. Fan-game *scripts* come from the official open repository, which contains no game media. See [docs/LEGAL.md](docs/LEGAL.md).

## Repository layout

| Path | What's there |
|---|---|
| [`PRD.md`](PRD.md) · [`ROADMAP.md`](ROADMAP.md) | Product requirements and milestones |
| [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) | Contracts: catalog schema, history format, Swift Core API |
| [`docs/FORMATS.md`](docs/FORMATS.md) | Hypseus, EmuELEC/Batocera/ES-DE, RetroArch thumbnails, ScreenScraper, OpenEmu notes |
| [`docs/REFERENCE-CATALOG.md`](docs/REFERENCE-CATALOG.md) | Human-readable list of every game with expected files and launch commands |
| [`data/catalog.json`](data/catalog.json) | The game catalog (schema v1), shared by Mac and web |
| [`data/history/`](data/history) | One Markdown archive page per work |
| [`apple/`](apple) | Swift package: `DaphtZingsCore` (logic) + `DaphtZings` (SwiftUI app + SceneKit arcade) |
| [`web/`](web) | Vite + React + react-three-fiber companion site |
| [`tools/`](tools) | Python scripts that rebuild the catalog from the Hypseus data repo |

## Quick start (Mac)

```bash
git clone https://github.com/CarlosFranzetti/DaphtZings.git
cd DaphtZings/apple

# 1. Build the Hypseus Singe engine (native arm64, via Homebrew + CMake)
./scripts/build-hypseus.sh          # installs to ~/DaphtZings/bin/hypseus

# 2. Build and package the app
./scripts/build-app.sh              # → apple/build/DaphtZings.app
open build/DaphtZings.app
```

Requirements: macOS 14+, Apple Silicon, Xcode or the Command Line Tools (Swift 5.10+; verified on Swift 6.3.3 / macOS 27), and Homebrew for the engine build.

Tests use Swift Testing. With only the Command Line Tools installed, point SwiftPM at the bundled framework:
```bash
CLT=/Library/Developer/CommandLineTools/Library/Developer
swift test -Xswiftc -F -Xswiftc $CLT/Frameworks -Xlinker -rpath -Xlinker $CLT/Frameworks -Xlinker -rpath -Xlinker $CLT/usr/lib
```

### Adding games

1. Open the app, then drag your game files onto the window: Daphne ROM zips (`lair.zip`), frame files and video (`lair.txt`, `lair.m2v`, `lair.ogg`), whole `.daphne` folders, Singe zip ROMs or `*_rompack.zip` bundles.
2. Or point **Settings → Library** at an existing EmuELEC/Batocera/RetroPie `roms` folder.
3. Press **Sync Fan Games** (⇧⌘S) to install every fan-made game script. Add each game's video to play it.

Each game's detail page lists the exact files it expects. The same information is in [docs/REFERENCE-CATALOG.md](docs/REFERENCE-CATALOG.md).

Default library layout:
```
~/DaphtZings/
├── hypseus/   roms/  vldp/<game>/  singe/  bezels/  ram/
├── artwork/<game-id>/  boxart.png marquee.png snap.png title.png fanart.png bezel.png preview.mp4
├── scripts/   (synced fan-game data)
└── bin/hypseus
```

## Web version

```bash
cd web && npm install && npm run dev     # http://localhost:5173
npm run build && npm test
```
Live at **https://daphtzings.vercel.app** (Vercel, root directory `web/`, auto-deploys from `main`). It's browse-only. **Play on Mac** opens `daphtzings://play/<id>` in the app.

## Keyboard

| Where | Keys |
|---|---|
| Everywhere | ⌘1 List · ⌘2 Arcade · ⌘3 Flip · ⇧⌘F Big Box · ⌃⌘S Sidebar · ⌘R Rescan · ⌘O Import · ⇧⌘S Sync fan games · ⇧⌘A Download artwork |
| Big Box | ←/→ or D-pad browse · LB/RB category · Return/A play · X favorite · Y info · Esc/B back |
| Flip | ← → browse · Return play · I info |
| 3D Arcade | W/S move · A/D strafe · ←/→ or Q/E or drag to turn (no tilt) · one steady walking speed · Return play · I info · click the minimap or **Go to aisle** to glide · gamepad supported |

## Credits

- **Hypseus Singe** by DirtBagXon (GPL-3), built on Daphne by Matt Ownby and Singe by Scott Duensing.
- **hypseus_singe_data:** fan-made game scripts by the Hypseus/Singe community (see each history page for authors).
- History research sources are listed on every page. The [Dragon's Lair Project](https://www.dragons-lair-project.com/) is the essential archive of laserdisc arcade history.
- Bezel layouts by [The Bezel Project](https://github.com/thebezelproject).

All game titles and trademarks belong to their respective owners. DaphtZings code is MIT-licensed ([LICENSE](LICENSE)).
