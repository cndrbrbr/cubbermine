# Cubbermine – Lokaler Test mit drei VMware-VMs

**Status:** Testplan (Entwurf, 25.12.2026). Nichts davon ist aufgebaut. Der Plan gehört zum K3s-Labor aus [planning.md](planning.md), M1.

**Ziel:** Den geplanten K3s-Cluster ([architecture.md](architecture.md)) auf **einem Rechner mit drei Debian-VMs unter VMware** nachbauen. Jede VM steht für einen der drei Hosts MeckMinecraft, NC3 und Codefield. Geprüft werden soll, was sich ohne die produktiven Server klären lässt:

- Control-Plane-Variante: **drei kombinierte Nodes** mit eingebettetem etcd (Vorschlag) oder **dedizierte Control Plane** (Entscheidung Phase 1), siehe [architecture.md](architecture.md), „Alternative: Control Plane auf den bestehenden Hosts“.
- Speicher: `local-path` gegen Longhorn ([dockerminecraft.md](dockerminecraft.md), 4.6 und offene Entscheidung 5).
- **Server-Umzug** zwischen Nodes ([dockerminecraft.md](dockerminecraft.md), 4.8).
- Verhalten bei Ausfall eines und zweier Nodes, Wartung, Backup und Restore.

Was der lokale Test **nicht** zeigt, steht in Abschnitt 8.

---

## 1. Architektur des Testaufbaus

```mermaid
flowchart TB
    subgraph pc["Testrechner · VMware Workstation · Host-OS"]
        kubectl["kubectl · helm<br/>Kubeconfig aus cm1"]
        mc["Minecraft-Client<br/>(Java)"]
        restsrv[("restic-Ziel<br/>Stellvertreter der Storage Box<br/>z. B. rest-server oder SFTP")]

        subgraph vmnet["VMware-Netz vmnet2 · NAT · 192.168.50.0/24"]
            subgraph cm1["VM cm1 · steht für MeckMinecraft<br/>4 vCPU · 8 GB · 192.168.50.11"]
                k1["K3s Server + etcd"]
                p1["Proxy (BungeeCord)<br/>Lobby, mc-a"]
            end
            subgraph cm2["VM cm2 · steht für NC3<br/>4 vCPU · 8 GB · 192.168.50.12"]
                k2["K3s Server + etcd"]
                p2["mc-b (große Welt)"]
            end
            subgraph cm3["VM cm3 · steht für Codefield<br/>2 vCPU · 4 GB · 192.168.50.13"]
                k3["K3s Server + etcd<br/>Taint: nur leichte Pods"]
                p3["Website-Testpod"]
            end
        end
    end

    k1 <-->|"WireGuard wg0<br/>10.10.0.11–13"| k2
    k2 <-->|"WireGuard wg0"| k3
    k1 <-->|"WireGuard wg0"| k3
    kubectl -->|"API :6443"| k1
    mc -->|":25565 ServiceLB"| p1
    p1 -->|"Service-DNS"| p2
    k1 -. "Backup-Jobs" .-> restsrv
    k2 -. "Backup-Jobs" .-> restsrv
```

Die VMs sind ein **verkleinertes Abbild** der Produktion. Die Größenverhältnisse bleiben ungefähr erhalten: zwei große Hosts und ein kleiner (Codefield: 4 vCPU, 10 GB). Zwischen den VMs läuft wie in der Produktion geplant ein eigenes WireGuard-Netz. Der Cluster-Verkehr (K3s, etcd, Flannel) geht nur über `wg0`, nicht über das VMware-Netz.

### 1.1 Variante „dedizierte Control Plane“ im selben Aufbau

Für den Vergleich mit der Phase-1-Entscheidung gibt es zwei Möglichkeiten:

