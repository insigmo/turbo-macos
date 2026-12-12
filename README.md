**English** | [Русский](README.ru.md) | [简体中文](README.zh-CN.md) | [Español](README.es.md) | [Français](README.fr.md) | [العربية](README.ar.md) | [Italiano](README.it.md) | [Deutsch](README.de.md)

# turbo-macos

Two scripts that make a macOS virtual machine (VMware + OpenCore, for example [OC4VM](https://github.com/DrDonk/OC4VM)) or an OpenCore hackintosh without GPU acceleration as fast and light as possible. Looks are sacrificed for speed.

- **`mac-turbo.sh`** runs inside macOS. It backs everything up, disables SIP through OpenCore, reboots, tunes the system after you log in, removes itself from autostart, and reboots again.
- **`vm-turbo.ps1`** runs on the Windows host. It tunes the VM's `.vmx` file and the host for the CPU and RAM that host actually has.

## Why

A macOS VM on VMware gets no Metal acceleration, so WindowServer draws everything in software, on the CPU. Liquid Glass, transparency, blur and animations become expensive, and so do the dozens of background services macOS starts on its own: Siri, Apple Intelligence, photo and media analysis, iCloud, telemetry, Spotlight indexing.

Measured on one VM (macOS 26.7.2 in VMware Workstation, 4 vCPU, 8 GB RAM, Ryzen 7 5700U host):

| | before | after |
|---|---|---|
| load average a few minutes after boot | 348 | 0.4 |
| running processes | ~500 | ~300 |
| free RAM | 355 MB | 4.2 GB |

## Warnings

- **SIP gets disabled.** Without System Integrity Protection, malware that gains root can modify system files and hide much better. macOS updates arrive as full installers (~15 GB) instead of small deltas, and some apps (Apple Pay, some iOS apps) may refuse to run.
- **`vm-turbo.ps1` adds Windows Defender exclusions** for the VM folder and `vmware-vmx.exe`. Defender will not scan files there.
- **Many features stop working** (see [What stops working](#what-stops-working)).
- A wrong edit of OpenCore's `config.plist` can leave the VM unbootable. **Take a VM snapshot first.**
- Both scripts back up what they change and can restore it, but this is an unsupported setup. Use at your own risk.

## Quick start

1. Take a snapshot of the VM in VMware.
2. Shut macOS down. On the Windows host, open PowerShell **as administrator**:
   ```powershell
   Invoke-WebRequest https://raw.githubusercontent.com/insigmo/turbo-macos/master/vm-turbo.ps1 -OutFile vm-turbo.ps1
   powershell -ExecutionPolicy Bypass -File .\vm-turbo.ps1 -DryRun
   powershell -ExecutionPolicy Bypass -File .\vm-turbo.ps1
   ```
3. Start the VM. In macOS, open Terminal:
   ```bash
   curl -fsSL https://raw.githubusercontent.com/insigmo/turbo-macos/master/mac-turbo.sh -o mac-turbo.sh
   sudo bash mac-turbo.sh
   ```
4. The Mac reboots. Log in again and wait: a notification says the optimization is running, and the Mac reboots once more when it is done.

## mac-turbo.sh

```bash
sudo bash mac-turbo.sh            # start: backup, SIP off, reboot, optimize, reboot
bash mac-turbo.sh status          # show what the script sees; changes nothing
sudo bash mac-turbo.sh restore    # restore everything from the backup (SIP too) and reboot
```

### How it runs

1. **Backup** to `~/speedup-backup`: user preferences, the list of disabled services, power settings, Spotlight state, wallpaper store, Software Update and crash reporter preferences, a copy of OpenCore's `config.plist` and the original `csr-active-config` value. An existing backup is never overwritten, so the first one always holds the original state.
2. **SIP off.** It finds `EFI/OC/config.plist` (mounting EFI partitions if needed), sets `csr-active-config` to `FF0F0000` and adds the key to `NVRAM > Delete`, so OpenCore writes it at boot. Then it installs a LaunchDaemon and reboots.
3. **After the reboot** the daemon waits until you log in, because half of the settings live in your user session, and then optimizes.
4. **Cleanup.** It removes the LaunchDaemon and reboots one last time.

If SIP is already off, it optimizes right away and reboots once. If no OpenCore config is found (a real Mac), it stops and tells you to run `csrutil disable` from Recovery.

Progress log: `/var/log/mac-turbo.log`.

### What it changes

| Area | Change |
|---|---|
| Visuals | Reduce Transparency and Reduce Motion on, Liquid Glass off (`com.apple.SwiftUI.DisableSolarium`), window, scroll, Quick Look, Dock and Finder animations off |
| Desktop | static black wallpaper, also for the idle screen (no aerial video), no desktop icons, Stage Manager and widgets off |
| User services | 125 launch agents disabled and unloaded: Siri, Apple Intelligence, photo and media analysis, iCloud, Find My, Messages and FaceTime, Game Center, Screen Time, HomeKit, suggestions, analytics, Spotlight UI |
| System services | 24 daemons: crash reporting, analytics, spindump, tailspin, power logging, Find My, Game Controller, model manager, Neural Engine and Touch ID services |
| Spotlight | indexing off on all volumes, index erased |
| Power | no sleep, standby, Power Nap or wake-on-LAN, sleep image removed |
| Updates | security updates still install, large macOS updates are no longer pre-downloaded in the background |

A login agent (`~/Library/LaunchAgents/local.speedup.disable-agents.plist`) re-applies the user service list at every login.

Deliberately left alone: screen capture, TCC, clipboard, audio, accessibility and networking (so remote-desktop tools keep working), Safari, Software Update, the keyboard layout menu, FileVault.

### What stops working

Siri and Apple Intelligence, iCloud and Find My, Messages and FaceTime, AirDrop and Handoff, Calendar and Reminders sync, location prompts, text-to-speech, Spotlight search and Cmd+Space (open apps from Finder or the Dock), the animated and aerial wallpapers.

### Restore

`sudo bash mac-turbo.sh restore` imports the saved preferences, re-enables every service that was enabled before, turns Spotlight indexing back on, sets power settings back to macOS defaults, restores the wallpaper and the update preferences, writes the original `csr-active-config` back into OpenCore and NVRAM, removes the autostart and the login agent, and reboots.

## vm-turbo.ps1

Run it in an elevated PowerShell on the Windows host, with the VM powered off.

```powershell
.\vm-turbo.ps1 -DryRun            # show the plan; changes nothing, no admin needed
.\vm-turbo.ps1                    # apply (backs everything up first)
.\vm-turbo.ps1 -NoNvme            # apply, but keep the system disk on SATA
.\vm-turbo.ps1 -RemoveStaleVmem   # also delete leftover *.vmem memory files in the VM folder
.\vm-turbo.ps1 -Restore           # put back the .vmx, VMware config.ini, Defender and power plan
.\vm-turbo.ps1 -VmxPath C:\VMs\macos\macos.vmx   # pick the VM explicitly
```

Without `-VmxPath`, it takes the first VM with a `darwin` guest OS from VMware Workstation's list of recent VMs.

| Where | Change |
|---|---|
| CPU | vCPUs = physical cores − 2 (2 to 8), all in one socket |
| RAM | never lowered; raised to half of host RAM if that is more, but not above host RAM − 4 GB or 16 GB |
| Memory file | `mainMem.useNamedFile = FALSE`: VM memory is no longer mirrored to a `.vmem` file on disk |
| Memory overhead | `MemTrimRate = 0`, `sched.mem.pshare.enable = FALSE` |
| Disk | system disk moved from SATA to NVMe (skip with `-NoNvme`) |
| Defender | the VM folder and `vmware-vmx.exe` excluded from scanning |
| Power | High performance power plan |
| VMware | `prefvmx.minVmMemPct = 100` in `config.ini`: VM memory stays in host RAM |

Not touched: the network card (OC4VM uses `e1000e` on purpose), sound, 3D settings. Forcing 3D acceleration does not give macOS Metal and can crash VMware.

The backup goes to `vm-turbo-backup\` next to the `.vmx`. If macOS does not boot after the disk move, run `.\vm-turbo.ps1 -Restore`.

`prefvmx.minVmMemPct = 100` keeps all VM memory in RAM, so on a host with little RAM VMware may refuse to start a second VM at the same time.

## Known limitations

- **Screen capture can crash WindowServer.** With the software renderer, an app that asks ScreenCaptureKit for 10-bit or YUV output crashes WindowServer (`The software renderer does not support 10-bit or YUV DisplayStream output`). macOS then restarts the session and the desktop flashes white. The fix belongs in the capturing app: request 8-bit BGRA (`kCVPixelFormatType_32BGRA`).
- The aerial wallpaper extension is still loaded by WallpaperAgent (about 14 MB). Removing it would require modifying the sealed system volume.
- Disabled services stay disabled across reboots only while SIP is off.
- The service lists are tuned for macOS 26 Tahoe on x86_64. On other versions some labels may not exist; they are skipped.

## Tested on

macOS 26.7.2 (Tahoe), VMware Workstation on Windows 11, OC4VM 3.0.1, host AMD Ryzen 7 5700U, 16 GB RAM.

## License

[GPL-3.0](LICENSE)
