#!/usr/bin/env bash
# Tests the gym plans on Linux, no iPhone needed.
set -e
cd "$(dirname "$0")/.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
swiftc -swift-version 5 Sources/FitTrack/WayBack.swift Sources/FitTrack/Models.swift Sources/FitTrack/GymPlans.swift scripts/gymplans-tests/main.swift -o "$out/test"
"$out/test"
