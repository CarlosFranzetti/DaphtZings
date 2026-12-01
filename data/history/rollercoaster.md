---
workId: rollercoaster
title: Rollercoaster (Adventures in VideoLand)
maker: David Lubar (author); published in Creative Computing
year: 1982
platform: Apple II with laserdisc (Singe port)
confidence: medium
sources:
  - label: Creative Computing index, January 1982 (v8n1)
    url: https://www.atarimagazines.com/creative/index/index.php?issue=v8n1
  - label: Adventures in Videoland (1981/1982), Blue Renga blog
    url: https://bluerenga.blog/2022/08/23/adventures-in-videoland-1981-1982
  - label: Adventures in Videoland - Rollercoaster, MobyGames
    url: https://www.mobygames.com/game/apple2/adventures-in-videoland-rollercoaster
  - label: Rollercoaster readme and walkthrough (00-non-qte/rollercoaster)
    url: https://github.com/DirtBagXon/hypseus_singe_data/tree/master/00-non-qte/rollercoaster
---
## Overview
Adventures in VideoLand: Rollercoaster is an early Apple II text adventure that borrowed footage from a laserdisc of the 1977 film Rollercoaster. It is one of the oldest games of its kind, and the Singe engine can run it in the same way it runs arcade laserdisc games.

## History
Creative Computing printed the game in its January 1982 issue, volume 8 number 1, and the magazine's index credits David Lubar as author. The same issue ran a companion article by David H. Ahl about the game. The author of a blog post on the subject says delays may have put the actual release in 1981. The program was written for an Apple II connected to a videodisc player. When the player has the film's disc, the game cuts to still frames and short clips from the movie at matching moments; without it, text takes over.

You receive an anonymous tip that a saboteur has planted a bomb on a roller coaster. The first stage is a midway full of puzzles. A uniform lets you into a shack where a book explains how to turn radios into jammers, coins buy a shot at a teddy bear, and batteries hidden in the bear power the jammer. Some choices are fatal: accepting the waiter's offer to eat at the restaurant ends the game at once, and the wrong use of the jammer can leave the game unwinnable. Creative Computing later republished it on disk with slight text changes and an easier bear puzzle.

## Gameplay
It is a parser-driven adventure: you type commands such as TAKE, EXAMINE, OPEN, WEAR and MAKE JAMMER, and the screen shows both text and film footage. The Hypseus package includes a full walkthrough listing the commands in order.

## Legacy & versions
The catalog runs the game under Hypseus Singe 2 using a script and framework file in the rollercoaster folder. The readme suggests optional scanline, blank-search and minimum-seek-delay settings, and a framefile line can be swapped to use the original still images instead of re-encoded clips. You still need the video from the 1977 film.

## Did you know?
- Singe added direct support for this game, which overlays the text on the video.
