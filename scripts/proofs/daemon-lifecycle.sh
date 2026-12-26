#!/bin/sh
# shellcheck source=scripts/proof-lib.sh
. "$(dirname "$0")/../proof-lib.sh"

reject() {
    code=0
    "$BIN" "$@" >"$TMP/error" 2>&1 || code=$?
    if [ "$code" != 2 ] || ! grep -q '^okiro: invalid arguments' "$TMP/error"; then
        echo "expected invalid arguments for $*" >&2
        exit 1
    fi
}

echo '{"default_duration":"2s","low_battery_percent":0}' >"$OKIRO_CONFIG"
start_daemon
reject_daemon "already listening"
reject daemon
reject --help
reject --version
reject toggle
reject --toggle extra
reject --bar-sync --toggle
check_assertion "$PID" none
"$BIN" --toggle
check_assertion "$PID" PreventUserIdleSystemSleep
await_assertion none
"$BIN" --bar-sync
check_assertion "$PID" none
stop_daemon
if "$BIN" --toggle 2>"$TMP/error"; then exit 1; fi
grep -q 'cannot reach' "$TMP/error"
echo "daemon-lifecycle passed (invocation, duplicate rejection, expiry, sync and offline handling)"
