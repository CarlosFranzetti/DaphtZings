#!/usr/bin/env python3
"""Builds laserdisc-catalog.md and laserdisc-catalog.json.
Game lists come from Hypseus doc/CmdLine.md and the DirtBagXon/hypseus_singe_data repo;
expected media file names are read from each game's framefile in that repo."""
import json, sys

FF = json.load(open(sys.argv[1]))  # framefiles.json from framefiles.py
DLP = "https://www.dragons-lair-project.com/games/pages/"
DATA = "https://github.com/DirtBagXon/hypseus_singe_data/tree/master/"
BZ = {"ace","astron","badlands","bega","cliff","cobraab","esh","galaxy","gpworld","interstellar",
      "lair","lair2","mach3","roadblaster","sdq","timetraveler","tq","uvt"}

def media(key):
    f = FF.get(key)
    if not f: return ("", 0, [])
    return (f["dir"], f["count"], f["files"])

def fmt_media(key, maxn=3):
    d, n, files = media(key)
    if not n: return "see framefile"
    shown = ", ".join(f"`{x}`" for x in files[:maxn])
    more = f" + {n-maxn} more" if n > maxn else ""
    where = "" if d in (".", "./", "") else f" in `{d.rstrip('/')}/`"
    return f"{shown}{more}{where} (+ matching `.ogg`)"

# ---------- 1. Original arcade games (Daphne driver) ----------
# year/maker from general knowledge: confirm on the linked history page.
DAPHNE = [
 # type, variants, title, maker, year, dlp page, MAME set (only where confirmed), notes
 ("lair", "lair_a…lair_f, lair_x, lair_n1, laireuro, lair_d2, lair_ita, dle11, dle21", "Dragon's Lair", "Cinematronics", "1983", "dl.asp", "dlair", "dle11/dle21 = Dragon's Lair Enhancement (fan ROM)"),
 ("ace", "ace_a, ace_a2, ace91, ace91_euro, aceeuro, sae", "Space Ace", "Cinematronics", "1984", "sa.asp", "spaceace", "sae = Space Ace Enhancement; `-spaceace91` for '91 disc"),
 ("lair2", "lair2_*", "Dragon's Lair II: Time Warp", "Leland", "1991", "dl2.asp", "", ""),
 ("cliff", "cliffalt, cliffalt2, cliff_ox", "Cliff Hanger", "Stern", "1983", "ch.asp", "cliffhgr", "`-vertical_stretch 24` removes black bars"),
 ("gtg", "", "Goal to Go", "Stern", "1983", "gtg.asp", "", "Hypseus game notes say it may not function"),
 ("mach3", "", "M.A.C.H. 3", "Mylstar (Gottlieb)", "1983", "m3.asp", "mach3", ""),
 ("uvt", "", "Us vs. Them", "Mylstar (Gottlieb)", "1984", "uvt.asp", "", ""),
 ("cobra", "cobraab, cobraconv, cobram3", "Cobra Command", "Data East", "1984", "cc.asp", "", ""),
 ("bega", "begar1", "Bega's Battle", "Data East", "1983", "bb.asp", "", ""),
 ("roadblaster", "", "Road Blaster", "Data East", "1985", "rb.asp", "", "Also a Singe Framework version (see Singe 2)"),
 ("astron", "astronp", "Astron Belt", "Sega", "1983", "ab.asp", "", "First laserdisc arcade game"),
 ("galaxy", "galaxyp", "Galaxy Ranger", "Sega", "1984", "gr.asp", "", ""),
 ("blazer", "", "Star Blazer", "Sega", "1983", "gr.asp", "", "Shares hardware with Galaxy Ranger"),
 ("gpworld", "", "GP World", "Sega", "1984", "gpw.asp", "", ""),
 ("badlands", "badlandp", "Badlands", "Konami", "1984", "bl.asp", "", "Also `badlands_lite` Framework zip"),
 ("esh", "eshalt, eshalt2, eshfix7, eshfix7alt, eshfix7alt2", "Esh's Aurunmilla", "Funai / Gakken", "1984", "ea.asp", "", ""),
 ("interstellar", "", "Interstellar Laser Fantasy", "Funai", "1983", "ilf.asp", "", ""),
 ("sdq", "sdq*", "Super Don Quix-ote", "Universal", "1984", "sdq.asp", "", ""),
 ("tq", "tq*", "Thayer's Quest", "RDI Video Systems", "1984", "tq.asp", "", "`-tqkeys` shows on-screen keyboard; `-nospeech`"),
]

