# DaphtZings: legal notes

Plain-language summary for contributors and users. This is not legal advice.

## What is in this project

- **DaphtZings app code (Swift, web, tools): MIT.** See `LICENSE`.
- **Hypseus Singe is GPL-3.** The app does not link to it or include its code. It launches the `hypseus` binary as a **separate process** with command-line arguments. If we ever ship a Hypseus binary, we ship it as its own component with its GPL-3 licence text and a pointer to the matching source (https://github.com/DirtBagXon/hypseus-singe), and the app stays MIT.
- **The name "Hypseus".** The Hypseus README says any direct or indirect commercial use of the "Hypseus" mark is prohibited without the owner's permission. We use the name only to describe compatibility ("works with Hypseus Singe"). The app has its own name and does not use "Hypseus" in its title, icon or store listing. Commercial distribution of DaphtZings would need that permission first.
- **hypseus_singe_data** (https://github.com/DirtBagXon/hypseus_singe_data) is a community collection of fan-made scripts, graphics and sounds. Its README says it contains no copyrighted material and no game video or audio. We download it from the official releases, keep its own licence and credits intact, and do not redistribute it inside the app. Some zip packages in it include small extra clips (for example `*-extra.m2v`); we install them as published and do not alter or re-host them.
- **Bezel and overlay artwork** (Bezel Project, Hypseus bezel sets) is made by others under their own terms. We do not bundle it. The app reads it from folders the user supplies.

## What users bring

- **ROMs, disc video (`.m2v`), audio (`.ogg`) and commercial artwork come from the user.** DaphtZings never bundles, hosts, links to or downloads ROMs or game video. The script sync fetches only the open `hypseus_singe_data` release (no video).
- Users are responsible for owning or having the right to use what they load. The app does not check legality.
- **Online lookups use the user's own accounts.** Artwork scraping (for example ScreenScraper) uses the user's account and the developer credentials the service issues to us. Scraped media is stored in the user's local cache only, is never uploaded or bundled, and stays under the provider's terms.

## Content we write

- **History and catalogue text is original prose.** Each entry in `data/history/` is written in our own words from facts gathered in research, and lists its sources in the front matter. We do not copy passages from wikis or fan sites. Facts are not copyrightable, but wording and images are, so we keep both separate.
- Corrections are welcome. If a fact looks wrong, open an issue with a source.
- 3D cabinets, placeholder marquees and title cards are original, generated art. We do not ship reproductions of real cabinet artwork, box art or logos.

## Trademarks

Game titles, logos and character names (for example Dragon's Lair, Space Ace, Cliff Hanger, Mad Dog McCree) belong to their respective owners. Names appear only to identify the games, with no endorsement or affiliation implied. DaphtZings is not affiliated with Hypseus, Daphne, Singe, EmulationStation, ES-DE, Batocera, RetroPie, EmuELEC, Recalbox, AmberELEC, RetroArch/Libretro, ScreenScraper, The Bezel Project, OpenEmu or MAME. Those names belong to their owners.

## Takedowns

If you own rights to something in this repository and want it changed or removed, open an issue or contact the maintainer and we will respond promptly.
