#!/bin/bash
# mac-turbo.sh - one-shot, unattended speedup for a macOS VM / OpenCore hackintosh
# without GPU acceleration. Looks are sacrificed for speed.
#
#   sudo bash mac-turbo.sh            start: backup -> disable SIP (OpenCore) -> reboot ->
#                                     after login: optimize -> remove itself -> reboot
#   sudo bash mac-turbo.sh status     show what the script sees; changes nothing
#   sudo bash mac-turbo.sh restore    put everything back from the backup (SIP too) and reboot
#
# The run after the first reboot starts by itself (LaunchDaemon) and waits until the
# user logs in, because half of the settings live in the user's session.
# Progress log: /var/log/mac-turbo.log
#
# SIP can only be switched from inside macOS on an OpenCore machine (csr-active-config in
# EFI/OC/config.plist). On a real Mac the script stops and says how to do it in Recovery.
# Lumepeer is never touched.

set -u
export PATH=/usr/bin:/bin:/usr/sbin:/sbin:/usr/libexec
MODE=${1:-start}
[ "$(id -u)" -eq 0 ] || [ "$MODE" = status ] || { echo "Run as root: sudo bash $0"; exit 1; }
INSTALL_DIR=/usr/local/libexec/mac-turbo
SELF="$INSTALL_DIR/mac-turbo.sh"
STATE_DIR=/var/db/mac-turbo
STATE="$STATE_DIR/state"
DAEMON_LABEL=local.mac-turbo
DAEMON_PLIST=/Library/LaunchDaemons/$DAEMON_LABEL.plist
LOG=/var/log/mac-turbo.log
OC_GUID=7C436110-AB2A-4BBB-A880-FE41995C9F82
SIP_OFF_B64=/w8AAA==          # csr-active-config FF0F0000: SIP fully off (Big Sur and later)

log() { echo "[$(date '+%F %T')] $*"; }

# ------------------------------------------------------------------ target user
if [ -f "$STATE" ]; then . "$STATE"; fi          # stage 2 reads U from here
U=${U:-${SUDO_USER:-}}
{ [ -z "$U" ] || [ "$U" = root ]; } && U=$(stat -f %Su /dev/console)
{ [ -z "$U" ] || [ "$U" = root ]; } && { echo "Cannot tell which user to tune. Run it with sudo from that user's account."; exit 1; }
UIDN=$(id -u "$U") || { echo "No such user: $U"; exit 1; }
HOMEDIR=$(dscl . -read "/Users/$U" NFSHomeDirectory | awk '{print $2}')
B="$HOMEDIR/speedup-backup"          # same folder as mac-speedup.sh, so an older original backup is kept

asuser() { launchctl asuser "$UIDN" sudo -u "$U" "$@"; }
w()      { asuser defaults write "$@" 2>/dev/null || log "  FAILED: defaults write $*"; }
save_state() { mkdir -p "$STATE_DIR"; printf 'U=%q\nSTAGE=%q\nOC_CONFIG=%q\n' "$U" "$1" "${OC_CONFIG:-}" > "$STATE"; }

USER_DOMAINS="NSGlobalDomain com.apple.dock com.apple.finder com.apple.universalaccess
  com.apple.Siri com.apple.assistant.support com.apple.WindowManager com.apple.screensaver
  com.apple.desktopservices"

