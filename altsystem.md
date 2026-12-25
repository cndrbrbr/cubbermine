# Cubbermine – Beschreibung des Altsystems

**Stand:** 25.12.2026, erhoben direkt auf den drei Hosts (laufende Container, Compose-Projekte, Volumes, Timer, Firewall, offene Ports, Backup-Läufe); enthält die Sofortmaßnahmen vom 16.11.2026 ([planning.md](planning.md), Abschnitt S), die Offsite-Kopie der Backups ([backups.md](backups.md)) und die Änderungen seit dem 18.11.2026 (NC3 mc6/mc7, Bedrock-Zugang über Geyser, Umstieg auf Minecraft 26.4/26.4.1). Vorheriger Stand: 17.11.2026. Dieses Dokument beschreibt das **heute produktiv laufende System auf Docker-Compose-Basis**, das durch Cubbermine abgelöst werden soll. Zielarchitektur: [architecture.md](architecture.md); Analyse der Minecraft-Images: [dockerminecraft.md](dockerminecraft.md); Websites und Dienste: [websites-monitoring.md](websites-monitoring.md).

---

## 1. Überblick

Drei einzeln betriebene virtuelle Server beim selben Provider (netcup; erkennbar an Hostnamen und DNS-Server), jeweils mit Debian 13 und Docker. Es gibt **keinen Cluster und kein gemeinsames privates Netz**: Jeder Host betreibt seine Container mit eigenen Docker-Compose-Projekten und einem eigenen Caddy als HTTPS-Einstieg. Verbindungen zwischen den Hosts laufen über die öffentlichen IP-Adressen (Monitoring, Backups, Verwaltung per SSH).

| Host | Öffentliche IPv4 | Rolle | Hauptdomains |
|---|---|---|---|
| **MeckMinecraft** | `185.170.113.136` | Minecraft-Netzwerk mit BungeeCord und Lobby (Java und Bedrock), Homepage, Monitoring-Zentrale | `meckminecraft.de` |
| **NC3** | `2.56.99.112` | Minecraft-Server mc1–mc7 einzeln erreichbar (Standalone), Backup-Tresor aller Hosts, weitere Webdienste | `cndrbrbr.de`, `*.cndrbrbr.de` |
| **Codefield** | `89.58.11.96` | JavaScript-Workshop-Server mit Webseiten, orbita2core (gestoppt) | `codefield.de` |

Netzqualität zwischen den Hosts (gemessen 14.–16.11.2026, [PreNetzwerkmessung.md](PreNetzwerkmessung.md)): ein Router dazwischen, RTT rund 0,5 ms, 1 Gbit/s je Host, Pfad-MTU 1500.

**Externe Dienste**, von denen das System abhängt:

| Dienst | Wofür |
|---|---|
| Hetzner Storage Box BX21 (Helsinki) | verschlüsselte Offsite-Kopie des Backup-Tresors (restic), seit 16.11.2026; Details in [backups.md](backups.md) |
| Let's Encrypt | TLS-Zertifikate der drei Caddy-Instanzen |
| Discord (Webhook) | Alarme aus Grafana, SSH-Login-Meldungen |
| SMTP des Providers | Login-Codes und Einladungen der Adminpanels |
| GitHub | Repositories aller Komponenten; Images werden heute noch auf den Hosts gebaut |
| DNS | Wildcard-Einträge `*.meckminecraft.de` → MeckMinecraft, `*.cndrbrbr.de` → NC3 |

### 1.1 Gesamtarchitektur

```mermaid
flowchart TB
    players["Minecraft-Clients (Java)"]
    bedrock["Bedrock-Clients"]
    browser["Browser"]
    filezilla["Schüler · FileZilla"]
    discord["Discord"]

    subgraph meck["MeckMinecraft · 185.170.113.136 · 8 vCPU · 16 GB"]
        mcaddy["Caddy :80/:443<br/>meckminecraft.de · admin. · grafana.<br/>karte-inigresso. · karte-campus."]
        mhome["Homepage + Statusseite<br/>statisch, von Caddy ausgeliefert"]
        bungee["BungeeCord :25565<br/>Geyser + Floodgate :19132/:19133"]
        lobby["Lobby"]
        mmc["mc1–mc5<br/>Spigot · SSH :2221–2225"]
        madmin["Adminpanel"]
        prom["Prometheus v3.11.0<br/>nur lokal"]
        graf["Grafana 12.4.2<br/>nur lokal"]
    end

    subgraph nc3["NC3 · 2.56.99.112 · 10 vCPU · 24 GB · 1,5 TB"]
        ncaddy["omasys-caddy :80/:443<br/>cndrbrbr.de · ai. · admin. · kookie. · karte."]
        nmc["mc1–mc7 Standalone<br/>:25565–25571 · SSH :2221–2227<br/>mc1 = Forge"]
        nadmin["Adminpanel"]
        omasys["Omasys<br/>nur lokal"]
        nq["NonameQuiz<br/>Web · KI-Proxy · Ollama 0.35.0"]
        kookie["Kookie"]
        vault[("mineback-Tresor<br/>/var/lib/mineback · 155 GB")]
        bhttp["nginx :8088<br/>Backups für restore"]
        offsite["restic<br/>mineback-offsite 03:30"]
    end

    subgraph cf["Codefield · 89.58.11.96 · 4 vCPU · 10 GB"]
        ccaddy["caddy-proxy :80/:443<br/>codefield.de · javascript. · upload. · karte."]
        cspigot["Workshop-Spigot :25565<br/>jsmn-Upload · BlueMap"]
        chome["Homepage · IDE"]
        o2c["orbita2core<br/>gestoppt"]
    end

    subgraph hz["Hetzner · Helsinki"]
        box[("Storage Box BX21<br/>restic-mineback · verschlüsselt")]
    end

    players --> bungee --> lobby
    bedrock --> bungee
    bungee --> mmc
    players --> nmc
    players --> cspigot
    browser --> mcaddy
    browser --> ncaddy
    browser --> ccaddy
    mcaddy --> mhome
    mcaddy --> madmin
    mcaddy -->|"/api/prometheus"| prom
    mcaddy --> graf
    ncaddy --> nadmin
    ncaddy --> omasys
    ncaddy --> nq
    ncaddy --> kookie
    ccaddy --> chome
    ccaddy --> cspigot
    filezilla -->|"SFTP"| mmc
    filezilla -->|"SFTP"| nmc
    madmin -->|"SSH + RCON"| mmc
    nadmin -->|"SSH + RCON"| nmc
    prom -.->|":9940 · :9100"| mmc
    prom -.->|":9941–9947 · :9100"| nmc
    prom -.->|":9940 · :9100"| cspigot
    graf --> prom
    graf --> discord
    meck -.->|"mineback 02:15 · SSH"| vault
    cf -.->|"mineback 02:15 · SSH"| vault
    nmc -.->|"mineback lokal"| vault
    vault --> bhttp
    vault --> offsite
    offsite -->|"SSH · nur anhängen"| box
```