# ---------- 2. Singe 1 / "Elder Modernized" zip ROMs ----------
SINGE1 = [
 # zip, framefile key, title, origin, dlp, notes
 ("actionmax.zip", "00-singe1/actionmax/bluethunder.txt", "ActionMax (5 games: 38 Ambush Alley, Blue Thunder, Hydrosub 2021, Pops Ghostly, Sonic Fury)", "Worlds of Wonder VHS light-gun system, 1987", "", "Multi-game zip: add `-usealt <game>`"),
 ("aurunmilla.zip", "00-singe2-ports-sbc/aurunmilla/aurunmilla.txt", "Esh's Aurunmilla (Singe simulation)", "Funai/Gakken arcade", "ea.asp", ""),
 ("conan_ML_rompack.zip", "", "Future Boy Conan (Conan il ragazzo del futuro)", "Fan game, 1978 anime footage", "", "Rompack: read its README"),
 ("daitarn.zip", "00-singe1/daitarn/daitarn.txt", "Daitarn 3 (L'imbattibile Daitarn 3)", "Fan game by POIU, anime footage", "", ""),
 ("dragon.zip", "00-singe1/dragon/dragon.txt", "Dragon Trainer", "Fan game, film footage", "", ""),
 ("hayate.zip", "00-singe1/hayate/hayate.txt", "Ninja Hayate", "Taito arcade, 1984", "nh.asp", "Repo has a death-loop fix (v1.15)"),
 ("jack.zip", "00-singe1/jack/jack.txt", "Samurai Jack", "Fan game, cartoon footage", "", "Repo note mentions `-blend_sprites`, which current CmdLine.md no longer lists"),
 ("pussinboots.zip", "00-singe1/pussinboots/pussinboots.txt", "Puss in Boots", "Fan game by POIU, film footage", "", ""),
 ("rollercoaster.zip", "00-non-qte/rollercoaster/rollercoaster.txt", "Rollercoaster (Adventures in VideoLand)", "Apple II laserdisc game", "", "Not a quick-time-event game"),
 ("timegal.zip", "00-singe1/timegal/timegal.txt", "Time Gal", "Taito arcade, 1985", "tga.asp", "Repo suggests a higher-res video encode"),
 ("timetraveler.zip", "00-singe1/timetraveler/timetraveler.txt", "Time Traveler", "Sega holographic arcade, 1991", "tt.asp", ""),
 ("triad.zip", "00-singe2-ports-sbc/triad/triad.txt", "Triad Stone", "FMV game", "", ""),
 ("typing-md2.zip", "00-non-qte/typing-md2/typing-md2.txt", "Mad Dog II: Typing Edition", "Fan conversion of ALG's Mad Dog II", "md2.asp", "Keyboard typing game"),
]
SINGE1_FOLDER_ONLY = [
 ("cliffhanger", "00-singe1/cliffhanger/cliffhanger.txt", "Cliff Hanger (Singe 1 v1.02 by Karis)", "Fan Singe version of the Stern game", "ch.asp"),
 ("freedomfighter", "00-singe1/freedomfighter/freedomfighter.txt", "Freedom Fighter", "Singe version of the arcade game", "ffr.asp"),
 ("starblazers", "00-singe1/starblazers/starblazers.txt", "Star Blazers (Yamato)", "Singe version", "sbz.asp"),
 ("crimepatrol", "00-singe1/crimepatrol/crimepatrol.txt", "Crime Patrol (ALG Collection, legacy)", "American Laser Games, 1993", "cp.asp"),
 ("drugwars", "00-singe1/drugwars/drugwars.txt", "Crime Patrol 2: Drug Wars (legacy)", "American Laser Games, 1993", "cp2.asp"),
 ("johnnyrock", "00-singe1/johnnyrock/johnnyrock.txt", "Who Shot Johnny Rock? (legacy)", "American Laser Games, 1991", "wsjr.asp"),
 ("lbh", "00-singe1/lbh/lbh.txt", "The Last Bounty Hunter (legacy)", "American Laser Games, 1994", "lbh.asp"),
 ("maddog", "00-singe1/maddog/maddog.txt", "Mad Dog McCree (legacy)", "American Laser Games, 1990", "md.asp"),
 ("maddog2", "00-singe1/maddog2/maddog2.txt", "Mad Dog II: The Lost Gold (legacy)", "American Laser Games, 1992", "md2.asp"),
 ("spacepirates", "00-singe1/spacepirates/spacepirates.txt", "Space Pirates (legacy)", "American Laser Games, 1992", "sp.asp"),
]

