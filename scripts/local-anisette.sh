#!/bin/bash
# Points xtool at our own anisette server instead of the shared public one.
#
# xtool has https://mac-ani.jkcoxson.com built in with no setting to change it, so
# inside WSL only we:
#   1. resolve mac-ani.jkcoxson.com to 127.0.0.1 (/etc/hosts),
#   2. terminate TLS on 127.0.0.1:443 with a cert from our own local CA,
#      trusted only by this Ubuntu install, and forward to
#   3. the anisette-v3-server Docker container (Docker Desktop) on 127.0.0.1:6969.
#
# Run as root:  wsl -d Ubuntu -u root --cd <FitTrack> -- bash scripts/local-anisette.sh
# Undo:         bash scripts/local-anisette.sh --undo
set -euo pipefail

HOST=mac-ani.jkcoxson.com
DIR=/etc/xtool-anisette
CA_TRUST=/usr/local/share/ca-certificates/xtool-local-anisette.crt
UNIT=/etc/systemd/system/xtool-anisette-tls.service

if [[ "${1:-}" == "--undo" ]]; then
    systemctl disable --now xtool-anisette-tls.service 2>/dev/null || true
    rm -f "$UNIT" "$CA_TRUST"
    update-ca-certificates --fresh >/dev/null
    sed -i "/[[:space:]]$HOST\$/d" /etc/hosts
    rm -rf "$DIR"
    systemctl daemon-reload
    echo "Undone. xtool uses the public anisette server again."
    echo "(/etc/wsl.conf generateHosts=false was left in place.)"
    exit 0
fi

command -v socat >/dev/null || { apt-get update -qq && apt-get install -y -qq socat; }

mkdir -p "$DIR"; chmod 700 "$DIR"; cd "$DIR"
if [[ ! -f ca.key ]]; then
    openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -keyout ca.key -out ca.crt \
        -subj "/CN=FitTrack local anisette CA" \
        -addext "basicConstraints=critical,CA:TRUE" -addext "keyUsage=critical,keyCertSign,cRLSign" 2>/dev/null
    # Only this one name may ever be signed by this CA.
fi
if [[ ! -f server.crt ]]; then
    openssl req -newkey rsa:2048 -nodes -keyout server.key -out server.csr -subj "/CN=$HOST" 2>/dev/null
    printf "subjectAltName=DNS:%s\nextendedKeyUsage=serverAuth\n" "$HOST" > ext.cnf
    openssl x509 -req -in server.csr -CA ca.crt -CAkey ca.key -CAcreateserial -days 825 \
        -out server.crt -extfile ext.cnf 2>/dev/null
fi
cp ca.crt "$CA_TRUST"
update-ca-certificates >/dev/null

grep -q "[[:space:]]$HOST\$" /etc/hosts || echo "127.0.0.1 $HOST" >> /etc/hosts
# Stop WSL from rewriting /etc/hosts (and dropping the line above) at boot.
if ! grep -q '^generateHosts' /etc/wsl.conf 2>/dev/null; then
    printf "\n[network]\ngenerateHosts = false\n" >> /etc/wsl.conf
fi

cat > "$UNIT" <<EOF
[Unit]
Description=TLS front for the local anisette server (for xtool)
After=network.target

[Service]
ExecStart=/usr/bin/socat openssl-listen:443,reuseaddr,fork,cert=$DIR/server.crt,key=$DIR/server.key,verify=0 tcp:127.0.0.1:6969
Restart=always

[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
systemctl enable --now xtool-anisette-tls.service >/dev/null
systemctl restart xtool-anisette-tls.service
sleep 1
echo "Test: $(curl -sS -m 15 https://$HOST/v3/client_info || echo FAILED)"