---

## 2. Hosts im Detail

Gemeinsam auf allen drei Hosts: Debian GNU/Linux 13 (trixie), Kernel 6.12.113, Docker 29.9.1 mit Compose 5.6.0, OpenSSH auf Port 22, `prometheus-node-exporter` auf Port 9100 (Basic Auth), mineback-Agent als systemd-Timer (täglich 02:15), SSH-Login-Benachrichtigung an Discord. Eine Host-Firewall gibt es nicht (INPUT-Policy `ACCEPT`); einzelne Regeln stehen in der Docker-Kette `DOCKER-USER`. Diese Kette sieht den Zielport **nach** der Portweiterleitung, also den Port im Container: Eine Regel für Port 9940 erfasst damit alle Metrik-Ports eines Hosts (9940–9947 außen), weil jeder Minecraft-Container seine Metriken intern auf 9940 anbietet.

### 2.1 MeckMinecraft (`185.170.113.136`)

**Hardware:** 8 vCPU (QEMU), 16 GB RAM (davon ca. 11 GB belegt), 157 GB Platte (44 % belegt, 65 GB).

| Compose-Projekt (Pfad) | Container | Image | Öffentliche Ports |
|---|---|---|---|
| `minecrafthostingserver` (`/root/minecraftHostingServer`, Branch `main`, + Override) | `bungee` | eigenes Image (BungeeCord, OpenJDK 21) | 25565; Bedrock 19132/tcp+udp, 19133/udp (seit 28.11.2026) |
| | `lobby` | eigenes Spigot-Image | 9940 (Metriken) |
| | `mc1`–`mc5` | eigenes Spigot-Image | SSH 2221–2225, Metriken 9941–9945 |
| | `adminpanel` | eigenes Image (Python 3.12) | – (über Caddy) |
| `minecraftdash` (`/root/mcDashProject/minecraftDash`) | `caddy` | `caddy:2-alpine` | 80, 443 |
| | `prometheus` | `prom/prometheus:v3.11.0` | 9090 nur lokal (`127.0.0.1`); öffentlich nur `/api/prometheus/` über Caddy |
| | `grafana` | `grafana/grafana:12.4.2` | 3000 nur lokal; öffentlich über Caddy `https://grafana.meckminecraft.de` |

**Minecraft-Server** (Version laut `/server/.version`, Titel = MOTD):

| Container | Spigot | Inhalt | Besonderheiten |
|---|---|---|---|
| `bungee` | BungeeCord Build 2119 (26.4.1-Unterstützung) | Proxy | Geyser 2.12.1 + Floodgate 2.2.5 für Bedrock-Spieler (RakNet UDP 19132, NetherNet: Signalisierung TCP 19132, WebRTC UDP 19133), MeckLobby-bungee (`/lobby`). Die Jar von Build 2119 wurde per `docker cp` in den Container kopiert; das Image enthält noch die alte Jar |
| `lobby` | 26.3 | MeckMinecraft Lobby (MeckHub-Figuren, Spiele-Plattform) | BlueMap Schulcampus → `karte-campus.meckminecraft.de` (seit 14.12.2026), Multiverse, ViaVersion + ViaBackwards |
| `mc1` | 26.4 | WorldMystery Survival | ViaVersion + ViaBackwards |
| `mc2` | 26.4 | Inigresso (+ Correctness) | BlueMap → `karte-inigresso.meckminecraft.de` |
| `mc3` | 26.4 | JavaScript Workshop 1 | flache Welt, neu angelegt 18.12.2026; jsmn 26.4 per Katalog-Patch im Container |
| `mc4` | 26.3 | JavaScript Workshop 2 | jsmn |
| `mc5` | 26.3 | MeckTown | Multiverse, CoreProtect, BlockWatch, ViaVersion von Hand |

**Konfiguration außerhalb von Git:** `minecraftDash/secrets/node-exporter-password` (node_exporter-Passwort für Prometheus), `grafana/provisioning/alerting/contactpoints.yaml` (Discord-Webhook, `skip-worktree`).

