#!/bin/bash
# Install_RealMac.command - macOS-RTL-WIFI on a real Intel Mac without OpenCore or Clover.
#
# WARNING - REAL MACS ONLY. A Mac booted with OpenCore or Clover: do NOT use this script, use
# Wireless USB macOS-RTL-WIFI.pkg. The bootloader already injects the
# kext; a second copy in /Library/Extensions would conflict with it.
# Create_Build.tool copies it to Build/Release, next to macOS-RTL-WIFI.kext and RTLWiFiBar.app
# (Release.zip from the GitHub release ships the same items with it).
# Double-click it there.
#   Install:    ./Install_RealMac.command
#   Uninstall:  ./Install_RealMac.command --uninstall
set -euo pipefail
cd "$(dirname "$0")"
HERE="$(pwd)"   # the kext and the app sit next to the script

LE=/Library/Extensions
APP=/Applications/RTLWiFiBar.app
AGENT=/Library/LaunchAgents/Wlan.Software.plist
KEXTS=(macOS-RTL-WIFI.kext)

# Root needed: relaunch through sudo (keeps the argument)
if [ "$(id -u)" != 0 ]; then
  echo "Administrator password required."
  exec sudo "$0" "$@"
fi

CONSOLE_UID=$(stat -f %u /dev/console 2>/dev/null || echo 501)

rebuild_kexts() {
  echo "Touch Extensions"
  touch /Library/Extensions/
}

stop_agent() {
  [ "$CONSOLE_UID" != 0 ] && launchctl bootout "gui/$CONSOLE_UID/Wlan.Software" 2>/dev/null || true
  pkill -x RTLWiFiBar 2>/dev/null || true
}

# ---------------------------------------------------------------- uninstall
if [ "${1:-}" = "--uninstall" ]; then
  stop_agent
  rm -f "$AGENT"
  rm -rf "$APP"
  for K in "${KEXTS[@]}"; do rm -rf "$LE/$K"; done
  rm -rf /private/var/db/receipts/com.109Driver.WirelessUSBmacOS-RTL-WIFI.*
  rebuild_kexts
  echo "Uninstalled. Restart the Mac to unload the kext."
  exit 0
fi

# ---------------------------------------------------------------- checks
[ "$(uname -m)" = "x86_64" ] || { echo "error: Intel Macs only (the kext is x86_64)."; exit 1; }
for F in "${KEXTS[@]}" RTLWiFiBar.app; do
  [ -d "$HERE/$F" ] || { echo "error: $F not found next to this script (run it from Build/Release or the unzipped Release.zip)."; exit 1; }
done

echo "= = = = = = = = = = = = = = = = = = = = = = = = ="
echo "WARNING - for REAL Intel Macs only, booted WITHOUT OpenCore or Clover."
echo "Booted with OpenCore or Clover: use Wireless USB macOS-RTL-WIFI.pkg instead."
echo "Never keep macOS-RTL-WIFI.kext in the EFI"
echo "(OpenCore or Clover) and in /Library/Extensions at the same time."
echo "= = = = = = = = = = = = = = = = = = = = = = = = ="
# A bootloader leaves marks: NVRAM on UEFI machines; on legacy BIOS machines (emulated NVRAM)
# the logout hook that saves nvram.plist, and the firmware vendor in the device tree.
# Outputs are captured then matched in bash (no grep -q pipe: with pipefail an early close
# made the test come out false). Case-insensitive.
BOOTLOADER=""
lc() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]'; }
NV=$(lc "$(nvram -p 2>/dev/null || true)")
HOOK=$(lc "$(defaults read com.apple.loginwindow LogoutHook 2>/dev/null || true)")
FW=$(lc "$(ioreg -l -p IODeviceTree 2>/dev/null | tr -d '\0' || true)")
if [[ "$NV" == *opencore-version* || "$HOOK" == *opencore* || "$HOOK" == *acidanthera* ]]; then
  BOOTLOADER="OpenCore"
