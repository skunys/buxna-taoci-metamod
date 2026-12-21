#!/bin/sh
# Buxna Taoci Metamod + Hostage Suite - Linux 32-bit install
#
#   ./install.sh /path/to/hlds/cstrike
#
# Copies everything this package ships into a running server:
#   addons/hostagecap/dlls/hostage_cap_mm_i386.so   the metamod cap plugin
#   addons/amxmodx/plugins/cs16_hostage_suite.amxx  the AMXX suite
#   addons/amxmodx/configs/hostages/*.cfg           per-map hostage sets
#   models/3dm_hossie01..04.mdl                     hostage models
#
# It writes the one metamod line for you.  It prints (does not edit) the AMXX
# lines, and it never overwrites a hostage .cfg that is already on the server.
# Stop the server before running it: overwriting a loaded .amxx corrupts it.

set -e

GAME="${1:-}"
if [ -z "$GAME" ]; then
    echo "usage: $0 /path/to/cstrike" >&2
    exit 1
fi
if [ ! -d "$GAME/addons/amxmodx" ]; then
    echo "$GAME does not look like a cstrike folder (no addons/amxmodx)" >&2
    exit 1
fi

HERE=$(cd "$(dirname "$0")" && pwd)
FILE=hostage_cap_mm_i386.so
LINE="linux addons/hostagecap/dlls/hostage_cap_mm_i386.so"

# ---- metamod plugin -------------------------------------------------------
DLL_DIR="$GAME/addons/hostagecap/dlls"
PLUGINS_INI="$GAME/addons/metamod/plugins.ini"

mkdir -p "$DLL_DIR"
rm -f "$DLL_DIR/hostage_cap_mm_amd64.so"            # never leave the wrong arch behind
cp "$HERE/addons/hostagecap/dlls/$FILE" "$DLL_DIR/$FILE"
echo "plugin  -> $DLL_DIR/$FILE"

mkdir -p "$GAME/addons/metamod"
[ -f "$PLUGINS_INI" ] || : > "$PLUGINS_INI"
TMP="$PLUGINS_INI.tmp.$$"
grep -v "hostagecap/dlls/hostage_cap_mm" "$PLUGINS_INI" > "$TMP" || true
mv "$TMP" "$PLUGINS_INI"
printf '%s\n' "$LINE" >> "$PLUGINS_INI"
echo "metamod -> $PLUGINS_INI: $LINE"

# ---- AMXX suite ----------------------------------------------------------
mkdir -p "$GAME/addons/amxmodx/plugins"
cp "$HERE/addons/amxmodx/plugins/cs16_hostage_suite.amxx" "$GAME/addons/amxmodx/plugins/"
echo "suite   -> $GAME/addons/amxmodx/plugins/cs16_hostage_suite.amxx"

# ReAPI 5.29 module (32-bit, the only Linux build that exists)
if [ -f "$HERE/addons/amxmodx/modules/reapi_amxx_i386.so" ]; then
    mkdir -p "$GAME/addons/amxmodx/modules"
    cp "$HERE/addons/amxmodx/modules/reapi_amxx_i386.so" "$GAME/addons/amxmodx/modules/"
    echo "reapi   -> $GAME/addons/amxmodx/modules/reapi_amxx_i386.so (5.29)"
fi

mkdir -p "$GAME/addons/amxmodx/configs/hostages"
for cfg in "$HERE/addons/amxmodx/configs/hostages/"*.cfg; do
    dest="$GAME/addons/amxmodx/configs/hostages/$(basename "$cfg")"
    if [ -f "$dest" ]; then
        echo "config  -> $dest (exists, kept: that is your saved set)"
    else
        cp "$cfg" "$dest"
        echo "config  -> $dest"
    fi
done

mkdir -p "$GAME/models"
for mdl in "$HERE/models/"*.mdl; do
    cp "$mdl" "$GAME/models/"
    echo "model   -> $GAME/models/$(basename "$mdl")"
done

# ---- report --------------------------------------------------------------
MODULES="$GAME/addons/amxmodx/configs/modules.ini"
if [ -f "$MODULES" ] && ! grep -qE '^[[:space:]]*reapi[[:space:]]*$' "$MODULES"; then
    echo
    echo "WARNING: 'reapi' is still commented out in $MODULES"
    echo "         The module is installed now; the suite's round flow needs the line uncommented."
fi

cat <<EOF

Files are in place. Two lines still have to be set by hand:

  1. $GAME/addons/amxmodx/configs/modules.ini
       reapi                     (uncomment)

  2. $GAME/addons/amxmodx/configs/plugins.ini
       ; comment out the old separate ones, then add:
       cs16_hostage_suite.amxx

Restart, then check:
  meta list      -> Buxna Taoci Metamod  v1.5  RUN
  hostage_cap    -> 2 (default)
  hostage_status -> map, cap, hostages in the world, saved points
  amx_plugins    -> Hostage Suite 1.0  running

Live edits (running server, no restart, no node): hostage_add, hostage_move,
hostage_del, hostage_save, hostage_load, hostage_reset.  Full list + Serbian
guide: README.txt in this folder and UPUTSTVO-SR.md in the package root.

To rebuild the .amxx on the server, the sources are in this folder under
addons/amxmodx/scripting/ (not copied by this script).
EOF