**Volumes (Größe):** `lobby_data` 1,5 GB, `mc1_data` 1,3 GB, `mc2_data` **8,4 GB** (Inigresso mit BlueMap-Kacheln), `mc3_data` 910 MB, `mc4_data` 400 MB, `mc5_data` 2,0 GB, `bungee_data` 140 MB, `adminpanel_data` 2,5 MB, `grafana-data` 51 MB, Caddy-Zertifikate. `prometheus-data` 790 MB (benannt seit 16.11.2026). Dazu rund 25 anonyme Volumes (Reste früherer Container, u. a. das frühere anonyme Prometheus-Volume mit 1,1 GB, dessen Daten ins benannte Volume kopiert wurden).

**Zeitgesteuert:** root-Cron stündlich `update-server-names.py` (schreibt Servernamen/MOTD für die Homepage-Karten), mineback-Agent 02:15.

**Firewall:** `DOCKER-USER`: Container-Port 9940 von außen (eth0) gesperrt, damit sind alle Metrik-Ports 9940–9945 von außen zu; Prometheus fragt sie lokal ab.

### 2.2 NC3 (`2.56.99.112`)

**Hardware:** 10 vCPU (AMD EPYC-Rome), 24 GB RAM (ca. 18 GB belegt), 1,5 TB Platte (31 % belegt, 436 GB, davon 155 GB mineback-Tresor; vor dem ersten prune am 18.11.2026 77–79 %, weil alte Sicherungen nie gelöscht wurden).

| Compose-Projekt (Pfad) | Container | Image | Öffentliche Ports |
|---|---|---|---|
| `minecrafthostingserver` (`/root/hostMC/minecraftHostingServer`, Branch `local-nc3`, + Override + `special-cases/mc1-forge`) | `mc1` (Forge, Typ `custom`) | eigenes Spigot-Image | Minecraft 25565, Voice-Chat **24454/udp**, SSH 2221, Metriken 9941 |
| | `mc2`–`mc5` | eigenes Spigot-Image | Minecraft 25566–25569, SSH 2222–2225, Metriken 9942–9945 |
| | `mc6`, `mc7` (seit 27./29.11.2026, von Hand ergänzt) | eigenes Spigot-Image | Minecraft 25570–25571, SSH 2226–2227, Metriken 9946–9947 |
| | `adminpanel` | eigenes Image | – (über omasys-caddy) |
| `omasys` (`/root/omasys/omasys`) | `omasys-caddy` | `caddy:2-alpine` | 80, 443 (HTTPS-Einstieg für **alle** Dienste auf NC3) |
| | `omasys` | eigenes Image (Node-App) | 3000 nur lokal (`127.0.0.1`, über `.env` seit 16.11.2026) |
| `nonamequiz` (`/root/nonamequiz-deploy`) | `nonamequiz-web` | `nginx:alpine` (Dateien direkt aus `/root/nonamequiz`) | – |
| | `nonamequiz-ai-proxy` | eigenes Image | – |
| | `nonamequiz-ollama` | `ollama/ollama:0.35.0` (mistral, nur CPU, max. 6 Kerne / 8 GB) | – |
| `kookie` (`/root/kookie/deploy`) | `kookie-web` | `nginx:alpine` | – |

Alle Webdienste hängen am Netz `omasys_default`, damit `omasys-caddy` sie erreicht; `mc4` und `mc5` ebenfalls (für die BlueMaps).

**Minecraft-Server:**

| Container | Version | Inhalt | Besonderheiten |
|---|---|---|---|
| `mc1` | Forge 1.20.1 (Typ `custom`) | Lifesteal-Server eines Schülers | Simple Voice Chat (24454/udp); Version nie ändern |
| `mc2` | Spigot 26.3 | Build Contest (KAG Minecraft-AG) | BuildContest-Plugin, Verbindungsdrosselung aus (Schulklassen hinter einer NAT-Adresse) |
| `mc3` | Spigot 26.3 | OnyxCraft | |
| `mc4` | Spigot 26.3 | SoftSurvival | BlueMap → `karte-softsurvival.cndrbrbr.de`, AxCalendar (Adventskalender) |
| `mc5` | Spigot 26.3 | The Ehle's World | BlueMap → `karte.cndrbrbr.de` |
| `mc6` | Spigot **26.4.1** | VaPvP | ViaVersion + ViaBackwards |
| `mc7` | Spigot **26.4.1** | RoboFortress-Testserver | flache Welt, ViaVersion + ViaBackwards |

`mc2`–`mc5` haben ViaVersion, damit auch 26.4-Clients beitreten können. `mc6` und `mc7` sind von Hand in die erzeugte `docker-compose.yml`, die Override-Datei, `servers.json` und die Skriptlisten eingetragen; ein erneutes `setup.sh` mit fünf Servern würde sie wieder entfernen.

**Volumes (Größe):** `mc1_data` 1,8 GB, `mc2_data` 430 MB, `mc3_data` 1,5 GB, `mc4_data` **43 GB** (SoftSurvival), `mc5_data` 4,3 GB, `mc6_data` 560 MB, `mc7_data` 540 MB, `adminpanel_data` 0,4 MB, `omasys_omasys_data` 1,2 GB, `nonamequiz_ollama` 4,4 GB, Caddy. **Ungenutzte Altbestände** (unverändert seit November): `minecraft_mcsrv25` 69 GB, `minecraft_run` 17 GB, `minecraft_mcserver` 138 MB, `mcbuild25_*` 118 MB, `minecrafthostingserver_lobby_data` 223 MB und `_bungee_data` 26 MB (NC3 läuft ohne BungeeCord), mehrere anonyme Volumes; außerdem Verzeichnisse `/root/hostMC/backup` (21 GB) und `backup2` (18 GB).