```mermaid
flowchart LR
    subgraph v1["Möglichkeit 1: vierte kleine VM"]
        cp["cm0 · 2 vCPU · 4 GB<br/>K3s Server, Taint NoSchedule"]
        w1["cm1 Agent"]
        w2["cm2 Agent"]
        w3["cm3 Agent"]
        cp --> w1
        cp --> w2
        cp --> w3
    end
    subgraph v2["Möglichkeit 2: ohne vierte VM"]
        cpb["cm1 · K3s Server<br/>Taint NoSchedule"]
        wb2["cm2 Agent"]
        wb3["cm3 Agent"]
        cpb --> wb2
        cpb --> wb3
    end
```

Möglichkeit 1 entspricht der Planung (vier Rechner) und braucht etwa 4 GB RAM mehr. Möglichkeit 2 kommt mit drei VMs aus, dann gibt es aber nur zwei Worker. Empfehlung: **Möglichkeit 1**, falls der Testrechner genug RAM hat.

---

## 2. Voraussetzungen

| Was | Mindestens | Empfohlen | Bemerkung |
|---|---|---|---|
| CPU des Testrechners | 8 Kerne / 16 Threads | 12+ Kerne | Virtualisierung (VT-x/AMD-V) im BIOS an |
| RAM | 24 GB | 32 GB | 20 GB für die VMs (8 + 8 + 4), Rest für das Host-OS; mit cm0 weitere 4 GB |
| Platte | 200 GB SSD frei | NVMe | etcd braucht schnelle Schreibzugriffe; auf HDD sind die Ergebnisse wertlos |
| Virtualisierung | VMware Workstation Pro oder Player | Workstation Pro | Pro kann Snapshots und eigene virtuelle Netze; das wird hier mehrfach gebraucht |
| ISO | Debian 13 (trixie) netinst amd64 | | dieselbe Version wie auf den Hosts |
| Internet | für Paketinstallation, K3s, Images | | |

**VM-Ausstattung:**

| VM | steht für | vCPU | RAM | Platte 1 (System) | Platte 2 (Longhorn) | IP VMware-Netz | IP WireGuard |
|---|---|---|---|---|---|---|---|
| cm1 | MeckMinecraft | 4 | 8 GB | 40 GB | 40 GB | 192.168.50.11 | 10.10.0.11 |
| cm2 | NC3 | 4 | 8 GB | 40 GB | 60 GB | 192.168.50.12 | 10.10.0.12 |
| cm3 | Codefield | 2 | 4 GB | 30 GB | 20 GB | 192.168.50.13 | 10.10.0.13 |
| cm0 (optional) | dedizierte Control Plane | 2 | 4 GB | 30 GB | – | 192.168.50.10 | 10.10.0.10 |

Die Adressen sind Vorschläge. Die WireGuard-Adressen entsprechen dem Schema, das auch für die Produktion festgelegt werden muss ([planning.md](planning.md), M1).

---

## 3. Aufbau Schritt für Schritt

### 3.1 VMware-Netz

1. In VMware Workstation (Virtual Network Editor) ein eigenes Netz `vmnet2` anlegen: Typ NAT, Subnetz `192.168.50.0/24`, DHCP aus.
2. Alle VMs bekommen eine Netzwerkkarte an `vmnet2`.
3. Optional für Portfreigaben (Minecraft-Client auf einem anderen Rechner im LAN): NAT-Weiterleitung `25565 → 192.168.50.11:25565` im Netzwerkeditor.

### 3.2 VM-Vorlage

Eine VM `cm-vorlage` installieren und danach klonen (vollständiger Klon, kein verknüpfter):

```bash
# Debian 13 minimal: nur "SSH server" und "Standard-Systemwerkzeuge"
apt update && apt install -y curl wireguard open-iscsi nfs-common chrony jq
systemctl enable --now iscsid          # für Longhorn
swapoff -a && sed -i '/ swap / s/^/#/' /etc/fstab   # Kubernetes ohne Swap
```

Nach jedem Klon in der neuen VM:

```bash
hostnamectl set-hostname cm1           # cm2, cm3, cm0
rm /etc/machine-id && systemd-machine-id-setup
rm /etc/ssh/ssh_host_* && dpkg-reconfigure openssh-server
# statische IP in /etc/network/interfaces, z. B. für cm1:
#   address 192.168.50.11/24, gateway 192.168.50.2 (VMware-NAT-Gateway), dns-nameservers 192.168.50.2
```

