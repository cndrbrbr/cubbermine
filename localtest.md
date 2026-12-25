# Cubbermine – Lokaler Test mit drei VMware-VMs

**Status:** Testplan (Entwurf, 25.12.2026). Nichts davon ist aufgebaut. Der Plan gehört zum K3s-Labor aus [planning.md](planning.md), M1.

**Ziel:** Den geplanten K3s-Cluster ([architecture.md](architecture.md)) auf **einem Windows-11-Rechner mit drei Debian-VMs unter VMware Workstation** nachbauen. Jede VM steht für einen der drei Hosts MeckMinecraft, NC3 und Codefield. Geprüft werden soll, was sich ohne die produktiven Server klären lässt:

- Control-Plane-Variante: **drei kombinierte Nodes** mit eingebettetem etcd (Vorschlag) oder **dedizierte Control Plane** (Entscheidung Phase 1), siehe [architecture.md](architecture.md), „Alternative: Control Plane auf den bestehenden Hosts“.
- Speicher: `local-path` gegen Longhorn ([dockerminecraft.md](dockerminecraft.md), 4.6 und offene Entscheidung 5).
- **Server-Umzug** zwischen Nodes ([dockerminecraft.md](dockerminecraft.md), 4.8).
- Verhalten bei Ausfall eines und zweier Nodes, Wartung, Backup und Restore.

Was der lokale Test **nicht** zeigt, steht in Abschnitt 8. Die Skripte für Windows und die VMs liegen in [localtest/](localtest/) (Übersicht in Abschnitt 3.9).

---

## 1. Architektur des Testaufbaus

