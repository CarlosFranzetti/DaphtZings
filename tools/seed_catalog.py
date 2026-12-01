#!/usr/bin/env python3
"""Converts the reference catalog (laserdisc-catalog.json) into data/catalog.json (schema v1).
Usage: seed_catalog.py <laserdisc-catalog.json> <out catalog.json>"""
import json, re, sys
src = json.load(open(sys.argv[1]))
CATEGORY = {"daphne": "arcade-original", "singe": "singe", "singe-folder": "singe", "singe2-framework": "singe2", "none": "history-only"}
ALG = ("American Laser Games",)
def slug(s): return re.sub(r'[^a-z0-9]+', '-', s.lower()).strip('-')
games, seen = [], set()
for g in src["games"]:
    gid = slug(g["id"])
    if gid in seen: gid = slug(g["id"] + "-" + g["engine"])
    seen.add(gid)
    origin = g.get("origin") or ""
    cat = CATEGORY[g["engine"]]
    if g["engine"] != "daphne" and g["engine"] != "none":
        if "Fan" in origin or "fan" in origin: cat = "fan-made"
        elif "Original Hypseus" in origin: cat = "homebrew"
        elif any(a in origin for a in ALG) or "Lightgun" in origin or "lightgun" in origin: cat = "lightgun"
        elif "Remaster" in origin: cat = "remaster"
        else: cat = "singe-port"
    m = re.search(r'(19\d\d|20\d\d)', origin + " " + (g.get("year") or "") + " " + (g.get("makerYear") or ""))
    maker = g.get("maker")
    if not maker and origin:
        maker = origin.split(",")[0].replace("Fan game by ", "").strip() if "," in origin else None
    launch = None
    if g["engine"] == "daphne":
        launch = {"gameType": g["gameType"], "alternateTypes": g["alternateTypes"], "rom": f'{g["gameType"]}.zip',
                  "vldpFolder": g["gameType"], "framefile": f'{g["gameType"]}.txt', "zlua": None, "usealt": None, "extraArgs": []}
    elif g["engine"] in ("singe", "singe2-framework"):
        z = (g.get("zlua") or "").split("/")[-1] or None
        stem = z[:-4] if z else gid
        ff = g.get("framefile")
        ff = ff if (ff and ff.endswith(".txt") and " " not in ff) else f"{stem}.txt"
        launch = {"gameType": "singe", "alternateTypes": [], "rom": None, "vldpFolder": stem, "framefile": ff,
                  "zlua": z, "usealt": "bluethunder" if stem == "actionmax" else None, "extraArgs": []}
    elif g["engine"] == "singe-folder":
        name = g["folder"].split("/")[-1]
        launch = {"gameType": "singe", "alternateTypes": [], "rom": None, "vldpFolder": name, "framefile": f"{name}.txt",
                  "zlua": None, "script": f"singe/{name}/{name}.singe", "usealt": None, "extraArgs": []}
    lightgun = cat == "lightgun" or "2-player" in g["title"]
    if launch and lightgun: launch["extraArgs"] = ["-manymouse"]
    links = []
    if g.get("history"): links.append({"label": "Dragon's Lair Project archive page", "url": g["history"]})
    sp = g.get("framefileFromRepo") or (g.get("rompack") and f'00-zip-roms/{g["rompack"]}')
    if sp: links.append({"label": "Game scripts (hypseus_singe_data)", "url": "https://github.com/DirtBagXon/hypseus_singe_data/tree/master/" + sp.rsplit("/", 1)[0] if "/" in sp else "https://github.com/DirtBagXon/hypseus_singe_data/tree/master/00-zip-roms"})
    games.append({
        "id": gid, "title": g["title"], "sortTitle": re.sub(r'^(The|A) ', '', g["title"]),
        "engine": {"daphne": "daphne", "none": "none", "singe2-framework": "singe2"}.get(g["engine"], "singe"),
        "category": cat, "year": int(m.group(1)) if m else None, "maker": maker,
        "summary": g.get("notes") or "", "origin": origin or None,
        "launch": launch,
        "media": {"dir": g.get("mediaDir"), "files": g.get("mediaFiles") or []},
        "scriptPackage": g.get("rompack") or ((g.get("zlua") or "").split("/")[-1] or None),
        "controls": "lightgun" if lightgun else ("keyboard" if "Typing" in g["title"] else "joystick"),
        "players": 2 if "2-player" in g["title"] else 1,
        "bezel": g.get("bezel"), "mameSet": g.get("mameSet"),
        "historyFile": f"history/{gid}.md", "links": links, "tags": [],
        "status": g.get("status")})
json.dump({"schemaVersion": 1, "generated": src["generated"], "hypseusVersion": src["hypseusSourceVersion"],
           "games": games}, open(sys.argv[2], "w"), indent=2, ensure_ascii=False)
print(len(games), "games;", sorted({g["category"] for g in games}))
