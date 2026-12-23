#!/usr/bin/env bash
# Test which file sizes copy to the iPhone over the USB passthrough.
sizes="${@:-1000 16000 60000 70000 200000 1000000}"
for size in $sizes; do
  head -c $size /dev/urandom > /tmp/xfer-test.bin
  start=$(date +%s)
  timeout 15 afcclient put /tmp/xfer-test.bin /xfer-test.bin >/dev/null 2>&1
  rc=$?
  echo "$size bytes: exit=$rc after $(( $(date +%s) - start ))s"
  afcclient rm /xfer-test.bin >/dev/null 2>&1
  [ $rc -eq 124 ] && break
done
