#!/usr/bin/env python3
"""Check the built Info.plist and that every playlist song matches the right catalog recording.

Mirrors the matching rules in MusicPlayer.bestMatch so results reflect what the app will play.
"""
import json
import plistlib
import re
import sys
import time
import urllib.parse
import urllib.request

p = plistlib.load(open("xtool/FitTrack.app/Info.plist", "rb"))
print("Info.plist:", {k: p.get(k) for k in ("NSAppleMusicUsageDescription", "UIBackgroundModes")})

src = open("Sources/FitTrack/Music.swift").read()
songs = re.findall(r'Track\(title: "((?:[^"\\]|\\.)*)", artist: "((?:[^"\\]|\\.)*)"\)', src)
UNWANTED = ["remix", "mix)", "live", "karaoke", "instrumental", "cover", "sped up", "slowed", "acoustic", "tribute"]


def norm(s):
    return s.lower().replace("’", "'").replace("‘", "'").strip(" '\"")


def best_match(title, artist, results):
    main = artist.split(" ft.")[0]
    t = norm(title)
    word = max((w for w in norm(main).split(" ") if w != "the"), key=len, default="")
    best = None
    for r in results:
        if not r.get("previewUrl"):
            continue
        name = norm(r["trackName"])
        if word not in norm(r["artistName"]):
            continue
        if name == t:
            score = 10
        elif name.startswith(t):
            score = 6
        else:
            continue
        if any(u in name and u not in t for u in UNWANTED):
            score -= 5
        if best is None or score > best[0]:
            best = (score, r)
    return best[1] if best else None


for country in sys.argv[1:] or ["us"]:
    missing = []
    for title, artist in songs:
        main = artist.split(" ft.")[0]
        q = urllib.parse.urlencode({"term": f"{title} {main}", "entity": "song", "limit": 8, "country": country})
        data = json.load(urllib.request.urlopen("https://itunes.apple.com/search?" + q, timeout=15))
        m = best_match(title, artist, data["results"])
        print(f"  [{country}] {title} - {artist}: {m['trackName'] + ' / ' + m['artistName'] if m else 'NOT FOUND'}")
        if not m:
            missing.append(title)
        time.sleep(3.2)  # the public API allows roughly 20 searches a minute
    print(f"{country}: {len(songs) - len(missing)}/{len(songs)} found; missing: {missing}")
