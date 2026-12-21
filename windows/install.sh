#!/bin/sh
# Buxna Taoci Metamod - Windows install (run from Git Bash / MSYS)
#
#   ./install.sh /path/to/cstrike
#
# Only the cap plugin: the AMXX suite has its own Windows package.

set -e

GAME="${1:-}"
if [ -z "$GAME" ]; then
    echo "usage: $0 /path/to/cstrike" >&2
    exit 1
fi
if [ ! -d "$GAME/addons/metamod" ]; then
    echo "$GAME does not look like a cstrike folder (no addons/metamod)" >&2
    exit 1
fi

HERE=$(cd "$(dirname "$0")" && pwd)
FILE=hostage_cap_mm.dll
LINE="win32 addons/hostagecap/dlls/hostage_cap_mm.dll"

DLL_DIR="$GAME/addons/hostagecap/dlls"
PLUGINS_INI="$GAME/addons/metamod/plugins.ini"

mkdir -p "$DLL_DIR"
cp "$HERE/addons/hostagecap/dlls/$FILE" "$DLL_DIR/$FILE"
echo "copied  -> $DLL_DIR/$FILE"

[ -f "$PLUGINS_INI" ] || : > "$PLUGINS_INI"
TMP="$PLUGINS_INI.tmp.$$"
grep -v "hostagecap/dlls/hostage_cap_mm" "$PLUGINS_INI" > "$TMP" || true
mv "$TMP" "$PLUGINS_INI"
printf '%s\n' "$LINE" >> "$PLUGINS_INI"
echo "added   -> $PLUGINS_INI: $LINE"

echo
echo "Restart the server, then check:  meta list   and   hostage_cap"