**Außerhalb von Docker:**

| Dienst | Aufgabe |
|---|---|
| mineback-Tresor `/var/lib/mineback` (155 GB; 141 GB nach dem ersten prune am 18.11.2026) | nimmt die verschlüsselten Backups **aller drei Hosts** an (Benutzer `mc-backup` per SSH) |
| nginx auf Port **8088** | liefert `/var/lib/mineback/public` aus; daraus holt der `restore`-Befehl der Minecraft-Container seine Backups (`BACKUP_URL`) |
| `mineback-freshness.timer` | schreibt Alter des letzten Backups als Metrik für node_exporter (Textfile-Collector) |
| `mineback-offsite.timer` (täglich 03:30) und `/usr/local/sbin/mineback-offsite` | verschlüsselte Kopie von `store/` mit restic auf die Hetzner Storage Box; SSH-Schlüssel `/root/.ssh/storagebox_ed25519` darf dort nur anhängen; Zugangsdatei und Passwort in `/root/.config/restic/`; Metriken in `mineback_offsite.prom`. Erstlauf (~830 GB) am 17.11.2026 um 04:07 abgeschlossen; die täglichen Läufe dauern seitdem etwa 10 Minuten (zuletzt 25.12.2026, 03:39, erfolgreich). Vor jedem Lauf sammelt `/usr/local/sbin/mineback-offsite-collect` Zugangsdateien von NC3 und MeckMinecraft nach `/var/lib/mineback-offsite-extra` (nur root), die mitgesichert werden |
| `kookie-import.timer` | vierteljährlicher Rezept-Import (1. Jan/Apr/Jul/Okt, 03:40) über `deploy/kookie-update.sh` |
| Kookie-Daten `/var/lib/kookie` (12 MB), Kochbuch-PDF `/root/BienesKochbuch.pdf` | Daten für `kookie-web` |

**Firewall:** `DOCKER-USER` → Kette `MC-METRICS`: Container-Port 9940 nur von MeckMinecraft (`185.170.113.136`), sonst gesperrt; das gilt für alle Metrik-Ports 9941–9947, also auch mc6/mc7; geladen von `mc-firewall.service` (`/root/hostMC/fw.sh`).

**Konfiguration außerhalb von Git:** `/root/omasys/omasys/.env` (Domain, Port nur lokal, Zugangsdaten; seit 16.11.2026), `/root/nonamequiz-deploy/` (kein Repository, `proxy.env` mit Zugangstoken), `keys/`, `secrets/` und `.env` von minecraftHostingServer.

### 2.3 Codefield (`89.58.11.96`)

**Hardware:** 4 vCPU (QEMU), 10 GB RAM (ca. 2 GB belegt), 235 GB Platte (27 % belegt).

| Compose-Projekt (Pfad) | Container | Image | Öffentliche Ports |
|---|---|---|---|
| `caddy-proxy` (`/root/caddy-proxy`) | `caddy-proxy-caddy-1` | `caddy:2-alpine` | 80, 443, 35581–35583, 35591–35593 (orbita2core) |
| `javascriptminecraftworkshopserver` (`/root/javascriptMinecraftWorkshopServer`, mit `docker-compose.proxy.yml`) | `…-spigot-1` | eigenes Spigot-Image (Spigot **26.4.1** seit 25.12.2026, vorher 26.4 ab 12.12.2026) | Minecraft 25565, Metriken 9940; jsmn-Upload 25580 und BlueMap 8100 nur über Caddy |
| | `…-homepage-1` | eigenes Image (`nginx:trixie`, `envsubst`) | – |
| | `…-webscriptcraft-1` | eigenes Image (`nginx:trixie`) | – |
| `testo2c` (`/root/testo2c`) | orbita2core-Knoten und Sim-Agenten | eigene Images | **zurzeit gestoppt** |

**Volumes (Größe):** `minecraft_data` 6,4 GB (mit Welt-Sicherungen vor den Versionswechseln), `testo2c_node1-data` … `node3-data` je 7,3 GB, Caddy-Volumes (auch ungenutzte des eingebauten Caddy des Workshop-Projekts und von testo2c).

**Zeitgesteuert:** mineback-Agent 02:15.

**Plugins im Workshop-Server:** aus dem Image jsmn 1.1.0, CaveCompass 0.10.1 und geomaptools 4.37 (jeweils Build `-mc26.4`), PrometheusExporter; von Hand im Volume BlueMap 5.31, WorldEdit 7.4.6, WorldGuard 7.0.21, ProtectionStones 2.10.6, GroupManager, BlockWatch 0.3.2, MeckLobby, ViaVersion 5.13.3-SNAPSHOT + ViaBackwards 5.13.2 (seit 25.12.2026). Das Image hat **keinen Plugin-Katalog**; von Hand abgelegte Plugins bleiben bei Neustarts erhalten. Die Spigot-Version ist seit 25.12.2026 ein eigenes Build-Argument (`SPIGOT_VERSION=26.4.1`), getrennt von `MC_VERSION=26.4`, nach dem die Plugin-Releases ausgewählt werden.

**Hinweise:** Der Workshop-Server hat kein RCON; Konsolenbefehle nur über `docker attach`. Er wird **nicht** mit `start_production.sh` gestartet (das würde einen zweiten Caddy auf 80/443 starten), sondern mit `docker compose -f docker-compose.yml -f docker-compose.proxy.yml up -d` und Umgebungsvariablen für Domain, IDE- und Upload-Adresse. Port 9940 ist noch nicht durch eine Firewallregel geschützt; die Regel ist vorbereitet (`/root/fw-metrics.sh`, Unit `mc-firewall.service`), aber noch nicht aktiviert.

