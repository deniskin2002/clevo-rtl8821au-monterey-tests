#!/bin/bash
# Offline, official iperf source. No install or system/EFI changes.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
export LC_ALL=C
umask 077
cd "$(dirname "$0")"
BASE="$PWD"
trap 'echo; echo "Нажмите Enter, чтобы закрыть окно."; read -r _ || true' EXIT
[[ $(uname -s) == Darwin ]] || exit 1
echo 'de018b5252e2a7068c89fac8b35a295d83334f2b7814aa9532a2a8107b04a4a9  iperf-3.22.1.tar.gz' | /usr/bin/shasum -a 256 -c -
/usr/bin/xcrun -f clang >/dev/null 2>&1 || { echo 'Нужны инструменты компиляции Xcode/CLT. Бинарный iperf3 пока не создан.'; exit 1; }
mkdir -p "$BASE/Builds"
WORK=$(mktemp -d "$BASE/Builds/iperf3-XXXXXX")
/usr/bin/tar -xzf iperf-3.22.1.tar.gz -C "$WORK"
cd "$WORK/iperf-3.22.1"
# TCP/UDP LAN tests need no OpenSSL, authentication or extra libraries.
CC=$(/usr/bin/xcrun -f clang) CFLAGS='-arch x86_64 -mmacosx-version-min=12.0 -O2' LDFLAGS='-arch x86_64 -mmacosx-version-min=12.0' ./configure --disable-shared --enable-static --without-openssl > "$WORK/configure.log" 2>&1 || { tail -n 50 "$WORK/configure.log"; exit 1; }
/usr/bin/make -j2 > "$WORK/make.log" 2>&1 || { tail -n 50 "$WORK/make.log"; exit 1; }
BIN="$WORK/iperf-3.22.1/src/iperf3"
[[ -s "$BIN" ]] || exit 1
/usr/bin/lipo -archs "$BIN" | /usr/bin/grep -qx x86_64
/usr/bin/otool -L "$BIN" > "$WORK/dependencies.txt"
if /usr/bin/grep -E '/(usr/local|opt|Cellar)/|libiperf' "$WORK/dependencies.txt"; then echo 'External dependency found; refusing to package'; exit 1; fi
/usr/bin/codesign --force --sign - "$BIN"
/usr/bin/codesign --verify --strict "$BIN"
[[ ! -e "$BASE/iperf3" ]] || { echo 'Существующий iperf3 сохранён. Новый находится в папке Builds.'; exit 1; }
/bin/cp "$BIN" "$BASE/iperf3"
"$BASE/iperf3" --version
/usr/bin/shasum -a 256 "$BASE/iperf3" > "$WORK/receipt.txt"
echo 'iperf3 создан рядом с Diagnose-WiFi.command. Системная установка не выполнялась.'
