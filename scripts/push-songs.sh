#!/usr/bin/env bash
# Copy songs from this PC into FitTrack's My Music folder over the USB cable.
# Usage (run as root inside Ubuntu):  bash scripts/push-songs.sh <file or folder> [more...]
# Windows paths work too, e.g. "C:\Users\ashir\Music\Workout".
# FitTrack picks the songs up the next time it's opened (or pull down to refresh in My Music).
set -u
APP="${FITTRACK_BUNDLE_ID:-XTL-V983SM5C5H.com.example.FitTrack}"
exts='mp3|m4a|aac|wav|aif|aiff|caf|flac|alac|m4b'

[ $# -eq 0 ] && { echo "Usage: $0 <song file or folder> ..."; exit 1; }
afcclient --container "$APP" mkdir Documents/Music >/dev/null 2>&1

sent=0; failed=0
for arg in "$@"; do
  src="$arg"
  [[ "$src" =~ ^[A-Za-z]:\\ ]] && src="$(wslpath "$src")"
  if [ -d "$src" ]; then
    mapfile -d '' files < <(find "$src" -maxdepth 1 -type f -regextype posix-extended -iregex ".*\.($exts)$" -print0)
  else
    files=("$src")
  fi
  for f in "${files[@]}"; do
    name="$(basename "$f")"
    if ! [[ "${name,,}" =~ \.($exts)$ ]]; then echo "skip (not audio): $name"; continue; fi
    if afcclient --container "$APP" put "$f" "Documents/Music/$name" >/dev/null 2>&1; then
      echo "sent: $name"; sent=$((sent + 1))
    else
      echo "FAILED: $name"; failed=$((failed + 1))
    fi
  done
done
echo "Done: $sent sent, $failed failed. Open FitTrack → Music → My Music."
