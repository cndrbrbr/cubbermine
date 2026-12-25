#!/bin/bash
# cm-longhorn-disk.sh - zweite Platte formatieren und unter /var/lib/longhorn einhaengen (localtest.md 3.6)
# Vom Windows-Rechner fuer jede VM mit zweiter Platte:
#   Get-Content -Raw ..\vm\cm-longhorn-disk.sh | ssh root@192.168.50.11 "tr -d '\r' | bash"
# Nimmt die einzige leere Platte ohne Partitionen; bricht ab, wenn es keine oder mehrere gibt.
set -euo pipefail
MNT=/var/lib/longhorn

if mountpoint -q "$MNT"; then echo "$MNT ist schon eingehaengt"; exit 0; fi

ROOTDISK="$(lsblk -no PKNAME "$(findmnt -no SOURCE /)")"
mapfile -t CAND < <(lsblk -dno NAME,TYPE | awk '$2=="disk"{print $1}' | while read -r d; do
  [ "$d" = "$ROOTDISK" ] && continue
  [ -z "$(lsblk -no FSTYPE "/dev/$d" | tr -d '[:space:]')" ] && [ "$(lsblk -no NAME "/dev/$d" | wc -l)" = 1 ] && echo "$d"
done)

[ "${#CAND[@]}" = 1 ] || { echo "erwartet genau eine leere Platte, gefunden: ${CAND[*]:-keine}" >&2; exit 1; }
DEV="/dev/${CAND[0]}"

mkfs.ext4 -q -L longhorn "$DEV"
mkdir -p "$MNT"
echo "LABEL=longhorn $MNT ext4 defaults,nofail 0 2" >> /etc/fstab
mount "$MNT"
echo "$(hostname): $DEV unter $MNT eingehaengt ($(df -h --output=size "$MNT" | tail -1 | tr -d ' '))"