# ---------- 3. Multiplayer / multi-language rompacks (maintained ALG + others) ----------
ROMPACKS = [
 ("MadDog_McCree_MP_rompack.zip", "maddog-hd.zip", "maddog-hd.txt", "Mad Dog McCree (2-player)", "American Laser Games, 1990", "md.asp"),
 ("MadDogII_Lost_Gold_MP_rompack.zip", "maddog2-hd.zip", "maddog2-hd.txt", "Mad Dog II: The Lost Gold (2-player)", "American Laser Games, 1992", "md2.asp"),
 ("Who_Shot_Johnny_Rock_MP_rompack.zip", "wsjr-hd.zip", "wsjr-hd.txt", "Who Shot Johnny Rock? (2-player)", "American Laser Games, 1991", "wsjr.asp"),
 ("Space_Pirates_MP_rompack.zip", "spacepirates-hd.zip", "spacepirates-hd.txt", "Space Pirates (2-player)", "American Laser Games, 1992", "sp.asp"),
 ("Gallaghers_Gallery_MP_rompack.zip", "gallagher.zip", "gallagher.txt", "Gallagher's Gallery (2-player)", "American Laser Games, 1992", "gg.asp"),
 ("Crime_Patrol_MP_rompack.zip", "crimepatrol-hd.zip", "crimepatrol-hd.txt", "Crime Patrol (2-player)", "American Laser Games, 1993", "cp.asp"),
 ("Drug_Wars_MP_rompack.zip", "drugwars-hd.zip", "drugwars-hd.txt", "Crime Patrol 2: Drug Wars (2-player)", "American Laser Games, 1993", "cp2.asp"),
 ("Last_Bounty_Hunter_MP_rompack.zip", "lbh-hd.zip", "lbh-hd.txt", "The Last Bounty Hunter (2-player)", "American Laser Games, 1994", "lbh.asp"),
 ("Fast_Draw_Showdown_MP_rompack.zip", "fastdraw.zip", "fastdraw.txt", "Fast Draw Showdown (2-player)", "American Laser Games, 1994", "fds.asp"),
 ("Cops_MP_rompack_NoCDMusic.zip", "cops.zip", "cops.txt", "COPS (2-player)", "Lightgun arcade, c. 1994 (maker unconfirmed)", "c.asp"),
 ("Platoon_MP_rompack.zip", "platoon.zip", "platoon.txt", "Platoon (2-player)", "Lightgun arcade (maker unconfirmed)", "pt.asp"),
 ("Marbella_Vice_MP_ML_rompack.zip", "marbvice.zip", "marbvice.txt", "Marbella Vice (2-player, English/Spanish)", "Spanish lightgun arcade", "mv.asp"),
 ("Tierras_Salvajes_MP_ML_rompack.zip", "tierras.zip", "tierras.txt", "Tierras Salvajes (2-player, English/Spanish)", "Spanish lightgun arcade", "ts.asp"),
 ("Road_Blaster_ML_rompack.zip", "Road_Blaster.zip", "Road_Blaster.txt", "Road Blaster (Framework, multi-language)", "Data East, 1985", "rb.asp"),
 ("Future_Boy_ML_rompack.zip", "Future_Boy.zip", "Future_Boy.txt", "Future Boy Conan (multi-language)", "Fan game, anime footage", ""),
 ("Captain_Power_rompack.zip", "captainpower.zip", "cpower1-4.txt, cpowergh.txt", "Captain Power VHS Game Simulator", "Fan simulator by Widge, 2024 (1987 VHS toy line)", ""),
 ("Video_Driver_rompack.zip", "videodriver.zip", "6 framefiles (halahara, calichase, patrolman, pursuit, roadracer, seaside)", "Sega Video Driver / Family Driver Simulator", "Fan simulator by Widge, 2024", ""),
]

# ---------- 4. Singe 2 "Framework" zip ROMs ----------
FRAMEWORK = [
 # zip stem, title, source/kind, dlp
 ("dragons_lair_1080", "Dragon's Lair (1080p Framework)", "Remaster of the Cinematronics game", "dl.asp"),
 ("DLe", "Dragon's Lair Enhanced", "Remaster", "dl.asp"),
 ("dragons_lair_II_1080", "Dragon's Lair II (1080p)", "Remaster", "dl2.asp"),
 ("DL2e", "Dragon's Lair II: Time Warp Enhanced", "Remaster", "dl2.asp"),
 ("DL_TV", "Dragon's Lair TV (1984 Ruby-Spears cartoon)", "Fan game", ""),
 ("space_ace_1080", "Space Ace (1080p)", "Remaster", "sa.asp"),
 ("SAe", "Space Ace Enhanced", "Remaster", "sa.asp"),
 ("CliffHD", "Cliff Hanger HD", "Remaster of the Stern game", "ch.asp"),
 ("Road_Blaster", "Road Blaster", "Remaster of the Data East game", "rb.asp"),
 ("badlands_lite", "Badlands (lite)", "Remaster of the Konami game", "bl.asp"),
 ("Esh_Aurunmilla", "Esh's Aurunmilla (Maximi1ium remix, 2024)", "Remaster", "ea.asp"),
 ("Super_Don_Quix-ote", "Super Don Quix-ote", "Remaster", "sdq.asp"),
 ("SuperDQ", "Super Don Quix-ote (Kimmy framework)", "Remaster", "sdq.asp"),
 ("HayateHD", "Ninja Hayate HD", "Remaster of the Taito game", "nh.asp"),
 ("hayate_1080", "Ninja Hayate (1080p)", "Remaster", "nh.asp"),
 ("TimegalHD", "Time Gal HD", "Remaster of the Taito game", "tga.asp"),
 ("Chantze_HD", "Chantze's Stone / Triad Stone HD (use `-usealt Triad_HD` for Triad)", "FMV game", ""),
 ("Roller_Coaster", "Rollercoaster (Adventures in VideoLand)", "Apple II laserdisc game", ""),
 ("BD13", "Brain Dead 13", "Port of the 1995 ReadySoft FMV game (Kimmy framework)", ""),
 ("FBC", "Future Boy Conan (Kimmy framework)", "Fan game, anime footage", ""),
 ("FumaConspiracy", "Fuma Conspiracy", "Fan game", ""),
 ("AlteredCarbon", "Altered Carbon: Resleeved", "Fan game, anime film footage", ""),
 ("Arcade_Xperience_Vol1", "Arcade Xperience Vol. 1", "Fan compilation", ""),
 ("Arcade_Xperience_Vol2", "Arcade Xperience Vol. 2", "Fan compilation", ""),
 ("Arcade_Xperience_Vol3", "Arcade Xperience Vol. 3", "Fan compilation", ""),
 ("Asterix", "Asterix", "Fan game, animated film footage", ""),
 ("Astroboy", "Astro Boy", "Fan game, anime footage", ""),
 ("Daitarn_3", "Daitarn 3 (Singe 2)", "Fan game, anime footage", ""),
 ("Danmachi", "DanMachi", "Fan game, anime footage", ""),
 ("DragonTrainer", "Dragon Trainer (Singe 2)", "Fan game, film footage", ""),
 ("F13", "Friday the 13th", "Fan game, film footage", ""),
 ("Fire_and_Ice", "Fire and Ice", "Fan game, 1983 Bakshi/Frazetta film", ""),
 ("Freddy", "Freddy", "Fan game; its .singe is a commented 'make your own game' template", ""),
 ("Mononoke", "Princess Mononoke", "Fan game, anime film footage", ""),
 ("Puss_in_Boots", "Puss in Boots (Singe 2)", "Fan game, film footage", ""),
 ("Samurai_Jack", "Samurai Jack (Singe 2)", "Fan game, cartoon footage", ""),
 ("SecretOfNimh", "The Secret of NIMH", "Fan game, 1982 Don Bluth film", ""),
 ("Sonic_the_Hedgehog_1996", "Sonic the Hedgehog: The Movie (1996 OVA)", "Fan game, anime footage", ""),
 ("StarshipTroopers", "Starship Troopers", "Fan game, film footage", ""),
 ("SuckerPunch", "Sucker Punch", "Fan game, film footage", ""),
 ("Sugar_Rush", "Sugar Rush", "Fan game, animated film footage", ""),
 ("Survival", "Survival Horror", "Fan game (non-QTE)", ""),
 ("Titan_AE", "Titan A.E.", "Fan game, 2000 Don Bluth film", ""),
 ("Tron", "Tron", "Fan game, 1982 film footage", ""),
 ("Venus_Wars", "Venus Wars", "Fan game, anime film footage", ""),
]
FRAMEWORK_FOLDER_ONLY = [
 ("00-singe2/Oeil-Pour-Oeil", "Oeil-Pour-Oeil", "Fan game (title per folder name; not confirmed)"),
 ("00-singe2/WSJR_HD", "Who Shot Johnny Rock? HD (Noir)", "Singe 2 port of the ALG game"),
 ("00-singe2/CP_HD", "Crime Patrol HD", "Singe 2 port of the ALG game"),
 ("00-singe2/CP2DW_HD", "Crime Patrol 2: Drug Wars HD", "Singe 2 port of the ALG game"),
 ("00-singe2/LBH_HD", "The Last Bounty Hunter HD", "Singe 2 port of the ALG game"),
 ("00-singe2/Maddog_HD", "Mad Dog McCree HD", "Singe 2 port of the ALG game"),
 ("00-singe2/Maddog2_HD", "Mad Dog II: The Lost Gold HD", "Singe 2 port of the ALG game"),
 ("00-singe2/Space_Pirates_HD", "Space Pirates HD", "Singe 2 port of the ALG game"),
 ("00-kimmy/mazinga", "Mazinga Z", "Fan game by MaX7o, 2025 (Kimmy framework)"),
 ("00-non-qte/rick", "Rick's Revenge", "Original Hypseus game (non-QTE)"),
 ("00-non-qte/minesweeper", "Minesweeper", "Original Hypseus game (non-QTE)"),
 ("00-non-qte/spacerocks", "Space Rocks", "Original Hypseus game (non-QTE)"),
 ("00-singe2-ports-sbc/cracke", "Cracké", "Fan mini-game, cartoon footage"),
 ("00-singe2-ports-sbc/scrat", "Scrat: No Time for Nuts", "Fan mini-game by Bladescater"),
]

