#!/usr/bin/env python3
"""Check YouTube video IDs with YouTube's public oEmbed endpoint.

oEmbed answers 200 with the video's title for embeddable videos, 401 when the owner
has disabled embedding, and 404/400 when the video doesn't exist.
Usage: check-youtube.py ID [ID ...]   or no args to check the IDs in Music.swift.
"""
import json
import re
import sys
import urllib.error
import urllib.request


def check(vid):
    url = f"https://www.youtube.com/oembed?format=json&url=https://www.youtube.com/watch?v={vid}"
    try:
        data = json.load(urllib.request.urlopen(url, timeout=15))
        return "OK", f"{data['title']}  [{data['author_name']}]"
    except urllib.error.HTTPError as e:
        return {401: "NO-EMBED", 403: "NO-EMBED", 404: "MISSING", 400: "MISSING"}.get(e.code, f"HTTP {e.code}"), ""


if len(sys.argv) > 1:
    pairs = [(v, v) for v in sys.argv[1:]]
else:
    src = open("Sources/FitTrack/Music.swift").read()
    pairs = re.findall(r'"([^"]+\|[^"]+)": "([A-Za-z0-9_-]{11})"', src)
    pairs = [(label, vid) for label, vid in pairs]

bad = 0
for label, vid in pairs:
    status, info = check(vid)
    bad += status != "OK"
    print(f"{status:9} {vid}  {label:45}  {info}")
print(f"{len(pairs) - bad}/{len(pairs)} OK")