USER_AGENTS="photoanalysisd mediaanalysisd suggestd knowledge-agent siriknowledged assistantd
  Siri.agent parsecd gamed cloudphotod photolibraryd siriactionsd financed tipsd newsd
  chronod duetexpertd ScreenTimeAgent homed familycircled AMPLibraryAgent itunescloudd
  voicebankingd intelligenceplatformd generativeexperiencesd siriinferenced sirittsd
  triald biomesyncd ReportCrash spotlightknowledged spotlightknowledged.importer
  spotlightknowledged.updater weatherd shazamd routined ContextStoreAgent proactived
  inputanalyticsd translationd intelligencecontextd mlruntimed StatusKitAgent
  UsageTrackingAgent amsengagementd peopled passd helpd
  AMPDeviceDiscoveryAgent AppSSOAgent BTServer.cloudpairing BiomeAgent CommCenter
  GameController.gamecontrolleragentd ManagedSettingsAgent MobileAccessoryUpdater.fudHelperAgent
  ModelCatalogAgent SafeEjectGPUAgent SecureBackupDaemon ThreadCommissionerService
  accessibility.heard ap.adprivacyd ap.promotedcontentd appplaceholdersyncd askpermissiond
  assistant_cdmd betaenrollmentagent bird businessservicesd cdpd ciphermld cmfsyncagent
  cmio.ContinuityCaptureAgent communicationtrustd contacts.donation-agent corespeechd
  dataaccess.dataaccessd email.maild feedbackd findmy.findmylocateagent followupd
  frauddefensed homeeventsd iCloudNotificationAgent icloud.searchpartyuseragent imagent
  imautomatichistorydeletionagent imcore.imtransferagent imdpersistence.IMDPersistenceAgent
  intelligentroutingd jetpackassetd knowledgeconstructiond liveactivitiesd milod mlhostd
  mobiletimerd ndoagent parsec-fbf replicatord siri.context.service sociallayerd
  syncdefaultsd telephonyutilities.callservicesd metrickitd analyticsagent dprivacyd
  identityservicesd transparencyd appleaccounttransparencyd swtransparencyd linkd remindd
  calaccessd CoreLocationAgent rapportd-user sharingd amsaccountsd accessibility.axassetsd
  SoftwareUpdateNotificationManager amp.mediasharingd speech.speechdatainstallerd
  speech.speechsynthesisd.x86_64 speech.synthesisserver Spotlight corespotlightd"
# Costs: Siri, Apple Intelligence, iCloud, Find My, Messages/FaceTime, AirDrop/Handoff,
# Calendar/Reminders, location prompts, text-to-speech, Spotlight / Cmd+Space.
# Deliberately NOT here: anything Lumepeer may rely on (replayd, tccd, pboard, audio,
# accessibility, networking), Safari's own agents, software update, keyboard-layout menu.

SYSTEM_DAEMONS="ReportCrash.Root analyticsd ReportMemoryException audioanalyticsd
  ecosystemanalyticsd wifianalyticsd osanalytics.osanalyticshelper signpost.signpost_reporter
  PerfPowerServicesExtended powerlogHelperd tailspind spindump GameController.gamecontrollerd
  modelmanagerd triald.system aned biometrickitd findmy.findmybeaconingd findmymac
  findmymacmessenger icloud.findmydeviced icloud.searchpartyd PerfPowerServices
  managedappdistributiond"

WALLPAPER_STORE="$HOMEDIR/Library/Application Support/com.apple.wallpaper/Store/Index.plist"
SU_PREFS=/Library/Preferences/com.apple.SoftwareUpdate.plist
CR_PREFS="/Library/Application Support/CrashReporter/DiagnosticMessagesHistory.plist"

# ------------------------------------------------------------------ helpers
sip_is_off() { csrutil status 2>/dev/null | grep -qE 'status: disabled|Filesystem Protections: disabled'; }

find_oc_config() {
  local f d
  for f in /Volumes/*/EFI/OC/config.plist; do [ -f "$f" ] && { echo "$f"; return 0; }; done
  # not mounted: try every EFI System Partition
  for d in $(diskutil list | awk '/EFI/ {print $NF}'); do
    diskutil mount "$d" >/dev/null 2>&1 || continue
    for f in /Volumes/*/EFI/OC/config.plist; do [ -f "$f" ] && { echo "$f"; return 0; }; done
  done
  return 1
}

# cp a file into the backup only if it is not there yet (the first copy is the original)
keep() { [ -e "$2" ] || { [ -e "$1" ] && cp -p "$1" "$2"; }; }

backup() {
  mkdir -p "$B"
  if [ ! -f "$B/.done" ]; then
    for dom in $USER_DOMAINS; do asuser defaults export "$dom" "$B/$dom.plist" 2>/dev/null; done
    asuser defaults -currentHost export com.apple.screensaver "$B/screensaver-currenthost.plist" 2>/dev/null
    launchctl print-disabled "gui/$UIDN" > "$B/launchctl-disabled-before.txt"
    launchctl print-disabled system      > "$B/launchctl-system-disabled-before.txt"
    pmset -g > "$B/pmset-before.txt"
    mdutil -as > "$B/mdutil-before.txt" 2>&1
    touch "$B/.done"
    log "Backup of user settings and services saved to $B"
  else
    log "Backup already exists in $B, keeping the original; adding only what is missing"
  fi
  keep "$WALLPAPER_STORE" "$B/wallpaper-Index.plist"
  keep "$SU_PREFS" "$B/com.apple.SoftwareUpdate.plist"
  keep "$CR_PREFS" "$B/DiagnosticMessagesHistory.plist"
  [ -e "$B/csr-active-config.txt" ] || nvram csr-active-config > "$B/csr-active-config.txt" 2>&1
  if [ -n "${OC_CONFIG:-}" ]; then
    keep "$OC_CONFIG" "$B/opencore-config.plist"     # full copy, for manual recovery
    # the one value restore needs: csr-active-config as it was before this script
    [ -s "$B/opencore-csr-original.txt" ] || \
      plutil -extract "NVRAM.Add.$OC_GUID.csr-active-config" raw "$OC_CONFIG" > "$B/opencore-csr-original.txt"
  fi
  chown -R "$U" "$B"
}

