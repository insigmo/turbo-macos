[English](README.md) | [Русский](README.ru.md) | [简体中文](README.zh-CN.md) | [Español](README.es.md) | **Français** | [العربية](README.ar.md) | [Italiano](README.it.md) | [Deutsch](README.de.md)

# turbo-macos

Deux scripts qui rendent une machine virtuelle macOS (VMware + OpenCore, par exemple [OC4VM](https://github.com/DrDonk/OC4VM)) ou un hackintosh OpenCore sans accélération GPU aussi rapide et léger que possible. L'apparence est sacrifiée au profit de la vitesse.

- **`mac-turbo.sh`** s'exécute dans macOS. Il fait une sauvegarde, désactive SIP via OpenCore, redémarre, optimise le système une fois que vous êtes connecté, se retire du démarrage automatique et redémarre encore une fois.
- **`vm-turbo.ps1`** s'exécute sur l'hôte Windows. Il règle le fichier `.vmx` de la VM et l'hôte lui-même en fonction du processeur et de la RAM dont cet hôte dispose réellement.

## Pourquoi

macOS dans VMware ne bénéficie pas de l'accélération Metal : WindowServer dessine donc tout en logiciel, sur le processeur. Liquid Glass, la transparence, le flou et les animations deviennent coûteux, tout comme les dizaines de services d'arrière-plan que macOS lance de lui-même : Siri, Apple Intelligence, analyse des photos et des médias, iCloud, télémétrie, indexation Spotlight.

Mesuré sur une VM (macOS 26.7.2 dans VMware Workstation, 4 vCPU, 8 Go de RAM, hôte Ryzen 7 5700U) :

| | avant | après |
|---|---|---|
| load average quelques minutes après le démarrage | 348 | 0.4 |
| processus en cours | ~500 | ~300 |
| RAM libre | 355 Mo | 4.2 Go |

## Avertissements

- **SIP est désactivé.** Sans System Integrity Protection, un logiciel malveillant qui obtient les droits root peut modifier les fichiers système et se cacher bien mieux. Les mises à jour de macOS arrivent sous forme d'installeurs complets (~15 Go) au lieu de petits deltas, et certaines apps (Apple Pay, certaines apps iOS) peuvent refuser de fonctionner.
- **`vm-turbo.ps1` ajoute des exclusions à Windows Defender** pour le dossier de la VM et `vmware-vmx.exe`. Defender n'analysera plus les fichiers qui s'y trouvent.
- **De nombreuses fonctions cessent de fonctionner** (voir [Ce qui ne fonctionne plus](#ce-qui-ne-fonctionne-plus)).
- Une mauvaise modification du `config.plist` d'OpenCore peut empêcher la VM de démarrer. **Faites d'abord un instantané de la VM.**
- Les deux scripts sauvegardent ce qu'ils modifient et savent le restaurer, mais cette configuration n'est pas prise en charge. À utiliser à vos risques et périls.

## Démarrage rapide

1. Faites un instantané de la VM dans VMware.
2. Éteignez macOS. Sur l'hôte Windows, ouvrez PowerShell **en tant qu'administrateur** :
   ```powershell
   Invoke-WebRequest https://raw.githubusercontent.com/insigmo/turbo-macos/master/vm-turbo.ps1 -OutFile vm-turbo.ps1
   powershell -ExecutionPolicy Bypass -File .\vm-turbo.ps1 -DryRun
   powershell -ExecutionPolicy Bypass -File .\vm-turbo.ps1
   ```
3. Démarrez la VM. Dans macOS, ouvrez le Terminal :
   ```bash
   curl -fsSL https://raw.githubusercontent.com/insigmo/turbo-macos/master/mac-turbo.sh -o mac-turbo.sh
   sudo bash mac-turbo.sh
   ```
4. Le Mac redémarre. Reconnectez-vous et patientez : une notification indique que l'optimisation est en cours, et le Mac redémarre encore une fois à la fin.

## mac-turbo.sh

```bash
sudo bash mac-turbo.sh            # démarrage : sauvegarde, SIP off, redémarrage, optimisation, redémarrage
bash mac-turbo.sh status          # affiche ce que voit le script ; ne modifie rien
sudo bash mac-turbo.sh restore    # restaure tout depuis la sauvegarde (SIP compris) et redémarre
```

### Déroulement

1. **Sauvegarde** dans `~/speedup-backup` : préférences de l'utilisateur, liste des services désactivés, réglages d'énergie, état de Spotlight, stockage des fonds d'écran, préférences de Software Update et du rapport de plantage, une copie du `config.plist` d'OpenCore et la valeur d'origine de `csr-active-config`. Une sauvegarde existante n'est jamais écrasée : la première contient toujours l'état d'origine.
2. **SIP désactivé.** Le script trouve `EFI/OC/config.plist` (en montant les partitions EFI si nécessaire), règle `csr-active-config` sur `FF0F0000` et ajoute la clé à `NVRAM > Delete` pour qu'OpenCore l'écrive au démarrage. Il installe ensuite un LaunchDaemon et redémarre.
3. **Après le redémarrage**, le daemon attend que vous vous connectiez, car la moitié des réglages se trouvent dans votre session utilisateur, puis il optimise.
4. **Nettoyage.** Il supprime le LaunchDaemon et redémarre une dernière fois.

Si SIP est déjà désactivé, il optimise tout de suite et ne redémarre qu'une fois. S'il ne trouve pas de configuration OpenCore (un vrai Mac), il s'arrête et vous indique d'exécuter `csrutil disable` depuis Recovery.

Journal : `/var/log/mac-turbo.log`.

### Ce qu'il modifie

| Domaine | Modification |
|---|---|
| Visuel | Réduire la transparence et Réduire les animations activés, Liquid Glass désactivé (`com.apple.SwiftUI.DisableSolarium`), animations des fenêtres, du défilement, de Coup d'œil, du Dock et du Finder désactivées |
| Bureau | fond d'écran noir statique, y compris pour l'écran de veille (plus de vidéo aérienne), pas d'icônes sur le bureau, Stage Manager et widgets désactivés |
| Services utilisateur | 125 launch agents désactivés et déchargés : Siri, Apple Intelligence, analyse des photos et des médias, iCloud, Localiser, Messages et FaceTime, Game Center, Temps d'écran, HomeKit, suggestions, analyses, interface de Spotlight |
| Services système | 24 daemons : rapports de plantage, analyses, spindump, tailspin, journal d'énergie, Localiser, Game Controller, gestionnaire de modèles, services Neural Engine et Touch ID |
| Spotlight | indexation désactivée sur tous les volumes, index effacé |
| Énergie | pas de veille, de standby, de Power Nap ni de réveil par le réseau, image de veille supprimée |
| Mises à jour | les mises à jour de sécurité s'installent toujours, les grosses mises à jour de macOS ne sont plus téléchargées à l'avance en arrière-plan |

Un agent de connexion (`~/Library/LaunchAgents/local.speedup.disable-agents.plist`) réapplique la liste des services utilisateur à chaque connexion.

Volontairement laissés intacts : la capture d'écran, TCC, le presse-papiers, l'audio, l'accessibilité et le réseau (pour que les outils de bureau à distance continuent de fonctionner), Safari, Software Update, le menu de disposition du clavier, FileVault.

### Ce qui ne fonctionne plus

Siri et Apple Intelligence, iCloud et Localiser, Messages et FaceTime, AirDrop et Handoff, la synchronisation de Calendrier et Rappels, les demandes de localisation, la synthèse vocale, la recherche Spotlight et Cmd+Espace (ouvrez les apps depuis le Finder ou le Dock), les fonds d'écran animés et aériens.

### Restauration

`sudo bash mac-turbo.sh restore` importe les préférences sauvegardées, réactive tous les services qui étaient actifs, réactive l'indexation Spotlight, remet les réglages d'énergie aux valeurs par défaut de macOS, restaure le fond d'écran et les préférences de mise à jour, réécrit la valeur d'origine de `csr-active-config` dans OpenCore et la NVRAM, supprime le démarrage automatique et l'agent de connexion, puis redémarre.

## vm-turbo.ps1

Exécutez-le dans un PowerShell administrateur sur l'hôte Windows, VM éteinte.

```powershell
.\vm-turbo.ps1 -DryRun            # affiche le plan ; ne modifie rien, pas besoin d'administrateur
.\vm-turbo.ps1                    # applique (sauvegarde tout d'abord)
.\vm-turbo.ps1 -NoNvme            # applique, mais laisse le disque système en SATA
.\vm-turbo.ps1 -RemoveStaleVmem   # supprime aussi les fichiers mémoire *.vmem restants dans le dossier de la VM
.\vm-turbo.ps1 -Restore           # restaure le .vmx, le config.ini de VMware, Defender et le mode de gestion de l'alimentation
.\vm-turbo.ps1 -VmxPath C:\VMs\macos\macos.vmx   # choisit la VM explicitement
```

Sans `-VmxPath`, il prend la première VM dont le système invité est `darwin` dans la liste des VMs récentes de VMware Workstation.

| Où | Modification |
|---|---|
| CPU | vCPU = cœurs physiques − 2 (de 2 à 8), tous sur un seul socket |
| RAM | jamais réduite ; augmentée à la moitié de la RAM de l'hôte si c'est plus, sans dépasser RAM de l'hôte − 4 Go ni 16 Go |
| Fichier mémoire | `mainMem.useNamedFile = FALSE` : la mémoire de la VM n'est plus copiée dans un fichier `.vmem` sur le disque |
| Surcoût mémoire | `MemTrimRate = 0`, `sched.mem.pshare.enable = FALSE` |
| Disque | disque système déplacé de SATA vers NVMe (à éviter avec `-NoNvme`) |
| Defender | le dossier de la VM et `vmware-vmx.exe` exclus de l'analyse |
| Alimentation | mode Performances élevées |
| VMware | `prefvmx.minVmMemPct = 100` dans `config.ini` : la mémoire de la VM reste dans la RAM de l'hôte |

Non modifiés : la carte réseau (OC4VM utilise `e1000e` exprès), le son, les réglages 3D. Forcer l'accélération 3D ne donne pas Metal à macOS et peut faire planter VMware.

La sauvegarde est placée dans `vm-turbo-backup\` à côté du `.vmx`. Si macOS ne démarre plus après le déplacement du disque, exécutez `.\vm-turbo.ps1 -Restore`.

`prefvmx.minVmMemPct = 100` garde toute la mémoire de la VM en RAM : sur un hôte qui a peu de RAM, VMware peut refuser de lancer une deuxième VM en même temps.

## Limitations connues

- **La capture d'écran peut faire planter WindowServer.** Avec le rendu logiciel, une app qui demande à ScreenCaptureKit une sortie 10 bits ou YUV fait planter WindowServer (`The software renderer does not support 10-bit or YUV DisplayStream output`). macOS redémarre alors la session et le bureau clignote en blanc. La correction revient à l'app qui capture l'écran : demander du BGRA 8 bits (`kCVPixelFormatType_32BGRA`).
- L'extension de fonds d'écran aériens est toujours chargée par WallpaperAgent (environ 14 Mo). La retirer exigerait de modifier le volume système scellé.
- Les services désactivés ne le restent après un redémarrage que tant que SIP est désactivé.
- Les listes de services sont réglées pour macOS 26 Tahoe sur x86_64. Sur d'autres versions, certains labels peuvent ne pas exister ; ils sont ignorés.

## Testé sur

macOS 26.7.2 (Tahoe), VMware Workstation sous Windows 11, OC4VM 3.0.1, hôte AMD Ryzen 7 5700U, 16 Go de RAM.

## Licence

[GPL-3.0](LICENSE)
