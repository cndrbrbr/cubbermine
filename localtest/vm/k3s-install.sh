#!/bin/bash
# k3s-install.sh - K3s auf einer Labor-VM installieren (localtest.md 3.4/3.5)
# Wird von Install-LabK3s.ps1 per ssh in die VM geschickt:
#   K3S_VERSION=<v> K3S_TOKEN=<t> bash -s -- <modus> <wg-ip> <lab-ip> <erster-server-wg-ip>
# Modi:
#   first   erster Server, legt den etcd-Cluster an (Variante A)
#   join    weiterer Server im etcd-Cluster (Variante A)
#   single  einzige, dedizierte Control Plane ohne normale Pods (Variante B)
#   agent   Worker (Variante B)
# Cluster-Verkehr nur ueber WireGuard (wg0); die VMware-Adresse nur fuer kubectl vom Windows-Rechner.
set -euo pipefail
MODE="$1" WGIP="$2" LABIP="$3" FIRST="$4"
: "${K3S_VERSION:?K3S_VERSION fehlt}"
export INSTALL_K3S_VERSION="$K3S_VERSION"
# Der erste bzw. einzige Server erzeugt den Token selbst; ein leerer K3S_TOKEN darf nicht stoeren
if [ "$MODE" = first ] || [ "$MODE" = single ]; then unset K3S_TOKEN; fi

ip -o addr show wg0 | grep -q "inet $WGIP/" || { echo "wg0 hat nicht $WGIP - erst WireGuard einrichten" >&2; exit 1; }

COMMON=(--node-ip "$WGIP" --flannel-iface wg0)
RESERVE=(--kubelet-arg=system-reserved=cpu=250m,memory=512Mi
         --kubelet-arg=kube-reserved=cpu=250m,memory=512Mi)
SERVER=(--advertise-address "$WGIP" --tls-san "$WGIP" --tls-san "$LABIP"
        --etcd-snapshot-schedule-cron "0 */6 * * *" --etcd-snapshot-retention 8)

case "$MODE" in
  first)
    curl -sfL https://get.k3s.io | sh -s - server --cluster-init "${COMMON[@]}" "${SERVER[@]}" "${RESERVE[@]}" ;;
  join)
    : "${K3S_TOKEN:?K3S_TOKEN fehlt}"; export K3S_TOKEN
    curl -sfL https://get.k3s.io | sh -s - server --server "https://$FIRST:6443" "${COMMON[@]}" "${SERVER[@]}" "${RESERVE[@]}" ;;
  single)
    curl -sfL https://get.k3s.io | sh -s - server --cluster-init "${COMMON[@]}" "${SERVER[@]}" \
      --node-taint CriticalAddonsOnly=true:NoExecute ;;
  agent)
    : "${K3S_TOKEN:?K3S_TOKEN fehlt}"; export K3S_TOKEN
    export K3S_URL="https://$FIRST:6443"
    curl -sfL https://get.k3s.io | sh -s - agent "${COMMON[@]}" "${RESERVE[@]}" ;;
  *) echo "unbekannter Modus: $MODE" >&2; exit 1 ;;
esac

# warten, bis der Dienst laeuft
for _ in $(seq 1 60); do
  systemctl is-active --quiet k3s 2>/dev/null && break
  systemctl is-active --quiet k3s-agent 2>/dev/null && break
  sleep 2
done
echo "$(hostname): K3s $K3S_VERSION als $MODE installiert"