oc_ensure_csr_in_delete() {   # so OpenCore rewrites csr-active-config on every boot
  local cfg=$1
  plutil -extract "NVRAM.Delete.$OC_GUID" json -o - "$cfg" >/dev/null 2>&1 || \
    plutil -insert "NVRAM.Delete.$OC_GUID" -array "$cfg"
  plutil -extract "NVRAM.Delete.$OC_GUID" json -o - "$cfg" | grep -q '"csr-active-config"' || \
    plutil -insert "NVRAM.Delete.$OC_GUID" -string csr-active-config -append "$cfg"
}

disable_sip_opencore() {
  local cfg=$1
  cp -p "$cfg" "$cfg.bak-turbo"
  plutil -replace "NVRAM.Add.$OC_GUID.csr-active-config" -data "$SIP_OFF_B64" "$cfg" &&
  oc_ensure_csr_in_delete "$cfg" &&
  plutil -lint "$cfg" >/dev/null || {
    log "ERROR: editing $cfg failed, original put back"; cp -p "$cfg.bak-turbo" "$cfg"; return 1; }
  nvram csr-active-config=%ff%0f%00%00 2>/dev/null   # usually refused while SIP is on; OpenCore does it at boot
  log "OpenCore: csr-active-config set to FF0F0000 in $cfg (copy: $cfg.bak-turbo)"
}

install_daemon() {
  mkdir -p "$INSTALL_DIR"
  cp "$SCRIPT_PATH" "$SELF"; chmod 755 "$SELF"
  cat > "$DAEMON_PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$DAEMON_LABEL</string>
  <key>ProgramArguments</key><array><string>/bin/bash</string><string>$SELF</string><string>stage2</string></array>
  <key>RunAtLoad</key><true/>
  <key>StandardOutPath</key><string>$LOG</string>
  <key>StandardErrorPath</key><string>$LOG</string>
</dict></plist>
PLIST
  chown root:wheel "$DAEMON_PLIST"; chmod 644 "$DAEMON_PLIST"
  log "Autostart installed: $DAEMON_PLIST"
}

remove_daemon() { rm -f "$DAEMON_PLIST"; }   # no bootout: that would kill this very script

notify() { asuser osascript -e "display notification \"$1\" with title \"mac-turbo\"" >/dev/null 2>&1; }

wait_for_login() {
  log "Waiting for $U to log in..."
  until [ "$(stat -f %Su /dev/console)" = "$U" ] && pgrep -u "$UIDN" -x Dock >/dev/null; do sleep 10; done
  sleep 20   # let the session finish starting
  log "$U is logged in"
}

# ------------------------------------------------------------------ the optimization itself
static_wallpaper() {
  [ -f "$WALLPAPER_STORE" ] || return 0
  asuser osascript -e 'tell application "System Events" to tell every desktop to set picture to "/System/Library/Desktop Pictures/Solid Colors/Black.png"' >/dev/null 2>&1
  sleep 3
  local t; t=$(mktemp /tmp/wp.XXXXXX)
  cp "$WALLPAPER_STORE" "$t" && plutil -convert xml1 "$t" || { rm -f "$t"; return 0; }
  # reuse the static image's Configuration for every choice still on the dynamic "default"
  # provider (idle screen / lock screen), so the aerial video wallpaper is never rendered
  perl -0pi -e '
    if (m{<key>Configuration</key>\s*<data>\s*([^<]+?)\s*</data>\s*<key>Files</key>\s*(?:<array/>|<array>.*?</array>)\s*<key>Provider</key>\s*<string>com\.apple\.wallpaper\.choice\.image</string>}s) {
      my $c = $1;
      s{(<key>Configuration</key>\s*<data>)[^<]*(</data>\s*<key>Files</key>\s*(?:<array/>|<array>.*?</array>)\s*<key>Provider</key>\s*<string>)default(</string>)}{$1$c$2com.apple.wallpaper.choice.image$3}gs;
    }' "$t"
  if plutil -lint "$t" >/dev/null && plutil -convert binary1 "$t"; then
    cp "$t" "$WALLPAPER_STORE"; chown "$U" "$WALLPAPER_STORE"; killall WallpaperAgent 2>/dev/null
    log "Wallpaper: static image for desktop and idle screen"
  fi
  rm -f "$t"
}