```mermaid
flowchart TB
    subgraph pc["Windows-11-Rechner · VMware Workstation Pro"]
        kubectl["PowerShell · kubectl · helm<br/>Lab-Skripte · Kubeconfig aus cm1"]
        mc["Minecraft-Client<br/>(Java)"]
        restsrv[("rest-server 192.168.50.1:8000<br/>Stellvertreter der Storage Box<br/>nur anhängen")]

        subgraph vmnet["VMware-NAT-Netz VMnet8 · 192.168.50.0/24 · Rechner .1 · Gateway .2"]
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
| Betriebssystem | Windows 11 (64 Bit) | Windows 11 Pro | Home reicht; Pro/Enterprise erlauben, Hyper-V/VBS gezielt abzuschalten (3.0) |
| Virtualisierung | VMware Workstation Pro | aktuelle Version (17.6 oder neuer) | seit November 2024 kostenlos, auch für berufliche Nutzung; Download über ein Broadcom-Konto. Gebraucht werden Snapshots, der Virtual Network Editor und `vmrun.exe` |
| Werkzeuge unter Windows | OpenSSH-Client, winget | | beides in Windows 11 enthalten; kubectl, helm, restic und rest-server installiert das Skript `Install-LabTools.ps1` |
| ISO | Debian 13 (trixie) netinst amd64 | | dieselbe Version wie auf den Hosts |
| Internet | für Paketinstallation, K3s, Images | | |

**VM-Ausstattung:**

| VM | steht für | vCPU | RAM | Platte 1 (System) | Platte 2 (Longhorn) | IP VMware-Netz | IP WireGuard |
|---|---|---|---|---|---|---|---|
| Vorlage `cm-vorlage` | – | 2 | 2 GB | 30 GB | – | 192.168.50.9 | – |
| cm1 | MeckMinecraft | 4 | 8 GB | 40 GB | 40 GB | 192.168.50.11 | 10.10.0.11 |
| cm2 | NC3 | 4 | 8 GB | 40 GB | 60 GB | 192.168.50.12 | 10.10.0.12 |
| cm3 | Codefield | 2 | 4 GB | 30 GB | 20 GB | 192.168.50.13 | 10.10.0.13 |
| cm0 (optional) | dedizierte Control Plane | 2 | 4 GB | 30 GB | – | 192.168.50.10 | 10.10.0.10 |

Die Adressen sind Vorschläge und stehen zentral in `localtest/windows/LabConfig.ps1`; die Skripte setzen CPU, RAM und die zweite Platte beim Klonen selbst. Die WireGuard-Adressen entsprechen dem Schema, das auch für die Produktion festgelegt werden muss ([planning.md](planning.md), M1).

---

## 3. Aufbau Schritt für Schritt

### 3.0 Windows-11-Rechner vorbereiten

1. **VMware Workstation Pro** installieren (Download über das Broadcom-Support-Portal, kostenloses Konto nötig).
2. **Hyper-V und virtualisierungsbasierte Sicherheit (VBS):** VMware läuft auch mit aktiviertem Hyper-V (über die Windows-Hypervisor-Plattform), dann aber merklich langsamer, und die etcd-Messungen (T8) werden verfälscht. Prüfen mit `msinfo32` → „Virtualisierungsbasierte Sicherheit“. Für das Labor sinnvoll, falls vertretbar: in „Windows-Features“ Hyper-V, „VM-Plattform“ und „Windows-Hypervisorplattform“ abwählen sowie unter „Windows-Sicherheit → Gerätesicherheit → Kernisolierung“ die Speicherintegrität ausschalten, dann neu starten. **Das senkt den Schutz des Rechners**; WSL2 und Docker Desktop funktionieren dann nicht mehr. Wer das nicht möchte, testet mit Hyper-V und bewertet T8 entsprechend vorsichtig.
3. **Energieoptionen:** Höchstleistung, Standby im Netzbetrieb aus (sonst schlafen die VMs während langer Tests ein).
4. **Virenscanner:** den VM-Ordner (`C:\VMs\cubbermine`) vom Echtzeitscan ausnehmen, sonst bremst Microsoft Defender jeden Plattenzugriff der VMs.
5. **Repository holen und Skripte freigeben** (PowerShell als normaler Benutzer):

   ```powershell
   git clone https://github.com/cndrbrbr/cubbermine.git C:\src\cubbermine
   cd C:\src\cubbermine\localtest\windows
   Set-ExecutionPolicy -Scope CurrentUser RemoteSigned
   Get-ChildItem ..\ -Recurse -Include *.ps1 | Unblock-File
   ```

   Die Datei `.gitattributes` sorgt dafür, dass die Bash-Skripte für die VMs auch unter Windows LF-Zeilenenden behalten; die Lab-Skripte entfernen zusätzlich jedes `\r`, bevor sie ein Skript in eine VM schicken.
6. **Werkzeuge installieren:** `.\Install-LabTools.ps1`. Es prüft VMware (`vmrun.exe`, `vmware-vdiskmanager.exe`) und den OpenSSH-Client, erzeugt bei Bedarf einen SSH-Schlüssel `%USERPROFILE%\.ssh\id_ed25519` (ohne Passphrase, nur für das Labor), installiert kubectl, helm und restic über winget und lädt `rest-server.exe`. Danach eine neue PowerShell öffnen.
7. **`LabConfig.ps1` anpassen:** VM-Ordner, Pfad für das restic-Ziel und die **K3s-Version** (`K3sVersion`, eine feste Version für alle Nodes).

### 3.1 VMware-Netz

VMware Workstation erlaubt nur **ein NAT-Netz, VMnet8**. Dieses Netz wird für das Labor umgestellt:

1. Virtual Network Editor als Administrator öffnen („Change Settings“), **VMnet8** wählen.
2. Subnetz `192.168.50.0`, Maske `255.255.255.0`, Haken bei „Use local DHCP service“ **entfernen**.
3. „NAT Settings“: Gateway `192.168.50.2` (Standard). Der Windows-Rechner bekommt im VMnet8 die Adresse `192.168.50.1`.
4. Optional, damit Clients aus dem Heimnetz spielen können: unter „NAT Settings → Port Forwarding“ TCP `25565 → 192.168.50.11:25565`.

**Achtung:** Andere VMs, die schon VMnet8 nutzen, bekommen damit ein anderes Netz. Falls das stört: ein Host-only-Netz (z. B. VMnet2, `192.168.50.0/24`, ohne DHCP) für den Cluster und VMnet8 als zweite Netzwerkkarte nur für den Internetzugang. Die Skripte gehen vom einfachen Fall (nur VMnet8) aus.

Prüfen in PowerShell: `Get-NetIPAddress -IPAddress 192.168.50.1` muss den Adapter „VMware Network Adapter VMnet8“ zeigen.

### 3.2 VM-Vorlage und Klone

**Vorlage von Hand anlegen** (einmalig, etwa 20 Minuten):

1. In VMware „Create a New Virtual Machine“: Typ „Debian 12.x 64-bit“ (bzw. die neueste Debian-Auswahl), 2 vCPU, 2 GB RAM, 30 GB Platte als **eine Datei**, Netzwerk **NAT (VMnet8)**, Name und Ordner `C:\VMs\cubbermine\cm-vorlage`.
2. Debian 13 netinst installieren:
   - Netzwerk **manuell** konfigurieren (kein DHCP im VMnet8): IP `192.168.50.9/24`, Gateway und DNS `192.168.50.2`, Hostname `cm-vorlage`.
   - root-Passwort setzen, einen Benutzer `cm` anlegen.
   - Partitionierung: „Geführt – vollständige Festplatte“, **ohne LVM**, alles in einer Partition.
   - Softwareauswahl: nur „SSH-Server“ und „Standard-Systemwerkzeuge“.
3. Den SSH-Schlüssel des Windows-Rechners für root hinterlegen (PowerShell):

   ```powershell
   scp $env:USERPROFILE\.ssh\id_ed25519.pub cm@192.168.50.9:
   ssh -t cm@192.168.50.9 "su -c 'install -d -m 700 /root/.ssh && cat /home/cm/id_ed25519.pub >> /root/.ssh/authorized_keys && chmod 600 /root/.ssh/authorized_keys'"
   ssh root@192.168.50.9 hostname          # muss ohne Passwort gehen
   ```

4. Pakete und Grundeinstellungen (WireGuard, open-iscsi, open-vm-tools, chrony, Swap aus):

   ```powershell
   Get-Content -Raw ..\vm\template-setup.sh | ssh root@192.168.50.9 "tr -d '\r' | bash"
   ssh root@192.168.50.9 poweroff
   ```

**Klone erzeugen:** `.\New-LabVMs.ps1`. Das Skript klont für jede aktivierte VM aus `LabConfig.ps1` einen **vollständigen Klon** mit `vmrun clone`, setzt CPU und RAM in der `.vmx`-Datei, legt die zweite Platte für Longhorn mit `vmware-vdiskmanager` an und hängt sie ein. Danach startet es die Klone **nacheinander**, weil jeder zunächst die IP der Vorlage hat. In jeden Klon schickt es `vm/cm-personalize.sh`; das setzt Hostname, IP, eine neue machine-id und neue SSH-Host-Schlüssel und startet die VM neu.

Danach den Ausgangszustand sichern:

```powershell
.\Lab.ps1 -Action Status
.\Lab.ps1 -Action Save -Snapshot Basis
```

Was die Skripte tun, entspricht diesen Befehlen in der VM (zum Nachvollziehen, falls ein Schritt von Hand nötig ist):

```bash
apt update && apt install -y curl wireguard open-iscsi nfs-common chrony jq rsync open-vm-tools
systemctl enable --now iscsid          # für Longhorn
swapoff -a && sed -i '/ swap / s/^/#/' /etc/fstab   # Kubernetes ohne Swap
hostnamectl set-hostname cm1           # cm2, cm3, cm0
rm /etc/machine-id && systemd-machine-id-setup
rm /etc/ssh/ssh_host_* && dpkg-reconfigure openssh-server
# statische IP in /etc/network/interfaces, z. B. für cm1:
#   address 192.168.50.11/24, gateway 192.168.50.2 (VMware-NAT-Gateway), dns-nameservers 192.168.50.2
```

### 3.3 WireGuard zwischen den VMs

**Mit Skript:** `.\New-LabWireGuard.ps1`. Jede VM erzeugt ihren privaten Schlüssel selbst (er verlässt die VM nicht), das Skript sammelt nur die öffentlichen Schlüssel, schreibt auf jeder VM `/etc/wireguard/wg0.conf` mit allen anderen VMs als Peers, startet `wg-quick@wg0` und prüft jede Verbindung per `ping`. Danach `.\Lab.ps1 -Action Save -Snapshot WireGuard`.

Von Hand: je VM ein Schlüsselpaar (`wg genkey | tee priv | wg pubkey > pub`), dann `/etc/wireguard/wg0.conf` als vollständiges Netz (jede VM kennt die beiden anderen), Beispiel cm1:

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

Vom Windows-Rechner für alle VMs (der Name der Netzwerkkarte kann abweichen, `ip -br link` zeigt ihn):

```powershell
. .\LabCommon.ps1
foreach ($vm in Get-LabVMs) { Invoke-LabSsh $vm.Ip 'tc qdisc replace dev $(ip -o route show default | cut -d'' '' -f5) root netem delay 0.25ms 0.05ms' }
```

Wieder entfernen: dasselbe mit `tc qdisc del dev <Karte> root`. Die Einstellung überlebt keinen Neustart.

### 3.4 K3s – Variante A: drei kombinierte Nodes (Vorschlag)

**Mit Skript:** `.\Install-LabK3s.ps1 -Variant A`. Es installiert mit `vm/k3s-install.sh` cm1 als ersten Server, holt den Token, nimmt cm2 und cm3 als weitere Server auf, holt die Kubeconfig nach `%USERPROFILE%\.kube\cubbermine-lab.yaml` (Adresse `https://192.168.50.11:6443`, Kontext `cubbermine-lab`), wartet auf alle Nodes und setzt Label und Taint für cm3. In jeder neuen PowerShell danach:

