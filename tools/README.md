# tools

| Script | What it does |
|---|---|
| `scan_framefiles.py <hypseus_singe_data clone>` | Reads every frame file and writes `framefiles.json` (media dir + expected `.m2v` list per game). |
| `build_reference_md.py framefiles.json out.md out.json` | Builds the human-readable reference catalog (`docs/REFERENCE-CATALOG.md`) and its JSON. |
| `seed_catalog.py reference.json data/catalog.json` | Converts the reference JSON into `data/catalog.json` (schema v1). |
| `apply_research.py` | Merges verified maker/year/controls from `data/research/*.json` into the catalog. |
| `build_revisions.py <hypseus src root> data/revisions.json [data/catalog.json]` | Reads the Hypseus Singe C++ source (game ROM tables, `-pal_*` flags, seek test landmarks) and writes `data/revisions.json` for the ROM and disc revision check. Run it with `python3 -I`. |

Typical refresh:
```bash
git clone --depth 1 https://github.com/DirtBagXon/hypseus_singe_data /tmp/hsd
python3 tools/scan_framefiles.py /tmp/hsd   # writes framefiles.json next to the script's cwd
```
# usage: python3 tools/enrich_launchbox.py Metadata.xml data/catalog.json lb_facts.json, then merge (see git history)
