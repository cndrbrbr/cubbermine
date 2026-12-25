#!/bin/bash
# template-setup.sh - Pakete und Grundeinstellungen der VM-Vorlage (localtest.md 3.2)
# Einmal in der frisch installierten Vorlage als root ausfuehren, z. B. vom Windows-Rechner:
#   Get-Content -Raw ..\vm\template-setup.sh | ssh root@192.168.50.9 "tr -d '\r' | bash"
set -euo pipefail

apt-get update
DEBIAN_FRONTEND=noninteractive apt-get install -y \
  curl ca-certificates wireguard open-iscsi nfs-common chrony jq rsync open-vm-tools

systemctl enable --now iscsid open-vm-tools chrony

# Kubernetes ohne Swap
swapoff -a
sed -i '/\sswap\s/ s/^/#/' /etc/fstab

# zweite Platte (Longhorn) wird nach dem Klonen eingehaengt, siehe cm-longhorn-disk.sh
apt-get clean
echo "Vorlage fertig. Jetzt herunterfahren: poweroff"