```powershell
$env:KUBECONFIG = "$env:USERPROFILE\.kube\cubbermine-lab.yaml"
kubectl get nodes -o wide
```

Die Befehle, die das Skript in den VMs ausführt, von Hand:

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

Zum Umschalten alle VMs auf den Snapshot „WireGuard“ zurücksetzen und K3s neu installieren:

```powershell
.\Lab.ps1 -Action Revert -Snapshot WireGuard
# für Möglichkeit 1 vorher in LabConfig.ps1 cm0 auf Enabled = $true setzen und .\New-LabVMs.ps1 -Name cm0,
# dann .\New-LabWireGuard.ps1 (cm0 braucht ebenfalls wg0)
.\Install-LabK3s.ps1 -Variant B
```

Das Skript nimmt cm0 als einzige Control Plane, falls cm0 aktiviert ist, sonst cm1 (Möglichkeit 2). Von Hand:

- cm0 (bzw. cm1 bei Möglichkeit 2) als einziger Server: `server --node-ip 10.10.0.10 --flannel-iface wg0 --node-taint CriticalAddonsOnly=true:NoExecute` (keine normalen Pods). Für einen einzelnen Server reicht SQLite; zum Vergleich mit Variante A ist `--cluster-init` (etcd mit einem Mitglied) sinnvoller.
- cm1–cm3 als Agents: `curl -sfL https://get.k3s.io | K3S_URL=https://10.10.0.10:6443 K3S_TOKEN=<Token> sh -s - agent --node-ip 10.10.0.1x --flannel-iface wg0`.

