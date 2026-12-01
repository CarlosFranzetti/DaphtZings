---
workId: typing-md2
title: "Mad Dog II: Typing Edition"
maker: RDG2010 (fan conversion; script header)
year:
platform: Hypseus Singe 1 (fan game)
confidence: medium
sources:
  - label: Mad Dog II: Typing Edition readme (00-non-qte/typing-md2)
    url: https://github.com/DirtBagXon/hypseus_singe_data/tree/master/00-non-qte/typing-md2
  - label: typing-md2.singe script header
    url: https://github.com/DirtBagXon/hypseus_singe_data/tree/master/00-non-qte/typing-md2/typing-md2.singe
  - label: Singe 1 replacement files notes
    url: https://github.com/DirtBagXon/hypseus_singe_data/tree/master/00-singe1
  - label: Mad Dog II - The Lost Gold, Wikipedia
    url: https://en.wikipedia.org/wiki/Mad_Dog_II:_The_Lost_Gold
---
## Overview
Mad Dog II: Typing Edition replaces the light gun with a keyboard. It reworks the Mad Dog II footage into a typing game in the spirit of The Typing of the Dead, so you defeat enemies by typing words and phrases rather than aiming.

## History
The readme calls it a conversion of Mad Dog 2 into a typing game and compares it to Typing of the Dead. The script header names RDG2010 as author, the same person behind the ALG Collection for Singe, and calls the project the Lost Gold typing edition. It reports version 0.20b. The package uses Singe 1 and a set of video clips of its own, listed in the readme, rather than a single stock disc. The framefile lists clips for a trailer, an intro, segments named after Beaver, Bonnie and the Professor (the three guides of the original) and a long run of short death clips.

Several of the main segments in the readme's file list run past 100 MB, which shows how much video the game carries. No release date appears in the files, so the year is left blank.

## Gameplay
The Lua files include a word and phrase bank, a typewriter module with the clatter of keys, a carriage return and a margin bell, and a hitbox script for a train scene. Pressing keys takes the place of shooting, and the setup code distinguishes short words, long words and special "magic" words.

## Legacy & versions
This is a fan-made side project and not a version of an official release. It uses Singe 1 in the catalog, as a single-player game controlled by keyboard. The script was updated with SDL2 keycode changes in this repository, according to the Singe 1 notes. The original Mad Dog II is covered under its own entry.
