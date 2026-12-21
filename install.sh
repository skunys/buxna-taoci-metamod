#!/bin/sh
# Pick the right build for a cstrike folder and run its installer.
#
#   ./install.sh /path/to/cstrike              # by this machine
#   ./install.sh /path/to/cstrike windows
#   ./install.sh /path/to/cstrike linux32      # 32-bit HLDS / ReHLDS (full package)
#   ./install.sh /path/to/cstrike linux64      # 64-bit engine only (full package)
#
# Every folder is self-contained; this script just forwards to its install.sh,
# so you can also run one of those directly.

set -e

GAME="${1:-}"
VARIANT="${2:-}"
HERE=$(cd "$(dirname "$0")" && pwd)

if [ -z "$GAME" ]; then
    echo "usage: $0 /path/to/cstrike [windows|linux32|linux64]" >&2
    exit 1
fi

if [ -z "$VARIANT" ]; then
    case "$(uname -s 2>/dev/null)" in
        Linux)
            case "$(uname -m)" in
                x86_64|amd64) VARIANT=linux64 ;;
                *)            VARIANT=linux32 ;;
            esac
            ;;
        *) VARIANT=windows ;;
    esac
    echo "detected variant: $VARIANT"
fi

case "$VARIANT" in
    windows|linux32|linux64) ;;
    *)
        echo "unknown variant '$VARIANT' (windows, linux32, linux64)" >&2
        exit 1
        ;;
esac

if [ ! -d "$HERE/$VARIANT" ]; then
    echo "missing folder: $HERE/$VARIANT" >&2
    exit 1
fi

exec sh "$HERE/$VARIANT/install.sh" "$GAME"