### 3.6 Speicher

- **`local-path`** ist bei K3s dabei (StorageClass `local-path`, Standard).
- **Longhorn** zusätzlich, auf Platte 2 jeder VM. Die Platte formatiert und hängt `vm/cm-longhorn-disk.sh` unter `/var/lib/longhorn` ein (nimmt nur eine leere Platte ohne Partitionen):

```powershell
. .\LabCommon.ps1
$script = Get-VmScript 'cm-longhorn-disk.sh'
foreach ($vm in Get-LabVMs | Where-Object DataGB -gt 0) { Invoke-LabSsh $vm.Ip bash -StdIn $script }
```

Dann Longhorn installieren (vom Windows-Rechner, mit gesetztem `KUBECONFIG`):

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

Auf dem Windows-Rechner: `.\Start-LabResticServer.ps1` (läuft im Vordergrund, eigenes Fenster offen lassen). Es legt einmalig eine Firewall-Regel an (Administrator-Abfrage), die Port 8000 nur aus `192.168.50.0/24` und nur für `rest-server.exe` öffnet, und startet `rest-server` auf `192.168.50.1:8000` mit `--append-only`. Repository-Adresse für die Backup-Jobs: `rest:http://192.168.50.1:8000/<name>`. Zum Aufräumen (`restic forget --prune`, Teil von T10) das Skript mit `-AdminMode` starten, dann ohne `--append-only`. Benutzerverwaltung gibt es im Labor nicht (`--no-auth`). Ein CronJob je Server, wie in [architecture.md](architecture.md) beschrieben: `save-off`, `save-all flush`, restic, `save-on`. Die Option „nur anhängen“ wird damit ebenfalls getestet.

### 3.9 Skriptübersicht

| Datei | Läuft auf | Aufgabe |
|---|---|---|
| `localtest/windows/LabConfig.ps1` | Windows | zentrale Einstellungen: Pfade, Adressen, VM-Ausstattung, K3s-Version |
| `localtest/windows/LabCommon.ps1` | Windows | gemeinsame Funktionen (vmrun, ssh, `.vmx` bearbeiten), wird von allen Skripten geladen |
| `localtest/windows/Install-LabTools.ps1` | Windows | VMware prüfen, SSH-Schlüssel, kubectl, helm, restic, rest-server |
| `localtest/windows/New-LabVMs.ps1` | Windows | Klone aus der Vorlage, CPU/RAM/zweite Platte, Personalisierung |
| `localtest/windows/Lab.ps1` | Windows | alle VMs starten, stoppen (auch hart für Ausfalltests), Snapshots anlegen, zurücksetzen, auflisten, löschen |
| `localtest/windows/New-LabWireGuard.ps1` | Windows | WireGuard-Vollvermaschung mit Verbindungstest |
| `localtest/windows/Install-LabK3s.ps1` | Windows | K3s Variante A oder B, Kubeconfig, Label/Taint für cm3 |
| `localtest/windows/Start-LabResticServer.ps1` | Windows | restic-Ziel mit Firewall-Regel |
| `localtest/vm/template-setup.sh` | Vorlage | Pakete und Grundeinstellungen |
| `localtest/vm/cm-personalize.sh` | Klon | Hostname, IP, machine-id, SSH-Host-Schlüssel, Neustart |
| `localtest/vm/k3s-install.sh` | VM | K3s als `first`, `join`, `single` oder `agent` |
| `localtest/vm/cm-longhorn-disk.sh` | VM | zweite Platte für Longhorn einhängen |

