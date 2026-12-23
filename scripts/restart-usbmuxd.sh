#!/usr/bin/env bash
# Restart usbmuxd (newer build in /usr/local). Pass "verbose" for detailed logs. Run as root.
pkill -9 -f 'xtool dev run' 2>/dev/null
pkill -9 -x usbmuxd 2>/dev/null
sleep 1
rm -f /var/run/usbmuxd /var/run/usbmuxd.pid
: > /var/log/usbmuxd.log
if [ "$1" = "verbose" ]; then v="-v -v"; else v=""; fi
/usr/local/sbin/usbmuxd -b -U usbmux -l /var/log/usbmuxd.log $v
sleep 3
pgrep -a usbmuxd
