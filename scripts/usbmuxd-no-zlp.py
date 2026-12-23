#!/usr/bin/env python3
"""Patch usbmuxd's device.c so it never sends a packet whose size is a multiple of 512.

usbipd-win/WSL drops USB zero-length packets (ZLPs). usbmuxd must send a ZLP after any
bulk transfer that is an exact multiple of the max packet size (512), so such transfers
hang the iPhone connection. Splitting off the last byte avoids needing a ZLP at all.
"""
import sys

path = sys.argv[1]
src = open(path).read()

old = """		res = send_tcp(conn, TH_ACK, conn->ob_buf, size);
		if(res < 0) {
			connection_teardown(conn);
			return;
		}
		conn->tx_seq += size;"""

new = """		// WSL/usbip workaround: never send a packet that would need a zero-length packet
		int ovh = ((conn->dev->version < 2) ? 8 : (int)sizeof(struct mux_header)) + (int)sizeof(struct tcphdr);
		int first = size;
		if (size > 1 && ((size + ovh) % 512) == 0)
			first = size - 1;
		res = send_tcp(conn, TH_ACK, conn->ob_buf, first);
		if(res < 0) {
			connection_teardown(conn);
			return;
		}
		conn->tx_seq += first;
		if (first < size) {
			res = send_tcp(conn, TH_ACK, conn->ob_buf + first, size - first);
			if(res < 0) {
				connection_teardown(conn);
				return;
			}
			conn->tx_seq += size - first;
		}"""

if "WSL/usbip workaround" in src:
    print("already patched")
elif src.count(old) != 1:
    sys.exit("patch target not found")
else:
    open(path, "w").write(src.replace(old, new))
    print("patched")