# ---------- 5. Laserdisc games outside Hypseus ----------
OUTSIDE = [
 ("Firefox", "Atari, 1984", "MAME", "ffx.asp"),
 ("Cube Quest", "Simutrek, 1983", "MAME", "cq.asp"),
 ("Star Rider", "Williams, 1984", "Not emulated in Hypseus; preservation work at DLP Tech Center", "sr.asp"),
 ("Laser Grand Prix", "Taito, 1983", "Not emulated", "lgp.asp"),
 ("Attack of the Zolgear", "Namco, 1994", "Not emulated", "az.asp"),
 ("Casino Strip", "Status Games", "Not emulated", "cs.asp"),
 ("Quarter Horse", "Electro-Sport, 1983", "Not emulated", "qh.asp"),
 ("Street Viper", "", "Not emulated", "sv.asp"),
 ("Top Gear", "Universal (prototype)", "Not emulated", "tge.asp"),
 ("Zorton Brothers", "", "Not emulated", "zb.asp"),
 ("Visionquest", "", "Not emulated", "vq.asp"),
 ("Project Dragoon", "", "Not emulated", "pd.asp"),
]

def dlp(page): return f"[history]({DLP}{page})" if page else "—"

out = []
w = out.append
w("# LaserDisc Arcade Archive: Game Catalog & Asset Guide")
w("")
w("_Built 1 Dec 2026 for a personal Apple Silicon front end running **Hypseus Singe**. "
  "This file does **not** link to ROMs or disc video. Each entry lists the files you supply and the exact names Hypseus expects, so your own copies load cleanly._")
