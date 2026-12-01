import sys, json, re, collections
import xml.etree.ElementTree as ET
xml, cat_path, out = sys.argv[1], sys.argv[2], sys.argv[3]
tags = collections.Counter()
games = []
alts = collections.defaultdict(list)
for ev, el in ET.iterparse(xml, events=("end",)):
    if el.tag == "Game":
        d = {c.tag: (c.text or "").strip() for c in el}
        tags.update(d.keys()); games.append(d); el.clear()
    elif el.tag == "GameAlternateName":
        d = {c.tag: (c.text or "").strip() for c in el}
        if d.get("DatabaseID"): alts[d["DatabaseID"]].append(d.get("AlternateName",""))
        el.clear()
    elif el.tag in ("GameImage",):
        el.clear()
print("Game tags:", sorted(tags))
def norm(s):
    s = s.lower().replace("&", "and")
    s = re.sub(r"\((.*?)\)", "", s)
    for w in ["2-player", "legacy", "enhanced", "1080p", " hd", "framework", "singe 2", "singe"]:
        s = s.replace(w, "")
    s = re.sub(r"^the |, the$", "", s.strip())
    return re.sub(r"[^a-z0-9]", "", s)
PREF = {"Arcade": 0, "Daphne": 0, "Windows": 2, "Sega CD": 3, "3DO Interactive Multiplayer": 3, "Philips CD-i": 3, "Nintendo Wii": 4}
idx = collections.defaultdict(list)
for g in games:
    if g.get("Platform") not in PREF: continue
    for n in [g.get("Name", "")] + alts.get(g.get("DatabaseID", ""), []):
        idx[norm(n)].append(g)
cat = json.load(open(cat_path))
facts = {}
for c in cat["games"]:
    if c["category"] in ("fan-made", "homebrew"): continue
    base = c["title"]
    cands = idx.get(norm(base), [])
    if not cands: continue
    g = sorted(cands, key=lambda g: PREF.get(g.get("Platform"), 9))[0]
    f = {"launchboxId": int(g["DatabaseID"]) if g.get("DatabaseID", "").isdigit() else None,
         "platform": g.get("Platform"),
         "developer": g.get("Developer") or None, "publisher": g.get("Publisher") or None,
         "genres": [x.strip() for x in (g.get("Genres") or "").split(";") if x.strip()],
         "maxPlayers": int(g["MaxPlayers"]) if (g.get("MaxPlayers") or "").isdigit() else None,
         "releaseDate": (g.get("ReleaseDate") or g.get("ReleaseYear") or "")[:10] or None,
         "wikipedia": g.get("WikipediaURL") or None, "communityRating": float(g["CommunityRating"]) if g.get("CommunityRating") else None}
    facts[c["id"]] = f
json.dump(facts, open(out, "w"), indent=1)
print(len(facts), "games matched of", len(cat["games"]))
for k in ["lair", "ace", "maddog", "timegal", "astron", "cops", "firefox"]:
    print(k, facts.get(k))
