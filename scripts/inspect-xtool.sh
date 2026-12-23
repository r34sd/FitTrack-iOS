#!/bin/bash
cd /tmp/xt || exit 1
BIN=squashfs-root/usr/bin/xtool
strings -n 3 "$BIN" | grep -n -B6 -A6 -E '^group\.$' | head -70