install_login_helper() {
  # re-applies the agent list inside the GUI session on every login
  local hd="$HOMEDIR/.speedup"
  mkdir -p "$hd" "$HOMEDIR/Library/LaunchAgents"
  cat > "$hd/disable-agents.sh" <<HELPER
#!/bin/bash
for s in $(echo $USER_AGENTS); do
  launchctl disable "gui/\$(id -u)/com.apple.\$s" 2>/dev/null
  launchctl bootout "gui/\$(id -u)/com.apple.\$s" 2>/dev/null && continue
  pid=\$(launchctl print "gui/\$(id -u)/com.apple.\$s" 2>/dev/null | awk '/^\tpid = /{print \$3; exit}')
  [ -n "\$pid" ] && kill -TERM "\$pid" 2>/dev/null
done
exit 0
HELPER
  chmod 755 "$hd/disable-agents.sh"
  cat > "$HOMEDIR/Library/LaunchAgents/local.speedup.disable-agents.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>local.speedup.disable-agents</string>
  <key>ProgramArguments</key><array><string>/bin/bash</string><string>$hd/disable-agents.sh</string></array>
  <key>RunAtLoad</key><true/>
  <key>LimitLoadToSessionType</key><string>Aqua</string>
</dict></plist>
PLIST
  chown -R "$U" "$hd" "$HOMEDIR/Library/LaunchAgents/local.speedup.disable-agents.plist"
}

optimize() {
  log "Visual effects and animations..."
  w com.apple.universalaccess reduceTransparency -bool true
  w com.apple.universalaccess reduceMotion -bool true
  w NSGlobalDomain AppleReduceDesktopTinting -bool true
  w NSGlobalDomain com.apple.SwiftUI.DisableSolarium -bool true      # Liquid Glass off
  w NSGlobalDomain NSAutomaticWindowAnimationsEnabled -bool false
  w NSGlobalDomain NSWindowResizeTime -float 0.001
  w NSGlobalDomain NSScrollAnimationEnabled -bool false
  w NSGlobalDomain NSScrollViewRubberbanding -bool false
  w NSGlobalDomain NSToolbarFullScreenAnimationDuration -float 0
  w NSGlobalDomain NSBrowserColumnAnimationSpeedMultiplier -float 0
  w NSGlobalDomain NSDocumentRevisionsWindowTransformAnimation -bool false
  w NSGlobalDomain QLPanelAnimationDuration -float 0
  w NSGlobalDomain NSUseAnimatedFocusRing -bool false
  w NSGlobalDomain AppleShowScrollBars -string Always
  w NSGlobalDomain NSInitialToolTipDelay -int 0

  log "Dock, Finder, Stage Manager, widgets, Siri, screensaver..."
  w com.apple.dock launchanim -bool false
  w com.apple.dock autohide -bool true
  w com.apple.dock autohide-delay -float 0
  w com.apple.dock autohide-time-modifier -float 0
  w com.apple.dock expose-animation-duration -float 0
  w com.apple.dock springboard-show-duration -float 0
  w com.apple.dock springboard-hide-duration -float 0
  w com.apple.dock mineffect -string scale
  w com.apple.dock minimize-to-application -bool true
  w com.apple.dock show-recents -bool false
  w com.apple.dock mru-spaces -bool false
  w com.apple.dock workspaces-swoosh-animation-off -bool true
  w com.apple.dock show-process-indicators -bool false
  w com.apple.dock wvous-tl-corner -int 0
  w com.apple.dock wvous-tr-corner -int 0
  w com.apple.dock wvous-bl-corner -int 0
  w com.apple.dock wvous-br-corner -int 1
  w com.apple.finder DisableAllAnimations -bool true
  w com.apple.finder ShowRecentTags -bool false
  w com.apple.finder FXEnableExtensionChangeWarning -bool false
  w com.apple.finder CreateDesktop -bool false
  w com.apple.desktopservices DSDontWriteNetworkStores -bool true
  w com.apple.desktopservices DSDontWriteUSBStores -bool true
  w com.apple.WindowManager GloballyEnabled -bool false
  w com.apple.WindowManager EnableStandardClickToShowDesktop -bool false
  w com.apple.WindowManager StandardHideWidgets -bool true
  w com.apple.WindowManager StageManagerHideWidgets -bool true
  w com.apple.assistant.support "Assistant Enabled" -bool false
  w com.apple.Siri StatusMenuVisible -bool false
  w com.apple.Siri VoiceTriggerUserEnabled -bool false
  w com.apple.screensaver idleTime -int 0
  asuser defaults -currentHost write com.apple.screensaver idleTime -int 0

  static_wallpaper

  log "User background services ($(echo $USER_AGENTS | wc -w | tr -d ' '))..."
  local s n=0
  for s in $USER_AGENTS; do
    launchctl disable "gui/$UIDN/com.apple.$s" 2>/dev/null && n=$((n+1))
    launchctl bootout "gui/$UIDN/com.apple.$s" 2>/dev/null
  done
  log "  disabled $n"
  install_login_helper

  log "System services ($(echo $SYSTEM_DAEMONS | wc -w | tr -d ' '))..."
  for s in $SYSTEM_DAEMONS; do
    launchctl disable "system/com.apple.$s" 2>/dev/null || log "  FAILED disable $s"
    launchctl bootout "system/com.apple.$s" 2>/dev/null
  done
  defaults write "$CR_PREFS" AutoSubmit -bool false
  defaults write "$CR_PREFS" ThirdPartyDataSubmit -bool false

  log "Spotlight indexing off, power settings, update downloads..."
  mdutil -a -i off >/dev/null 2>&1
  mdutil -a -E    >/dev/null 2>&1
  pmset -a sleep 0 disksleep 0 standby 0 powernap 0 proximitywake 0 womp 0 hibernatemode 0
  rm -f /var/vm/sleepimage
  # security fixes still install; big OS updates are no longer pre-downloaded in the background
  defaults write "$SU_PREFS" AutomaticDownload -bool false
  defaults write "$SU_PREFS" CriticalUpdateInstall -bool true
  defaults write "$SU_PREFS" ConfigDataInstall -bool true
  log "Optimization finished"
}