**VMware-Snapshot „Basis“** von jeder VM anlegen. Damit lässt sich jeder Test sauber wiederholen.

### 3.3 WireGuard zwischen den VMs

Je VM ein Schlüsselpaar (`wg genkey | tee priv | wg pubkey > pub`), dann `/etc/wireguard/wg0.conf` als vollständiges Netz (jede VM kennt die beiden anderen), Beispiel cm1:

```ini
[Interface]
Address = 10.10.0.11/24
ListenPort = 51820
PrivateKey = <privater Schlüssel cm1>

[Peer]   # cm2
PublicKey = <öffentlicher Schlüssel cm2>
Endpoint = 192.168.50.12:51820
AllowedIPs = 10.10.0.12/32

[Peer]   # cm3
PublicKey = <öffentlicher Schlüssel cm3>
Endpoint = 192.168.50.13:51820
AllowedIPs = 10.10.0.13/32
```

```bash
systemctl enable --now wg-quick@wg0
ping -c3 10.10.0.12 && ping -c3 10.10.0.13
```

Optional die Produktionsbedingungen nachstellen. Gemessen sind dort rund 0,5 ms RTT ([PreNetzwerkmessung.md](PreNetzwerkmessung.md)); im VMware-Netz ist die Latenz deutlich kleiner:

```bash
tc qdisc add dev ens33 root netem delay 0.25ms 0.05ms   # je Richtung ≈ 0,5 ms RTT
```

### 3.4 K3s – Variante A: drei kombinierte Nodes (Vorschlag)

Auf **cm1** (erster Server, legt den etcd-Cluster an):

```bash
curl -sfL https://get.k3s.io | INSTALL_K3S_VERSION=<feste Version> sh -s - server \
  --cluster-init \
  --node-ip 10.10.0.11 --advertise-address 10.10.0.11 --flannel-iface wg0 \
  --tls-san 10.10.0.11 \
  --kubelet-arg=system-reserved=cpu=250m,memory=512Mi \
  --kubelet-arg=kube-reserved=cpu=250m,memory=512Mi \
  --etcd-snapshot-schedule-cron "0 */6 * * *" --etcd-snapshot-retention 8
cat /var/lib/rancher/k3s/server/node-token
```

Auf **cm2** und **cm3** (dasselbe mit eigener Adresse und `--server`):

```bash
curl -sfL https://get.k3s.io | INSTALL_K3S_VERSION=<feste Version> K3S_TOKEN=<Token> sh -s - server \
  --server https://10.10.0.11:6443 \
  --node-ip 10.10.0.12 --advertise-address 10.10.0.12 --flannel-iface wg0 \
  --kubelet-arg=system-reserved=cpu=250m,memory=512Mi \
  --kubelet-arg=kube-reserved=cpu=250m,memory=512Mi
```

cm3 als kleinen Node kennzeichnen (entspricht Codefield):

```bash
kubectl label node cm3 cubbermine/groesse=klein
kubectl taint node cm3 cubbermine/klein=true:NoSchedule   # nur Pods mit Toleration
```

Die Kubeconfig `/etc/rancher/k3s/k3s.yaml` von cm1 auf den Testrechner kopieren und die Server-Adresse auf `https://192.168.50.11:6443` ändern. Dafür `--tls-san 192.168.50.11` zusätzlich setzen, oder `kubectl` direkt auf cm1 benutzen.

Prüfen:

```bash
kubectl get nodes -o wide              # alle drei Ready, Rollen control-plane,etcd,master
kubectl -n kube-system get pods
```

### 3.5 K3s – Variante B: dedizierte Control Plane

Zum Umschalten alle VMs auf den Snapshot „Basis“ zurücksetzen (WireGuard dann neu einrichten, oder einen zweiten Snapshot „WireGuard“ nach 3.3 anlegen).

