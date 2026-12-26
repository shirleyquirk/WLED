#!/bin/bash
# Sets up the rig on 64-bit Raspberry Pi OS Lite. Run it as root from this folder:
#   sudo ./install.sh path/to/rig-arm64
# Running it again updates the program and keeps your settings and key.
set -euo pipefail
cd "$(dirname "$0")"
binary=${1:?give the path of the rig program}
[ "$(id -u)" = 0 ] || { echo "run it with sudo"; exit 1; }

# All from Debian. sigrok's own open firmware for the logic analyser is included.
apt-get update -q
apt-get install -qy curl esptool sigrok-cli sigrok-firmware-fx2lafw

id rig >/dev/null 2>&1 || useradd --system --home-dir /var/lib/rig --shell /usr/sbin/nologin rig
install -m 755 "$binary" /usr/local/bin/rig
install -m 644 rig.service /etc/systemd/system/rig.service

if [ ! -e /etc/rig.json ]; then
  made=$(/usr/local/bin/rig key)
  hash=$(sed -n 's/.*"keySha256": "\([0-9a-f]*\)".*/\1/p' <<<"$made")
  sed "s/\"keySha256\": \"\"/\"keySha256\": \"$hash\"/" ../rig.example.json > /etc/rig.json
  echo; sed -n 1,2p <<<"$made"; echo
fi
chown root:rig /etc/rig.json
chmod 640 /etc/rig.json

# A board with bad firmware can pretend to be a keyboard. Leave it nothing to
# type into: no login on the screen, no Ctrl+Alt+Del, no SysRq. Use SSH.
systemctl mask getty@tty1.service autovt@.service ctrl-alt-del.target
echo 'kernel.sysrq = 0' > /etc/sysctl.d/90-rig.conf
sysctl -q -p /etc/sysctl.d/90-rig.conf || true

systemctl daemon-reload
systemctl enable rig.service
echo "Now put your boards in /etc/rig.json, then: sudo systemctl restart rig"
echo "Serial ports connected at the moment:"
ls /dev/serial/by-path/ 2>/dev/null || echo "  none"
