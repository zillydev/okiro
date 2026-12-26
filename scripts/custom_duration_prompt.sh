#!/bin/sh
set -eu
SCRIPT_DIR=$(CDPATH='' cd "$(dirname "$0")" && pwd)
OKIRO_BIN=${OKIRO_BIN:-"$SCRIPT_DIR/../bin/okiro"}
OSASCRIPT=${OSASCRIPT:-/usr/bin/osascript}
DUR=$("$OSASCRIPT" -e 'text returned of (display dialog "Keep awake for how long? (45m, 2h, 1h30m)" default answer "" with title "okiro")' 2>/dev/null) || exit 0
case $DUR in
    *[![:space:]]*) exec "$OKIRO_BIN" start "$DUR" ;;
    *) exit 0 ;;
esac
