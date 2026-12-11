#!/bin/bash
# Builds only into this package. No PKG, no install, no EFI access, no sudo.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
export LC_ALL=C
umask 077
cd "$(dirname "$0")"
BASE="$PWD"
trap 'echo; echo "Нажмите Enter, чтобы закрыть окно."; read -r _ || true' EXIT
[[ $(uname -s) == Darwin ]] || { echo 'Run on macOS'; exit 1; }
echo 'Варианты: E00 — измерения; E01 — RX32K; E02 — HT20; E03 — BA timer; E04 — вместе.'
VARIANT="${1:-}"
if [[ -z "$VARIANT" ]]; then read -r -p 'Вариант (первый тест E02): ' VARIANT; fi
case "$VARIANT" in E00|E01|E02|E03|E04) ;; *) exit 1;; esac
[[ -x /usr/bin/xcodebuild ]] || { echo 'Нужен полный Xcode; kext не собран.'; exit 1; }
/usr/bin/xcodebuild -version >/dev/null 2>&1 || { echo 'Полный Xcode не выбран; kext не собран.'; exit 1; }
SDK=$(/usr/bin/xcrun --sdk macosx --show-sdk-path)
[[ -d "$SDK/System/Library/Frameworks/Kernel.framework/Headers" ]] || { echo 'В SDK нет заголовков Kernel.framework'; exit 1; }
# Verify all package input hashes, not the stale upstream MANIFEST.sha256.
/usr/bin/shasum -a 256 -c Package-SHA256.txt >/dev/null || { echo 'Package checksum mismatch'; exit 1; }
mkdir -p "$BASE/Builds"
WORK=$(mktemp -d "$BASE/Builds/$VARIANT-XXXXXX")
echo "Каталог сборки: $WORK"
/usr/bin/ditto "$BASE/Source" "$WORK/Source"
cd "$WORK/Source"
/usr/bin/patch --batch --fuzz=0 --dry-run -p1 < "$BASE/Patches/$VARIANT.patch"
/usr/bin/patch --batch --fuzz=0 -p1 < "$BASE/Patches/$VARIANT.patch"
VERSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' Driver/Info.plist)
/usr/bin/xcodebuild -project macOS-RTL-WIFI.xcodeproj -target macOS-RTL-WIFI -configuration Release build ARCHS=x86_64 ONLY_ACTIVE_ARCH=NO MACOSX_DEPLOYMENT_TARGET=12.0 MODULE_VERSION="$VERSION" SYMROOT="$WORK/products" OBJROOT="$WORK/objects" > "$WORK/build.log" 2>&1 || { echo "Сборка не прошла. Лог: $WORK/build.log"; exit 1; }
KEXT="$WORK/products/Release/macOS-RTL-WIFI.kext"
[[ -s "$KEXT/Contents/MacOS/macOS-RTL-WIFI" ]] || exit 1
/usr/bin/codesign --verify --strict "$KEXT"
/usr/bin/lipo -archs "$KEXT/Contents/MacOS/macOS-RTL-WIFI" | /usr/bin/grep -qx x86_64
{
 echo "variant=$VARIANT"
 echo 'source_commit=d7503dff0118deae7499279972c52292bdb7951e'
 /usr/bin/xcodebuild -version
 /usr/bin/xcrun --sdk macosx --show-sdk-version
 /usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$KEXT/Contents/Info.plist"
 /usr/bin/shasum -a 256 "$KEXT/Contents/MacOS/macOS-RTL-WIFI"
 /usr/bin/otool -l "$KEXT/Contents/MacOS/macOS-RTL-WIFI" | /usr/bin/awk '$1=="uuid"{print "MachO_UUID=" $2}'
} > "$WORK/receipt.txt"
echo "Собран экспериментальный kext: $KEXT"
echo 'Он НЕ установлен и НЕ добавлен в OpenCore. См. TEST-AND-ROLLBACK-RU.txt.'