# ------------------------------------------------------------------ restore
restore() {
  [ -f "$B/.done" ] || { echo "No backup in $B - nothing to restore"; exit 1; }
  log "Restoring from $B ..."
  local dom s
  for dom in $USER_DOMAINS; do
    if [ -f "$B/$dom.plist" ]; then asuser defaults import "$dom" "$B/$dom.plist"
    else asuser defaults delete "$dom" 2>/dev/null; fi
  done
  [ -f "$B/screensaver-currenthost.plist" ] && \
    asuser defaults -currentHost import com.apple.screensaver "$B/screensaver-currenthost.plist"
  launchctl bootout "gui/$UIDN/local.speedup.disable-agents" 2>/dev/null
  rm -f "$HOMEDIR/Library/LaunchAgents/local.speedup.disable-agents.plist"
  rm -rf "$HOMEDIR/.speedup"
  for s in $USER_AGENTS; do
    grep -q "\"com.apple.$s\" => disabled" "$B/launchctl-disabled-before.txt" 2>/dev/null && continue
    launchctl enable "gui/$UIDN/com.apple.$s"
  done
  for s in $SYSTEM_DAEMONS; do
    grep -q "\"com.apple.$s\" => disabled" "$B/launchctl-system-disabled-before.txt" 2>/dev/null && continue
    launchctl enable "system/com.apple.$s"
  done
  if [ -f "$B/wallpaper-Index.plist" ]; then
    cp "$B/wallpaper-Index.plist" "$WALLPAPER_STORE"; chown "$U" "$WALLPAPER_STORE"
  fi
  [ -f "$B/com.apple.SoftwareUpdate.plist" ] && cp -p "$B/com.apple.SoftwareUpdate.plist" "$SU_PREFS"
  [ -f "$B/DiagnosticMessagesHistory.plist" ] && cp -p "$B/DiagnosticMessagesHistory.plist" "$CR_PREFS"
  mdutil -a -i on >/dev/null 2>&1
  pmset -a sleep 10 disksleep 10 displaysleep 10 standby 1 powernap 1 proximitywake 1 womp 1

  # SIP: put the original csr-active-config back into OpenCore and keep it in the Delete
  # list, so OpenCore really rewrites the NVRAM value at the next boot
  local cfg="${OC_CONFIG:-}"; [ -n "$cfg" ] || cfg=$(find_oc_config)
  local orig; orig=$(cat "$B/opencore-csr-original.txt" 2>/dev/null)
  if [ -n "$cfg" ] && [ -n "$orig" ]; then
    cp -p "$cfg" "$cfg.bak-turbo-restore"
    if plutil -replace "NVRAM.Add.$OC_GUID.csr-active-config" -data "$orig" "$cfg" &&
       oc_ensure_csr_in_delete "$cfg" && plutil -lint "$cfg" >/dev/null; then
      log "OpenCore: csr-active-config back to $orig, SIP returns after reboot"
      # also write NVRAM now (allowed while SIP is off)
      hex=$(echo "$orig" | base64 -D | xxd -p | sed 's/../%&/g')
      nvram "csr-active-config=$hex" 2>/dev/null
    else
      cp -p "$cfg.bak-turbo-restore" "$cfg"; log "ERROR: could not edit $cfg, SIP left as it is"
    fi
  else
    log "No OpenCore value saved: SIP left as it is (on a real Mac: Recovery -> csrutil enable)"
  fi
  remove_daemon; rm -rf "$STATE_DIR" "$INSTALL_DIR"
  log "Restore done. Rebooting in 10 seconds."
  sleep 10; shutdown -r now
}