w("")
w("**Engine:** [Hypseus Singe](https://github.com/DirtBagXon/hypseus-singe), GPL-3. The source on GitHub was at **v3.0.2** (SDL3) when this was written; check [Releases](https://github.com/DirtBagXon/hypseus-singe/releases) before building.  ")
w("**Game scripts (no video):** [hypseus_singe_data](https://github.com/DirtBagXon/hypseus_singe_data), the official repo of Singe 1, Singe 2 and fan-made Lua game files. Grab a [release](https://github.com/DirtBagXon/hypseus_singe_data/releases) that matches your Hypseus version.  ")
w("**Command-line reference:** [CmdLine.md](https://github.com/DirtBagXon/hypseus-singe/blob/master/doc/CmdLine.md) · [Bezels.md](https://github.com/DirtBagXon/hypseus-singe/blob/master/doc/Bezels.md) · [Singe Lua API](https://github.com/DirtBagXon/hypseus-singe/blob/master/doc/singe.txt)")
w("")
w("> **Accuracy notes.** Game types, zip names and expected media names come from the Hypseus docs and the repo files themselves. Makers and years in the tables are from general knowledge; the linked Dragon's Lair Project page is where to confirm them. Fan-game titles marked \"per folder name\" haven't been confirmed elsewhere.")
w("")
w("## Contents")
w("1. [Folder layout on your Mac](#1-folder-layout-on-your-mac)")
w("2. [Launch commands & options your app can expose](#2-launch-commands--options)")
w("3. [Original arcade games (Daphne driver)](#3-original-arcade-games-daphne-driver) — 19")
w("4. [Singe 1 / Elder-Modernized zip ROMs](#4-singe-1--elder-modernized-zip-roms)")
w("5. [Multiplayer & multi-language rompacks](#5-multiplayer--multi-language-rompacks)")
w("6. [Singe 2 Framework zip ROMs](#6-singe-2-framework-zip-roms)")
w("7. [Other Singe 2, fan & original games (folder installs)](#7-other-singe-2-fan--original-games)")
w("8. [Laserdisc games outside Hypseus](#8-laserdisc-games-outside-hypseus)")
w("9. [Artwork, video & info sources for the archive](#9-artwork-video--info-sources)")
w("10. [Where to buy legitimate copies](#10-where-to-buy-legitimate-copies)")
w("11. [Converting video you own](#11-converting-video-you-own)")
w("12. [Making your own games](#12-making-your-own-games)")
w("")
w("---")
w("## 1. Folder layout on your Mac")
w("")
w("The Hypseus home folder holds `pics, fonts, ram, roms, midi, sound, vldp` and optionally `singe` (README). Examples use `~/.hypseus`; your app can point anywhere with `-homedir`, `-romdir` and `-bezeldir`.")
w("")
w("```")
w("~/.hypseus/")
w("├── roms/")
w("│   ├── lair.zip               ← Daphne: original arcade ROM, named after the game type")
w("│   ├── timegal.zip            ← Singe: zipped Lua ROM from hypseus_singe_data (loaded with -zlua)")
w("│   └── DLe.zip                ← Singe 2 Framework zip ROM")
w("├── vldp/")
w("│   ├── lair/")
w("│   │   ├── lair.txt           ← framefile (lists the video files + start frames)")
w("│   │   ├── lair.m2v           ← your video (MPEG-2)")
w("│   │   └── lair.ogg           ← your audio (Ogg Vorbis)")
w("│   ├── timegal/  timegal.txt  timegal.m2v  timegal.ogg")
w("│   └── DLe/      DLe.txt  Video/lair.m2v  Video/lair.ogg   ← Framework games keep media in Video/")
w("├── singe/                     ← only for unzipped (folder) Singe installs + the Framework folder")
w("├── bezels/                    ← PNG bezels for -bezel")
w("└── ram/                       ← NVRAM / high scores")
w("```")
w("")
w("- **Daphne games:** the ROM zip, the folder and the framefile all share the game-type name. Since v2.11.2, Singe zips load directly with `-zlua` (or `-script`) and don't need to sit in `singe/`.")
w("- **Framefile first line** is the media folder relative to the framefile (e.g. `Video/` or `.`). Everything after is `<start frame>  <file>.m2v`. Each `.m2v` needs a matching `.ogg`.")
w("- **Speed-up index files** (`.m2v.bf`, `.ogg.bf`) are generated automatically; they're optional.")
w("")
w("## 2. Launch commands & options")
w("")
w("```bash")
w("# Daphne game (original ROM + disc video)")
w("hypseus lair vldp -framefile ~/.hypseus/vldp/lair/lair.txt -homedir ~/.hypseus -fullscreen")
w("")
w("# Singe zip ROM")
w("hypseus singe vldp -zlua ~/.hypseus/roms/timegal.zip -framefile ~/.hypseus/vldp/timegal/timegal.txt -homedir ~/.hypseus")
w("")
w("# Multi-game zip: pick the game inside")
w("hypseus singe vldp -zlua roms/actionmax.zip -usealt bluethunder -framefile vldp/actionmax/bluethunder.txt")
w("```")
w("")
w("Options worth a settings screen in your app (full list in CmdLine.md):")
w("")
w("| Area | Options |")
w("|---|---|")
w("| Display | `-fullscreen`, `-x`/`-y`, `-screen <n>`, `-scalefactor 25-100`, `-shiftx`/`-shifty`, `-rotate 0-359`, `-vertical_screen`, `-alwaysontop` |")
w("| Image | `-linear_scale` (smoothing), `-scanlines`, `-blend` (deinterlace), `-luma 0-8`, `-monochrome`, `-force_aspect_ratio` / `-preserve_aspect_ratio` / `-ignore_aspect_ratio`, `-horizontal_stretch`, `-vertical_stretch` |")
w("| Renderer | `-opengl`, `-vulkan`, `-novsync`, `-texturestream` / `-texturetarget`, `-nohwaccel` |")
w("| Bezels & scoreboards | `-bezel <png>`, `-bezeldir`, `-overlaybezel`, `-scorebezel`, `-scorepanel`, `-annunbezel`, `-tqkeys`, `-useoverlaysb 1\\|2`, `-original_overlay` |")
w("| Audio | `-volume_vldp 0-64` (disc audio), `-volume_nonvldp 0-64` (game sounds), `-nosound`, `-startsilent`, `-prefer_samples`, `-altaudio <suffix>` (e.g. `-es` Spanish tracks) |")
w("| Input | `-gamepad`, `-keymapfile <ini>`, `-manymouse` (lightguns/Sinden), `-border <1-10> <color>` (Sinden border), `-js_range 1-20`, `-nocrosshair`, `-xratio`/`-yratio` |")
w("| Laserdisc feel | `-seek_frames_per_ms`, `-min_seek_delay`, `-blank_searches`, `-blank_skips`, `-fastboot`, `-cheat`, `-bank` (DIP switches) |")
w("| Singe overlays | `-fullalpha`, `-8bit_overlay` |")
w("")
w("> **Shaders:** CmdLine.md lists no shader option. A CRT shader would have to come from your own app, e.g. by capturing the Hypseus window, or from a later Hypseus release.")
w("")
w("## 3. Original arcade games (Daphne driver)")
w("")
w("Each needs **`roms/<type>.zip`** (original board ROMs) **+ `vldp/<type>/<type>.txt` + `.m2v` + `.ogg`**. The framefile's media names come with whatever disc rip or purchase you're using. \"Bezel\" means a per-game PNG exists in the Bezel Project's Daphne set.")
w("")
w("| Game | Game type (first arg) | Alternate types | Maker · Year | Bezel | Archive | Notes |")
w("|---|---|---|---|---|---|---|")
for t, alts, title, maker, yr, page, mame, notes in DAPHNE:
    bz = "✓" if t in BZ or (t == "cobra" and "cobraab" in BZ) else "—"
    extra = (f"MAME set: `{mame}`. " if mame else "") + notes
    w(f"| **{title}** | `{t}` | {('`'+alts+'`') if alts else '—'} | {maker} · {yr} | {bz} | {dlp(page)} | {extra} |")
