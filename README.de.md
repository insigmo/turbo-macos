[English](README.md) | [Русский](README.ru.md) | [简体中文](README.zh-CN.md) | [Español](README.es.md) | [Français](README.fr.md) | [العربية](README.ar.md) | [Italiano](README.it.md) | **Deutsch**

# turbo-macos

Zwei Skripte, die eine macOS-VM (VMware + OpenCore, zum Beispiel [OC4VM](https://github.com/DrDonk/OC4VM)) oder einen OpenCore-Hackintosh ohne GPU-Beschleunigung so schnell und schlank wie möglich machen. Das Aussehen wird der Geschwindigkeit geopfert.

- **`mac-turbo.sh`** läuft in macOS. Es legt ein Backup an, deaktiviert SIP über OpenCore, startet neu, optimiert das System nach deiner Anmeldung, entfernt sich aus dem Autostart und startet noch einmal neu.
- **`vm-turbo.ps1`** läuft auf dem Windows-Host. Es passt die `.vmx`-Datei der VM und den Host selbst an die CPU und den RAM an, die dieser Host tatsächlich hat.

## Warum

macOS in VMware bekommt keine Metal-Beschleunigung, daher zeichnet WindowServer alles in Software auf der CPU. Liquid Glass, Transparenz, Unschärfe und Animationen werden teuer, ebenso die Dutzenden Hintergrunddienste, die macOS von selbst startet: Siri, Apple Intelligence, Foto- und Medienanalyse, iCloud, Telemetrie, Spotlight-Indexierung.

Gemessen auf einer VM (macOS 26.7.2 in VMware Workstation, 4 vCPU, 8 GB RAM, Host mit Ryzen 7 5700U):

| | vorher | nachher |
|---|---|---|
| Load Average wenige Minuten nach dem Start | 348 | 0.4 |
| laufende Prozesse | ~500 | ~300 |
| freier RAM | 355 MB | 4.2 GB |

## Warnungen

- **SIP wird deaktiviert.** Ohne System Integrity Protection kann Schadsoftware mit Root-Rechten Systemdateien verändern und sich viel besser verstecken. macOS-Updates kommen als vollständige Installer (~15 GB) statt als kleine Deltas, und manche Apps (Apple Pay, einige iOS-Apps) verweigern womöglich den Dienst.
- **`vm-turbo.ps1` fügt Ausnahmen zu Windows Defender hinzu** für den VM-Ordner und `vmware-vmx.exe`. Defender prüft die Dateien dort nicht mehr.
- **Viele Funktionen hören auf zu funktionieren** (siehe [Was nicht mehr funktioniert](#was-nicht-mehr-funktioniert)).
- Eine fehlerhafte Änderung an OpenCores `config.plist` kann die VM unbootbar machen. **Erstelle zuerst einen Snapshot der VM.**
- Beide Skripte sichern, was sie ändern, und können es wiederherstellen, aber das ist eine nicht unterstützte Konfiguration. Nutzung auf eigenes Risiko.

## Schnellstart

1. Erstelle in VMware einen Snapshot der VM.
2. Fahre macOS herunter. Öffne auf dem Windows-Host PowerShell **als Administrator**:
   ```powershell
   Invoke-WebRequest https://raw.githubusercontent.com/insigmo/turbo-macos/master/vm-turbo.ps1 -OutFile vm-turbo.ps1
   powershell -ExecutionPolicy Bypass -File .\vm-turbo.ps1 -DryRun
   powershell -ExecutionPolicy Bypass -File .\vm-turbo.ps1
   ```
3. Starte die VM. Öffne in macOS das Terminal:
   ```bash
   curl -fsSL https://raw.githubusercontent.com/insigmo/turbo-macos/master/mac-turbo.sh -o mac-turbo.sh
   sudo bash mac-turbo.sh
   ```
4. Der Mac startet neu. Melde dich wieder an und warte: Eine Mitteilung zeigt an, dass die Optimierung läuft, und danach startet der Mac noch einmal neu.

## mac-turbo.sh

```bash
sudo bash mac-turbo.sh            # Start: Backup, SIP aus, Neustart, Optimierung, Neustart
bash mac-turbo.sh status          # zeigt, was das Skript sieht; ändert nichts
sudo bash mac-turbo.sh restore    # stellt alles aus dem Backup wieder her (auch SIP) und startet neu
```

### Ablauf

1. **Backup** nach `~/speedup-backup`: Benutzereinstellungen, Liste der deaktivierten Dienste, Energieeinstellungen, Spotlight-Status, Hintergrundbild-Speicher, Einstellungen von Software Update und Absturzberichten, eine Kopie von OpenCores `config.plist` und der ursprüngliche Wert von `csr-active-config`. Ein vorhandenes Backup wird nie überschrieben, das erste enthält also immer den Originalzustand.
2. **SIP aus.** Das Skript findet `EFI/OC/config.plist` (und hängt bei Bedarf EFI-Partitionen ein), setzt `csr-active-config` auf `FF0F0000` und fügt den Schlüssel zu `NVRAM > Delete` hinzu, damit OpenCore ihn beim Booten schreibt. Danach installiert es einen LaunchDaemon und startet neu.
3. **Nach dem Neustart** wartet der Daemon, bis du dich anmeldest, weil die Hälfte der Einstellungen in deiner Benutzersitzung liegt, und optimiert dann.
4. **Aufräumen.** Es entfernt den LaunchDaemon und startet ein letztes Mal neu.

Ist SIP schon aus, optimiert es sofort und startet nur einmal neu. Findet es keine OpenCore-Konfiguration (ein echter Mac), bricht es ab und sagt dir, dass du `csrutil disable` in Recovery ausführen sollst.

Protokoll: `/var/log/mac-turbo.log`.

### Was es ändert

| Bereich | Änderung |
|---|---|
| Darstellung | Transparenz reduzieren und Bewegung reduzieren an, Liquid Glass aus (`com.apple.SwiftUI.DisableSolarium`), Animationen von Fenstern, Scrollen, Übersicht, Dock und Finder aus |
| Schreibtisch | statisches schwarzes Hintergrundbild, auch für den Ruhebildschirm (kein Luftaufnahmen-Video), keine Symbole auf dem Schreibtisch, Stage Manager und Widgets aus |
| Benutzerdienste | 125 Launch Agents deaktiviert und entladen: Siri, Apple Intelligence, Foto- und Medienanalyse, iCloud, „Wo ist?“, Nachrichten und FaceTime, Game Center, Bildschirmzeit, HomeKit, Vorschläge, Analysen, Spotlight-Oberfläche |
| Systemdienste | 24 Daemons: Absturzberichte, Analysen, spindump, tailspin, Energieprotokoll, „Wo ist?“, Game Controller, Modellverwaltung, Dienste für Neural Engine und Touch ID |
| Spotlight | Indexierung auf allen Volumes aus, Index gelöscht |
| Energie | kein Ruhezustand, kein Standby, kein Power Nap, kein Wake-on-LAN, Ruhezustandsabbild gelöscht |
| Updates | Sicherheitsupdates werden weiter installiert, große macOS-Updates werden nicht mehr vorab im Hintergrund geladen |

Ein Login-Agent (`~/Library/LaunchAgents/local.speedup.disable-agents.plist`) wendet die Liste der Benutzerdienste bei jeder Anmeldung erneut an.

Absichtlich unverändert: Bildschirmaufnahme, TCC, Zwischenablage, Audio, Bedienungshilfen und Netzwerk (damit Remote-Desktop-Tools weiter funktionieren), Safari, Software Update, das Tastaturlayout-Menü, FileVault.

### Was nicht mehr funktioniert

Siri und Apple Intelligence, iCloud und „Wo ist?“, Nachrichten und FaceTime, AirDrop und Handoff, Synchronisierung von Kalender und Erinnerungen, Standortabfragen, Sprachausgabe, Spotlight-Suche und Cmd+Leertaste (Apps über Finder oder Dock öffnen), animierte Hintergründe und Luftaufnahmen.

### Wiederherstellen

`sudo bash mac-turbo.sh restore` importiert die gesicherten Einstellungen, aktiviert alle Dienste wieder, die vorher aktiv waren, schaltet die Spotlight-Indexierung wieder ein, setzt die Energieeinstellungen auf die macOS-Standardwerte zurück, stellt Hintergrundbild und Update-Einstellungen wieder her, schreibt den ursprünglichen `csr-active-config` zurück in OpenCore und den NVRAM, entfernt Autostart und Login-Agent und startet neu.

## vm-turbo.ps1

Führe es in einer PowerShell mit Administratorrechten auf dem Windows-Host aus, während die VM ausgeschaltet ist.

```powershell
.\vm-turbo.ps1 -DryRun            # zeigt den Plan; ändert nichts, keine Administratorrechte nötig
.\vm-turbo.ps1                    # anwenden (sichert vorher alles)
.\vm-turbo.ps1 -NoNvme            # anwenden, aber die Systemplatte auf SATA lassen
.\vm-turbo.ps1 -RemoveStaleVmem   # zusätzlich übrig gebliebene *.vmem-Speicherdateien im VM-Ordner löschen
.\vm-turbo.ps1 -Restore           # .vmx, VMware-config.ini, Defender und Energiesparplan wiederherstellen
.\vm-turbo.ps1 -VmxPath C:\VMs\macos\macos.vmx   # VM ausdrücklich wählen
```

Ohne `-VmxPath` nimmt es die erste VM mit Gastbetriebssystem `darwin` aus der Liste der zuletzt verwendeten VMs von VMware Workstation.

| Wo | Änderung |
|---|---|
| CPU | vCPUs = physische Kerne − 2 (2 bis 8), alle in einem Sockel |
| RAM | nie verringert; auf die Hälfte des Host-RAM erhöht, falls das mehr ist, aber nicht über Host-RAM − 4 GB oder 16 GB |
| Speicherdatei | `mainMem.useNamedFile = FALSE`: Der VM-Speicher wird nicht mehr in eine `.vmem`-Datei auf der Platte gespiegelt |
| Speicher-Overhead | `MemTrimRate = 0`, `sched.mem.pshare.enable = FALSE` |
| Platte | Systemplatte von SATA auf NVMe verschoben (mit `-NoNvme` überspringen) |
| Defender | VM-Ordner und `vmware-vmx.exe` vom Scan ausgenommen |
| Energie | Energiesparplan Höchstleistung |
| VMware | `prefvmx.minVmMemPct = 100` in `config.ini`: Der VM-Speicher bleibt im Host-RAM |

Nicht angefasst: die Netzwerkkarte (OC4VM nutzt absichtlich `e1000e`), Sound, 3D-Einstellungen. Erzwungene 3D-Beschleunigung gibt macOS kein Metal und kann VMware abstürzen lassen.

Das Backup liegt in `vm-turbo-backup\` neben der `.vmx`. Startet macOS nach dem Verschieben der Platte nicht, führe `.\vm-turbo.ps1 -Restore` aus.

`prefvmx.minVmMemPct = 100` hält den gesamten VM-Speicher im RAM, daher kann VMware auf einem Host mit wenig RAM den gleichzeitigen Start einer zweiten VM verweigern.

## Bekannte Einschränkungen

- **Bildschirmaufnahme kann WindowServer abstürzen lassen.** Mit dem Software-Renderer bringt eine App, die bei ScreenCaptureKit 10-Bit- oder YUV-Ausgabe anfordert, WindowServer zum Absturz (`The software renderer does not support 10-bit or YUV DisplayStream output`). macOS startet dann die Sitzung neu, und der Schreibtisch blitzt weiß auf. Die Lösung gehört in die aufnehmende App: 8-Bit-BGRA anfordern (`kCVPixelFormatType_32BGRA`).
- WallpaperAgent lädt die Erweiterung für Luftaufnahmen-Hintergründe weiterhin (etwa 14 MB). Sie zu entfernen, würde Änderungen am versiegelten Systemvolume erfordern.
- Deaktivierte Dienste bleiben nach einem Neustart nur deaktiviert, solange SIP aus ist.
- Die Dienstlisten sind auf macOS 26 Tahoe auf x86_64 abgestimmt. Unter anderen Versionen fehlen eventuell einige Labels; sie werden übersprungen.

## Getestet mit

macOS 26.7.2 (Tahoe), VMware Workstation unter Windows 11, OC4VM 3.0.1, Host AMD Ryzen 7 5700U, 16 GB RAM.

## Lizenz

[GPL-3.0](LICENSE)
