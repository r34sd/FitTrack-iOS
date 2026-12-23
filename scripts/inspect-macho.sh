#!/bin/bash
# Show the app-group entitlement signed into the app and the widget.
cd "$(dirname "$0")/.." || exit 1
for f in xtool/FitTrack.app/FitTrack xtool/FitTrack.app/PlugIns/FitTrackWidget.appex/FitTrackWidget; do
  echo "== $f"
  strings "$f" | grep -E '<string>group\.|application-identifier' -A1 | grep -E 'group\.|<string>' | sort -u | head -5
done
