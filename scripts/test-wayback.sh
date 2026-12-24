#!/usr/bin/env bash
# Tests the way-back guidance on Linux, no iPhone needed.
set -e
cd "$(dirname "$0")/.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
swiftc -swift-version 5 Sources/FitTrack/WayBack.swift scripts/wayback-tests/main.swift -o "$out/test"
"$out/test"