**Reihenfolge insgesamt:**

```powershell
cd C:\src\cubbermine\localtest\windows
.\Install-LabTools.ps1                     # 3.0
# VMnet8 umstellen (3.1), Vorlage installieren und template-setup.sh (3.2)
.\New-LabVMs.ps1                           # 3.2
.\Lab.ps1 -Action Save -Snapshot Basis
.\New-LabWireGuard.ps1                     # 3.3
.\Lab.ps1 -Action Save -Snapshot WireGuard
.\Install-LabK3s.ps1 -Variant A            # 3.4
# Longhorn-Platten und Longhorn (3.6), Workloads (3.7), restic-Ziel (3.8)
.\Lab.ps1 -Action Save -Snapshot "Variante A bereit"
```

Die Skripte sind **nicht auf einem Windows-Rechner getestet** (erstellt am 25.12.2026; die Bash-Skripte nur auf Syntax geprüft). Beim ersten Durchlauf mit Fehlern rechnen und die Skripte dann korrigieren.

---

## 4. Testfälle

Vor jedem Test einen **VMware-Snapshot** aller VMs anlegen, danach zurücksetzen, wenn der Test etwas kaputt gemacht hat:

```powershell
.\Lab.ps1 -Action Save   -Snapshot "vor T3"
.\Lab.ps1 -Action Stop   -Name cm2 -Hard      # T3: Ausfall von cm2 (wie Stecker ziehen)
.\Lab.ps1 -Action Revert -Snapshot "vor T3"
```

Snapshots laufender VMs enthalten den Arbeitsspeicher und sind entsprechend groß (bis zu RAM-Größe je VM); nicht mehr benötigte mit `-Action Delete` entfernen.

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
    s0["0 · Windows vorbereiten<br/>Install-LabTools.ps1"] --> s1["1 · VMnet8 umstellen<br/>+ VM-Vorlage"]
    s1 --> s2["2 · New-LabVMs.ps1<br/>Snapshot Basis"]
    s2 --> s3["3 · New-LabWireGuard.ps1<br/>Snapshot WireGuard"]
    s3 --> s4["4 · Install-LabK3s.ps1 -Variant A<br/>Longhorn, Monitoring"]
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

- **Windows als Unterbau:** Windows-Updates, Virenscanner und ein aktiver Hyper-V (3.0) beeinflussen die Messwerte. Während der Lasttests (T8) keine anderen Programme laufen lassen.
- **Alle VMs teilen sich eine physische Platte und CPU.** Last auf einer VM bremst die anderen, was in der Produktion nicht passiert, und eine schnelle lokale NVMe kann besser sein als die Platten der vServer. Die etcd-Werte aus T8 sind daher nur ein Hinweis; die eigentliche Bestätigung muss im K3s-Labor auf den echten Hosts erfolgen (M1).
- **Netz:** Das VMware-Netz ist schneller und zuverlässiger als die Verbindung zwischen den Hosts. `netem` (3.3) nähert die Latenz an, nicht aber Ausfälle beim Provider (z. B. die Störung vom 16.11.2026, [PreNetzwerkmessung.md](PreNetzwerkmessung.md)).
- **Größen:** VMs und Welten sind kleiner als in der Produktion (NC3 mc4 hat 43 GB). Umzugszeiten deshalb je GB messen und hochrechnen.
- **Images und Plugins:** Mit dem Stellvertreter-Image werden Plugins, Plugin-Katalog, jsmn und Forge (NC3 mc1, Typ `custom`) nicht geprüft.
- **Öffentlicher Zugang:** Portweiterleitungen, DNS, TLS-Zertifikate und Firewalls der Hosts sind nicht Teil des lokalen Tests.
