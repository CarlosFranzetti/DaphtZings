# LaserCade: library and artwork formats

Implementation spec for the scanner, launcher and asset resolver. Verified on 2026-12-01 against local source (`/home/claude/hs` = DirtBagXon/hypseus-singe, `/home/claude/dirtbagxon/hypseus_singe_data`) and the web pages cited per section. Anything not confirmed is marked **unverified**. Summaries are in our own words.

Contents: 1 Hypseus home and arguments · 2 hypseus_singe_data · 3 Frontend library layouts · 4 gamelist.xml and ES-DE media · 5 RetroArch thumbnails · 6 Bezels · 7 ScreenScraper · 8 OpenEmu · 9 Other engines · 10 Scanner rules · 11 Conflicts with ARCHITECTURE.md

---

## 1. Hypseus Singe: home layout and arguments

Sources: `/home/claude/hs/README.md`, `doc/CmdLine.md`, `doc/Bezels.md`, `src/io/homedir.cpp`, `src/io/cmdline.cpp`, `src/ldp-out/ldp-vldp.cpp`, `src/ldp-out/ldp-vldp-audio.cpp`, `src/game/singe.cpp`, `src/video/video.cpp`, `scripts/singe.sh`. Repo: https://github.com/DirtBagXon/hypseus-singe

### 1.1 Command shape

```
hypseus <gameType> vldp -framefile <ff> [options]          # Daphne original
hypseus singe vldp -framefile <ff> -zlua <zip> [-usealt <name>] [options]   # Singe zip ROM
hypseus singe vldp -framefile <ff> -script <file.singe> [options]            # Singe unpacked
```

The game type and `-framefile` are required (CmdLine.md). `-zlua` or `-script` is required for Singe. Only one script/zip may be loaded.

### 1.2 Home directory

- Expected home folders: `pics, fonts, ram, roms, midi, sound, vldp` and optionally `singe` (README).
- `-homedir <dir>`: sets home and creates (if missing) `logs/ midi/ fonts/ bezels/ screenshots/`, plus `ram/` (when no `-ramdir`) and `roms/` (when no `-romdir`).
- With no `-homedir`, Unix defaults to `~/.hypseus` (source: `parse_homedir`). Our app always passes `-homedir`.
- Lookup helper `find_file(name)`: tries `<home>/<name>`, falls back to the application dir (`.`, i.e. the current working directory) if absent. Used for `hypinput.ini`, `gamecontrollerdb.txt`, `framefile/<x>`.
- `-datadir <dir>`: a `chdir` into that directory. Everything cwd-relative afterwards (see 1.5) resolves against it. README's Singe example passes both `-homedir` and `-datadir` with the same path.
- `-ramdir <path>`: alternate save-RAM dir. Hi-scores and Singe `.cfg` data go here when set.

### 1.3 ROM directory (`-romdir`)

