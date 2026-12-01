# LaserDisc Arcade Archive: Game Catalog & Asset Guide

_Built 1 Dec 2026 for a personal Apple Silicon front end running **Hypseus Singe**. This file does **not** link to ROMs or disc video. Each entry lists the files you supply and the exact names Hypseus expects, so your own copies load cleanly._

**Engine:** [Hypseus Singe](https://github.com/DirtBagXon/hypseus-singe), GPL-3. The source on GitHub was at **v3.0.2** (SDL3) when this was written; check [Releases](https://github.com/DirtBagXon/hypseus-singe/releases) before building.  
**Game scripts (no video):** [hypseus_singe_data](https://github.com/DirtBagXon/hypseus_singe_data), the official repo of Singe 1, Singe 2 and fan-made Lua game files. Grab a [release](https://github.com/DirtBagXon/hypseus_singe_data/releases) that matches your Hypseus version.  
**Command-line reference:** [CmdLine.md](https://github.com/DirtBagXon/hypseus-singe/blob/master/doc/CmdLine.md) · [Bezels.md](https://github.com/DirtBagXon/hypseus-singe/blob/master/doc/Bezels.md) · [Singe Lua API](https://github.com/DirtBagXon/hypseus-singe/blob/master/doc/singe.txt)

> **Accuracy notes.** Game types, zip names and expected media names come from the Hypseus docs and the repo files themselves. Makers and years in the tables are from general knowledge; the linked Dragon's Lair Project page is where to confirm them. Fan-game titles marked "per folder name" haven't been confirmed elsewhere.

## Contents
1. [Folder layout on your Mac](#1-folder-layout-on-your-mac)
2. [Launch commands & options your app can expose](#2-launch-commands--options)
3. [Original arcade games (Daphne driver)](#3-original-arcade-games-daphne-driver) — 19
4. [Singe 1 / Elder-Modernized zip ROMs](#4-singe-1--elder-modernized-zip-roms)
5. [Multiplayer & multi-language rompacks](#5-multiplayer--multi-language-rompacks)
6. [Singe 2 Framework zip ROMs](#6-singe-2-framework-zip-roms)
7. [Other Singe 2, fan & original games (folder installs)](#7-other-singe-2-fan--original-games)
8. [Laserdisc games outside Hypseus](#8-laserdisc-games-outside-hypseus)
9. [Artwork, video & info sources for the archive](#9-artwork-video--info-sources)
10. [Where to buy legitimate copies](#10-where-to-buy-legitimate-copies)
11. [Converting video you own](#11-converting-video-you-own)
12. [Making your own games](#12-making-your-own-games)

---
## 1. Folder layout on your Mac

The Hypseus home folder holds `pics, fonts, ram, roms, midi, sound, vldp` and optionally `singe` (README). Examples use `~/.hypseus`; your app can point anywhere with `-homedir`, `-romdir` and `-bezeldir`.

```
~/.hypseus/
├── roms/
│   ├── lair.zip               ← Daphne: original arcade ROM, named after the game type
│   ├── timegal.zip            ← Singe: zipped Lua ROM from hypseus_singe_data (loaded with -zlua)
│   └── DLe.zip                ← Singe 2 Framework zip ROM
├── vldp/
│   ├── lair/
│   │   ├── lair.txt           ← framefile (lists the video files + start frames)
│   │   ├── lair.m2v           ← your video (MPEG-2)
│   │   └── lair.ogg           ← your audio (Ogg Vorbis)
│   ├── timegal/  timegal.txt  timegal.m2v  timegal.ogg
│   └── DLe/      DLe.txt  Video/lair.m2v  Video/lair.ogg   ← Framework games keep media in Video/
├── singe/                     ← only for unzipped (folder) Singe installs + the Framework folder
├── bezels/                    ← PNG bezels for -bezel
└── ram/                       ← NVRAM / high scores
```

- **Daphne games:** the ROM zip, the folder and the framefile all share the game-type name. Since v2.11.2, Singe zips load directly with `-zlua` (or `-script`) and don't need to sit in `singe/`.
- **Framefile first line** is the media folder relative to the framefile (e.g. `Video/` or `.`). Everything after is `<start frame>  <file>.m2v`. Each `.m2v` needs a matching `.ogg`.
- **Speed-up index files** (`.m2v.bf`, `.ogg.bf`) are generated automatically; they're optional.

## 2. Launch commands & options

```bash
# Daphne game (original ROM + disc video)
hypseus lair vldp -framefile ~/.hypseus/vldp/lair/lair.txt -homedir ~/.hypseus -fullscreen

# Singe zip ROM
hypseus singe vldp -zlua ~/.hypseus/roms/timegal.zip -framefile ~/.hypseus/vldp/timegal/timegal.txt -homedir ~/.hypseus

# Multi-game zip: pick the game inside
hypseus singe vldp -zlua roms/actionmax.zip -usealt bluethunder -framefile vldp/actionmax/bluethunder.txt
```

Options worth a settings screen in your app (full list in CmdLine.md):

| Area | Options |
|---|---|
| Display | `-fullscreen`, `-x`/`-y`, `-screen <n>`, `-scalefactor 25-100`, `-shiftx`/`-shifty`, `-rotate 0-359`, `-vertical_screen`, `-alwaysontop` |
| Image | `-linear_scale` (smoothing), `-scanlines`, `-blend` (deinterlace), `-luma 0-8`, `-monochrome`, `-force_aspect_ratio` / `-preserve_aspect_ratio` / `-ignore_aspect_ratio`, `-horizontal_stretch`, `-vertical_stretch` |
| Renderer | `-opengl`, `-vulkan`, `-novsync`, `-texturestream` / `-texturetarget`, `-nohwaccel` |
| Bezels & scoreboards | `-bezel <png>`, `-bezeldir`, `-overlaybezel`, `-scorebezel`, `-scorepanel`, `-annunbezel`, `-tqkeys`, `-useoverlaysb 1\|2`, `-original_overlay` |
| Audio | `-volume_vldp 0-64` (disc audio), `-volume_nonvldp 0-64` (game sounds), `-nosound`, `-startsilent`, `-prefer_samples`, `-altaudio <suffix>` (e.g. `-es` Spanish tracks) |
| Input | `-gamepad`, `-keymapfile <ini>`, `-manymouse` (lightguns/Sinden), `-border <1-10> <color>` (Sinden border), `-js_range 1-20`, `-nocrosshair`, `-xratio`/`-yratio` |
| Laserdisc feel | `-seek_frames_per_ms`, `-min_seek_delay`, `-blank_searches`, `-blank_skips`, `-fastboot`, `-cheat`, `-bank` (DIP switches) |
| Singe overlays | `-fullalpha`, `-8bit_overlay` |

> **Shaders:** CmdLine.md lists no shader option. A CRT shader would have to come from your own app, e.g. by capturing the Hypseus window, or from a later Hypseus release.

## 3. Original arcade games (Daphne driver)

Each needs **`roms/<type>.zip`** (original board ROMs) **+ `vldp/<type>/<type>.txt` + `.m2v` + `.ogg`**. The framefile's media names come with whatever disc rip or purchase you're using. "Bezel" means a per-game PNG exists in the Bezel Project's Daphne set.

| Game | Game type (first arg) | Alternate types | Maker · Year | Bezel | Archive | Notes |
|---|---|---|---|---|---|---|
| **Dragon's Lair** | `lair` | `lair_a…lair_f, lair_x, lair_n1, laireuro, lair_d2, lair_ita, dle11, dle21` | Cinematronics · 1983 | ✓ | [history](https://www.dragons-lair-project.com/games/pages/dl.asp) | MAME set: `dlair`. dle11/dle21 = Dragon's Lair Enhancement (fan ROM) |
| **Space Ace** | `ace` | `ace_a, ace_a2, ace91, ace91_euro, aceeuro, sae` | Cinematronics · 1984 | ✓ | [history](https://www.dragons-lair-project.com/games/pages/sa.asp) | MAME set: `spaceace`. sae = Space Ace Enhancement; `-spaceace91` for '91 disc |
| **Dragon's Lair II: Time Warp** | `lair2` | `lair2_*` | Leland · 1991 | ✓ | [history](https://www.dragons-lair-project.com/games/pages/dl2.asp) |  |
| **Cliff Hanger** | `cliff` | `cliffalt, cliffalt2, cliff_ox` | Stern · 1983 | ✓ | [history](https://www.dragons-lair-project.com/games/pages/ch.asp) | MAME set: `cliffhgr`. `-vertical_stretch 24` removes black bars |
| **Goal to Go** | `gtg` | — | Stern · 1983 | — | [history](https://www.dragons-lair-project.com/games/pages/gtg.asp) | Hypseus game notes say it may not function |
| **M.A.C.H. 3** | `mach3` | — | Mylstar (Gottlieb) · 1983 | ✓ | [history](https://www.dragons-lair-project.com/games/pages/m3.asp) | MAME set: `mach3`.  |
| **Us vs. Them** | `uvt` | — | Mylstar (Gottlieb) · 1984 | ✓ | [history](https://www.dragons-lair-project.com/games/pages/uvt.asp) |  |
| **Cobra Command** | `cobra` | `cobraab, cobraconv, cobram3` | Data East · 1984 | ✓ | [history](https://www.dragons-lair-project.com/games/pages/cc.asp) |  |
| **Bega's Battle** | `bega` | `begar1` | Data East · 1983 | ✓ | [history](https://www.dragons-lair-project.com/games/pages/bb.asp) |  |
| **Road Blaster** | `roadblaster` | — | Data East · 1985 | ✓ | [history](https://www.dragons-lair-project.com/games/pages/rb.asp) | Also a Singe Framework version (see Singe 2) |
| **Astron Belt** | `astron` | `astronp` | Sega · 1983 | ✓ | [history](https://www.dragons-lair-project.com/games/pages/ab.asp) | First laserdisc arcade game |
| **Galaxy Ranger** | `galaxy` | `galaxyp` | Sega · 1984 | ✓ | [history](https://www.dragons-lair-project.com/games/pages/gr.asp) |  |
| **Star Blazer** | `blazer` | — | Sega · 1983 | — | [history](https://www.dragons-lair-project.com/games/pages/gr.asp) | Shares hardware with Galaxy Ranger |
| **GP World** | `gpworld` | — | Sega · 1984 | ✓ | [history](https://www.dragons-lair-project.com/games/pages/gpw.asp) |  |
| **Badlands** | `badlands` | `badlandp` | Konami · 1984 | ✓ | [history](https://www.dragons-lair-project.com/games/pages/bl.asp) | Also `badlands_lite` Framework zip |
| **Esh's Aurunmilla** | `esh` | `eshalt, eshalt2, eshfix7, eshfix7alt, eshfix7alt2` | Funai / Gakken · 1984 | ✓ | [history](https://www.dragons-lair-project.com/games/pages/ea.asp) |  |
| **Interstellar Laser Fantasy** | `interstellar` | — | Funai · 1983 | ✓ | [history](https://www.dragons-lair-project.com/games/pages/ilf.asp) |  |
| **Super Don Quix-ote** | `sdq` | `sdq*` | Universal · 1984 | ✓ | [history](https://www.dragons-lair-project.com/games/pages/sdq.asp) |  |
| **Thayer's Quest** | `tq` | `tq*` | RDI Video Systems · 1984 | ✓ | [history](https://www.dragons-lair-project.com/games/pages/tq.asp) | `-tqkeys` shows on-screen keyboard; `-nospeech` |

## 4. Singe 1 / Elder-Modernized zip ROMs

Zips live in [`00-zip-roms/00-Elder-Modernized-zip-rom`](https://github.com/DirtBagXon/hypseus_singe_data/tree/master/00-zip-roms/00-Elder-Modernized-zip-rom). Launch with `hypseus singe vldp -zlua roms/<zip> -framefile vldp/<game>/<game>.txt`.

| Game | Zip ROM | Expected media (from framefile) | Origin | Archive | Notes |
|---|---|---|---|---|---|
| **ActionMax (5 games: 38 Ambush Alley, Blue Thunder, Hydrosub 2021, Pops Ghostly, Sonic Fury)** | `actionmax.zip` | `video_actionmaxintro.m2v`, `bluethunder/video_bluethunder.m2v`, `video_menu.m2v` (+ matching `.ogg`) | Worlds of Wonder VHS light-gun system, 1987 | — | Multi-game zip: add `-usealt <game>` |
| **Esh's Aurunmilla (Singe simulation)** | `aurunmilla.zip` | `aurunmilla.m2v` (+ matching `.ogg`) | Funai/Gakken arcade | [history](https://www.dragons-lair-project.com/games/pages/ea.asp) |  |
| **Future Boy Conan (Conan il ragazzo del futuro)** | `conan_ML_rompack.zip` | see rompack README | Fan game, 1978 anime footage | — | Rompack: read its README |
| **Daitarn 3 (L'imbattibile Daitarn 3)** | `daitarn.zip` | `video/title.m2v`, `video/intro01.m2v`, `video/level01.m2v` + 9 more (+ matching `.ogg`) | Fan game by POIU, anime footage | — |  |
| **Dragon Trainer** | `dragon.zip` | `video/title.m2v`, `video/intro01.m2v`, `video/level01.m2v` + 12 more (+ matching `.ogg`) | Fan game, film footage | — |  |
| **Ninja Hayate** | `hayate.zip` | `hayate.m2v` (+ matching `.ogg`) | Taito arcade, 1984 | [history](https://www.dragons-lair-project.com/games/pages/nh.asp) | Repo has a death-loop fix (v1.15) |
| **Samurai Jack** | `jack.zip` | `video/title.m2v`, `video/intro01.m2v`, `video/level01.m2v` + 7 more (+ matching `.ogg`) | Fan game, cartoon footage | — | Repo note mentions `-blend_sprites`, which current CmdLine.md no longer lists |
| **Puss in Boots** | `pussinboots.zip` | `video/title.m2v`, `video/intro01.m2v`, `video/level01.m2v` + 8 more (+ matching `.ogg`) | Fan game by POIU, film footage | — |  |
| **Rollercoaster (Adventures in VideoLand)** | `rollercoaster.zip` | `cdrom/00000_00030.m2v`, `cdrom/06726_06959.m2v`, `cdrom/08300_08488.m2v` + 10 more (+ matching `.ogg`) | Apple II laserdisc game | — | Not a quick-time-event game |
| **Time Gal** | `timegal.zip` | `timegal.m2v` (+ matching `.ogg`) | Taito arcade, 1985 | [history](https://www.dragons-lair-project.com/games/pages/tga.asp) | Repo suggests a higher-res video encode |
| **Time Traveler** | `timetraveler.zip` | `dvd/vts_01_1.m2v`, `dvd/vts_02_1.m2v`, `dvd/vts_03_1.m2v` + 14 more (+ matching `.ogg`) | Sega holographic arcade, 1991 | [history](https://www.dragons-lair-project.com/games/pages/tt.asp) |  |
| **Triad Stone** | `triad.zip` | `triad.m2v`, `maptriad.m2v` (+ matching `.ogg`) | FMV game | — |  |
| **Mad Dog II: Typing Edition** | `typing-md2.zip` | `cdrom/a_trailer.m2v`, `cdrom/b_aintro.m2v`, `cdrom/b_death01.m2v` + 210 more (+ matching `.ogg`) | Fan conversion of ALG's Mad Dog II | [history](https://www.dragons-lair-project.com/games/pages/md2.asp) | Keyboard typing game |

**Folder-only Singe 1 installs** (no zip yet; copy the folder into `singe/`). The original ALG lightgun builds here are legacy. Use the rompacks in §5 instead:

| Game | Folder | Expected media | Origin | Archive |
|---|---|---|---|---|
| Cliff Hanger (Singe 1 v1.02 by Karis) | [`cliffhanger`](https://github.com/DirtBagXon/hypseus_singe_data/tree/master/00-singe1/cliffhanger) | `dvd/menus.m2v`, `dvd/intro01.m2v`, `dvd/level01.m2v` + 7 more (+ matching `.ogg`) | Fan Singe version of the Stern game | [history](https://www.dragons-lair-project.com/games/pages/ch.asp) |
| Freedom Fighter | [`freedomfighter`](https://github.com/DirtBagXon/hypseus_singe_data/tree/master/00-singe1/freedomfighter) | `cdrom/title.m2v`, `cdrom/intro.m2v`, `cdrom/death.m2v` + 11 more (+ matching `.ogg`) | Singe version of the arcade game | [history](https://www.dragons-lair-project.com/games/pages/ffr.asp) |
| Star Blazers (Yamato) | [`starblazers`](https://github.com/DirtBagXon/hypseus_singe_data/tree/master/00-singe1/starblazers) | `dvd/title.m2v`, `dvd/intro.m2v`, `dvd/death.m2v` + 9 more (+ matching `.ogg`) | Singe version | [history](https://www.dragons-lair-project.com/games/pages/sbz.asp) |
| Crime Patrol (ALG Collection, legacy) | [`crimepatrol`](https://github.com/DirtBagXon/hypseus_singe_data/tree/master/00-singe1/crimepatrol) | `cdrom/a_cpintro.m2v`, `cdrom/b_airterrorist.m2v`, `cdrom/b_death01.m2v` + 267 more (+ matching `.ogg`) | American Laser Games, 1993 | [history](https://www.dragons-lair-project.com/games/pages/cp.asp) |
| Crime Patrol 2: Drug Wars (legacy) | [`drugwars`](https://github.com/DirtBagXon/hypseus_singe_data/tree/master/00-singe1/drugwars) | `cdrom/a_dwintro.m2v`, `cdrom/b_partner01.m2v`, `cdrom/b_partner02.m2v` + 289 more (+ matching `.ogg`) | American Laser Games, 1993 | [history](https://www.dragons-lair-project.com/games/pages/cp2.asp) |
| Who Shot Johnny Rock? (legacy) | [`johnnyrock`](https://github.com/DirtBagXon/hypseus_singe_data/tree/master/00-singe1/johnnyrock) | `cdrom/a_intro.m2v`, `cdrom/b_astart.m2v`, `cdrom/b_start1d1.m2v` + 220 more (+ matching `.ogg`) | American Laser Games, 1991 | [history](https://www.dragons-lair-project.com/games/pages/wsjr.asp) |
| The Last Bounty Hunter (legacy) | [`lbh`](https://github.com/DirtBagXon/hypseus_singe_data/tree/master/00-singe1/lbh) | `cdrom/a_trailer.m2v`, `cdrom/b_armybase.m2v`, `cdrom/b_death1.m2v` + 250 more (+ matching `.ogg`) | American Laser Games, 1994 | [history](https://www.dragons-lair-project.com/games/pages/lbh.asp) |
| Mad Dog McCree (legacy) | [`maddog`](https://github.com/DirtBagXon/hypseus_singe_data/tree/master/00-singe1/maddog) | `dvd/vts_01_1.m2v`, `dvd/vts_02_1.m2v`, `dvd/vts_03_1.m2v` + 13 more (+ matching `.ogg`) | American Laser Games, 1990 | [history](https://www.dragons-lair-project.com/games/pages/md.asp) |
| Mad Dog II: The Lost Gold (legacy) | [`maddog2`](https://github.com/DirtBagXon/hypseus_singe_data/tree/master/00-singe1/maddog2) | `cdrom/a_trailer.m2v`, `cdrom/b_aintro.m2v`, `cdrom/b_death01.m2v` + 209 more (+ matching `.ogg`) | American Laser Games, 1992 | [history](https://www.dragons-lair-project.com/games/pages/md2.asp) |
| Space Pirates (legacy) | [`spacepirates`](https://github.com/DirtBagXon/hypseus_singe_data/tree/master/00-singe1/spacepirates) | `cdrom/a_trailer.m2v`, `cdrom/b_dc01.m2v`, `cdrom/b_dc02.m2v` + 147 more (+ matching `.ogg`) | American Laser Games, 1992 | [history](https://www.dragons-lair-project.com/games/pages/sp.asp) |

## 5. Multiplayer & multi-language rompacks

These bundles in [`00-zip-roms`](https://github.com/DirtBagXon/hypseus_singe_data/tree/master/00-zip-roms) each hold the zip ROM + framefile + a README. **MP** = 2-player, **ML** = multi-language audio. The 2-player ALG versions are the maintained ones and need the *new 2-player* video/audio described in each README. Most expect a single `<name>.m2v` / `<name>.ogg`.

| Game | Rompack | Inner zip ROM | Framefile | Origin | Archive |
|---|---|---|---|---|---|
| **Mad Dog McCree (2-player)** | `MadDog_McCree_MP_rompack.zip` | `maddog-hd.zip` | `maddog-hd.txt` | American Laser Games, 1990 | [history](https://www.dragons-lair-project.com/games/pages/md.asp) |
| **Mad Dog II: The Lost Gold (2-player)** | `MadDogII_Lost_Gold_MP_rompack.zip` | `maddog2-hd.zip` | `maddog2-hd.txt` | American Laser Games, 1992 | [history](https://www.dragons-lair-project.com/games/pages/md2.asp) |
| **Who Shot Johnny Rock? (2-player)** | `Who_Shot_Johnny_Rock_MP_rompack.zip` | `wsjr-hd.zip` | `wsjr-hd.txt` | American Laser Games, 1991 | [history](https://www.dragons-lair-project.com/games/pages/wsjr.asp) |
| **Space Pirates (2-player)** | `Space_Pirates_MP_rompack.zip` | `spacepirates-hd.zip` | `spacepirates-hd.txt` | American Laser Games, 1992 | [history](https://www.dragons-lair-project.com/games/pages/sp.asp) |
| **Gallagher's Gallery (2-player)** | `Gallaghers_Gallery_MP_rompack.zip` | `gallagher.zip` | `gallagher.txt` | American Laser Games, 1992 | [history](https://www.dragons-lair-project.com/games/pages/gg.asp) |
| **Crime Patrol (2-player)** | `Crime_Patrol_MP_rompack.zip` | `crimepatrol-hd.zip` | `crimepatrol-hd.txt` | American Laser Games, 1993 | [history](https://www.dragons-lair-project.com/games/pages/cp.asp) |
| **Crime Patrol 2: Drug Wars (2-player)** | `Drug_Wars_MP_rompack.zip` | `drugwars-hd.zip` | `drugwars-hd.txt` | American Laser Games, 1993 | [history](https://www.dragons-lair-project.com/games/pages/cp2.asp) |
| **The Last Bounty Hunter (2-player)** | `Last_Bounty_Hunter_MP_rompack.zip` | `lbh-hd.zip` | `lbh-hd.txt` | American Laser Games, 1994 | [history](https://www.dragons-lair-project.com/games/pages/lbh.asp) |
| **Fast Draw Showdown (2-player)** | `Fast_Draw_Showdown_MP_rompack.zip` | `fastdraw.zip` | `fastdraw.txt` | American Laser Games, 1994 | [history](https://www.dragons-lair-project.com/games/pages/fds.asp) |
| **COPS (2-player)** | `Cops_MP_rompack_NoCDMusic.zip` | `cops.zip` | `cops.txt` | Lightgun arcade, c. 1994 (maker unconfirmed) | [history](https://www.dragons-lair-project.com/games/pages/c.asp) |
| **Platoon (2-player)** | `Platoon_MP_rompack.zip` | `platoon.zip` | `platoon.txt` | Lightgun arcade (maker unconfirmed) | [history](https://www.dragons-lair-project.com/games/pages/pt.asp) |
| **Marbella Vice (2-player, English/Spanish)** | `Marbella_Vice_MP_ML_rompack.zip` | `marbvice.zip` | `marbvice.txt` | Spanish lightgun arcade | [history](https://www.dragons-lair-project.com/games/pages/mv.asp) |
| **Tierras Salvajes (2-player, English/Spanish)** | `Tierras_Salvajes_MP_ML_rompack.zip` | `tierras.zip` | `tierras.txt` | Spanish lightgun arcade | [history](https://www.dragons-lair-project.com/games/pages/ts.asp) |
| **Road Blaster (Framework, multi-language)** | `Road_Blaster_ML_rompack.zip` | `Road_Blaster.zip` | `Road_Blaster.txt` | Data East, 1985 | [history](https://www.dragons-lair-project.com/games/pages/rb.asp) |
| **Future Boy Conan (multi-language)** | `Future_Boy_ML_rompack.zip` | `Future_Boy.zip` | `Future_Boy.txt` | Fan game, anime footage | — |
| **Captain Power VHS Game Simulator** | `Captain_Power_rompack.zip` | `captainpower.zip` | `cpower1-4.txt, cpowergh.txt` | Fan simulator by Widge, 2024 (1987 VHS toy line) | — |
| **Sega Video Driver / Family Driver Simulator** | `Video_Driver_rompack.zip` | `videodriver.zip` | `6 framefiles (halahara, calichase, patrolman, pursuit, roadracer, seaside)` | Fan simulator by Widge, 2024 | — |

COPS needs Hypseus ≥ 2.12.1 plus CD music tracks placed inside its zip (see README). Tierras Salvajes needs ≥ 2.11.6; Marbella Vice and Future Boy need ≥ 2.11.5.

## 6. Singe 2 Framework zip ROMs

From [`00-zip-roms/00-Framework-zip-rom`](https://github.com/DirtBagXon/hypseus_singe_data/tree/master/00-zip-roms/00-Framework-zip-rom) (Hypseus ≥ 2.11.6). Each `<name>.zip` has a matching `<name>.txt` framefile whose media sit in `Video/`. Most of these are **fan-made games built on footage from films and TV**. The scripts are free, but the footage belongs to the rights holders.

| Game | Zip ROM + framefile | Expected media | What it is | Archive |
|---|---|---|---|---|
| **Dragon's Lair (1080p Framework)** | `dragons_lair_1080.zip` / `dragons_lair_1080.txt` | `lair.m2v` in `Video/` (+ matching `.ogg`) | Remaster of the Cinematronics game | [history](https://www.dragons-lair-project.com/games/pages/dl.asp) |
| **Dragon's Lair Enhanced** | `DLe.zip` / `DLe.txt` | `lair.m2v` in `Video/` (+ matching `.ogg`) | Remaster | [history](https://www.dragons-lair-project.com/games/pages/dl.asp) |
| **Dragon's Lair II (1080p)** | `dragons_lair_II_1080.zip` / `dragons_lair_II_1080.txt` | `lair2.m2v` in `Video/` (+ matching `.ogg`) | Remaster | [history](https://www.dragons-lair-project.com/games/pages/dl2.asp) |
| **Dragon's Lair II: Time Warp Enhanced** | `DL2e.zip` / `DL2e.txt` | `dl2e.m2v` in `Video/` (+ matching `.ogg`) | Remaster | [history](https://www.dragons-lair-project.com/games/pages/dl2.asp) |
| **Dragon's Lair TV (1984 Ruby-Spears cartoon)** | `DL_TV.zip` / `DL_TV.txt` | `dltv.m2v` in `Video/` (+ matching `.ogg`) | Fan game | — |
| **Space Ace (1080p)** | `space_ace_1080.zip` / `space_ace_1080.txt` | `sae1080.m2v` in `Video/` (+ matching `.ogg`) | Remaster | [history](https://www.dragons-lair-project.com/games/pages/sa.asp) |
| **Space Ace Enhanced** | `SAe.zip` / `SAe.txt` | `SAe.m2v` in `Video/` (+ matching `.ogg`) | Remaster | [history](https://www.dragons-lair-project.com/games/pages/sa.asp) |
| **Cliff Hanger HD** | `CliffHD.zip` / `CliffHD.txt` | `cliff.m2v` in `Video/` (+ matching `.ogg`) | Remaster of the Stern game | [history](https://www.dragons-lair-project.com/games/pages/ch.asp) |
| **Road Blaster** | `Road_Blaster.zip` / `Road_Blaster.txt` | `roadblaster.m2v` in `Video/` (+ matching `.ogg`) | Remaster of the Data East game | [history](https://www.dragons-lair-project.com/games/pages/rb.asp) |
| **Badlands (lite)** | `badlands_lite.zip` / `badlands_lite.txt` | `badlands.m2v` in `Video/` (+ matching `.ogg`) | Remaster of the Konami game | [history](https://www.dragons-lair-project.com/games/pages/bl.asp) |
| **Esh's Aurunmilla (Maximi1ium remix, 2024)** | `Esh_Aurunmilla.zip` / `Esh_Aurunmilla.txt` | `esh.m2v` in `Video/` (+ matching `.ogg`) | Remaster | [history](https://www.dragons-lair-project.com/games/pages/ea.asp) |
| **Super Don Quix-ote** | `Super_Don_Quix-ote.zip` / `Super_Don_Quix-ote.txt` | `sdq.m2v` in `Video/` (+ matching `.ogg`) | Remaster | [history](https://www.dragons-lair-project.com/games/pages/sdq.asp) |
| **Super Don Quix-ote (Kimmy framework)** | `SuperDQ.zip` / `SuperDQ.txt` | `superdq.m2v` in `Video/` (+ matching `.ogg`) | Remaster | [history](https://www.dragons-lair-project.com/games/pages/sdq.asp) |
| **Ninja Hayate HD** | `HayateHD.zip` / `HayateHD.txt` | `hayate.m2v` in `Video/` (+ matching `.ogg`) | Remaster of the Taito game | [history](https://www.dragons-lair-project.com/games/pages/nh.asp) |
| **Ninja Hayate (1080p)** | `hayate_1080.zip` / `hayate_1080.txt` | `hayate.m2v` in `Video/` (+ matching `.ogg`) | Remaster | [history](https://www.dragons-lair-project.com/games/pages/nh.asp) |
| **Time Gal HD** | `TimegalHD.zip` / `TimegalHD.txt` | `timegal.m2v` in `Video/` (+ matching `.ogg`) | Remaster of the Taito game | [history](https://www.dragons-lair-project.com/games/pages/tga.asp) |
| **Chantze's Stone / Triad Stone HD (use `-usealt Triad_HD` for Triad)** | `Chantze_HD.zip` / `Chantze_HD.txt` | `chantze.m2v` in `Video/` (+ matching `.ogg`) | FMV game | — |
| **Rollercoaster (Adventures in VideoLand)** | `Roller_Coaster.zip` / `Roller_Coaster.txt` | `00000_00030.m2v`, `06726_06959.m2v`, `08300_08488.m2v` + 10 more in `Video/` (+ matching `.ogg`) | Apple II laserdisc game | — |
| **Brain Dead 13** | `BD13.zip` / `BD13.txt` | `BD13.m2v` in `Video/` (+ matching `.ogg`) | Port of the 1995 ReadySoft FMV game (Kimmy framework) | — |
| **Future Boy Conan (Kimmy framework)** | `FBC.zip` / `FBC.txt` | `conan.m2v` in `Video/` (+ matching `.ogg`) | Fan game, anime footage | — |
| **Fuma Conspiracy** | `FumaConspiracy.zip` / `FumaConspiracy.txt` | `fuma.m2v` in `Video/` (+ matching `.ogg`) | Fan game | — |
| **Altered Carbon: Resleeved** | `AlteredCarbon.zip` / `AlteredCarbon.txt` | `carbon.m2v` in `Video/` (+ matching `.ogg`) | Fan game, anime film footage | — |
| **Arcade Xperience Vol. 1** | `Arcade_Xperience_Vol1.zip` / `Arcade_Xperience_Vol1.txt` | `arcadex1.m2v` in `Video/` (+ matching `.ogg`) | Fan compilation | — |
| **Arcade Xperience Vol. 2** | `Arcade_Xperience_Vol2.zip` / `Arcade_Xperience_Vol2.txt` | `arcadex2.m2v` in `Video/` (+ matching `.ogg`) | Fan compilation | — |
| **Arcade Xperience Vol. 3** | `Arcade_Xperience_Vol3.zip` / `Arcade_Xperience_Vol3.txt` | `arcadex3.m2v` in `Video/` (+ matching `.ogg`) | Fan compilation | — |
| **Asterix** | `Asterix.zip` / `Asterix.txt` | `asterix.m2v` in `Video/` (+ matching `.ogg`) | Fan game, animated film footage | — |
| **Astro Boy** | `Astroboy.zip` / `Astroboy.txt` | `astroboy.m2v` in `Video/` (+ matching `.ogg`) | Fan game, anime footage | — |
| **Daitarn 3 (Singe 2)** | `Daitarn_3.zip` / `Daitarn_3.txt` | `daitarn3.m2v` in `Video/` (+ matching `.ogg`) | Fan game, anime footage | — |
| **DanMachi** | `Danmachi.zip` / `Danmachi.txt` | `Danmachi.m2v` in `Video/` (+ matching `.ogg`) | Fan game, anime footage | — |
| **Dragon Trainer (Singe 2)** | `DragonTrainer.zip` / `DragonTrainer.txt` | `dragontrainer.m2v` in `Video/` (+ matching `.ogg`) | Fan game, film footage | — |
| **Friday the 13th** | `F13.zip` / `F13.txt` | `f13.m2v` in `Video/` (+ matching `.ogg`) | Fan game, film footage | — |
| **Fire and Ice** | `Fire_and_Ice.zip` / `Fire_and_Ice.txt` | `fireandice.m2v` in `Video/` (+ matching `.ogg`) | Fan game, 1983 Bakshi/Frazetta film | — |
| **Freddy** | `Freddy.zip` / `Freddy.txt` | `freddy.m2v` in `Video/` (+ matching `.ogg`) | Fan game; its .singe is a commented 'make your own game' template | — |
| **Princess Mononoke** | `Mononoke.zip` / `Mononoke.txt` | `mononoke.m2v` in `Video/` (+ matching `.ogg`) | Fan game, anime film footage | — |
| **Puss in Boots (Singe 2)** | `Puss_in_Boots.zip` / `Puss_in_Boots.txt` | `Puss_in_Boots.m2v` in `Video/` (+ matching `.ogg`) | Fan game, film footage | — |
| **Samurai Jack (Singe 2)** | `Samurai_Jack.zip` / `Samurai_Jack.txt` | `jack.m2v` in `Video/` (+ matching `.ogg`) | Fan game, cartoon footage | — |
| **The Secret of NIMH** | `SecretOfNimh.zip` / `SecretOfNimh.txt` | `SecretOfNimh.m2v` in `Video/` (+ matching `.ogg`) | Fan game, 1982 Don Bluth film | — |
| **Sonic the Hedgehog: The Movie (1996 OVA)** | `Sonic_the_Hedgehog_1996.zip` / `Sonic_the_Hedgehog_1996.txt` | `00000_96960_main.m2v`, `96961-100581_attract.m2v`, `100582_101691_studios.m2v` + 2 more in `Video/` (+ matching `.ogg`) | Fan game, anime footage | — |
| **Starship Troopers** | `StarshipTroopers.zip` / `StarshipTroopers.txt` | `starshiptroopers.m2v` in `Video/` (+ matching `.ogg`) | Fan game, film footage | — |
| **Sucker Punch** | `SuckerPunch.zip` / `SuckerPunch.txt` | `suckerpunch.m2v` in `Video/` (+ matching `.ogg`) | Fan game, film footage | — |
| **Sugar Rush** | `Sugar_Rush.zip` / `Sugar_Rush.txt` | `Sugar_Rush.m2v` in `Video/` (+ matching `.ogg`) | Fan game, animated film footage | — |
| **Survival Horror** | `Survival.zip` / `Survival.txt` | `survival.m2v` in `Video/` (+ matching `.ogg`) | Fan game (non-QTE) | — |
| **Titan A.E.** | `Titan_AE.zip` / `Titan_AE.txt` | `titanae.m2v` in `Video/` (+ matching `.ogg`) | Fan game, 2000 Don Bluth film | — |
| **Tron** | `Tron.zip` / `Tron.txt` | `tron.m2v` in `Video/` (+ matching `.ogg`) | Fan game, 1982 film footage | — |
| **Venus Wars** | `Venus_Wars.zip` / `Venus_Wars.txt` | `Venus_Wars.m2v` in `Video/` (+ matching `.ogg`) | Fan game, anime film footage | — |

## 7. Other Singe 2, fan & original games

Folder installs: copy into `singe/` along with the `Framework` (or `FrameworkKimmy`) folder.

| Game | Repo folder | Expected media | What it is |
|---|---|---|---|
| Oeil-Pour-Oeil | [`00-singe2/Oeil-Pour-Oeil`](https://github.com/DirtBagXon/hypseus_singe_data/tree/master/00-singe2/Oeil-Pour-Oeil) | `oeil.m2v` in `Video/` (+ matching `.ogg`) | Fan game (title per folder name; not confirmed) |
| Who Shot Johnny Rock? HD (Noir) | [`00-singe2/WSJR_HD`](https://github.com/DirtBagXon/hypseus_singe_data/tree/master/00-singe2/WSJR_HD) | `johnnyrock.m2v` in `Video/` (+ matching `.ogg`) | Singe 2 port of the ALG game |
| Crime Patrol HD | [`00-singe2/CP_HD`](https://github.com/DirtBagXon/hypseus_singe_data/tree/master/00-singe2/CP_HD) | `crimepatrol.m2v` in `Video/` (+ matching `.ogg`) | Singe 2 port of the ALG game |
| Crime Patrol 2: Drug Wars HD | [`00-singe2/CP2DW_HD`](https://github.com/DirtBagXon/hypseus_singe_data/tree/master/00-singe2/CP2DW_HD) | `drugwars.m2v` in `Video/` (+ matching `.ogg`) | Singe 2 port of the ALG game |
| The Last Bounty Hunter HD | [`00-singe2/LBH_HD`](https://github.com/DirtBagXon/hypseus_singe_data/tree/master/00-singe2/LBH_HD) | `lbh.m2v` in `Video/` (+ matching `.ogg`) | Singe 2 port of the ALG game |
| Mad Dog McCree HD | [`00-singe2/Maddog_HD`](https://github.com/DirtBagXon/hypseus_singe_data/tree/master/00-singe2/Maddog_HD) | `maddog.m2v` in `Video/` (+ matching `.ogg`) | Singe 2 port of the ALG game |
| Mad Dog II: The Lost Gold HD | [`00-singe2/Maddog2_HD`](https://github.com/DirtBagXon/hypseus_singe_data/tree/master/00-singe2/Maddog2_HD) | `maddog2.m2v` in `Video/` (+ matching `.ogg`) | Singe 2 port of the ALG game |
| Space Pirates HD | [`00-singe2/Space_Pirates_HD`](https://github.com/DirtBagXon/hypseus_singe_data/tree/master/00-singe2/Space_Pirates_HD) | `spacepirates.m2v` in `Video/` (+ matching `.ogg`) | Singe 2 port of the ALG game |
| Mazinga Z | [`00-kimmy/mazinga`](https://github.com/DirtBagXon/hypseus_singe_data/tree/master/00-kimmy/mazinga) | `mazinga.m2v`, `patch_mazinga.m2v` in `Video/` (+ matching `.ogg`) | Fan game by MaX7o, 2025 (Kimmy framework) |
| Rick's Revenge | [`00-non-qte/rick`](https://github.com/DirtBagXon/hypseus_singe_data/tree/master/00-non-qte/rick) | see framefile | Original Hypseus game (non-QTE) |
| Minesweeper | [`00-non-qte/minesweeper`](https://github.com/DirtBagXon/hypseus_singe_data/tree/master/00-non-qte/minesweeper) | `minesweeper.m2v` (+ matching `.ogg`) | Original Hypseus game (non-QTE) |
| Space Rocks | [`00-non-qte/spacerocks`](https://github.com/DirtBagXon/hypseus_singe_data/tree/master/00-non-qte/spacerocks) | `spacerocks.m2v` (+ matching `.ogg`) | Original Hypseus game (non-QTE) |
| Cracké | [`00-singe2-ports-sbc/cracke`](https://github.com/DirtBagXon/hypseus_singe_data/tree/master/00-singe2-ports-sbc/cracke) | `cracke.m2v` (+ matching `.ogg`) | Fan mini-game, cartoon footage |
| Scrat: No Time for Nuts | [`00-singe2-ports-sbc/scrat`](https://github.com/DirtBagXon/hypseus_singe_data/tree/master/00-singe2-ports-sbc/scrat) | `scrat.m2v` (+ matching `.ogg`) | Fan mini-game by Bladescater |

**Tool:** [`00-tools/FrameViewer.singe`](https://github.com/DirtBagXon/hypseus_singe_data/tree/master/00-tools) steps through any video frame by frame. It's handy for finding scene and branch frames when you build your own game.

## 8. Laserdisc games outside Hypseus

For history-only cabinets in the walk-around arcade:

| Game | Maker · Year | Status | Archive |
|---|---|---|---|
| Firefox | Atari, 1984 | MAME | [history](https://www.dragons-lair-project.com/games/pages/ffx.asp) |
| Cube Quest | Simutrek, 1983 | MAME | [history](https://www.dragons-lair-project.com/games/pages/cq.asp) |
| Star Rider | Williams, 1984 | Not emulated in Hypseus; preservation work at DLP Tech Center | [history](https://www.dragons-lair-project.com/games/pages/sr.asp) |
| Laser Grand Prix | Taito, 1983 | Not emulated | [history](https://www.dragons-lair-project.com/games/pages/lgp.asp) |
| Attack of the Zolgear | Namco, 1994 | Not emulated | [history](https://www.dragons-lair-project.com/games/pages/az.asp) |
| Casino Strip | Status Games | Not emulated | [history](https://www.dragons-lair-project.com/games/pages/cs.asp) |
| Quarter Horse | Electro-Sport, 1983 | Not emulated | [history](https://www.dragons-lair-project.com/games/pages/qh.asp) |
| Street Viper | — | Not emulated | [history](https://www.dragons-lair-project.com/games/pages/sv.asp) |
| Top Gear | Universal (prototype) | Not emulated | [history](https://www.dragons-lair-project.com/games/pages/tge.asp) |
| Zorton Brothers | — | Not emulated | [history](https://www.dragons-lair-project.com/games/pages/zb.asp) |
| Visionquest | — | Not emulated | [history](https://www.dragons-lair-project.com/games/pages/vq.asp) |
| Project Dragoon | — | Not emulated | [history](https://www.dragons-lair-project.com/games/pages/pd.asp) |

## 9. Artwork, video & info sources

Use these for marquees, cabinet photos, flyers, title cards, short preview videos and history text. Check each site's terms. Most are free for personal use and some need an account.

| Source | What you get | How to use it |
|---|---|---|
| [Dragon's Lair Project](https://www.dragons-lair-project.com/games/) | Per-game histories, screenshots, [flyers](https://www.dragons-lair-project.com/games/materials/flyers/), [cabinet photos](https://www.dragons-lair-project.com/games/materials/cabinets/), [production artwork](https://www.dragons-lair-project.com/games/materials/artwork/), [audio/video samples](https://www.dragons-lair-project.com/games/materials/audiovideo/), [ports list](https://www.dragons-lair-project.com/games/related/ports.asp), [unreleased games](https://www.dragons-lair-project.com/games/unreleased/) | Best single source for the "history and info" panels. Per-game links are in every table above. |
| [ScreenScraper](https://www.screenscraper.fr/systemeinfos.php?plateforme=49) (system **Daphne**, ID **49**) | Box/flyer art, wheel logos, marquees, screenshots, title screens, **video snaps** | The scraper source used by ES-DE, Batocera and Skyscraper. Free account; its API needs dev credentials. Singe games are often listed under Daphne or Arcade. |
| [LaunchBox Games DB](https://gamesdb.launchbox-app.com/games/details/71636-dragons-lair) | Overviews, box art, screenshots, banners | Laserdisc games are mostly filed under **Arcade** (a separate Daphne platform exists but has little data). Search each game by title. |
| [Bezel Project: Daphne (standalone)](https://github.com/thebezelproject/bezelprojectSA-Daphne) · [RetroArch set](https://github.com/thebezelproject/bezelproject-Daphne) | 18 per-game bezels (PNG) named by game type | Copy `GameBezels/Daphne/<type>.png` to `bezels/` and pass `-bezel <type>.png`. They also make good cabinet screen surrounds in the 3D arcade. |
| [Arcade Database (ADB)](https://adb.arcadeitalia.net/) · [Progetto-Snaps](https://www.progettosnaps.net/) | MAME snaps, title screens, marquees, cabinets, control panels, flyers, manuals, **VideoSnaps** shortplay clips, history | Only for games that have a MAME set: `dlair`, `spaceace`, `cliffhgr`, `mach3`, plus Firefox and Cube Quest. Search by set name. |
| [Arcade Museum (KLOV)](https://arcade-museum.com/Videogame/mad-dog-mccree) | Maker, year, genre, cabinet type, flyers, owner photos | Good for the ALG and Sega titles. Search each game by name. |
| [Emulation General Wiki: LaserDisc](https://emulation.gametechwiki.com/index.php/Arcade_LaserDisc_emulators) | Which emulator runs what, compatibility table | Cross-check emulation status for the history panel. |
| [DirtBagXon on YouTube](https://www.youtube.com/@DirtBagXon) | Gameplay demos of Hypseus Singe games | Reference footage for picking preview-clip moments. Record your own clips from your own copies for the flip-through view. |
| [Hypseus doc/pics](https://github.com/DirtBagXon/hypseus-singe/tree/master/doc) | Built-in scoreboard/annunciator graphics, game notes (`gamelist.txt`) | Controls per game; the notes date from the Daphne era. |

**Preview videos & title cards from your own files:** the cleanest source is your own disc video. With `ffmpeg` you can cut a 20–30 s attract clip (`ffmpeg -ss <start> -t 25 -i game.m2v -c:v h264_videotoolbox -b:v 4M -an preview.mp4`) and grab a title card (`ffmpeg -ss <t> -i game.m2v -frames:v 1 title.png`). Use the framefile's start frames ÷ 29.97 to find scenes.

## 10. Where to buy legitimate copies

| What | Where | Notes |
|---|---|---|
| Dragon's Lair, Space Ace, Dragon's Lair 2: Time Warp | [Steam: Dragon's Lair](https://store.steampowered.com/app/227380) (Trilogy bundle) · [GOG: Dragon's Lair Trilogy](https://www.gog.com/en/game/dragons_lair_trilogy) | Digital Leisure releases. Reviews complain about Space Ace bugs in that port, but the purchase gives you licensed footage. |
| American Laser Games DOS versions | Second-hand originals | ScummVM began testing American Laser Games DOS titles in March 2026 (Mad Dog I & II, Crime Patrol 1 & 2, The Last Bounty Hunter and more). |
| Dragon's Lair 20th Anniversary DVDs (Digital Leisure, 2002) | Second-hand | Historically the permitted source of the MPEG streams Daphne used. |
| Original laserdiscs | Collectors' market · catalog at [LDDb](https://www.lddb.com/) | The most authentic source. Capture with a player or the [Domesday Duplicator](https://github.com/simoninns/DomesdayDuplicator). |

## 11. Converting video you own

From the hypseus_singe_data README (Singe 2 MP4 → Hypseus):

```bash
# video, with a 2 s lead-out so the last frames are reachable
ffmpeg -i <original>.mp4 -an -qscale:v 4 -b:v 6000k -vf tpad=stop_mode=clone:stop_duration=2 -codec:v mpeg2video <game>.m2v
# audio, skipping Singe 2's 330 ms audio delay
ffmpeg -i <original>.mp4 -ss 00:00:00.330 -vn -c:a libvorbis -ar 44100 -map a -b:a 160k <game>.ogg
# check frame count / duration against the framefile
mediainfo --Inform='Video;%FrameCount%' <file>
```

## 12. Making your own games

- **Lua API:** [doc/singe.txt](https://github.com/DirtBagXon/hypseus-singe/blob/master/doc/singe.txt) lists every Singe function.
- **Templates:** the `Freddy`, `Danmachi`, `Sugar_Rush` and `Arcade_Xperience` scripts in [`00-singe2`](https://github.com/DirtBagXon/hypseus_singe_data/tree/master/00-singe2) open with a comment that you can edit them to build your own laserdisc game in a few hours. They're the best starting point for your app's game maker.
- **Frameworks:** [`Framework`](https://github.com/DirtBagXon/hypseus_singe_data/tree/master/00-singe2/Framework) (Singe 2) and [`FrameworkKimmy`](https://github.com/DirtBagXon/hypseus_singe_data/tree/master/00-kimmy/FrameworkKimmy) (extended, with skins) handle overlays, scoring and menus.
- **Packaging:** a zip ROM must contain `singe/<Game>/…` (plus `singe/Framework/` if used), use standard deflate, and be named after the main `.singe` file. See [Creating a Zip ROM](https://github.com/DirtBagXon/hypseus_singe_data/tree/master/00-zip-roms#creating-or-converting-a-zip-rom-game).
- **Finding frames:** use `00-tools/FrameViewer.singe` to mark scene, success and death frames.

---
_Machine-readable copy of this catalog: `laserdisc-catalog.json` (same data, for your app's library database)._