- cm0 (bzw. cm1 bei Möglichkeit 2) als einziger Server: `server --node-ip 10.10.0.10 --flannel-iface wg0 --node-taint CriticalAddonsOnly=true:NoExecute` (keine normalen Pods). Für einen einzelnen Server reicht SQLite; zum Vergleich mit Variante A ist `--cluster-init` (etcd mit einem Mitglied) sinnvoller.
- cm1–cm3 als Agents: `curl -sfL https://get.k3s.io | K3S_URL=https://10.10.0.10:6443 K3S_TOKEN=<Token> sh -s - agent --node-ip 10.10.0.1x --flannel-iface wg0`.

### 3.6 Speicher

- **`local-path`** ist bei K3s dabei (StorageClass `local-path`, Standard).
- **Longhorn** zusätzlich, auf Platte 2 jeder VM (in `/var/lib/longhorn` einhängen):

```bash
helm repo add longhorn https://charts.longhorn.io && helm repo update
helm install longhorn longhorn/longhorn -n longhorn-system --create-namespace \
  --set defaultSettings.defaultReplicaCount=2
kubectl get storageclass               # local-path und longhorn
```

Zwei Replikate statt drei, weil cm3 klein ist. Ob drei Replikate auf den echten Hosts sinnvoll sind, ist Teil der Speicherentscheidung.

### 3.7 Test-Workloads

Namespace `minecraft`. Zwei Minecraft-Server als StatefulSet nach dem Muster in [dockerminecraft.md](dockerminecraft.md), 4.3:

- **mc-a** mit `local-path`, kleine Welt.
- **mc-b** mit `longhorn`, große Welt (für Umzug und Last mit dem Plugin Chunky 10–20 GB vorgenerieren).

**Image:** Das geplante Image `cubbermine/spigot` gibt es noch nicht. Für den Test eine von zwei Möglichkeiten:

1. **Das heutige Spigot-Image aus minecraftHostingServer** (`docker build` auf einer VM, dann `k3s ctr images import`). Das liegt näher an der Produktion, aber Spigot wird beim ersten Start gebaut (5–10 Minuten), und der Entrypoint ist noch nicht für Kubernetes umgebaut.
2. **`itzg/minecraft-server`** als Stellvertreter (z. B. `TYPE=PAPER`). Das ist für Plattformtests (Speicher, Umzug, Ausfall, Backup) ausreichend, sagt aber nichts über das eigene Image aus.

Minimalbeispiel (Stellvertreter-Image, Speicherklasse je Server anpassen):

```yaml
apiVersion: apps/v1
kind: StatefulSet
metadata: { name: mc-b, namespace: minecraft }
spec:
  serviceName: mc-b
  replicas: 1
  selector: { matchLabels: { app: mc-b } }
  template:
    metadata: { labels: { app: mc-b } }
    spec:
      terminationGracePeriodSeconds: 90
      nodeSelector: { kubernetes.io/hostname: cm2 }   # Umzug = diesen Wert ändern
      containers:
        - name: minecraft
          image: itzg/minecraft-server:<feste Version>
          env:
            - { name: EULA, value: "TRUE" }
            - { name: TYPE, value: "PAPER" }
            - { name: MEMORY, value: "2G" }
          ports: [ { containerPort: 25565 } ]
          resources:
            requests: { cpu: "1", memory: 2500Mi }
            limits:   { memory: 3Gi }
          volumeMounts: [ { name: data, mountPath: /data } ]
  volumeClaimTemplates:
    - metadata: { name: data }
      spec:
        accessModes: [ ReadWriteOnce ]
        storageClassName: longhorn
        resources: { requests: { storage: 25Gi } }
---
apiVersion: v1
kind: Service
metadata: { name: mc-b, namespace: minecraft }
spec:
  selector: { app: mc-b }
  ports: [ { port: 25565 } ]
```

Dazu ein **Proxy** (BungeeCord oder Velocity) als Deployment mit `Service` vom Typ `LoadBalancer` (K3s ServiceLB) auf Port 25565, Backends `mc-a.minecraft.svc` und `mc-b.minecraft.svc`. Außerdem ein kleiner Website-Pod mit Toleration für cm3.