elif [[ "$NV" == *clover* || "$HOOK" == *clover* || -d "/Library/Application Support/CloverLogoutHook" \
        || "$FW" == *43004c004f005600450052* ]]; then   # "CLOVER" in UTF-16, firmware-vendor
  BOOTLOADER="Clover"
fi
# The surest sign of a Hackintosh, whatever the bootloader settings: an SMC emulator is loaded
# (a real Mac has a real SMC). Also stop when our kext is already loaded without being in
# /Library/Extensions - the bootloader injects them.
LOADED=$(lc "$( { kmutil showloaded --list-only 2>/dev/null || kextstat 2>/dev/null; } || true)")
if [ -z "$BOOTLOADER" ]; then
  if [[ "$LOADED" == *virtualsmc* || "$LOADED" == *fakesmc* ]]; then
    BOOTLOADER="OpenCore or Clover (SMC emulator loaded)"
  elif [[ "$LOADED" == *com.rtlwifi.macos.driver* && ! -d "$LE/macOS-RTL-WIFI.kext" ]]; then
    BOOTLOADER="OpenCore or Clover (macOS-RTL-WIFI injected from the EFI)"
  fi
fi
if [ -n "$BOOTLOADER" ]; then
  echo "This Mac was booted by $BOOTLOADER: use Wireless USB macOS-RTL-WIFI.pkg instead."
  echo "Stopped - nothing was changed."
  exit 1
fi
read -r -p "Is this a real Intel Mac booted without OpenCore or Clover? [y/N] " A
[ "$A" = y ] || [ "$A" = Y ] || { echo "Cancelled - nothing was changed."; exit 1; }
if csrutil status 2>/dev/null | grep -qi "Kext Signing: enabled\|System Integrity Protection status: enabled\.$"; then
  echo "WARNING: SIP kext protection looks enabled - the kext is not signed by Apple and will not load."
  echo "         From Recovery, run: csrutil enable --without kext   (or csrutil disable), then restart."
  read -r -p "Install anyway? [y/N] " A
  [ "$A" = y ] || [ "$A" = Y ] || exit 1
fi

# ---------------------------------------------------------------- kexts
for K in "${KEXTS[@]}"; do
  rm -rf "$LE/$K"
  chmod -R 755 "$HERE/$K"
  chown -R root:wheel "$HERE/$K"
  cp -R "$HERE/$K" "$LE/"
done
echo "Kext installed in $LE"

# ---------------------------------------------------------------- app
stop_agent
rm -rf "$APP"
ditto "$HERE/RTLWiFiBar.app" "$APP"
chown -R root:wheel "$APP"
chmod -R 755 "$APP"
xattr -rd com.apple.quarantine "$APP" 2>/dev/null || true
echo "RTLWiFiBar installed in /Applications"

# ---------------------------------------------------------------- launch agent
cat > "$AGENT" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>Wlan.Software</string>
    <key>Program</key>
    <string>/Applications/RTLWiFiBar.app/Contents/MacOS/RTLWiFiBar</string>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <dict>
        <key>SuccessfulExit</key>
        <false/>
    </dict>
    <key>ThrottleInterval</key>
    <integer>15</integer>
</dict>
</plist>
PLIST
chown root:wheel "$AGENT"
chmod 644 "$AGENT"
[ "$CONSOLE_UID" != 0 ] && launchctl bootstrap "gui/$CONSOLE_UID" "$AGENT" 2>/dev/null || true
echo "Launch agent installed"

# ---------------------------------------------------------------- kext cache
rebuild_kexts
echo "= = = = = = = = = = = = = = = = = = = = = = = = ="
echo "Done. Next:"
echo " 1. System Settings > Privacy & Security: click Allow for the system extension (if asked)."
echo " 2. Restart, plug the dongle in."
echo "= = = = = = = = = = = = = = = = = = = = = = = = ="
