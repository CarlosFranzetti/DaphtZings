---
workId: captainpower
title: Captain Power VHS Game Simulator
maker: Widge (fan simulator); original toy line by Mattel
year: 2024
platform: Hypseus Singe (fan simulator)
confidence: high
sources:
  - label: Captain Power rompack readme (Widge, 2024)
    url: https://github.com/DirtBagXon/hypseus_singe_data/tree/master/00-zip-roms
  - label: Captain Power and the Soldiers of the Future, Wikipedia
    url: https://en.wikipedia.org/wiki/Captain_Power_and_the_Soldiers_of_the_Future
  - label: FMV World – Captain Power
    url: https://fmvworld.com/console_captainpower.html
  - label: Mental Floss – When Captain Power revolutionized TV
    url: https://www.mentalfloss.com/entertainment/tv/when-captain-power-and-soldiers-future-revolutionized-tv
---
## Overview
This is a fan-made reimagining of the interactive VHS tapes sold with Mattel's 1987 Captain Power toy line. It runs inside Hypseus Singe and replaces the toy jet with a mouse or light gun, so you shoot flashing targets on screen while a tape plays.

## History
Captain Power and the Soldiers of the Future was a live-action science-fiction series that Mattel financed in 1987, set in 2147 after machines had conquered humanity. Its toys, led by the XT-7 PowerJet, detected signals in the broadcast: the owner fired at enemy targets for points, and the show fired back at a sensor on the jet. A direct hit on the sensor ejected a small pilot figure. Three official tapes, Future Force Training, Bio-Dread Strike Mission and Raid on Volcania, contained a cockpit mission for the toy. Because they were ordinary VHS tapes, each mission played out the same way every time.

Widge wrote the Hypseus version in 2024 and says in the readme that it should be taken as a reimagining of the game, not an exact copy of the original equipment. The package covers three missions (cpower1 to 3), a "greatest hits" compilation and a fourth, widescreen mission based on Lord Dread Strikes Back, a fan-made tape by Daniel O'Byrne. It needs Hypseus Singe 2.11.3 or later, and the readme warns that the game will not run if Hypseus is started with the -texturestream option.

## Gameplay
Shoot flashing red targets for 50 points each. Flashing yellow regions represent enemy fire, and you lose a point for every video frame your sights stay in them. You start with five powerpoints, and one is lost for every 100 points of damage. A second button reports how many remain, and holding the trigger raises a shield, which also stops you from shooting. Finishing a mission pays a bonus of 100 times your accuracy percentage.

## Legacy & versions
This is a single fan simulator, shipped as one zipped ROM with a framefile for each tape. You provide your own video. A no-crosshair option is available, and the laser beams can be switched off in each mission script.

## Did you know?
- The XT-7 jet cost about $40 in its day, according to Mental Floss.
