#!/usr/bin/env bash
# Show what a running `xtool dev run` is doing (run as root).
for p in $(pgrep -f 'xtool dev run'); do
  echo "PID $p: $(grep -E '^State' /proc/$p/status)"
  echo "  wchan: $(cat /proc/$p/wchan 2>/dev/null)"
done
echo "--- kernel (usb/vhci):"
dmesg 2>/dev/null | grep -iE 'usb|vhci' | tail -8
echo "--- usb transfer counters:"
cat /sys/bus/usb/devices/*/product 2>/dev/null | grep -i iphone
