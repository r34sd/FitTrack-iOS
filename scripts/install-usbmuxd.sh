#!/usr/bin/env bash
# Replace Ubuntu's old usbmuxd 1.1.1 (hangs while copying apps: "message was too large 65536")
# with the current version built from libimobiledevice's source. Run as root.
set -e
export DEBIAN_FRONTEND=noninteractive
apt-get install -y -qq autoconf automake libtool pkg-config git \
  libplist-dev libimobiledevice-glue-dev libusb-1.0-0-dev libimobiledevice-dev >/dev/null
rm -rf /tmp/usbmuxd-src
git clone -q --depth 1 https://github.com/libimobiledevice/usbmuxd.git /tmp/usbmuxd-src
cd /tmp/usbmuxd-src
./autogen.sh --prefix=/usr/local --sbindir=/usr/local/sbin --without-systemd >/dev/null
make -s -j"$(nproc)" >/dev/null
make -s install >/dev/null
echo "installed: $(/usr/local/sbin/usbmuxd --version)"
