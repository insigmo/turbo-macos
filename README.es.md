[English](README.md) | [Русский](README.ru.md) | [简体中文](README.zh-CN.md) | **Español** | [Français](README.fr.md) | [العربية](README.ar.md) | [Italiano](README.it.md) | [Deutsch](README.de.md)

# turbo-macos

Dos scripts que hacen que una máquina virtual con macOS (VMware + OpenCore, por ejemplo [OC4VM](https://github.com/DrDonk/OC4VM)) o un hackintosh con OpenCore sin aceleración por GPU sea lo más rápido y ligero posible. Se sacrifica el aspecto a cambio de velocidad.

- **`mac-turbo.sh`** se ejecuta dentro de macOS. Hace una copia de seguridad, desactiva SIP a través de OpenCore, reinicia, optimiza el sistema cuando inicias sesión, se quita del arranque automático y reinicia otra vez.
- **`vm-turbo.ps1`** se ejecuta en el host Windows. Ajusta el archivo `.vmx` de la VM y el propio host según la CPU y la RAM que ese host tiene realmente.

## Por qué

macOS en VMware no recibe aceleración Metal, así que WindowServer dibuja todo por software, en la CPU. Liquid Glass, la transparencia, el desenfoque y las animaciones salen caros, igual que las decenas de servicios en segundo plano que macOS arranca por su cuenta: Siri, Apple Intelligence, análisis de fotos y multimedia, iCloud, telemetría, indexación de Spotlight.

Medido en una VM (macOS 26.7.2 en VMware Workstation, 4 vCPU, 8 GB de RAM, host con Ryzen 7 5700U):

| | antes | después |
|---|---|---|
| load average unos minutos después del arranque | 348 | 0.4 |
| procesos en ejecución | ~500 | ~300 |
| RAM libre | 355 MB | 4.2 GB |

## Advertencias

- **SIP se desactiva.** Sin System Integrity Protection, un malware que obtenga root puede modificar archivos del sistema y esconderse mucho mejor. Las actualizaciones de macOS llegan como instaladores completos (~15 GB) en lugar de pequeños deltas, y algunas apps (Apple Pay, algunas apps de iOS) pueden negarse a funcionar.
- **`vm-turbo.ps1` añade exclusiones a Windows Defender** para la carpeta de la VM y `vmware-vmx.exe`. Defender no analizará los archivos de ahí.
- **Muchas funciones dejan de funcionar** (ver [Qué deja de funcionar](#qué-deja-de-funcionar)).
- Una edición incorrecta del `config.plist` de OpenCore puede dejar la VM sin arrancar. **Haz antes una instantánea de la VM.**
- Ambos scripts guardan copia de lo que cambian y pueden restaurarlo, pero es una configuración sin soporte. Úsalos bajo tu propia responsabilidad.

## Inicio rápido

1. Haz una instantánea de la VM en VMware.
2. Apaga macOS. En el host Windows, abre PowerShell **como administrador**:
   ```powershell
   Invoke-WebRequest https://raw.githubusercontent.com/insigmo/turbo-macos/master/vm-turbo.ps1 -OutFile vm-turbo.ps1
   powershell -ExecutionPolicy Bypass -File .\vm-turbo.ps1 -DryRun
   powershell -ExecutionPolicy Bypass -File .\vm-turbo.ps1
   ```
3. Arranca la VM. En macOS, abre Terminal:
   ```bash
   curl -fsSL https://raw.githubusercontent.com/insigmo/turbo-macos/master/mac-turbo.sh -o mac-turbo.sh
   sudo bash mac-turbo.sh
   ```
4. El Mac se reinicia. Vuelve a iniciar sesión y espera: una notificación indica que la optimización está en marcha, y el Mac se reinicia una vez más al terminar.

## mac-turbo.sh

```bash
sudo bash mac-turbo.sh            # inicio: copia, SIP off, reinicio, optimización, reinicio
bash mac-turbo.sh status          # muestra lo que ve el script; no cambia nada
sudo bash mac-turbo.sh restore    # restaura todo desde la copia (SIP incluido) y reinicia
```

### Cómo funciona

1. **Copia de seguridad** en `~/speedup-backup`: preferencias del usuario, lista de servicios desactivados, ajustes de energía, estado de Spotlight, almacén de fondos de pantalla, preferencias de Software Update y del informe de fallos, una copia del `config.plist` de OpenCore y el valor original de `csr-active-config`. Una copia existente nunca se sobrescribe, así que la primera siempre guarda el estado original.
2. **SIP desactivado.** Busca `EFI/OC/config.plist` (montando particiones EFI si hace falta), pone `csr-active-config` a `FF0F0000` y añade la clave a `NVRAM > Delete` para que OpenCore la escriba al arrancar. Después instala un LaunchDaemon y reinicia.
3. **Tras el reinicio**, el daemon espera a que inicies sesión, porque la mitad de los ajustes viven en tu sesión de usuario, y entonces optimiza.
4. **Limpieza.** Elimina el LaunchDaemon y reinicia por última vez.

Si SIP ya está desactivado, optimiza de inmediato y reinicia una sola vez. Si no encuentra la configuración de OpenCore (un Mac real), se detiene y te indica que ejecutes `csrutil disable` desde Recovery.

Registro: `/var/log/mac-turbo.log`.

### Qué cambia

| Área | Cambio |
|---|---|
| Aspecto | Reducir transparencia y Reducir movimiento activados, Liquid Glass desactivado (`com.apple.SwiftUI.DisableSolarium`), animaciones de ventanas, desplazamiento, Vista rápida, Dock y Finder desactivadas |
| Escritorio | fondo negro estático, también para la pantalla en reposo (sin vídeo aéreo), sin iconos en el escritorio, Stage Manager y widgets desactivados |
| Servicios de usuario | 125 launch agents desactivados y descargados: Siri, Apple Intelligence, análisis de fotos y multimedia, iCloud, Buscar, Mensajes y FaceTime, Game Center, Tiempo de uso, HomeKit, sugerencias, analíticas, interfaz de Spotlight |
| Servicios del sistema | 24 daemons: informes de fallos, analíticas, spindump, tailspin, registro de energía, Buscar, Game Controller, gestor de modelos, servicios de Neural Engine y Touch ID |
| Spotlight | indexación desactivada en todos los volúmenes, índice borrado |
| Energía | sin reposo, standby, Power Nap ni activación por red, imagen de reposo eliminada |
| Actualizaciones | las actualizaciones de seguridad se siguen instalando, las grandes actualizaciones de macOS ya no se descargan de antemano en segundo plano |

Un agente de inicio de sesión (`~/Library/LaunchAgents/local.speedup.disable-agents.plist`) vuelve a aplicar la lista de servicios de usuario en cada inicio de sesión.

Se dejan intactos a propósito: captura de pantalla, TCC, portapapeles, audio, accesibilidad y red (para que las herramientas de escritorio remoto sigan funcionando), Safari, Software Update, el menú de distribución de teclado, FileVault.

### Qué deja de funcionar

Siri y Apple Intelligence, iCloud y Buscar, Mensajes y FaceTime, AirDrop y Handoff, sincronización de Calendario y Recordatorios, solicitudes de ubicación, texto a voz, búsqueda de Spotlight y Cmd+Espacio (abre las apps desde el Finder o el Dock), los fondos animados y aéreos.

### Restaurar

`sudo bash mac-turbo.sh restore` importa las preferencias guardadas, vuelve a activar todos los servicios que estaban activos, reactiva la indexación de Spotlight, devuelve los ajustes de energía a los valores por defecto de macOS, restaura el fondo de pantalla y las preferencias de actualización, vuelve a escribir el `csr-active-config` original en OpenCore y en la NVRAM, elimina el arranque automático y el agente de inicio de sesión, y reinicia.

## vm-turbo.ps1

Ejecútalo en un PowerShell con privilegios de administrador en el host Windows, con la VM apagada.

```powershell
.\vm-turbo.ps1 -DryRun            # muestra el plan; no cambia nada, no requiere administrador
.\vm-turbo.ps1                    # aplica (primero hace copia de todo)
.\vm-turbo.ps1 -NoNvme            # aplica, pero deja el disco del sistema en SATA
.\vm-turbo.ps1 -RemoveStaleVmem   # además borra los archivos de memoria *.vmem sobrantes en la carpeta de la VM
.\vm-turbo.ps1 -Restore           # restaura el .vmx, el config.ini de VMware, Defender y el plan de energía
.\vm-turbo.ps1 -VmxPath C:\VMs\macos\macos.vmx   # elige la VM explícitamente
```

Sin `-VmxPath`, toma la primera VM con sistema invitado `darwin` de la lista de VMs recientes de VMware Workstation.

| Dónde | Cambio |
|---|---|
| CPU | vCPU = núcleos físicos − 2 (de 2 a 8), todos en un socket |
| RAM | nunca se reduce; se sube a la mitad de la RAM del host si es mayor, pero no por encima de RAM del host − 4 GB ni de 16 GB |
| Archivo de memoria | `mainMem.useNamedFile = FALSE`: la memoria de la VM ya no se refleja en un archivo `.vmem` en disco |
| Sobrecarga de memoria | `MemTrimRate = 0`, `sched.mem.pshare.enable = FALSE` |
| Disco | disco del sistema movido de SATA a NVMe (omitir con `-NoNvme`) |
| Defender | la carpeta de la VM y `vmware-vmx.exe` excluidos del análisis |
| Energía | plan de energía Alto rendimiento |
| VMware | `prefvmx.minVmMemPct = 100` en `config.ini`: la memoria de la VM se queda en la RAM del host |

No se toca: la tarjeta de red (OC4VM usa `e1000e` a propósito), el sonido, los ajustes 3D. Forzar la aceleración 3D no le da Metal a macOS y puede hacer que VMware se cuelgue.

La copia se guarda en `vm-turbo-backup\` junto al `.vmx`. Si macOS no arranca después de mover el disco, ejecuta `.\vm-turbo.ps1 -Restore`.

`prefvmx.minVmMemPct = 100` mantiene toda la memoria de la VM en RAM, así que en un host con poca RAM VMware puede negarse a arrancar una segunda VM al mismo tiempo.

## Limitaciones conocidas

- **La captura de pantalla puede tumbar WindowServer.** Con el renderizador por software, una app que pide a ScreenCaptureKit salida de 10 bits o YUV hace caer WindowServer (`The software renderer does not support 10-bit or YUV DisplayStream output`). macOS reinicia entonces la sesión y el escritorio parpadea en blanco. La solución corresponde a la app que captura: pedir BGRA de 8 bits (`kCVPixelFormatType_32BGRA`).
- WallpaperAgent sigue cargando la extensión de fondos aéreos (unos 14 MB). Quitarla exigiría modificar el volumen del sistema sellado.
- Los servicios desactivados siguen así tras reiniciar solo mientras SIP está desactivado.
- Las listas de servicios están pensadas para macOS 26 Tahoe en x86_64. En otras versiones algunas etiquetas pueden no existir; se omiten.

## Probado en

macOS 26.7.2 (Tahoe), VMware Workstation en Windows 11, OC4VM 3.0.1, host AMD Ryzen 7 5700U, 16 GB de RAM.

## Licencia

[GPL-3.0](LICENSE)
