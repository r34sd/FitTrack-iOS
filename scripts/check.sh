#!/usr/bin/env bash
cd "$(dirname "$0")/.."
bin=xtool/FitTrack.app/FitTrack
echo "hello-world strings: $(grep -c 'Hello, world' "$bin")"
echo "--- app strings:"
strings -n 12 "$bin" | grep -iE 'workout|exercise' | head -8
echo "--- swift symbols:"
strings "$bin" | grep -E 'WorkoutStore|ExercisePicker' | head -3