---

## 3. Technischer Aufbau der Bausteine

### 3.1 Minecraft-Server (minecraftHostingServer)

Repository [minecraftHostingServer](https://github.com/cndrbrbr/minecraftHostingServer), auf MeckMinecraft (Branch `main`) und NC3 (Branch `local-nc3`) eingesetzt. Die Compose-Datei wird von `setup.sh` erzeugt; hostspezifische Einstellungen stehen in `docker-compose.override.yml` (auf NC3 über `COMPOSE_FILE` in `.env` geladen).

- **Ein Image für alle Server:** Debian trixie-slim mit GraalVM CE 25 (für die JavaScript-Engine von script4kids), BuildTools, Plugin-Katalog (alle freigegebenen Plugins je Minecraft-Version) und SSH-Server.
- **Spigot wird zur Laufzeit gebaut** (beim ersten Start einer Version, 5–10 Minuten) und als Jar auf dem Volume abgelegt; die Version je Server steht in `/server/.version` und wird mit `/mc-version.sh` gesetzt. Seit Dezember 2026 laufen **drei Versionen nebeneinander:**

  | Version | Server |
  |---|---|
  | 26.3 | MeckMinecraft lobby, mc4, mc5; NC3 mc2–mc5 |
  | 26.4 | MeckMinecraft mc1–mc3 (hinter BungeeCord) |
  | 26.4.1 | NC3 mc6, mc7; Codefield (seit 25.12.2026) |

  26.4.1-Clients scheitern an direkt erreichbaren 26.4-Servern beim Schlüsselaustausch der Anmeldung („Signature mismatch“ → „Protocol error“), auch mit ViaVersion; deshalb laufen die direkt erreichbaren 26.4-Server seit 25.12.2026 auf 26.4.1. Hinter BungeeCord gibt es keinen solchen Schlüsselaustausch mit dem Backend.
- **ViaVersion/ViaBackwards:** ViaVersion 5.13.3-SNAPSHOT (Entwicklungsstand mit Korrektur des Schlüsselaustauschs) und ViaBackwards 5.13.2 auf den 26.4/26.4.1-Servern; ViaVersion auch auf den 26.3-Servern. Auf Katalog-Servern wurde der Snapshot direkt im Container in den Katalog eingetragen (`/plugin-catalog/`), das geht beim Neuerstellen des Containers verloren, bis das Image mit dem geänderten Repository-Katalog neu gebaut wird.
- **Plugin-Katalog:** Bei jedem Start installiert `mc-plugins.sh sync` die Standard- und gesperrten Plugins und tauscht Katalog-Plugins aus, wenn sich ihre Variante ändert oder die Datei fehlt. Ein von Hand ersetztes Katalog-Plugin wird beim nächsten Start auf die Katalogversion zurückgesetzt; Plugins außerhalb des Katalogs bleiben unberührt.
- **Prozessmodell:** Bash-Entrypoint als PID 1 startet sshd und Java in einer Neustart-Schleife; „gestoppt“ heißt: Java aus, Container läuft weiter (Markerdatei `.stopped`).
- **Daten je Server** in einem eigenen Volume: `/server/data/cfg`, `/server/data/plugins`, `/server/data/worlds`, daneben Jar, Logs, `whitelist.json`, `ops.json`, SSH-Hostschlüssel, RCON-Passwort.
- **Zwei Servertypen:** `spigot` (verwaltet) und `custom` (eigene Server-Software mit `start.sh`, z. B. Forge auf NC3 mc1 mit Simple Voice Chat).
- **Modi:** MeckMinecraft im **BungeeCord-Modus** (alle Spieler über Port 25565, Server intern, `online-mode=false` hinter dem Proxy, Lobby nur für Admins verwaltbar); NC3 im **Standalone-Modus** (jeder Server mit eigenem Port, `online-mode=true`).
- Ausführliche Analyse: [dockerminecraft.md](dockerminecraft.md), Abschnitt 1.

### 3.2 Verwaltung: Adminpanel und FileZilla

- **Adminpanel** (je eine Instanz auf MeckMinecraft und NC3, `admin.meckminecraft.de` bzw. `admin.cndrbrbr.de`): Anmeldung mit E-Mail, Passwort und Code per E-Mail; Rollen Schüler (nur eigener Server) und Lehrkraft (alle Server). Funktionen: Start/Stopp/Neustart, Plugins aus dem Katalog installieren, eigene Plugins hochladen, Whitelist und Operator-Rechte, `server.properties` bearbeiten, Server zuweisen/freigeben, Aktionsprotokoll. Kein Restore von Backups in der Oberfläche.
- Das Adminpanel hat **keinen Docker-Socket**. Es steuert die Server über SSH mit den Schlüsseln des jeweiligen Servers (Benutzer `mc-ctrl`, Befehle über `mc-dispatch.sh`) und über RCON im Container. Mails gehen über SMTP des Providers.
- **FileZilla:** SFTP je Server (Benutzer `mc-sftp`, chroot auf den eigenen Server), Ports 2221–2225 auf beiden Hosts. **PuTTY wird nicht mehr genutzt**; der `mc-ctrl`-Zugang dient nur noch dem Adminpanel.
- Schlüssel liegen je Host in `keys/` neben der Compose-Datei, nicht im Repository.

### 3.3 Websites und HTTPS

Je Host ein Caddy mit Let's-Encrypt-Zertifikaten:

| Host | Caddy | Domains → Ziel |
|---|---|---|
| MeckMinecraft | `caddy` (minecraftDash) | `meckminecraft.de` → statische Homepage + `/api/prometheus/*` → Prometheus; `admin.meckminecraft.de` → Adminpanel; `grafana.meckminecraft.de` → Grafana (seit 16.11.2026); `karte-inigresso.meckminecraft.de` → BlueMap `mc2:8100`; `karte-campus.meckminecraft.de` → BlueMap `lobby:8100` (seit 14.12.2026) |
| NC3 | `omasys-caddy` | `cndrbrbr.de` → Omasys; `ai.cndrbrbr.de` → NonameQuiz; `admin.cndrbrbr.de` → Adminpanel; `kookie.cndrbrbr.de` → Kookie (Basic Auth); `karte.cndrbrbr.de` → BlueMap `mc5:8100`; `karte-softsurvival.cndrbrbr.de` → BlueMap `mc4:8100` |
| Codefield | `caddy-proxy` (`admin off`) | `codefield.de`, `www.codefield.de` → Workshop-Homepage; `javascript.codefield.de` → IDE; `upload.codefield.de` → `spigot:25580`; `karte.codefield.de` → BlueMap `spigot:8100`; `o2c.codefield.de:35581–35583/35591–35593` → orbita2core |

Mehrere Caddy-Blöcke wurden von Hand ergänzt und werden beim erneuten Ausführen der jeweiligen `setup.sh` überschrieben (MeckMinecraft). DNS: `*.cndrbrbr.de` als Wildcard auf NC3.

### 3.4 Monitoring und Benachrichtigung

- **Prometheus** (MeckMinecraft, alle 15 s): Job `minecraft` mit statischer Zielliste (Codefield :9940, MeckMinecraft :9940–9945, NC3 :9941–9947; Labels `server_name`, `local_name`) und Job `node` (node_exporter :9100 der drei Hosts, Label `machine`). Die Minecraft-Metriken liefert das Plugin PrometheusExporter in jedem Server (bei Forge: Mod + `metrics-adapter.py`).
- **Grafana** (MeckMinecraft, `https://grafana.meckminecraft.de`): Dashboard `minecraft.json`, Alert-Regeln (Server, Backups) mit Discord-Webhook, alles als Provisioning-Dateien.
- Prometheus und Grafana sind seit 16.11.2026 nur noch lokal bzw. über Caddy erreichbar; das node_exporter-Passwort liest Prometheus aus einer Datei außerhalb von Git.
- **Öffentliche Statusseite** `meckminecraft.de/server.html` fragt Prometheus direkt aus dem Browser ab; Karten-Titel (MOTD) aus `homepage/servers.json`, stündlich aktualisiert. Dazu seit 28.11.2026 die Serverübersicht `servermap.html`.
- **SSH-Logins** auf allen Hosts werden an Discord gemeldet.

### 3.5 Backups (mineback)

Repository [mineback](https://github.com/cndrbrbr/mineback).

- **Agent** auf jedem Host (`mineback-agent.timer`, täglich 02:15): sichert die Minecraft-Server (MeckMinecraft mc1–mc5, Lobby und Proxy; NC3 mc1–mc7, mc6/mc7 seit 25.12.2026; Codefield den Workshop-Server), verschlüsselt mit `age` und überträgt per SSH an den Tresor.
- **Lücken (Stand 25.12.2026):**
  - ~~NC3 mc6 und mc7 werden nicht gesichert~~ – behoben 25.12.2026: in `MINEBACK_SERVERS` in `/etc/mineback/agent.env` ergänzt (Sicherung `agent.env.bak-20261225`), erster Stand beider Server am 25.12.2026 von Hand erstellt, vollständig und im Katalog.
  - **NC3 mc1 (Forge)** scheitert jede Nacht beim Packen von `cfg`, `plugins` und `worlds`: mineback liest diese aus `/server/data/…`, ein Server vom Typ `custom` hat aber kein `/server/data` (Welt in `/server/world`, Mods in `/server/mods`, Konfiguration in `/server/config`); der letzte vollständige Stand (mit `manifest.json`) ist vom **25.09.2026**.
  - ~~MeckMinecraft bungee scheitert jede Nacht~~ – behoben 25.12.2026: Dem Container fehlte `zip`, mit dem mineback die Proxy-Konfiguration packt. `zip` wurde im laufenden Container nachinstalliert, ein Flottenlauf von Hand war vollständig erfolgreich. Im `bungee/Dockerfile` auf dem Host ist `zip` ergänzt (noch nicht eingecheckt); bis zum Neubau des Images geht `zip` beim Neuerstellen des Containers verloren. Letzter vollständiger Stand vorher: 24.09.2026.
  - Die abgebrochenen Läufe hinterlassen je Nacht ein Verzeichnis ohne `manifest.json` (zusammen rund 95 je Server, bei mc1 1,3 GB), das prune nicht erfasst.
  - Deshalb endet `mineback-agent.service` auf NC3 täglich mit Status `failed`, obwohl die übrigen Server gesichert werden; auf MeckMinecraft (seit 25.12.2026) und Codefield läuft er fehlerfrei.
- **Tresor** auf NC3 (`/var/lib/mineback`, 155 GB): `store/<host>/servers|fleets`, Katalog `catalog.sqlite`, öffentlich lesbare Sicht `public/` über nginx :8088 für den `restore`-Befehl der Container.
- **Aufbewahrung** laut `mineback.toml` (seit 18.11.2026): `keep_last = 1`, `keep_daily = 7`, `keep_weekly = 4` (etwa 11 Stände je Server); dauerhaft behalten werden Backups mit den Gründen `pre-restore`, `pre-version`, `workshop-final`. Gelöscht wird täglich um 03:00 durch `mineback-prune.timer` (`mineback vault prune --yes`). Bis 18.11.2026 lief prune nie (ohne `--yes` nur Probelauf), deshalb hatten sich 814 Sicherungen (858 GiB) angesammelt; der erste Lauf hat 575 davon gelöscht (718 GB frei). Nicht im Katalog erfasste Sicherungen (Folge des Fehlers „vault reindex failed“: NC3 mc1, Meck bungee, rund 15 bei Codefield) werden von prune nicht erfasst und bleiben liegen.
- **Offsite-Kopie** (seit 16.11.2026): `mineback-offsite` auf NC3 sichert `store/` täglich um 03:30 mit restic auf die Hetzner Storage Box in Helsinki. Verschlüsselt beim Absender, 25 MB/s, niedrige Priorität; der Zugang von NC3 darf nur anhängen (getestet: Löschen → `403 Forbidden`). Der Erstlauf mit rund 830 GB ist am 17.11.2026 abgeschlossen; seitdem werden nur noch Änderungen übertragen. Konzept und Anleitung: [backups.md](backups.md).
- **Überwachung:** `mineback-freshness` (NC3) liefert das Alter des letzten Backups an Prometheus; Grafana alarmiert per Discord. Für die Offsite-Kopie schreibt `mineback-offsite` eigene Metriken (`mineback_offsite_*`); seit 18.11.2026 alarmiert Grafana (MeckMinecraft, `rules-server.yaml`) per Discord über `srv-offsite-old` (letzte erfolgreiche Kopie älter als 36 h), `srv-offsite-collect` (Zugangsdateien nicht vollständig eingesammelt) und `srv-offsite-missing` (Metrik fehlt, obwohl NC3 erreichbar ist).
- Zusätzlich das ältere `backup.sh` von minecraftHostingServer (ZIP von `cfg`/`plugins`/`worlds`) und manuelle Sicherungen in `/root/hostMC/backup*`.

### 3.6 Weitere Dienste (NC3, Codefield)

| Dienst | Aufbau |
|---|---|
| Omasys | Node-App mit Datenverzeichnis `/data` im Volume, Zugang über PIN/Passwort/JWT aus `.env`; ihr Caddy ist zugleich Einstieg für alle NC3-Domains |
| NonameQuiz | statische Web-App (nginx, direkt aus dem Git-Checkout), KI-Proxy mit Zugangstoken, Ollama mit Modell mistral auf der CPU (`OLLAMA_KEEP_ALIVE=30m`, `NUM_PARALLEL=1`, `MAX_QUEUE=4`) |
| Kookie | statische Rezept-Website (nginx) mit Daten aus `/var/lib/kookie/data`, Basic Auth im Caddy; Import-Container (`kookie-importer`, `kookie-kochbuch`) nur beim vierteljährlichen Lauf |
| orbita2core (testo2c) | drei Orbital-Knoten (HTTP :8080, je 7,3 GB Daten) und drei Sim-Agenten (:9200); zurzeit gestoppt |

---

## 4. Port-Übersicht (öffentlich)

| Port | MeckMinecraft | NC3 | Codefield |
|---|---|---|---|
| 22/tcp | SSH (Admin) | SSH (Admin, mineback-Tresor) | SSH (Admin) |
| 80, 443/tcp | Caddy | omasys-caddy | caddy-proxy |
| 2221–2225/tcp | SFTP mc1–mc5 | SFTP mc1–mc5 | – |
| 2226–2227/tcp | – | SFTP mc6, mc7 | – |
| 3000/tcp | nur lokal (Grafana, seit 16.11.2026) | nur lokal (Omasys, seit 16.11.2026) | – |
| 8088/tcp | – | nginx (Backups für `restore`) | – |
| 9090/tcp | nur lokal (Prometheus, seit 16.11.2026) | – | – |
| 9100/tcp | node_exporter (Basic Auth) | node_exporter (Basic Auth) | node_exporter (Basic Auth) |
| 9940–9947/tcp | Metriken 9940–9945 (von außen gesperrt) | Metriken 9941–9947 (nur von MeckMinecraft) | Metriken 9940 (noch offen; Regel vorbereitet) |
| 19132/tcp+udp, 19133/udp | Bedrock über Geyser (BungeeCord) | – | – |
| 24454/udp | – | Voice-Chat mc1 (Forge) | – |
| 25565/tcp | BungeeCord | mc1 | Workshop-Server |
| 25566–25571/tcp | – | mc2–mc7 | – |
| 35581–35583, 35591–35593/tcp | – | – | orbita2core über Caddy (Dienste gestoppt) |

---

## 5. Repositories und Konfigurationsorte

| Repository | Host / Pfad | Besonderheiten |
|---|---|---|
| minecraftHostingServer | MeckMinecraft `/root/minecraftHostingServer` (`main`, lokaler Commit `29c1a66` nicht gepusht, dazu nicht eingecheckte Änderungen an `bungee/`), NC3 `/root/hostMC/minecraftHostingServer` (`local-nc3`, `d077588`) | erzeugte `docker-compose.yml` lokal geändert (NC3: mc6/mc7 von Hand); Override-Datei, `.env`, `keys/`, `secrets/` nur auf dem Host; Images seit dem Via-Snapshot nicht neu gebaut, offene Neubauten in `TODO.md` |
| minecraftDash (öffentlich) | MeckMinecraft `/root/mcDashProject/minecraftDash` | seit 16.11.2026 eingecheckt (zuletzt `a9c110d`, 14.12.2026); `secrets/` und `*.bak-*` per `.gitignore` ausgeschlossen; Push nur über NC3 (dort liegt der GitHub-Schlüssel) |
| javascriptMinecraftWorkshopServer | Codefield `/root/javascriptMinecraftWorkshopServer` (`main`, `af402d1`) | Start mit Proxy-Override, keine `.env`; eine nicht eingecheckte Änderung an `docker-compose.yml` |
| caddy-proxy | Codefield `/root/caddy-proxy` | |
| testo2c (orbita2core) | Codefield `/root/testo2c` | |
| omasys | NC3 `/root/omasys/omasys` | Caddyfile mit von Hand ergänzten Blöcken für alle NC3-Domains; `.env` nur auf dem Host |
| nonamequiz (+ Deploy-Ordner) | NC3 `/root/nonamequiz`, `/root/nonamequiz-deploy` | Live-Checkout wird direkt ausgeliefert (lokale Änderung `ai-service.js` mit Token, nie einchecken); Deploy-Ordner ist kein Repository |
| kookie | NC3 `/root/kookie` | privates Repository |
| mineback | NC3 `/root/mineback`; Konfiguration `/etc/mineback/` auf allen Hosts | Offsite-Skript `mineback-offsite` liegt bisher nur auf NC3 (später als mineback-Feature T9) |

---

## 6. Schwachstellen und Befunde

| Bereich | Befund |
|---|---|
| Sicherheit | ~~Prometheus (:9090), Grafana (:3000) und Omasys (:3000) direkt per HTTP öffentlich~~ – behoben 16.11.2026; offen: `/api/prometheus/` vollständig offen, keine Host-Firewall, Metrik-Port 9940 auf Codefield offen (Regel vorbereitet), Passwort des Storage-Box-Hauptkontos muss geändert werden |
| Backups | ~~NC3 mc6/mc7 nicht gesichert~~ – behoben 25.12.2026; NC3 mc1 (Forge, Typ `custom` ohne `/server/data`) scheitert jede Nacht, letzter vollständiger Stand vom 25.09.2026; der Agent-Dienst auf NC3 meldet deshalb täglich `failed` und verdeckt so neue Fehler. ~~MeckMinecraft bungee~~ – behoben 25.12.2026 (`zip` fehlte im Container). Der Tresor aller drei Hosts liegt auf NC3. **Offsite-Kopie seit 16.11.2026 eingerichtet** (restic auf Hetzner Storage Box, nur anhängen); seit dem 17.11.2026 liegt eine vollständige Kopie an einem anderen Ort. Im Tresor 7 tägliche und 4 wöchentliche Stände plus markierte Sonderstände (prune täglich 03:00 seit 18.11.2026). Offen: Admin-Zugang zum Aufräumen, Box-Snapshots, Restore-Test ([backups.md](backups.md)) |
| Speicher | NC3-Platte zu 31 % belegt (vor dem ersten prune am 18.11.2026: 79 %); rund 86 GB in ungenutzten alten Volumes und 39 GB in manuellen Backup-Ordnern (beides unverändert); MeckMinecraft 44 % (November 35 %), vor allem durch `mc2_data` mit 8,4 GB |
| Daten | ~~Prometheus nur mit anonymem Volume; Images ohne feste Version~~ – behoben 16.11.2026 (benanntes Volume; Prometheus v3.11.0, Grafana 12.4.2, Ollama 0.35.0) |
| Nachvollziehbarkeit | lokale, nicht eingecheckte Änderungen (generierte Compose-Dateien, Caddyfiles; minecraftDash am 16.11.2026 eingecheckt); von Hand ergänzte Konfigurationsblöcke, die bei `setup.sh` verloren gehen; mehrere Einstellungen nur in Dateien auf den Hosts. `.env` und `keys/` von minecraftHostingServer sichert mineback verschlüsselt mit (`hostconf-secrets.age`); Omasys-`.env`, NonameQuiz-Deploy-Dateien (inkl. `proxy.env`), `minecraftDash/secrets/` und den Grafana-Contact-Point sammelt seit 17.11.2026 `mineback-offsite-collect` vor jedem Offsite-Lauf ein; sie liegen damit nur in der Offsite-Kopie, nicht im Tresor. Das restic-Passwort wird bewusst nicht gesichert (muss offline liegen) |
| Versionen | drei Spigot-Versionen nebeneinander (26.3, 26.4, 26.4.1); ViaVersion als Entwicklungsstand (5.13.3-SNAPSHOT), bis 5.13.3 erscheint; Katalog-Änderungen und die neue BungeeCord-Jar stecken nur in den laufenden Containern und gehen beim Neuerstellen verloren, solange die Images nicht neu gebaut sind; Plugins von Drittanbietern (WorldEdit, Multiverse, CoreProtect u. a.) sind auf 26.4 nur teilweise geprüft |
| Betrieb | Spigot-Build zur Laufzeit (lange Erststarts); von Hand ergänzte Server (NC3 mc6/mc7) außerhalb von `setup.sh`; BungeeCord löst Backend-Adressen nur beim Start auf (nach Neuanlage der Server `bungee` neu starten); kein gemeinsames Netz, jede Querverbindung über öffentliche IPs; Verwaltung je Host getrennt (zwei Adminpanels, drei Caddy-Konfigurationen) |
| Verfügbarkeit | jeder Dienst hängt an genau einem Host; bei Ausfall eines Hosts sind dessen Server und Websites weg, bei NC3 zusätzlich der Backup-Tresor |

Die Befunde fließen in die Planung ein ([planning.md](planning.md): Sofortmaßnahmen im Bestand, M2 Archiv und Monitoring, M4 Migration).
