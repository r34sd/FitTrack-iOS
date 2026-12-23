#!/usr/bin/env bash
# Build (or with "run" install) FitTrack with xtool.
# xtool's networking needs stdin to be a pipe, not /dev/null, so we feed it an empty pipe.
cd "$(dirname "$0")/.."
cmd="${1:-build}"
if [ "$cmd" = "run" ]; then
  # Optional 2nd arg answers xtool's prompt (e.g. "yes" to revoke an old certificate).
  if [ -n "${2:-}" ]; then printf '%s\n' "$2"; fi | xtool dev run 2>&1 | grep --line-buffered -v '^\[[0-9]* / '
else
  printf '' | xtool dev build 2>&1 | grep --line-buffered -v '^\[[0-9]* / '
fi