# ------------------------------------------------------------------ modes
SCRIPT_PATH="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"
OC_CONFIG=${OC_CONFIG:-}

case $MODE in
status)
  echo "user:            $U (uid $UIDN), home $HOMEDIR"
  echo "SIP:             $(sip_is_off && echo off || echo on)"
  cfg=$(find_oc_config) || cfg=""
  echo "OpenCore config: ${cfg:-not found}"
  [ -n "$cfg" ] && echo "  csr-active-config in config: $(plutil -extract "NVRAM.Add.$OC_GUID.csr-active-config" raw "$cfg" 2>/dev/null) (AAAAAA== on, /w8AAA== off)"
  [ -s "$B/opencore-csr-original.txt" ] && echo "  original saved for restore:   $(cat "$B/opencore-csr-original.txt")"
  echo "backup:          $B $( [ -f "$B/.done" ] && echo '(exists)' || echo '(none yet)')"
  echo "stage:           $( [ -f "$STATE" ] && . "$STATE" && echo "$STAGE" || echo 'not started')"
  echo "autostart:       $( [ -f "$DAEMON_PLIST" ] && echo installed || echo none)"
  echo "log:             $LOG"
  ;;

start)
  OC_CONFIG=$(find_oc_config) || OC_CONFIG=""
  log "mac-turbo start for $U; OpenCore config: ${OC_CONFIG:-none}"
  backup
  if sip_is_off; then
    log "SIP is already off: optimizing right away"
    optimize
    remove_daemon; rm -rf "$STATE_DIR"
    log "All done. Rebooting in 10 seconds (log: $LOG)."
    sleep 10; shutdown -r now
    exit 0
  fi
  [ -n "$OC_CONFIG" ] || {
    echo "SIP is on and no OpenCore config was found, so it cannot be switched off from here."
    echo "Real Mac: boot into Recovery, open Terminal, run 'csrutil disable', reboot, then run this script again."
    exit 1; }
  disable_sip_opencore "$OC_CONFIG" || exit 1
  install_daemon
  save_state wait-sip-off
  log "Rebooting in 10 seconds. After you log in again the optimization runs by itself,"
  log "then the Mac reboots once more. Progress: $LOG"
  sleep 10; shutdown -r now
  ;;

stage2)
  exec >>"$LOG" 2>&1
  log "stage2: boot after SIP change"
  if ! sip_is_off; then
    log "WARNING: SIP is still on (OpenCore did not apply csr-active-config)."
    log "Optimizing anyway; system services will come back after reboot until SIP is off."
  fi
  save_state optimizing
  wait_for_login
  notify "Optimizing, the Mac will reboot when finished"
  optimize
  remove_daemon
  save_state done
  rm -rf "$INSTALL_DIR"
  log "All done, autostart removed. Rebooting in 15 seconds."
  notify "Done. Rebooting in 15 seconds"
  sleep 15; shutdown -r now
  ;;

restore) restore ;;

*) echo "Usage: sudo bash $0 [start|status|restore]"; exit 1 ;;
esac
