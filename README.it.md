[English](README.md) | [Русский](README.ru.md) | [简体中文](README.zh-CN.md) | [Español](README.es.md) | [Français](README.fr.md) | [العربية](README.ar.md) | **Italiano** | [Deutsch](README.de.md)

# turbo-macos

Due script che rendono una macchina virtuale macOS (VMware + OpenCore, ad esempio [OC4VM](https://github.com/DrDonk/OC4VM)) o un hackintosh OpenCore senza accelerazione GPU il più veloci e leggeri possibile. L'aspetto viene sacrificato in favore della velocità.

- **`mac-turbo.sh`** gira dentro macOS. Fa un backup, disattiva SIP tramite OpenCore, riavvia, ottimizza il sistema dopo il tuo login, si toglie dall'avvio automatico e riavvia di nuovo.
- **`vm-turbo.ps1`** gira sull'host Windows. Regola il file `.vmx` della VM e l'host stesso in base alla CPU e alla RAM che l'host ha davvero.

## Perché

macOS in VMware non riceve l'accelerazione Metal, quindi WindowServer disegna tutto via software, sulla CPU. Liquid Glass, trasparenze, sfocature e animazioni diventano costose, così come le decine di servizi in background che macOS avvia da solo: Siri, Apple Intelligence, analisi di foto e contenuti multimediali, iCloud, telemetria, indicizzazione di Spotlight.

Misurato su una VM (macOS 26.7.2 in VMware Workstation, 4 vCPU, 8 GB di RAM, host Ryzen 7 5700U):

| | prima | dopo |
|---|---|---|
| load average pochi minuti dopo l'avvio | 348 | 0.4 |
| processi in esecuzione | ~500 | ~300 |
| RAM libera | 355 MB | 4.2 GB |

## Avvertenze

- **SIP viene disattivato.** Senza System Integrity Protection, un malware che ottiene i permessi di root può modificare i file di sistema e nascondersi molto meglio. Gli aggiornamenti di macOS arrivano come installer completi (~15 GB) invece che come piccoli delta, e alcune app (Apple Pay, alcune app iOS) possono rifiutarsi di funzionare.
- **`vm-turbo.ps1` aggiunge esclusioni a Windows Defender** per la cartella della VM e per `vmware-vmx.exe`. Defender non analizzerà i file che si trovano lì.
- **Molte funzioni smettono di funzionare** (vedi [Cosa smette di funzionare](#cosa-smette-di-funzionare)).
- Una modifica sbagliata del `config.plist` di OpenCore può rendere la VM non avviabile. **Fai prima un'istantanea della VM.**
- Entrambi gli script salvano ciò che modificano e possono ripristinarlo, ma si tratta di una configurazione non supportata. Usali a tuo rischio.

## Avvio rapido

1. Fai un'istantanea della VM in VMware.
2. Spegni macOS. Sull'host Windows apri PowerShell **come amministratore**:
   ```powershell
   Invoke-WebRequest https://raw.githubusercontent.com/insigmo/turbo-macos/master/vm-turbo.ps1 -OutFile vm-turbo.ps1
   powershell -ExecutionPolicy Bypass -File .\vm-turbo.ps1 -DryRun
   powershell -ExecutionPolicy Bypass -File .\vm-turbo.ps1
   ```
3. Avvia la VM. In macOS apri Terminale:
   ```bash
   curl -fsSL https://raw.githubusercontent.com/insigmo/turbo-macos/master/mac-turbo.sh -o mac-turbo.sh
   sudo bash mac-turbo.sh
   ```
4. Il Mac si riavvia. Effettua di nuovo il login e attendi: una notifica avvisa che l'ottimizzazione è in corso, e al termine il Mac si riavvia ancora una volta.

## mac-turbo.sh

```bash
sudo bash mac-turbo.sh            # avvio: backup, SIP off, riavvio, ottimizzazione, riavvio
bash mac-turbo.sh status          # mostra ciò che vede lo script; non modifica nulla
sudo bash mac-turbo.sh restore    # ripristina tutto dal backup (SIP compreso) e riavvia
```

### Come funziona

1. **Backup** in `~/speedup-backup`: preferenze utente, elenco dei servizi disattivati, impostazioni di alimentazione, stato di Spotlight, archivio degli sfondi, preferenze di Software Update e dei report sugli arresti anomali, una copia del `config.plist` di OpenCore e il valore originale di `csr-active-config`. Un backup esistente non viene mai sovrascritto, quindi il primo conserva sempre lo stato originale.
2. **SIP disattivato.** Trova `EFI/OC/config.plist` (montando le partizioni EFI se serve), imposta `csr-active-config` a `FF0F0000` e aggiunge la chiave a `NVRAM > Delete`, così OpenCore la scrive all'avvio. Poi installa un LaunchDaemon e riavvia.
3. **Dopo il riavvio** il daemon aspetta il tuo login, perché metà delle impostazioni vive nella sessione utente, e poi ottimizza.
4. **Pulizia.** Rimuove il LaunchDaemon e riavvia un'ultima volta.

Se SIP è già disattivato, ottimizza subito e riavvia una sola volta. Se non trova la configurazione di OpenCore (un Mac vero), si ferma e ti dice di eseguire `csrutil disable` da Recovery.

Log: `/var/log/mac-turbo.log`.

### Cosa modifica

| Ambito | Modifica |
|---|---|
| Aspetto | Riduci trasparenza e Riduci movimento attivati, Liquid Glass disattivato (`com.apple.SwiftUI.DisableSolarium`), animazioni di finestre, scorrimento, Quick Look, Dock e Finder disattivate |
| Scrivania | sfondo nero statico, anche per la schermata di inattività (niente video aerei), nessuna icona sulla scrivania, Stage Manager e widget disattivati |
| Servizi utente | 125 launch agent disattivati e scaricati: Siri, Apple Intelligence, analisi di foto e contenuti multimediali, iCloud, Dov'è, Messaggi e FaceTime, Game Center, Tempo di utilizzo, HomeKit, suggerimenti, analisi, interfaccia di Spotlight |
| Servizi di sistema | 24 daemon: report sugli arresti anomali, analisi, spindump, tailspin, log energetico, Dov'è, Game Controller, gestore dei modelli, servizi Neural Engine e Touch ID |
| Spotlight | indicizzazione disattivata su tutti i volumi, indice cancellato |
| Alimentazione | niente stop, standby, Power Nap o riattivazione via rete, immagine di stop rimossa |
| Aggiornamenti | gli aggiornamenti di sicurezza continuano a installarsi, i grandi aggiornamenti di macOS non vengono più scaricati in anticipo in background |

Un agente di login (`~/Library/LaunchAgents/local.speedup.disable-agents.plist`) riapplica l'elenco dei servizi utente a ogni login.

Lasciati intatti di proposito: cattura dello schermo, TCC, appunti, audio, accessibilità e rete (così gli strumenti di desktop remoto continuano a funzionare), Safari, Software Update, il menu del layout di tastiera, FileVault.

### Cosa smette di funzionare

Siri e Apple Intelligence, iCloud e Dov'è, Messaggi e FaceTime, AirDrop e Handoff, sincronizzazione di Calendario e Promemoria, richieste di posizione, sintesi vocale, ricerca Spotlight e Cmd+Spazio (apri le app dal Finder o dal Dock), gli sfondi animati e aerei.

### Ripristino

`sudo bash mac-turbo.sh restore` importa le preferenze salvate, riattiva tutti i servizi che erano attivi prima, riattiva l'indicizzazione di Spotlight, riporta le impostazioni di alimentazione ai valori predefiniti di macOS, ripristina lo sfondo e le preferenze di aggiornamento, riscrive il `csr-active-config` originale in OpenCore e nella NVRAM, rimuove l'avvio automatico e l'agente di login, e riavvia.

## vm-turbo.ps1

Eseguilo in un PowerShell con privilegi di amministratore sull'host Windows, con la VM spenta.

```powershell
.\vm-turbo.ps1 -DryRun            # mostra il piano; non modifica nulla, non serve l'amministratore
.\vm-turbo.ps1                    # applica (prima fa il backup di tutto)
.\vm-turbo.ps1 -NoNvme            # applica, ma lascia il disco di sistema su SATA
.\vm-turbo.ps1 -RemoveStaleVmem   # elimina anche i file di memoria *.vmem rimasti nella cartella della VM
.\vm-turbo.ps1 -Restore           # ripristina il .vmx, il config.ini di VMware, Defender e la combinazione per il risparmio di energia
.\vm-turbo.ps1 -VmxPath C:\VMs\macos\macos.vmx   # sceglie la VM esplicitamente
```

Senza `-VmxPath` prende la prima VM con sistema guest `darwin` dall'elenco delle VM recenti di VMware Workstation.

| Dove | Modifica |
|---|---|
| CPU | vCPU = core fisici − 2 (da 2 a 8), tutti in un socket |
| RAM | mai ridotta; portata a metà della RAM dell'host se è di più, ma non oltre RAM dell'host − 4 GB né 16 GB |
| File di memoria | `mainMem.useNamedFile = FALSE`: la memoria della VM non viene più rispecchiata in un file `.vmem` su disco |
| Overhead di memoria | `MemTrimRate = 0`, `sched.mem.pshare.enable = FALSE` |
| Disco | disco di sistema spostato da SATA a NVMe (da saltare con `-NoNvme`) |
| Defender | cartella della VM e `vmware-vmx.exe` esclusi dalla scansione |
| Alimentazione | combinazione Prestazioni elevate |
| VMware | `prefvmx.minVmMemPct = 100` in `config.ini`: la memoria della VM resta nella RAM dell'host |

Non toccati: la scheda di rete (OC4VM usa `e1000e` di proposito), l'audio, le impostazioni 3D. Forzare l'accelerazione 3D non dà Metal a macOS e può mandare in crash VMware.

Il backup finisce in `vm-turbo-backup\` accanto al `.vmx`. Se macOS non si avvia dopo lo spostamento del disco, esegui `.\vm-turbo.ps1 -Restore`.

`prefvmx.minVmMemPct = 100` tiene tutta la memoria della VM in RAM, quindi su un host con poca RAM VMware può rifiutarsi di avviare una seconda VM contemporaneamente.

## Limitazioni note

- **La cattura dello schermo può mandare in crash WindowServer.** Con il renderer software, un'app che chiede a ScreenCaptureKit un output a 10 bit o YUV fa crashare WindowServer (`The software renderer does not support 10-bit or YUV DisplayStream output`). macOS riavvia allora la sessione e la scrivania lampeggia di bianco. La correzione spetta all'app che cattura lo schermo: richiedere BGRA a 8 bit (`kCVPixelFormatType_32BGRA`).
- WallpaperAgent carica ancora l'estensione degli sfondi aerei (circa 14 MB). Rimuoverla richiederebbe di modificare il volume di sistema sigillato.
- I servizi disattivati restano tali dopo un riavvio solo finché SIP è disattivato.
- Gli elenchi dei servizi sono pensati per macOS 26 Tahoe su x86_64. Su altre versioni alcune etichette potrebbero non esistere; vengono saltate.

## Testato su

macOS 26.7.2 (Tahoe), VMware Workstation su Windows 11, OC4VM 3.0.1, host AMD Ryzen 7 5700U, 16 GB di RAM.

## Licenza

[GPL-3.0](LICENSE)
