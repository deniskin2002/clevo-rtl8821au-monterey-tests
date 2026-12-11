#!/bin/bash
# Create_Build.tool - build macOS-RTL-WIFI.kext, the RTLWiFiBar menu bar app and the
# Wireless USB macOS-RTL-WIFI.pkg installer (OpenCore + Clover).
#   ./Create_Build.tool           release build
#   ./Create_Build.tool debug     debug build of the kext
#   ./Create_Build.tool -v        show the full compiler output
# Needs only Xcode: no downloads, no external SDK. Packaging uses pkgbuild/pkgutil (part of macOS).
set -euo pipefail
cd "$(dirname "$0")"

T=macOS-RTL-WIFI
APP_NAME=RTLWiFiBar
PKG_NAME="Wireless USB macOS-RTL-WIFI.pkg"
C=Release
VERBOSE=0
for a in "$@"; do
  case "$a" in
    debug)        C=Debug ;;
    -v|--verbose) VERBOSE=1 ;;
  esac
done
# SYMROOT is the build root: xcodebuild appends the configuration (Build/Release, Build/Debug)
S=Build
R="$S/Release"

# One private work folder per run, always removed - also when a step fails
WORK=$(mktemp -d "${TMPDIR:-/tmp}/macOS-RTL-WIFI-build.XXXXXX")
cleanup() { rm -rf "$WORK" ./PKG/efifolderclover ./PKG/efifolderoc; }
trap cleanup EXIT

# ---------------------------------------------------------------- version
VER=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Driver/Info.plist)
[ -n "$VER" ] || { echo "error: no CFBundleShortVersionString in Driver/Info.plist"; exit 1; }
# The pages follow the kext: every "Release x.y.z" becomes "Release $VER"
for F in README.md index.html "Support Donate.html"; do
  [ -f "$F" ] || continue
  if ! grep -qE "Release [0-9]+(\.[0-9]+)+" "$F"; then
    echo "warning: no \"Release x.y.z\" found in $F"
  elif ! grep -q "Release $VER" "$F"; then
    sed -i '' -E "s/Release [0-9]+(\.[0-9]+)+/Release $VER/g" "$F"
  fi
done
echo "macOS-RTL-WIFI $VER"

# Finder metadata must not end up in the kext, the app or the package
find . -name ".DS_Store" -type f -delete 2>/dev/null || true
rm -rf "$S"; mkdir -p "$S"

# ---------------------------------------------------------------- kext
XCB=(xcodebuild -project "$T.xcodeproj" -target "$T" -configuration "$C" build
     SYMROOT="$S" OBJROOT="$S/obj")
if [ "$VERBOSE" = 1 ]; then
  "${XCB[@]}"
else
  OUT=$("${XCB[@]}" 2>&1) || {
    printf '%s\n' "$OUT" | grep -E 'error:' || printf '%s\n' "$OUT" | tail -15
    exit 1
  }
fi
K="$S/$C/$T.kext"
[ -s "$K/Contents/MacOS/$T" ] || { echo "error: no kext produced"; exit 1; }
# a debug kext is packaged the same way: put it next to the app and the pkg
if [ "$C" != Release ]; then
  mkdir -p "$R"
  cp -R "$K" "$R/"
fi
echo "Kext OK ($C)"

# ---------------------------------------------------------------- app
SRC_DIR="./App/$APP_NAME"
SDK="$(xcrun --sdk macosx --show-sdk-path 2>/dev/null || true)"
[ -n "$SDK" ] && [ -d "$SDK" ] || { echo "error: no macOS SDK found (install Xcode or the command-line tools)" >&2; exit 1; }
CLANG="$(xcrun -f clang 2>/dev/null || command -v clang)"
BUNDLE="$R/$APP_NAME.app"
APPOBJ="$S/appobj"
mkdir -p "$BUNDLE/Contents/MacOS" "$BUNDLE/Contents/Resources" "$APPOBJ"
COMMON=(-fobjc-arc -fno-modules -Wall -Wno-deprecated-declarations
        -arch x86_64 -arch arm64 -mmacosx-version-min=11.0 -isysroot "$SDK" -I "$SRC_DIR")
OBJS=()
for SRC in main.m AppDelegate.m DriverClient.m ProfileStore.m RTWLog.m SignalIcon.m RTWCrashReporter.m; do
  OBJ="$APPOBJ/${SRC%.m}.o"
  "$CLANG" "${COMMON[@]}" -c "$SRC_DIR/$SRC" -o "$OBJ"
  OBJS+=("$OBJ")
done
"$CLANG" "${COMMON[@]}" -framework Cocoa -framework IOKit -framework Security \
  -o "$BUNDLE/Contents/MacOS/$APP_NAME" "${OBJS[@]}"