w("")
w("## 4. Singe 1 / Elder-Modernized zip ROMs")
w("")
w(f"Zips live in [`00-zip-roms/00-Elder-Modernized-zip-rom`]({DATA}00-zip-roms/00-Elder-Modernized-zip-rom). Launch with `hypseus singe vldp -zlua roms/<zip> -framefile vldp/<game>/<game>.txt`.")
w("")
w("| Game | Zip ROM | Expected media (from framefile) | Origin | Archive | Notes |")
w("|---|---|---|---|---|---|")
for z, key, title, origin, page, notes in SINGE1:
    w(f"| **{title}** | `{z}` | {fmt_media(key) if key else 'see rompack README'} | {origin} | {dlp(page)} | {notes} |")
w("")
w("**Folder-only Singe 1 installs** (no zip yet; copy the folder into `singe/`). The original ALG lightgun builds here are legacy. Use the rompacks in §5 instead:")
w("")
w("| Game | Folder | Expected media | Origin | Archive |")
w("|---|---|---|---|---|")
for folder, key, title, origin, page in SINGE1_FOLDER_ONLY:
    w(f"| {title} | [`{folder}`]({DATA}00-singe1/{folder}) | {fmt_media(key)} | {origin} | {dlp(page)} |")
w("")
w("## 5. Multiplayer & multi-language rompacks")
w("")
w(f"These bundles in [`00-zip-roms`]({DATA}00-zip-roms) each hold the zip ROM + framefile + a README. **MP** = 2-player, **ML** = multi-language audio. The 2-player ALG versions are the maintained ones and need the *new 2-player* video/audio described in each README. Most expect a single `<name>.m2v` / `<name>.ogg`.")
w("")
w("| Game | Rompack | Inner zip ROM | Framefile | Origin | Archive |")
w("|---|---|---|---|---|---|")
for pack, inner, ff, title, origin, page in ROMPACKS:
    w(f"| **{title}** | `{pack}` | `{inner}` | `{ff}` | {origin} | {dlp(page)} |")
w("")
w("COPS needs Hypseus ≥ 2.12.1 plus CD music tracks placed inside its zip (see README). Tierras Salvajes needs ≥ 2.11.6; Marbella Vice and Future Boy need ≥ 2.11.5.")
w("")
w("## 6. Singe 2 Framework zip ROMs")
w("")
w(f"From [`00-zip-roms/00-Framework-zip-rom`]({DATA}00-zip-roms/00-Framework-zip-rom) (Hypseus ≥ 2.11.6). Each `<name>.zip` has a matching `<name>.txt` framefile whose media sit in `Video/`. Most of these are **fan-made games built on footage from films and TV**. The scripts are free, but the footage belongs to the rights holders.")
w("")
w("| Game | Zip ROM + framefile | Expected media | What it is | Archive |")
w("|---|---|---|---|---|")
for stem, title, kind, page in FRAMEWORK:
    key = f"00-zip-roms/00-Framework-zip-rom/{stem}.txt"
    w(f"| **{title}** | `{stem}.zip` / `{stem}.txt` | {fmt_media(key)} | {kind} | {dlp(page)} |")
w("")
w("## 7. Other Singe 2, fan & original games")
w("")
w("Folder installs: copy into `singe/` along with the `Framework` (or `FrameworkKimmy`) folder.")
w("")
w("| Game | Repo folder | Expected media | What it is |")
w("|---|---|---|---|")
for folder, title, kind in FRAMEWORK_FOLDER_ONLY:
    name = folder.split('/')[-1]
    key = f"{folder}/{name}.txt"
    w(f"| {title} | [`{folder}`]({DATA}{folder}) | {fmt_media(key)} | {kind} |")
