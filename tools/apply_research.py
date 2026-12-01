#!/usr/bin/env python3
"""Merge verified facts from data/research/*.json into data/catalog.json, and
pull titles/summaries from history front matter. Run from the repo root."""
import glob, json, re

CAT = "data/catalog.json"
catalog = json.load(open(CAT))
facts = {}
for f in sorted(glob.glob("data/research/facts-*.json")):
    for row in json.load(open(f)):
        if row.get("workId"):
            facts[row["workId"]] = row

ORIGINAL_CATS = {"arcade-original", "singe-port", "lightgun", "history-only"}
changes = []
for g in catalog["games"]:
    f = facts.get(g.get("workId"))
    if not f:
        continue
    if g["category"] in ORIGINAL_CATS:
        for key in ("maker", "year"):
            v = f.get(key)
            if key == "year" and isinstance(v, str):
                m = re.search(r"(19|20)\d\d", v)
                v = int(m.group(0)) if m else None
            if v not in (None, "") and g.get(key) != v:
                changes.append(f'{g["id"]}.{key}: {g.get(key)!r} -> {v!r}')
                g[key] = v
    c = f.get("controls")
    if c in ("joystick", "lightgun", "keyboard") and g.get("controls") != c and "2-player" not in g["title"]:
        g["controls"] = c
        changes.append(f'{g["id"]}.controls -> {c}')

# summaries from history "## Overview"
for g in catalog["games"]:
    path = "data/" + (g.get("historyFile") or "")
    try:
        text = open(path, encoding="utf-8").read()
    except OSError:
        continue
    m = re.search(r"## Overview\s*\n(.+?)(\n## |\Z)", text, re.S)
    if m:
        overview = " ".join(m.group(1).split())
        if len(overview) > 320:
            overview = overview[:317].rsplit(" ", 1)[0] + "…"
        g["overview"] = overview

json.dump(catalog, open(CAT, "w"), indent=2, ensure_ascii=False)
print(f"{len(facts)} fact rows; {len(changes)} changes")
for c in changes:
    print("  ", c)