cp -f "$SRC_DIR/Info.plist" "$BUNDLE/Contents/Info.plist"
cp -f "$SRC_DIR/$APP_NAME.icns" "$BUNDLE/Contents/Resources/$APP_NAME.icns"
for LPROJ in "$SRC_DIR"/*.lproj; do
  [ -d "$LPROJ" ] && cp -R "$LPROJ" "$BUNDLE/Contents/Resources/"
done
codesign --force --sign - "$BUNDLE" 2>/dev/null || echo "[app] codesign unavailable - skipped"
[ -s "$BUNDLE/Contents/MacOS/$APP_NAME" ] || { echo "error: no app produced"; exit 1; }
echo "$APP_NAME OK"

# ---------------------------------------------------------------- package
echo "Create Package"
mkdir -p ./PKG/statusbarapp ./PKG/uninstall
ZIP=./PKG/statusbarapp/$APP_NAME.zip
rm -f "$ZIP"
( cd "$R" && ditto -c -k --keepParent "$APP_NAME.app" "../../$ZIP" ) 2>/dev/null \
  || ( cd "$R" && zip -r -q -y "../../$ZIP" "$APP_NAME.app" )
[ -s "$ZIP" ] || { echo "error: $APP_NAME.zip was not produced"; exit 1; }
echo "$APP_NAME.zip ready ($(du -h "$ZIP" | cut -f1))"

# Kext for the two bootloaders
rm -rf ./PKG/efifolderclover ./PKG/efifolderoc
mkdir -p ./PKG/efifolderclover/EFI/CLOVER/kexts/Other ./PKG/efifolderoc/EFI/OC/Kexts
cp -Rp "$R/$T.kext" ./PKG/efifolderclover/EFI/CLOVER/kexts/Other/
cp -Rp "$R/$T.kext" ./PKG/efifolderoc/EFI/OC/Kexts/

# Component packages - versioned with the release
COMP="$WORK/components"
mkdir -p "$COMP"
ID=com.109Driver.WirelessUSBmacOS-RTL-WIFI
pkgbuild --quiet --root ./PKG/statusbarapp    --scripts "./PKG/script/script statusbarapp" --identifier $ID.statusbarapp.pkg    --version "$VER" --install-location /Private/tmp/         "$COMP/statusbarapp.pkg"
pkgbuild --quiet --root ./PKG/agents                                                       --identifier $ID.Agents.pkg          --version "$VER" --install-location /Library/LaunchAgents "$COMP/agents.pkg"
pkgbuild --quiet --root ./PKG/efifolderoc     --scripts "./PKG/script/script oc"           --identifier $ID.EFIFOLDEROC.pkg     --version "$VER" --install-location /Private/tmp          "$COMP/efifolderoc.pkg"
pkgbuild --quiet --root ./PKG/efifolderclover --scripts "./PKG/script/script clover"       --identifier $ID.EFIFOLDERCLOVER.pkg --version "$VER" --install-location /Private/tmp          "$COMP/efifolderclover.pkg"
pkgbuild --quiet --root ./PKG/uninstall       --scripts "./PKG/script/script uninstall"    --identifier $ID.uninstall.pkg       --version "$VER" --install-location /                     "$COMP/uninstall.pkg"

# Final product package: expand the components next to the Distribution and the resources,
# then flatten (productbuild cannot write the .rtfd resources)
PD="$WORK/Package-DIR"
mkdir -p "$PD"
for P in statusbarapp agents efifolderoc efifolderclover uninstall; do
  pkgutil --expand "$COMP/$P.pkg" "$PD/$P.pkg"
done
sed "/<pkg-ref /s/version=\"1\.0\"/version=\"$VER\"/" ./PKG/Resources/Distribution > "$PD/Distribution"
cp -R ./PKG/Resources/Resources "$PD/"
pkgutil --flatten "$PD" "$R/$PKG_NAME"
[ -s "$R/$PKG_NAME" ] || { echo "error: $PKG_NAME was not produced"; exit 1; }

# Real Mac installer (Intel Macs without OpenCore or Clover), next to the kext and the app
if [ -f ./tools/Install_RealMac.command ]; then
  cp -f ./tools/Install_RealMac.command "$R/"
  chmod 755 "$R/Install_RealMac.command"
fi

# ---------------------------------------------------------------- pages and notices
[ -f "Support Donate.html" ] && cp -f "Support Donate.html" "$R/"
# License notices that must accompany the distribution
for f in THIRD-PARTY-NOTICES.md LICENSE-GPL-2.0.txt; do
  [ -f "./$f" ] && cp -f "./$f" "$R/"
done
# PayPal icon on the donation page (osxutils seticon, x86_64)
if [ -f "$R/Support Donate.html" ] && [ -x ./PKG/script/SETICON/seticon ] && [ -f ./PKG/script/SETICON/Paypal.icns ]; then
  ./PKG/script/SETICON/seticon -d ./PKG/script/SETICON/Paypal.icns "$R/Support Donate.html" \
    || echo "seticon skipped (x86_64 tool: needs an Intel Mac or Rosetta)"
fi

echo "= = = = = = = = = = = = = = = = = = = = = = = = ="
echo "$PKG_NAME $VER OK - Completed Done!"
echo "= = = = = = = = = = = = = = = = = = = = = = = = ="
# Open release (guarded: headless CI runners have no GUI session)
open "$R" 2>/dev/null || true