w("")
w(f"**Tool:** [`00-tools/FrameViewer.singe`]({DATA}00-tools) steps through any video frame by frame. It's handy for finding scene and branch frames when you build your own game.")
w("")
w("## 8. Laserdisc games outside Hypseus")
w("")
w("For history-only cabinets in the walk-around arcade:")
w("")
w("| Game | Maker · Year | Status | Archive |")
w("|---|---|---|---|")
for title, my, status, page in OUTSIDE:
    w(f"| {title} | {my or '—'} | {status} | {dlp(page)} |")
w("")
w("## 9. Artwork, video & info sources")
w("")
w("Use these for marquees, cabinet photos, flyers, title cards, short preview videos and history text. Check each site's terms. Most are free for personal use and some need an account.")
w("")
w("| Source | What you get | How to use it |")
w("|---|---|---|")
w("| [Dragon's Lair Project](https://www.dragons-lair-project.com/games/) | Per-game histories, screenshots, [flyers](https://www.dragons-lair-project.com/games/materials/flyers/), [cabinet photos](https://www.dragons-lair-project.com/games/materials/cabinets/), [production artwork](https://www.dragons-lair-project.com/games/materials/artwork/), [audio/video samples](https://www.dragons-lair-project.com/games/materials/audiovideo/), [ports list](https://www.dragons-lair-project.com/games/related/ports.asp), [unreleased games](https://www.dragons-lair-project.com/games/unreleased/) | Best single source for the \"history and info\" panels. Per-game links are in every table above. |")
w("| [ScreenScraper](https://www.screenscraper.fr/systemeinfos.php?plateforme=49) (system **Daphne**, ID **49**) | Box/flyer art, wheel logos, marquees, screenshots, title screens, **video snaps** | The scraper source used by ES-DE, Batocera and Skyscraper. Free account; its API needs dev credentials. Singe games are often listed under Daphne or Arcade. |")
w("| [LaunchBox Games DB](https://gamesdb.launchbox-app.com/games/details/71636-dragons-lair) | Overviews, box art, screenshots, banners | Laserdisc games are mostly filed under **Arcade** (a separate Daphne platform exists but has little data). Search each game by title. |")
w("| [Bezel Project: Daphne (standalone)](https://github.com/thebezelproject/bezelprojectSA-Daphne) · [RetroArch set](https://github.com/thebezelproject/bezelproject-Daphne) | 18 per-game bezels (PNG) named by game type | Copy `GameBezels/Daphne/<type>.png` to `bezels/` and pass `-bezel <type>.png`. They also make good cabinet screen surrounds in the 3D arcade. |")
w("| [Arcade Database (ADB)](https://adb.arcadeitalia.net/) · [Progetto-Snaps](https://www.progettosnaps.net/) | MAME snaps, title screens, marquees, cabinets, control panels, flyers, manuals, **VideoSnaps** shortplay clips, history | Only for games that have a MAME set: `dlair`, `spaceace`, `cliffhgr`, `mach3`, plus Firefox and Cube Quest. Search by set name. |")
w("| [Arcade Museum (KLOV)](https://arcade-museum.com/Videogame/mad-dog-mccree) | Maker, year, genre, cabinet type, flyers, owner photos | Good for the ALG and Sega titles. Search each game by name. |")
w("| [Emulation General Wiki: LaserDisc](https://emulation.gametechwiki.com/index.php/Arcade_LaserDisc_emulators) | Which emulator runs what, compatibility table | Cross-check emulation status for the history panel. |")
w("| [DirtBagXon on YouTube](https://www.youtube.com/@DirtBagXon) | Gameplay demos of Hypseus Singe games | Reference footage for picking preview-clip moments. Record your own clips from your own copies for the flip-through view. |")
w("| [Hypseus doc/pics](https://github.com/DirtBagXon/hypseus-singe/tree/master/doc) | Built-in scoreboard/annunciator graphics, game notes (`gamelist.txt`) | Controls per game; the notes date from the Daphne era. |")
w("")
w("**Preview videos & title cards from your own files:** the cleanest source is your own disc video. With `ffmpeg` you can cut a 20–30 s attract clip (`ffmpeg -ss <start> -t 25 -i game.m2v -c:v h264_videotoolbox -b:v 4M -an preview.mp4`) and grab a title card (`ffmpeg -ss <t> -i game.m2v -frames:v 1 title.png`). Use the framefile's start frames ÷ 29.97 to find scenes.")
w("")
w("## 10. Where to buy legitimate copies")
w("")
w("| What | Where | Notes |")
w("|---|---|---|")
w("| Dragon's Lair, Space Ace, Dragon's Lair 2: Time Warp | [Steam: Dragon's Lair](https://store.steampowered.com/app/227380) (Trilogy bundle) · [GOG: Dragon's Lair Trilogy](https://www.gog.com/en/game/dragons_lair_trilogy) | Digital Leisure releases. Reviews complain about Space Ace bugs in that port, but the purchase gives you licensed footage. |")
w("| American Laser Games DOS versions | Second-hand originals | ScummVM began testing American Laser Games DOS titles in March 2026 (Mad Dog I & II, Crime Patrol 1 & 2, The Last Bounty Hunter and more). |")
w("| Dragon's Lair 20th Anniversary DVDs (Digital Leisure, 2002) | Second-hand | Historically the permitted source of the MPEG streams Daphne used. |")
w("| Original laserdiscs | Collectors' market · catalog at [LDDb](https://www.lddb.com/) | The most authentic source. Capture with a player or the [Domesday Duplicator](https://github.com/simoninns/DomesdayDuplicator). |")
w("")
w("## 11. Converting video you own")
w("")
w("From the hypseus_singe_data README (Singe 2 MP4 → Hypseus):")
w("")
w("```bash")
w("# video, with a 2 s lead-out so the last frames are reachable")
w("ffmpeg -i <original>.mp4 -an -qscale:v 4 -b:v 6000k -vf tpad=stop_mode=clone:stop_duration=2 -codec:v mpeg2video <game>.m2v")
w("# audio, skipping Singe 2's 330 ms audio delay")
w("ffmpeg -i <original>.mp4 -ss 00:00:00.330 -vn -c:a libvorbis -ar 44100 -map a -b:a 160k <game>.ogg")
w("# check frame count / duration against the framefile")
w("mediainfo --Inform='Video;%FrameCount%' <file>")
w("```")
w("")
w("## 12. Making your own games")
w("")
w("- **Lua API:** [doc/singe.txt](https://github.com/DirtBagXon/hypseus-singe/blob/master/doc/singe.txt) lists every Singe function.")
w(f"- **Templates:** the `Freddy`, `Danmachi`, `Sugar_Rush` and `Arcade_Xperience` scripts in [`00-singe2`]({DATA}00-singe2) open with a comment that you can edit them to build your own laserdisc game in a few hours. They're the best starting point for your app's game maker.")
w(f"- **Frameworks:** [`Framework`]({DATA}00-singe2/Framework) (Singe 2) and [`FrameworkKimmy`]({DATA}00-kimmy/FrameworkKimmy) (extended, with skins) handle overlays, scoring and menus.")
w(f"- **Packaging:** a zip ROM must contain `singe/<Game>/…` (plus `singe/Framework/` if used), use standard deflate, and be named after the main `.singe` file. See [Creating a Zip ROM]({DATA}00-zip-roms#creating-or-converting-a-zip-rom-game).")
w("- **Finding frames:** use `00-tools/FrameViewer.singe` to mark scene, success and death frames.")
w("")
w("---")
w("_Machine-readable copy of this catalog: `laserdisc-catalog.json` (same data, for your app's library database)._")

