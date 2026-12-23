#!/usr/bin/env bash
# Check whether transfer hangs line up with zero-length packets (ZLPs). Run as root.
pkill -9 -x usbmuxd; sleep 1; rm -f /var/run/usbmuxd /var/run/usbmuxd.pid
: > /var/log/usbmuxd.log
nohup /usr/local/sbin/usbmuxd -U usbmux -v -v -v > /var/log/usbmuxd.log 2>&1 &
sleep 3
for i in 1 2 3 4 5 6 7 8; do
  head -c ${SIZE:-150000} /dev/urandom > /tmp/xfer-test.bin
  timeout 30 afcclient put /tmp/xfer-test.bin /xfer-test.bin >/dev/null 2>&1
  rc=$?
  echo "try $i: exit=$rc  ZLPs sent so far: $(grep -c 'Send ZLP' /var/log/usbmuxd.log)"
  [ $rc -eq 124 ] && break
  afcclient rm /xfer-test.bin >/dev/null 2>&1
done
echo "--- last usbmuxd lines before hang (no libusb noise):"
grep -vE 'libusb|preflight|Client [0-9]+ (accepted|connection closed|is going)' /var/log/usbmuxd.log | tail -12