**Monitoring:** kube-prometheus-stack mit Grafana, wichtig für die etcd-Messwerte (Abschnitt 4, T8).

### 3.8 Backup-Ziel als Stellvertreter der Storage Box

Auf dem Testrechner (oder in einer der VMs außerhalb des Clusters) ein restic-Ziel: `rest-server --append-only` oder ein SFTP-Benutzer. Ein CronJob je Server, wie in [architecture.md](architecture.md) beschrieben: `save-off`, `save-all flush`, restic, `save-on`. Die Option „nur anhängen“ wird damit ebenfalls getestet.

---

## 4. Testfälle

Vor jedem Test einen **VMware-Snapshot** aller VMs anlegen („vor T*n*“), danach zurücksetzen, wenn der Test etwas kaputt gemacht hat.

| Nr. | Test | Durchführung | Erwartetes Ergebnis | Variante |
|---|---|---|---|---|
| T1 | Cluster steht | 3.4 bzw. 3.5 | alle Nodes `Ready`, Cluster-Verkehr nur über `wg0` (`kubectl get nodes -o wide` zeigt 10.10.0.x) | A, B |
| T2 | Spieler erreichen Server über den Proxy | Client verbindet sich mit `192.168.50.11:25565`, wechselt zwischen mc-a und mc-b | Wechsel funktioniert, Backends sind von außen nicht erreichbar | A, B |
| T3 | Ausfall eines Nodes (nicht der Proxy-Node) | VM cm2 hart ausschalten | **A:** API weiter erreichbar (über cm1/cm3), etcd mit 2 von 3 Mitgliedern; mc-b (local-path) bleibt `Pending`, bis cm2 zurück ist; mc-b (Longhorn) startet nach Ablauf der Toleranzzeit (Standard 5 min) auf einem anderen Node. **B:** gleich, solange cm2 nicht die Control Plane ist | A, B |
| T4 | Ausfall der Control Plane | **A:** zwei Server ausschalten; **B:** cm0 ausschalten | API nicht erreichbar, **laufende** Minecraft-Pods spielen weiter; nach Wiederanlauf alles `Ready` ohne Eingriff | A, B |
| T5 | Umzug mit Longhorn | `nodeSelector` von mc-b auf cm1 ändern bzw. `kubectl drain cm2 --ignore-daemonsets --delete-emptydir-data` | Pod stoppt sauber (Welt gespeichert), startet auf cm1, Welt vollständig; Ausfall laut Messung (Ziel: 1–2 min) | A, B |
| T6 | Umzug mit `local-path` | Ablauf aus [dockerminecraft.md](dockerminecraft.md), 4.8: Backup → `replicas: 0` → Restore in neues PVC auf Ziel-Node (bzw. `rsync` über wg0) → umstellen → `replicas: 1` | Welt vollständig auf dem Ziel-Node; Dauer je GB messen (Schätzung: rund 1 min je 5–7 GB bei 1 Gbit/s) | A, B |
| T7 | Wartung im laufenden Betrieb | Nodes nacheinander `drain` → Neustart → `uncordon` | Cluster immer steuerbar (A); jeder Server höchstens einmal kurz weg | A |
| T8 | etcd unter Minecraft-Last | auf mc-b mit Chunky Chunks generieren, gleichzeitig BlueMap-Rendern bzw. Backup laufen lassen; etcd-Werte in Grafana: `etcd_disk_wal_fsync_duration_seconds` (99. Perzentil), `etcd_server_leader_changes_seen_total`, API-Latenz | fsync p99 dauerhaft unter etwa 10–25 ms, keine Leader-Wechsel; sonst sind Reserven oder Lastzeiten anzupassen. **Das ist der entscheidende Test für Variante A** | A (B als Vergleich) |
| T9 | Codefield-Node bleibt frei | mc-Pod ohne Toleration anlegen | Pod landet nie auf cm3 | A, B |
| T10 | Backup und Restore | CronJob läuft, Welt auf mc-a beschädigen, Restore-Job | Stand vom Backup wieder da; Löschen mit dem Backup-Zugang scheitert (nur anhängen) | A, B |
| T11 | etcd-Snapshot und Wiederherstellung | `k3s etcd-snapshot save`, dann Cluster auf einer frisch zurückgesetzten VM aus dem Snapshot wiederherstellen (`--cluster-reset --cluster-reset-restore-path=…`) | Cluster mit allen Ressourcen zurück; Ablauf als Anleitung festhalten | A, B |
| T12 | Neustart des ganzen Rechners | alle VMs herunterfahren und wieder starten | Cluster und alle Server kommen ohne Eingriff zurück | A, B |