open(sys.argv[2], "w").write("\n".join(out) + "\n")

# JSON for the app
games = []
for t, alts, title, maker, yr, page, mame, notes in DAPHNE:
    games.append({"id": t, "title": title, "engine": "daphne", "gameType": t,
        "alternateTypes": [a.strip() for a in alts.split(",") if a.strip()],
        "maker": maker, "year": yr, "rom": f"roms/{t}.zip", "framefile": f"vldp/{t}/{t}.txt",
        "bezel": f"{t}.png" if t in BZ else None, "mameSet": mame or None,
        "history": DLP + page if page else None, "notes": notes})
for z, key, title, origin, page, notes in SINGE1:
    d, n, files = media(key)
    games.append({"id": z.replace('.zip',''), "title": title, "engine": "singe", "zlua": f"roms/{z}",
        "framefileFromRepo": key or None, "mediaDir": d or None, "mediaFiles": files, "origin": origin,
        "history": DLP + page if page else None, "notes": notes})
for folder, key, title, origin, page in SINGE1_FOLDER_ONLY:
    d, n, files = media(key)
    games.append({"id": folder, "title": title, "engine": "singe-folder", "folder": f"singe/{folder}",
        "framefileFromRepo": key, "mediaDir": d, "mediaFiles": files, "origin": origin,
        "history": DLP + page if page else None})
for pack, inner, ff, title, origin, page in ROMPACKS:
    games.append({"id": inner.replace('.zip',''), "title": title, "engine": "singe", "rompack": pack,
        "zlua": f"roms/{inner}", "framefile": ff, "origin": origin, "history": DLP + page if page else None})
for stem, title, kind, page in FRAMEWORK:
    key = f"00-zip-roms/00-Framework-zip-rom/{stem}.txt"
    d, n, files = media(key)
    games.append({"id": stem, "title": title, "engine": "singe2-framework", "zlua": f"roms/{stem}.zip",
        "framefile": f"vldp/{stem}/{stem}.txt", "mediaDir": d, "mediaFiles": files, "origin": kind,
        "history": DLP + page if page else None})
for folder, title, kind in FRAMEWORK_FOLDER_ONLY:
    name = folder.split('/')[-1]; d, n, files = media(f"{folder}/{name}.txt")
    games.append({"id": name, "title": title, "engine": "singe-folder", "folder": f"singe/{name}",
        "mediaDir": d or None, "mediaFiles": files, "origin": kind})
for title, my, status, page in OUTSIDE:
    games.append({"id": title.lower().replace(' ', '_'), "title": title, "engine": "none",
        "status": status, "makerYear": my or None, "history": DLP + page})
json.dump({"generated": "2026-12-01", "hypseusSourceVersion": "v3.0.2",
           "sources": ["https://github.com/DirtBagXon/hypseus-singe/blob/master/doc/CmdLine.md",
                       "https://github.com/DirtBagXon/hypseus_singe_data"],
           "games": games}, open(sys.argv[3], "w"), indent=1)
print(len(games), "games")
