#!/bin/bash
# cm-personalize.sh - einen frischen Klon der Vorlage personalisieren (localtest.md 3.2)
# Wird von New-LabVMs.ps1 per ssh in die VM geschickt:
#   bash -s -- <hostname> <ip> <prefix> <gateway>
# Setzt Hostname, statische IP, neue machine-id und neue SSH-Host-Schluessel, dann Neustart.
set -euo pipefail
NAME="$1" IP="$2" PREFIX="$3" GW="$4"

[[ "$NAME" =~ ^cm[0-9]+$ ]] || { echo "ungueltiger Name: $NAME" >&2; exit 1; }
[[ "$IP" =~ ^[0-9.]+$ && "$GW" =~ ^[0-9.]+$ && "$PREFIX" =~ ^[0-9]+$ ]] || { echo "ungueltige Adresse" >&2; exit 1; }

IFACE="$(ip -o route show default | awk '{print $5; exit}')"
[ -n "$IFACE" ] || { echo "keine Standardroute gefunden" >&2; exit 1; }

hostnamectl set-hostname "$NAME"
sed -i "s/^127\.0\.1\.1.*/127.0.1.1\t$NAME/" /etc/hosts
grep -q "^127\.0\.1\.1" /etc/hosts || printf '127.0.1.1\t%s\n' "$NAME" >> /etc/hosts

rm -f /etc/machine-id /var/lib/dbus/machine-id
systemd-machine-id-setup >/dev/null

rm -f /etc/ssh/ssh_host_*
dpkg-reconfigure -f noninteractive openssh-server >/dev/null 2>&1

cat > /etc/network/interfaces <<EOF
# erzeugt von cm-personalize.sh
source /etc/network/interfaces.d/*

auto lo
iface lo inet loopback

auto $IFACE
iface $IFACE inet static
    address $IP/$PREFIX
    gateway $GW
    dns-nameservers $GW
EOF
# ohne resolvconf schreibt ifupdown keine DNS-Server
printf 'nameserver %s\n' "$GW" > /etc/resolv.conf

echo "$NAME: $IP/$PREFIX via $GW auf $IFACE - Neustart"
# Neustart verzoegert, damit die ssh-Sitzung sauber endet
systemd-run --on-active=2 /bin/systemctl reboot >/dev/null
