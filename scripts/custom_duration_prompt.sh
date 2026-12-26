#!/bin/sh
set -eu
SCRIPT_DIR=$(CDPATH='' cd "$(dirname "$0")" && pwd)
OKIRO_BIN=${OKIRO_BIN:-"$SCRIPT_DIR/../bin/okiro"}
OSASCRIPT=${OSASCRIPT:-/usr/bin/osascript}
DUR=$("$OSASCRIPT" -e 'text returned of (display dialog "Keep awake for how long? (45m, 2h, 1h30m)" default answer "" with title "okiro")' 2>/dev/null) || exit 0
DUR=$(printf '%s' "$DUR" | tr -d '[:space:]')
case "$DUR" in
    '') exit 0 ;;
    -*) printf "okiro: invalid duration '%s'\n" "$DUR" >&2; exit 1 ;;
esac
exec "$OKIRO_BIN" start "$DUR"