Messwerte (Ausfallzeiten, Übertragungsdauer, etcd-Latenzen, RAM-Verbrauch je Node) in eine Ergebnistabelle in diesem Dokument eintragen (Abschnitt 7).

---

## 5. Ablaufplan

```mermaid
flowchart LR
    s1["1 · VMware-Netz<br/>+ VM-Vorlage"] --> s2["2 · Klone cm1–cm3<br/>Snapshot Basis"]
    s2 --> s3["3 · WireGuard<br/>Snapshot WireGuard"]
    s3 --> s4["4 · K3s Variante A<br/>Longhorn, Monitoring"]
    s4 --> s5["5 · Workloads<br/>mc-a, mc-b, Proxy"]
    s5 --> s6["6 · Tests T1–T12"]
    s6 --> s7["7 · zurück auf Snapshot WireGuard<br/>K3s Variante B"]
    s7 --> s8["8 · Tests T1–T6, T8–T12"]
    s8 --> s9["9 · Auswertung<br/>Empfehlung für M0"]
```

Grober Zeitaufwand (Schätzung): Aufbau bis Schritt 5 etwa ein Tag, Tests je Variante etwa ein Tag, Auswertung ein halber Tag.

---

## 6. Ergebnis für die Planung

Der lokale Test liefert die Grundlage für zwei offene Punkte in [planning.md](planning.md), M0:

1. **Control-Plane-Variante:** Ist T8 in Variante A unauffällig und verhalten sich T3, T4 und T7 wie erwartet, spricht das für die kombinierten Nodes. Sonst bleibt es bei der dedizierten Control Plane.
2. **Speicherstrategie:** T5 und T6 zeigen Aufwand und Ausfallzeit eines Umzugs; T3 zeigt, ob ein Server bei Node-Ausfall von selbst woanders startet.

Die endgültige Entscheidung trifft das Projekt; danach wird [architecture.md](architecture.md) angepasst.

---

## 7. Ergebnisse

*Noch keine – hier nach den Tests eintragen (Datum, Variante, Messwert, Bewertung).*

| Test | Variante | Datum | Messwert | Bewertung |
|---|---|---|---|---|
| | | | | |

---

## 8. Grenzen der Aussagekraft

- **Alle VMs teilen sich eine physische Platte und CPU.** Last auf einer VM bremst die anderen, was in der Produktion nicht passiert, und eine schnelle lokale NVMe kann besser sein als die Platten der vServer. Die etcd-Werte aus T8 sind daher nur ein Hinweis; die eigentliche Bestätigung muss im K3s-Labor auf den echten Hosts erfolgen (M1).
- **Netz:** Das VMware-Netz ist schneller und zuverlässiger als die Verbindung zwischen den Hosts. `netem` (3.3) nähert die Latenz an, nicht aber Ausfälle beim Provider (z. B. die Störung vom 16.11.2026, [PreNetzwerkmessung.md](PreNetzwerkmessung.md)).
- **Größen:** VMs und Welten sind kleiner als in der Produktion (NC3 mc4 hat 43 GB). Umzugszeiten deshalb je GB messen und hochrechnen.
- **Images und Plugins:** Mit dem Stellvertreter-Image werden Plugins, Plugin-Katalog, jsmn und Forge (NC3 mc1, Typ `custom`) nicht geprüft.
- **Öffentlicher Zugang:** Portweiterleitungen, DNS, TLS-Zertifikate und Firewalls der Hosts sind nicht Teil des lokalen Tests.