- `get_romfile(x)`: if `-romdir` was **not** given, looks for `<home>/roms/<x>`, falling back to `./roms/<x>`. If `-romdir` **was** given, the path is `<romdir>/<x>` with no fallback (trailing `/` stripped, directory created if missing).
- Daphne board ROMs are loaded as `<romdir or home/roms>/<romsetname>.zip` (e.g. `lair.zip`; clones use the parent set name, so check the catalog's `rom` field). Missing ROM zip means the game cannot start.
- Batocera applies a patch (`003-romdir.patch`) that adds a `get_full_romfile` lookup before the stock one. Batocera passes `-romdir <userdata>/roms/<system>`. Exactly how its `roms/` subfolder is found is **unverified**. See https://github.com/batocera-linux/batocera.linux (package/batocera/emulators/hypseus-singe).

### 1.4 Singe arguments

- `-zlua <zip>` / `-script <file>`: the path is tested with a plain file-exists check on the string as given. **It is not resolved through `-homedir` or `-romdir`.** Relative paths are relative to the cwd (after any `-datadir`). Always pass absolute paths. (`singe.cpp`, ~line 421)
- Both options pick the same slot; `-zlua` additionally marks the file as a zip. A file ending in `.zip` is also treated as a zip.
- Zip startup file: the zip's basename with `.singe` (e.g. `timegal.zip` runs `timegal.singe`); with `-usealt <name>` it runs `<name>.singe` instead. `-usealt` accepts only `[A-Za-z0-9_.-]` (alias `-altscript`). Multi-game zips (e.g. `actionmax.zip -usealt bluethunder`) rely on this.
- Zip layout: top folder `singe/`, then `<game>/` and optionally `Framework/` (or `FrameworkKimmy/`) beside it. Zips must use plain deflate. Zip contains everything except `.m2v` and `.ogg`. (hypseus_singe_data `00-zip-roms/README.md`)
- Unpacked Singe games refer to their own folders by relative paths. For example `Tron.singe` sets `BASEDIR = "singe"` and `MYDIR = BASEDIR.."/Tron"`, and loads `singe/Framework/globals.singe`. So the process **cwd must be the Hypseus home** (or pass `-datadir <home>`), with `singe/<Game>/` and `singe/Framework/` below it.
- `-espath` / `-retropath` rewrite Singe data paths relative to the ROM dir for front ends. `-singedir <abs path>` rewrites to an absolute base. CmdLine.md calls this discouraged in favour of zlua. Batocera still passes both.
- Gun games: `-manymouse` (absolute mouse input, Sinden etc.), `-border <1-10> <w|r|g|b|x>` (implies manymouse), `-nocrosshair`, `-js_range`, `-nojoymouse`, `-xratio/-yratio`.

### 1.5 Framefile (`-framefile`)

- Resolution: first the string as given (cwd-relative or absolute). If not found, `<home>/framefile/<string>`, then `./framefile/<string>`. Pass an absolute path.
- Format (source `parse_framefile`):
  1. **Line 1 = media directory.** Absolute, or relative **to the folder containing the framefile** (not to cwd). `.`/`./` means "same folder"; `Video/` means a `Video` subfolder; `\` is converted to `/`; a trailing `/` is added if missing.
  2. Each following non-empty line: `<frameNumber> <filename>` separated by whitespace. `0 lair.m2v` is the usual first entry. A frame of `0` is only valid if the text is literally `0`.
  3. A file may be listed several times (multi-file discs: `0 a.m2v`, `54000 b.m2v`). Frame numbers ascend.
  4. At least 2 lines are required (media dir plus one entry) or the load fails.
- Examples in hypseus_singe_data: `timegal.txt` is `.` + `0 timegal.m2v`; `Tron.txt` and `DL2e.txt` are `Video/` + `0 tron.m2v`.
- Scanner use: parse the framefile, take line 1 as the media dir, resolve against the framefile's folder, then `exists()` each distinct filename. That list is `missingMedia`.

### 1.6 `.m2v` / `.ogg` pairing

- For video `X.m2v` the audio is `X.ogg`: the last 4 characters are removed and `<-altaudio suffix>.ogg` is appended (`oggize_path`). So `lair.m2v` pairs with `lair.ogg` in the same folder. `-altaudio _alt` would use `lair_alt.ogg`.
- Every `.m2v` listed needs its same-stem `.ogg`. A video without audio plays silent (LOGW only; severity **unverified**).
- On first use Hypseus parses each video and writes an index file next to it: `X.dat` (the code replaces the `.m2v` suffix with `dat`). ES-DE's example listing also shows `lair.dat`. Therefore **the media folder must be writable**, and the scanner should treat `*.dat` as ignorable, not as media. A read-only library works but is slow on every launch (**unverified**: not tested).
- Singe 2 recoding recipes (video: MPEG-2 `.m2v`, audio: Vorbis `.ogg` at 44.1 kHz) are in hypseus_singe_data `README.md`. Do not implement conversion. Offer an ffmpeg hint only.

### 1.6a The `.dat` index and the revision check

`X.dat` is what the revision check reads to count a disc's frames (`src/vldp/vldp_internal.cpp`):

- Header `{ uint8 version = 3; uint8 finished = 1; uint8 uses_fields; uint64 length }`. On 64-bit builds the struct is padded to 16 bytes (`length` at offset 8); on 32-bit x86 it is 12 bytes (`length` at offset 4). `length` is the size of the `.m2v` the index was built for; Hypseus rebuilds an index whose version, `finished` flag or `length` is wrong, and so does LaserCade (it ignores such a file).
- After the header come 8-byte entries, one per picture. Frames = (file size - header size) / 8.
- A disc's total frames = the start frame of its last video (from the frame file) + the frames in that video's `.dat`. With no `.dat` yet, the total is unknown and the check says so.
- The `.m2v` itself gives NTSC or PAL: the first sequence header (`00 00 01 B3`) holds a 4-bit frame_rate_code (1 = 23.976, 3 = 25, 4 = 29.97) plus width and height.

`data/revisions.json` (built by `tools/build_revisions.py` from the Hypseus Singe source) holds what each Hypseus game type loads and which disc it expects:

```json
{"version": 1, "source": "hypseus-singe <commit>",
 "games": {"ace": {"title": "...", "romZip": "ace.zip", "files": [{"name": "...", "size": 8192, "crc32": "1234abcd"}],
                   "family": "ace", "label": "...", "disc": {"id": "ace", "label": "..."}}},
 "discs": {"ace": {"label": "...", "system": "NTSC", "frames": null, "fps": 29.97,
                   "confidence": "documented|approximate|unknown", "notes": "...", "romTypes": ["ace"]}}}
```

`frames` is only filled when the Hypseus source states a total; landmark frames from its seek test are kept as `minFrames` (an "approximate" lower bound). Files that live in another game's zip carry that zip's name in `zip`.

### 1.7 Bezels

- `-bezel <name.png>`: must end in `.png`, and the stem may only contain `[A-Za-z0-9_-/]` (no spaces or dots). Looked up as `<bezeldir>/<name>`.
- Default `bezeldir` is the literal string `bezels` (cwd-relative, **not** `<home>/bezels`). Override with `-bezeldir <abs path>` (safe-path characters only). Always pass `-bezeldir` explicitly.
- Related: `-bezelflip`, `-scorebezel`, `-scorepanel` (lair/ace/tq), `-overlaybezel`, plus `-scalefactor/-shiftx/-shifty/-vertical_screen` (Bezels.md).
- Built-in bezel replacements live in `bezels/` (e.g. `annunon.png`, `tqkeys.png`; full list in Bezels.md).

### 1.8 Misc arguments worth wiring

`-fullscreen`, `-x/-y`, `-gamepad`, `-keymapfile` (alias `-config`), `-opengl`/`-vulkan`, `-linear_scale`, `-fastboot`, `-nolog`, `-noissues`, `-noserversend`, `-nocrc`, `-useoverlaysb <1|2>` (valid only for lair/ace/tq; EmuELEC notes it hard-fails for other types), `-apiversion` (prints version to stdout "for frontend usage"). Controller config: `hypinput.ini` / `hypinput_gamepad.ini` found via `find_file`.

### 1.9 Game types

Table in CmdLine.md (`lair`, `lair_a`…`lair2`, `ace`, `cliff…`, `dle11`, `dle21`, `sae`, `sdq`, `tq`, `uvt`, `singe` …). For Daphne games the first argument is the game type, which the EmuELEC/Batocera/RetroPie layouts derive from the `.daphne` folder name (section 3).

---

## 2. hypseus_singe_data

Local clone: `/home/claude/dirtbagxon/hypseus_singe_data`. Repo: https://github.com/DirtBagXon/hypseus_singe_data, READMEs at root, `00-singe2/`, `00-zip-roms/`.

### 2.1 Top-level folders

| Folder | Contents |
|---|---|
| `00-singe1/` | Legacy Singe 1 games, unpacked (`timegal/`, `maddog/`, `actionmax/`, `cliffhanger/`, …). Each has `<game>.singe` and often `<game>.txt`. |
| `00-singe2/` | Singe 2 games with full overlays, e.g. `Tron/`, `Asterix/`, `DL2e/`, `Mononoke/`. Requires the sibling `Framework/` folder (`framework.singe`, `globals.singe`, `hscore.singe`, `main.singe`, `service.singe`, `toolbox.singe`, `Fonts/`). Video goes in each game's `Video/`; the framefile says `Video/` on line 1. Games set `BASEDIR="singe"`. |
| `00-kimmy/` | Games built on `FrameworkKimmy/` (`framework.singe`, `main.singe`, `moves.singe`, `Cfg/`, `Skin/` …): `BD13`, `FBC`, `SuperDQ`, `mazinga`. |
| `00-non-qte/` | Non-QTE games (`Roller_Coaster`, `Survival`, `minesweeper`, `rick`, …). |
| `00-singe2-ports-gungames/`, `00-singe2-ports-sbc/` | Legacy low-spec/gun ports. The README says gun games here are legacy and the maintained two-player versions are zip ROMs. |
| `00-tools/` | `FrameViewer.singe` + `.txt`, `crosshair.png`. |
| `00-zip-roms/` | Zipped ROMs. See 2.2. |

The repo states it holds fan-made graphics, sounds and LUA only, with no copyrighted material, and no video or audio (root README).

### 2.2 `00-zip-roms`

- `00-Elder-Modernized-zip-rom/`: `actionmax.zip`, `aurunmilla.zip`, `daitarn.zip`, `dragon.zip`, `hayate.zip`, `jack.zip`, `pussinboots.zip`, `rollercoaster.zip`/`.txt`, `timegal.zip`, `timetraveler.zip`, `triad.zip`, `typing-md2.zip`, `conan_ML_rompack.zip`, `hayate_altsprite_rompack.zip`.
- `00-Framework-zip-rom/`: one `<Game>.zip` plus a sibling `<Game>.txt` framefile per game (`AlteredCarbon`, `Asterix`, `DL2e`, `DLe`, `Tron`…). These zips contain `singe/<Game>/…` and **bundle the Framework folder** (e.g. `Chantze_HD.zip` has `singe/Chantze_HD/` + `singe/Framework/`), so zip games need no external Framework.
- Top-level `*_rompack.zip` (Captain Power, Cops, Crime Patrol, Drug Wars, Fast Draw, Future Boy, Gallagher's Gallery, Last Bounty Hunter, Mad Dog I and II, Marbella Vice, Platoon, Road Blaster, Space Pirates, Tierras Salvajes, Video Driver, Who Shot Johnny Rock): a bundle with a `README.txt` (or `_README.txt`) at its first level. Inside are typically `<game>.zip` (the real zlua ROM), `<game>.txt` (framefile) and sometimes small extra media (`maddog-extra.m2v/.ogg`). Some are multi-game (`Video_Driver` carries six `.txt` files for one zip, `Captain_Power` four). The README names the install layout. A rompack is not itself a zlua ROM; the scanner must unpack the bundle, not pass it to `-zlua`.
- Filename flags: `ML` = multi-language, `MP` = multiplayer.
- The zip's own name equals its default `.singe` (`timegal.zip` → `timegal.singe`). Multi-game zips differ and need `-usealt`.
- Typical pairings (README): `roms/timegal.zip` + `vldp/timegal/timegal.{txt,m2v,ogg}`; multi-game: `roms/actionmax.zip -usealt bluethunder` + `vldp/actionmax/bluethunder.txt`; Framework zip: `roms/Chantze_HD.zip -usealt Triad_HD -framefile vldp/Chantze_HD/Chantze_HD.txt`.
- Zip ROMs need Hypseus 2.11.2+ (`-zlua`), multi-game 2.11.3+ (`-usealt`), Framework zips 2.11.6+.

### 2.3 Releases and API

- Releases page: https://github.com/DirtBagXon/hypseus_singe_data/releases . README tells users to download "the latest complete repository via Releases (zip or tgz)".
- Tags are `vMAJOR.MINOR.PATCH[-N]`: …, `v2.11.6-1`, `v3.0.0-1`, `v3.0.0-2`, `v3.0.1-1` (checked with `git ls-remote --tags`, 2026-12-01). They track the engine versions, which are separate: engine tags in DirtBagXon/hypseus-singe included `v3.0.0`, `v3.0.1`, `v3.0.2`. So the data release tag (`v3.0.1-1`) differs from the engine tag (`v3.0.2`). ARCHITECTURE's `hypseusVersion` is the engine one.
- `GET https://api.github.com/repos/DirtBagXon/hypseus_singe_data/releases/latest` returned on 2026-12-01: `tag_name: v3.0.1-1`, published 2026-08-16, `zipball_url: https://api.github.com/repos/DirtBagXon/hypseus_singe_data/zipball/v3.0.1-1`, `tarball_url`, and **three assets only**: `FrameworkKimmy_v1.01h.zip`, `Framework_v3.32j.zip`, `Kimmy_Tutorial_v401.pdf`. The games are in the source archive, not in assets.
- Sync design: read `tag_name`, compare with the stored tag; download `zipball_url` (GitHub redirects to codeload; the archive has one top-level folder named `<owner>-<repo>-<sha>`, standard GitHub behaviour, **unverified here**); unpack; then use `00-zip-roms/**`, `00-singe2/**`, etc. The unauthenticated API limit is 60 requests/hour per IP (GitHub documented default, **unverified here**), so cache and send `If-None-Match`.
- Optionally also download `Framework_v*.zip` / `FrameworkKimmy_v*.zip` assets for unpacked Singe 2 installs (they are the same folders as in the repo, **unverified byte-for-byte**).

---

## 3. Frontend library layouts

Common convention across front ends: a game is a **folder named `<name>.daphne`**; the extension makes EmulationStation list it as a game. Inside it:

```
<system>/<name>.daphne/
    <name>.txt        framefile (line 1 media dir, usually "." or "Video/")
    *.m2v, *.ogg      media named by the framefile
    <name>.commands   optional, extra CLI args on one line (read verbatim)
    <name>.zip        Singe zip ROM  (EmuELEC/Batocera/ES-DE style)
    <name>.singe      Singe script   (unpacked Singe)
<system>/roms/<romset>.zip      Daphne board ROMs (shared across games)
```

### 3.1 EmuELEC (verified from source)

Source: https://github.com/EmuELEC/EmuELEC , `packages/sx05re/emuelec/bin/hypseus.start.sh`, `emuelec-emulationstation/config/es_systems.json`, `emuelec/tmpfiles.d/emuelec-dirs.conf`, `emuelecRunEmu.sh`.

- Systems using Hypseus: `daphne` (`/storage/roms/daphne`), `actionmax` (`/storage/roms/actionmax`), `captpower`, `videodriver`. Each lists extension `.daphne` only. **There is no separate `singe` system**. `emuelec-dirs.conf` creates `/storage/roms/daphne/`, `/storage/roms/daphne/roms`, `/storage/roms/daphne/sound`.
- Launch script gets the `.daphne` folder; `name = basename minus extension`. Then:
  - `<dir>/<name>.commands` read and appended if present.
  - `<dir>/<name>.zip` exists → `hypseus singe vldp -gamepad -manymouse -framefile <dir>/<name>.txt -zlua <dir>/<name>.zip -fullscreen …`
  - else `<dir>/<name>.singe` exists → same with `-script <dir>/<name>.singe`
  - else → `hypseus <name> vldp -framefile <dir>/<name>.txt -fullscreen [-useoverlaysb 2 for lair|ace|tq]`. The game type is the folder stem.
  - Bezel: `<dir>/bezel_<name>.png` or `<dir>/<name>.png` via `-bezeldir <dir> -bezel <file>`.
- cwd is `/storage/.config/emuelec/configs/hypseus`, whose `roms` is a symlink to `/storage/roms/daphne/roms` (package.mk): that is how board ROM zips are found.
- Docs: EmuELEC wiki pages could not be fetched; the above is from source only.

### 3.2 Batocera (verified: wiki + es_systems.yml + launcher source)

Sources: https://wiki.batocera.org/systems:daphne , https://wiki.batocera.org/systems:singe , https://github.com/batocera-linux/batocera.linux (`es_systems.yml`, `python-src/batocera-launch/batocera_launch/emulators/hypseus_singe.py`).

- `daphne` system: `/userdata/roms/daphne/`. Extensions `.daphne` and `.squashfs` (wiki). Game folders `<gameType>.daphne/` with `<name>.txt`, optional `<name>.commands`, media. ROM zips in `/userdata/roms/daphne/roms/`; without the zip the game lists but will not run (wiki). Wiki example of `.commands`: `-nocrc -noissues -nolog -noserversend -latency 950 -x 640 -y 480 -bank 1 00110111 -bank 0 10011000`.
- `singe` system: `/userdata/roms/singe/` from v40 (earlier: inside `daphne`). Folders `<name>.daphne/`. Singe 1: `<name>.singe` + `<name>.txt` + media. Singe 2: `Asterix.daphne/{Cfg,Fonts,Overlay,Script,Sounds,Video/}` plus a sibling `Framework/` in the system folder (wiki). Asset versions are tied to Batocera releases; newer data on older Hypseus may not work (wiki).
- Launcher: the rom path is the `.daphne` dir; `stem` is the name. For `singe`: `<stem>.zip` inside dir → `-zlua`; else `<stem>.singe` → `-script`; always `-espath -framefile <dir>/<stem>.txt -singedir <roms/singe> -romdir <roms/singe> -homedir <config> -datadir <config>`. For daphne: `hypseus <stem> vldp -framefile … -romdir <roms/daphne> -homedir <config>`. Resolution comes from `ffprobe` on the first `.m2v` in the framefile (the launcher also searches subfolders of the game dir for that file).
- `.squashfs`: accepted extension; the internal layout is not documented on the wiki page (**unverified**; mount it and look for the same `<name>.txt` etc., or skip).
- Batocera bezel set: https://github.com/Tovarichtch/hypseus_singe_daphne_bezels (see 6).

### 3.3 RetroPie (verified: docs source)

Source: https://github.com/RetroPie/RetroPie-Docs `docs/Daphne.md` (https://retropie.org.uk/docs/Daphne , page behind a bot check; read from repo).

- Folder `~/RetroPie/roms/daphne` (docs show `/home/pi/RetroPie/roms/daphne`), extensions `.daphne` and `.ogv` (lr-dirksimple). Daphne: `dle21.daphne/{dle21.commands, dle21.txt, lair.m2v, lair.ogg}` and `roms/dle21.zip`.
- Singe goes in the **same `daphne` folder**: `timegal.daphne/{timegal.commands, timegal.txt, timegal.m2v, timegal.ogg, timegal.singe, …}` plus a (possibly empty) `roms/` folder. "Ensure the main `.singe` file matches the game directory name."
- Controller files: `/opt/retropie/configs/daphne/hypinput.ini` (hypseus).

### 3.4 Recalbox (partly verified)

Source: https://wiki.recalbox.com/en/emulators/arcade/daphne (read) and linked guides (play-daphne-games, play-singe-games, play-singe-2-games: **not read**).

- System `daphne`; emulators Hypseus (default), Libretro Hypseus_Singe (new in 10.1), Libretro DirkSimple. Extensions: Hypseus `.daphne`, libretro Hypseus_Singe `.daphne`, DirkSimple `.ogv`. The roms path in the page body was blank; Recalbox's usual `/recalbox/share/roms/daphne` is **unverified**. Singe uses the same system (the page says there is no separate system). Internal layout presumed identical to the above, **unverified**.
- Recalbox gamelist media goes in `<system folder>/media/{images,boxes,wheels,videos,manuals,maps,tipsandtricks}/` and tags `image`, `box`, `logo`, `video`, `manual`, `maps`, `tips`; "thumbnail no longer exists" from 10.1 (https://wiki.recalbox.com/en/basic-usage/features/internal-scraper).

### 3.5 AmberELEC (verified from source; JELOS wiki page blocked)

Source: https://github.com/AmberELEC/AmberELEC , `packages/games/emulators/hypseus-singe/hypseus.sh`, `packages/ui/emulationstation/config/es_systems.cfg`.

- System **`laserdisc`** (not `daphne`): `/storage/roms/laserdisc`, extensions `.daphne` and `.ld`; platform tags `arcade daphne americanlasergames actionmax`.
- Script: `dir` ends `.daphne` and has no `<name>.singe` → `hypseus <name> vldp -framefile <dir>/<name>.txt -fullscreen`; extension `.ld` and `<name>.singe` exists → bind-mounts the folder to `<name>.hypseus` and runs `singe vldp -framefile … -script <dir>/<name>.singe -retropath` (note `-script` with `-retropath`, no zip path). `.commands` supported. If neither case matches, it shows "No supported LaserDisc game found". The AmberELEC zlua path is not handled in this script (**unverified** for newer releases).

### 3.6 ES-DE (verified: USERGUIDE)

Source: https://gitlab.com/es-de/emulationstation-de/-/blob/master/USERGUIDE.md (fetched through a scraper; `raw` blocked by robots.txt).

- Two clone systems, **`laserdisc`** (recommended) and **`daphne`** (legacy), configured identically; ROM folders `~/ROMs/laserdisc` or `~/ROMs/daphne`. Emulator entries: Hypseus [Daphne], Hypseus [Singe], Hypseus [Singe ZLUA] (all standalone), MAME, DirkSimple, ares [Mega LD]. A Singe game needs its **alternative emulator** chosen per game.
- Daphne games: `~/ROMs/laserdisc/lair.daphne/` containing `lair.daphne` (an **empty marker file with the same name as the folder**; "directories interpreted as files" passes this file path), `lair.txt`, `lair.m2v`, `lair.ogg`, `lair.dat` (+ `.bf` index files), and optional `lair.commands` (example content `-fastboot -fullscreen`). Board ROMs: `Hypseus Singe/roms/` in the emulator install (not beside the game).
- Legacy Singe: folder renamed `<name>.singe/`; the `.singe` script must have `MYDIR` edited to an absolute path ending in `/` (no `~`).
- ZLUA Singe: a folder renamed **`<name>.zip/`** (a directory, despite the extension) holding the real files; alt-emulator "Singe ZLUA".
- MAME: `~/ROMs/laserdisc/cubeqst.zip` + `~/ROMs/laserdisc/cubeqst/cubeqst.chd`.
- DirkSimple: `~/ROMs/laserdisc/lair.ogv`, `cliff.ogv`.
- Media for such folders: filename keeps the folder's extension, e.g. `dig.scummvm.png` for `dig.scummvm/` (documented ScummVM example), so `lair.daphne` → `lair.daphne.png`.

### 3.7 Summary table for the scanner

| Front end | System folder(s) | Game container | Singe lives in | Board ROM zips |
|---|---|---|---|---|
| Hypseus home | `<home>/` | `vldp/<g>/`, `singe/<g>/` | `roms/<g>.zip` or `singe/<g>/` | `<home>/roms/` |
| EmuELEC | `roms/daphne`, `actionmax`, `captpower`, `videodriver` | `<g>.daphne/` | same folder; zip/script inside the `.daphne` | `roms/daphne/roms/` |
| Batocera ≥v40 | `roms/daphne`, `roms/singe` | `<g>.daphne/` | `roms/singe` | `roms/daphne/roms/` |
| Batocera ≤v39 | `roms/daphne` | `<g>.daphne/` | `roms/daphne` | `roms/daphne/roms/` |
| RetroPie | `roms/daphne` | `<g>.daphne/` | `roms/daphne` | `roms/daphne/roms/` |
| Recalbox | `roms/daphne` | `.daphne` (**unverified** detail) | `roms/daphne` | **unverified** |
| AmberELEC | `roms/laserdisc` | `<g>.daphne/`, `<g>.ld/` | `roms/laserdisc` | **unverified** |
| ES-DE | `ROMs/laserdisc` (or `daphne`) | `<g>.daphne/` (+marker file), `<g>.singe/`, `<g>.zip/` (dirs) | same | emulator's `roms/` |

---

## 4. EmulationStation `gamelist.xml` and ES-DE media

Sources: https://github.com/RetroPie/EmulationStation/blob/master/GAMELISTS.md (cloned), ES-DE USERGUIDE (above), https://docs.romm.app/5.1.0/getting-started/metadata-providers/ (secondary, shows the ES-DE tag set), Recalbox internal-scraper page.

### 4.1 Location

- RetroPie/classic ES: `[SYSTEM_PATH]/gamelist.xml`, else `~/.emulationstation/gamelists/[SYSTEM]/gamelist.xml`, else `/etc/emulationstation/gamelists/[SYSTEM]/gamelist.xml`. First found wins.
- ES-DE: **`~/ES-DE/gamelists/<system>/gamelist.xml`**. A `gamelist.xml` in the ROM tree is **ignored by default**. Batocera and Recalbox keep it in the system's ROM folder (Batocera path: **unverified** here; Recalbox: confirmed by its scraper page).

### 4.2 Structure and fields

`<gameList>` containing `<game>` (and `<folder>`) elements; every field is a string child element. Classic ES (GAMELISTS.md):

| Tag | Type | Notes |
|---|---|---|
| `path` | path | The game file or folder. Required key. A game may be a directory if its name has a matching extension (our `.daphne` folders). |
| `name` | string | Display name |
| `desc` | string | Description |
| `image` | image path | Box art or screenshot |
| `thumbnail` | image path | Smaller image |
| `video` | video path | |
| `rating` | float 0..1 | |
| `releasedate` | datetime | ISO-like `19950311T000000` (`%Y%m%dT%H%M%S`) |
| `developer`, `publisher`, `genre` | string | |
| `players` | integer | ES-DE and others may write ranges such as `1-2` as a string; parse leniently |
| `playcount`, `lastplayed`, `sortname` | statistic / sort | ignore |

Extended tags used by forks (ES-DE, Batocera, Recalbox): `marquee`, `fanart`, `cover`, `backcover`, `box3d`, `manual`, `miximage`, `physicalmedia`, `screenshot`, `title_screen`, `titleshot`, `wheel`, `lang`, `region`, `family`, `md5`. The user asked for `marquee` and `fanart`; the exact per-fork sets are **unverified**, so the parser must read any child element generically and map only the ones we use. Scope: ES-DE itself reads only text metadata from gamelist.xml and finds media by folder convention (4.4); the RomM doc says the same ("text properties that will be read"), treat as **unverified** for old ES-DE versions.

### 4.3 Path resolution

- `~/…` expands to the user's home.
- `./…` is relative to the **system games folder** (the folder that holds the gamelist's ROMs), not to the gamelist file's folder.
- Absolute paths stay absolute.
- Bare relative names (no `./`) are unreadable in ES-DE ("Another World.lha" fails; "./Another World.lha" works).
- Match entries to library games by the `path` basename (drop the `.daphne` extension to get the game stem), then by `name` as fallback.

### 4.4 ES-DE `downloaded_media`

Default `~/ES-DE/downloaded_media/<system>/<type>/`; changeable via the "Game media directory" setting. Types (USERGUIDE): `3dboxes, backcovers, covers, custom, fanart, manuals, marquees, miximages, physicalmedia, screenshots, titlescreens, videos`.

- File name = game file name without its true extension, plus the media extension: `…/covers/<romname>.png`. For a directory used as a file, the pseudo extension stays: `lair.daphne.png`, `lair.daphne.mp4`. Subfolders in the ROM path are mirrored.
- Images: `.jpg .png .webp`; videos: `.mp4 .mkv .avi .wmv .mov .webm .m4v`; extension must be lowercase.
- Mapping to our slots: boxart ← `covers` (then `3dboxes`, `physicalmedia`), marquee ← `marquees`, snap ← `screenshots`, title ← `titlescreens`, fanart ← `fanart`, previewVideo ← `videos`. `miximages` is generated by ES-DE and is a fine fallback for snap. Because system name may be `laserdisc` or `daphne`, search both. Use the folder stem and the `lair.daphne` form.

---

## 5. RetroArch / Lakka thumbnails

Sources: https://docs.libretro.com/guides/roms-playlists-thumbnails/ ; libretro-thumbnails aggregate https://github.com/libretro-thumbnails/libretro-thumbnails (127 submodules; `git ls-tree`, 2026-12-01).

- Layout: `<retroarch>/thumbnails/<playlist name without .lpl>/{Named_Boxarts,Named_Snaps,Named_Titles,Named_Logos}/<label>.png`. `Named_Logos` needs RetroArch newer than 1.19.1 and the XMB driver; PNG by default, JPG/BMP/TGA in newer builds.
- Filename = playlist item label with each of `& * / : ` < > ? \ |` replaced by `_` (`sanitize` in ARCHITECTURE is correct). Since 1.17.0 RetroArch tries up to three names: the ROM file name, the full label, and the label truncated before the first `(`.
- Playlist `.lpl` is JSON: `version` (e.g. `"1.0"`) and `items[]` with `path` (archive members as `file.zip#inner.ext`), `label`, `core_path`, `core_name`, `crc32` (`<hex>|crc` or `DETECT`), `db_name` (e.g. `Foo.lpl`); optional top-level `default_core_path`, `default_core_name`, `label_display_mode`, `sort_mode`, `base_content_directory`. Lakka uses the same folders (default under `/storage/thumbnails` is **unverified**).
- **No Daphne/laserdisc thumbnail repo exists.** The aggregate repo has no Daphne, Laserdisc, Singe or DirkSimple entry; only `MAME` and `FBNeo - Arcade Games` are arcade-adjacent. `git ls-remote` for `libretro-thumbnails/{Daphne,DAPHNE,Laserdisc,LaserDisc,Singe,DirkSimple}` also failed (nonexistent). libretro-database `rdb/`/`dat/` has no Daphne entry either. So a user's `thumbnails/<name>/` folders for laserdisc are self-made (or from MAME's repo for MAME-run laserdisc sets). The scanner should accept any playlist folder the user maps, with game titles from the catalog `title` as labels.
- MAME thumbnails (`thumbnails/MAME/Named_Snaps/<mame title>.png`) can cover MAME-only laserdisc titles, matched by title (**unverified** coverage).

---

## 6. Bezels

### 6.1 The Bezel Project Daphne repos (RetroArch overlays)

Sources (cloned, 2026-12-01): https://github.com/thebezelproject/bezelprojectSA-Daphne (57 files) and https://github.com/thebezelproject/bezelproject-Daphne (63 files).

- Layout in both: `retroarch/config/Daphne/<game>.cfg`, `retroarch/overlay/Daphne.{cfg,png}` (default), `retroarch/overlay/GameBezels/Daphne/<game>.{png,cfg}`.
- `<game>` names are Daphne short names (`ace, astron, badlands, bega, cliff, cobraab, esh, galaxy, gpworld, interstellar, lair, lair2, mach3, roadblaster, sdq, tq, uvt` in both repos). The `bezelproject-Daphne` repo adds `cobra`, `galaxyr`, `rb`; the `bezelprojectSA-Daphne` repo adds `timetraveler`.
- cfg format (RetroArch config fragments): `config/Daphne/lair.cfg` is one line `input_overlay = "/opt/retropie/configs/all/retroarch/overlay/GameBezels/Daphne/lair.cfg"`; `overlay/GameBezels/Daphne/lair.cfg` is `overlays = 1`, `overlay0_overlay = lair.png`, `overlay0_full_screen = true`, `overlay0_descs = 0`. Absolute RetroPie paths are baked in.
- These are RetroArch overlays for a libretro core (RetroPie), **not** Hypseus `-bezel` files. Their PNGs can be reused as artwork or as bezels only if they conform to Hypseus's rules (1.7). Image dimensions: **unverified**. README says they are for RetroPie via the Bezel Project installer. Licence: no licence file listed; treat as redistribution-restricted and do not bundle (**unverified**).

### 6.2 Hypseus-specific bezels

- https://github.com/Tovarichtch/hypseus_singe_daphne_bezels (used by Batocera via `hypseus-singe-bezels.mk`, LGPL-3.0): folders `Daphne/` (21 PNGs: `ace, astron, badlands, bega, blazer, cliff, cobra, cobraab, esh, galaxy, gpworld, gtg, interstellar, lair, lair2, mach3, roadblaster, sae, sdq, tq, uvt`), `Singe/` (51 PNGs, e.g. `38ambushalley.png`), `Kimmy/` (e.g. `bd13.png`), `default.png`. Meant for 4:3 video on 16:9 displays. One image per game family; Batocera maps variants to a bezel (`lair_a…lair_x, laireuro, lair_d2 → lair.png`, `ace_a, ace91 … → ace.png`, `dle11/dle21 → dle.png`, etc.; table in `hypseus_singe.py`). Copy these into `<home>/bezels/` or use `-bezeldir`, and pass `-bezel <stem>.png`. This is what ARCHITECTURE's `bezel: "lair.png"` should point at. Batocera lowercases the game name and falls back to `<name>.png`.
- Batocera only enables bezels when the display is wider than 4:3-ish (ratio ≥ 1.51) and the video is 4:3.

---

## 7. ScreenScraper API v2

Sources: https://www.screenscraper.fr/webapi2.php (official API doc, French; read via scraper); https://github.com/muldjord/skyscraper `src/screenscraper.cpp` (reference client: system ids and media names); https://github.com/rommapp/romm/issues/3835 (403 without dev credentials); https://github.com/smolak/my-mame-ui/issues/3 (secondary summary of media types/licence).

- Base: `https://api.screenscraper.fr/api2/` (some docs and clients use `www.screenscraper.fr/api2/`). Output `xml` default, or `output=json`.
- **Developer credentials are required**: every call needs `devid`, `devpassword`, `softname` from ScreenScraper (apply through their forum). RomM's issue shows requests without them return HTTP 403 while the same request with them succeeds. `ssid`/`sspassword` (the user's own account) are optional but unlocks higher limits and is the intended per-user usage. **We do not ship devid/devpassword in this repo.** Until we have them, the feature stays disabled or accepts user-supplied values.
- `jeuInfos.php` parameters: `devid`, `devpassword`, `softname`, `output`, `ssid`, `sspassword`, `systemeid` (Daphne = **49**, confirmed in Skyscraper's platform map), `romtype` (`rom` | `iso` | `dossier`/folder), `romnom` (file name with extension, or folder name), `romtaille` (bytes), `crc`/`md5`/`sha1` (official doc: at least one hash plus size unless exempted), `serialnum`, `gameid` (forces a lookup by id with no ROM info). Skyscraper's example query for a Daphne zip: `romnom=<name>&…`; with hashes it adds `crc=&md5=&sha1=&romtaille=`. For `.daphne` folders compute no hash; use `romtype=dossier` with `romnom=<folder name>` (**unverified** that ScreenScraper has Daphne entries keyed by folder name). If that fails, fall back to `jeuRecherche.php?systemeid=49&recherche=<title>`.
- Response `response.jeu`: `id`, `noms[]` (per region), `synopsis[]` (per language), `joueurs`, `note` (out of 20), `dates[]`, `editeur`, `developpeur`, `genres`, `medias[]` with `type`, `parent` (`jeu`), `region`, `url`, `format`.
- Media `type` strings we use (from Skyscraper and RomM code): `ss` (screenshot), `sstitle` (title screen), `wheel` / `wheel-hd` (logo), `marquee`, `screenmarquee`, `box-2D` (and `box-2D-back`, `box-3D`), `fanart`, `video`, `video-normalized` (no region; prefer it, Skyscraper does), `manuel`, `bezel*`. Region suffixes appear as e.g. `box-2D(us)`. Pick region client-side by priority.
  Our mapping: boxart ← `box-2D`, marquee ← `screenmarquee` then `marquee`, logo ← `wheel-hd`/`wheel`, snap ← `ss`, title ← `sstitle`, fanart ← `fanart`, preview ← `video-normalized` then `video`.
- Limits: the `ssuser` block returned with every `jeuInfos` response gives the user's `maxthreads`, `maxrequestsperdmin`, `maxrequestsperday`, `maxrequestskoperday` and `maxdownloadspeed`; read them at runtime and obey them. Typical numbers for guests/new accounts (1 thread, small daily quota) are **unverified**. The server also reports global load (`threadsmin`, `nbscrapeurs`, `serveurcpu*`). Cache every result, including "not found" (the KO quota is separate).
- Licence of content: community-contributed; one secondary source says CC BY-NC-SA 4.0 (**unverified**, check ScreenScraper's terms before any redistribution). Never bundle scraped media; store it only in the user's own cache.
- Etiquette: identify with `softname=LaserCade`; do not log passwords; send credentials only over HTTPS.

---

## 8. OpenEmu

Sources: https://github.com/OpenEmu/OpenEmu/issues/3608 ; OpenEmu wiki pages "Developers: How to Build Core Plugins" and "Console - Core Plugin Status & Wishlist" (cloned `OpenEmu.wiki.git`).

- Issue #3608: a user asked for laserdisc games to be supported by adding Daphne (later Hypseus). The maintainer said there is "not much interest in this now" and put it on the wish list for later evaluation, adding that it may or may not suit the project. Status: no commitment, nothing shipped. The wiki's wishlist also lists "Daphne, Hypseus" as a port anyone may attempt.
- Architecture: three layers: the OpenEmu app (audio/video output and HID input), a **System Plugin** (system id, ROM suffixes, button map, controller layouts as plists) and a **Core Plugin** (the emulator, tied to a system). A new core needs `OpenEmuBase.framework`/`OpenEmuSystem.framework`, an `OEGameCore` subclass, and a system plugin for "Laserdisc" which does not exist today. The wiki's per-step sections are placeholders ("porting…"), so details are **unverified**.
- Why it does not fit: OpenEmu cores render into a frame buffer the app presents, with the app owning audio and HID. Hypseus runs its own SDL3 window, VLDP MPEG decoding, audio and gamepad/gun handling, and needs a multi-GB disc image directory and per-game CLI flags. A core would need to be a port of Hypseus to a pull-model (render-to-buffer) design, with Singe's mouse/lightgun input mapped through OpenEmu's input model, which has no lightgun concept (**unverified**).
- **Conclusion:** build LaserCade as a standalone app that launches Hypseus as a separate process. Do not target OpenEmu.

---

## 9. Other laserdisc engines

- **DirkSimple** (https://github.com/icculus/DirkSimple): a from-scratch Lua implementation of Dragon's Lair and Cliff Hanger only (Space Ace and Cobra Command are future targets); needs one Ogg Theora `.ogv` per game named `lair.ogv` / `cliff.ogv` (video and Vorbis audio combined, made with ffmpeg from the same MPEG-2 + OGG assets) plus its `data/` folder next to the binary (in the app bundle on macOS). Also builds a libretro core. RetroPie (`.ogv` in `roms/daphne`), Recalbox (`.ogv`) and ES-DE (`laserdisc/lair.ogv`) all use it. License not stated on the page I read (**unverified**).
- **MAME laserdisc sets**: games MAME emulates but Hypseus does not (e.g. Cube Quest, Firefox; GameTechWiki). Layout (ES-DE): `lair.zip` set (use the MAME set name) beside `<set>/<set>.chd` (laserdisc image as CHD). MAME/Hypseus support sets are largely disjoint per ES-DE's guide. Which six MAME titles beyond those two: **unverified**. Catalog field `mameSet` stores the set name. We could launch MAME for these, but PRD scope is Hypseus; treat as `engine: "none"` with a link.
- **libretro**: "Arcade (Daphne HypseusHW)" core (https://docs.libretro.com/library/hypseushw/): layout `daphne/{framefile/,roms/,vldp/}`; extensions `.txt`, `.zip`, `.bat`; Windows x64, Linux x64, Android arm64 (macOS not listed); GPL-3. Recalbox 10.1 also ships "Libretro Hypseus_Singe" with `.daphne`. EmuELEC's es_systems also lists a `libretro daphne` core. The GameTechWiki page said the older libretro Daphne core only worked on Android (stale). Not relevant to a native macOS front end, but their folder layouts are why `.daphne` folders must be supported.
- **Hypseus on macOS**: README builds with Homebrew SDL3 packages and CMake; project provides "64bit Windows and MacOS X Ports". GameTechWiki lists original Daphne and MAME as available on macOS.

---

## 10. Scanner and resolver rules (derived)

1. Candidate containers: for each root in `external.json` and the Hypseus home, list the system folders by name: `daphne`, `singe`, `laserdisc`, `actionmax`, `captpower`, `videodriver`, plus the root itself (user may point straight at a system folder). Case-insensitive.
2. A game container is a directory whose extension is `.daphne`, `.singe`, `.ld`, `.hypseus` or `.zip`. A folder named `.zip` is a directory, so use `isDirectory`, not extension alone. Files with `.zip` directly in `roms/` are Daphne board ROMs or Singe zips.
3. Inside container `C` with stem `s`:
   - framefile: `C/s.txt`; else the only `*.txt` that parses as a framefile; else `C/vldp/…`.
   - `C/s.zip` → Singe zip (`-zlua`, absolute path); `C/s.singe` → Singe script; neither → Daphne with `gameType = s`. Look up catalog by `launch.gameType` first, then by `vldpFolder`/`zlua` stem, then by stem.
   - `C/s.commands`: one line of extra args. Tokenize with shell-like quoting. Do not interpret `-x/-y` etc.
   - bezel candidates: `C/bezel_s.png`, `C/s.png`.
   - Daphne ROM zip: `<systemFolder>/roms/<rom>.zip` (also `C/../roms`), then `<home>/roms`. If the system folder `roms/` exists but has no Singe zip, that is normal for Singe.
4. Framefile → media: resolve line 1 against the framefile's folder; check each file and its `.ogg` partner; ignore `.dat`, `.bf`, `.commands`, `.daphne` marker.
5. Hypseus home layout (own library): `roms/<zip>`, `vldp/<g>/<g>.txt + media`, `singe/<g>/<g>.singe + <g>.txt` and `singe/Framework`. Pass `-homedir <home>` and set cwd to `<home>` (required for unpacked Singe), absolute paths for `-framefile`, `-zlua`/`-script`, `-bezeldir`, and `-romdir` when ROMs sit elsewhere.
6. Singe 2 unpacked games (hypseus_singe_data `00-singe2/<G>`): need `singe/Framework/` in the same home; flag `missingScript` (or add a "Framework missing" message) if it is absent. Zip versions bundle it.
7. Asset lookup order per `ARCHITECTURE`/PRD, with these keys for ES-style sources: stem `s`, container name `s.daphne`, catalog `title`, `id`. ES gamelist matching by `path` basename; ES-DE media by `s.daphne.<ext>` first, then `s.<ext>`. RetroArch thumbnails by sanitized `title` (also try the container name).
8. Never write into foreign libraries except where Hypseus itself does (`.dat` index files in the media folder).

---

## 11. Conflicts with ARCHITECTURE.md / PRD.md

1. **EmuELEC has no `roms/singe`**; Singe games go in `roms/daphne/` (or actionmax/captpower/videodriver) as `.daphne` folders. `roms/singe` exists only on Batocera ≥ v40. AmberELEC and ES-DE use `laserdisc`; ES-DE also names zlua folders `<name>.zip/` and legacy ones `<name>.singe/`. ARCHITECTURE section 4's note ("`<root>/singe/<name>.daphne/` … or zip + txt") needs the system-name list in 10.1.
2. **Singe zip ROMs inside `.daphne` folders** are `<name>.zip` in the folder, not in `roms/` (EmuELEC, Batocera, ES-DE). `roms/<name>.zip` for Singe is the Hypseus-home layout only. The scanner needs both.
3. **`-zlua`/`-script` are not resolved via `-homedir`/`-romdir`**: pass absolute paths (ARCHITECTURE's sketch passes `zlua` as a bare name). `-framefile` also should be absolute.
4. **Working directory matters**: unpacked Singe scripts use `BASEDIR="singe"`, and `-bezel` looks in a cwd-relative `bezels`. Set cwd to the Hypseus home (or add `-datadir`) and pass `-bezeldir`.
5. **Framefile line 1 is relative to the framefile's folder**, not to the Hypseus home. `media.dir` in the catalog (`Video/`, `.`) is consistent with that, but the scanner must resolve it against the actual framefile location, including for `.daphne` containers.
6. **Data release assets do not contain the games.** `releases/latest` has three assets (two Framework zips + a PDF). The sync must download `zipball_url`. Latest tag is `v3.0.1-1` (data) while the engine is `v3.0.2`; `hypseusVersion` in the catalog is the engine, and the script-sync tag is separate. Rompacks must be unpacked (they hold the real zip, a framefile and sometimes `*-extra.m2v/.ogg`), and Framework zips already bundle Framework, so "copy 00-zip-roms/**/*.zip to roms/" would wrongly copy rompacks.
7. **Bezel Project Daphne repos are RetroArch overlays (RetroPie paths), not Hypseus bezels.** The Hypseus/Batocera set is `Tovarichtch/hypseus_singe_daphne_bezels`. `-bezel` names must be `[A-Za-z0-9_-/]+.png`.
8. **Media folder must be writable** (Hypseus writes `.dat` next to each `.m2v`).
9. **ScreenScraper needs dev credentials** (403 otherwise) and `systemeid=49`; `.daphne` folder lookups by name are unverified.
10. **libretro-thumbnails has no laserdisc/Daphne set**, so priority 3 in the PRD's artwork order will usually be empty unless the user built thumbnails themselves.
11. ES-DE's `gamelist.xml` lives under `~/ES-DE/gamelists/<system>/`, and ES-DE reads media from `downloaded_media` by file name rather than from gamelist tags; media names for `.daphne` folders keep the `.daphne` suffix.
