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
status_matches 'keys == ["alarm_armed","alarm_count","assertions","bar_ok","battery","config","config_error","disable_sleep_active","helper_available","lid_closed","power_ok","remaining_secs","state"] and
    .state == "idle" and .remaining_secs == null and .config_error == null and .helper_available and .power_ok and .bar_ok == false and
    (.battery | keys == ["has_battery","on_ac","percent"]) and
    .config == {"default_duration":"2s","allow_display_sleep":true,"lid_mode":"battery","low_battery_percent":0,"lid_warning_sound":true,"lid_warning_repeat":"1h"}'
idle_inode=$(stat -f '%i' "$OKIRO_STATUS_FILE")
reject_daemon "already listening"
reject daemon
reject --help
reject --version
reject toggle
reject --toggle extra
reject --bar-sync --toggle
check_assertion "$PID" none
"$BIN" --bar-sync
[ "$idle_inode" = "$(stat -f '%i' "$OKIRO_STATUS_FILE")" ]
"$BIN" --toggle
status_matches '.state == "active_timed" and .remaining_secs == 2'
[ "$idle_inode" != "$(stat -f '%i' "$OKIRO_STATUS_FILE")" ]
check_assertion "$PID" PreventUserIdleSystemSleep
await_status '.remaining_secs == 1'
await_assertion none
await_status '.state == "idle" and .remaining_secs == null and .assertions == []'
"$BIN" --bar-sync
check_assertion "$PID" none
stop_daemon
if "$BIN" --toggle 2>"$TMP/error"; then exit 1; fi
grep -q 'cannot reach' "$TMP/error"

# A failed replacement must leave its destination intact and discard its temporary file.
mkdir -p "$TMP/snapshots/blocked"
OKIRO_STATUS_FILE="$ROOT/$TMP/snapshots/blocked"
start_daemon
grep -q 'cannot publish status' "$TMP/daemon.log"
[ "$(ls -A "$TMP/snapshots")" = blocked ]
rmdir "$OKIRO_STATUS_FILE"
"$BIN" --bar-sync
status_matches '.state == "idle"'
stop_daemon
[ "$(ls -A "$TMP/snapshots")" = blocked ]

# Keep the test inputs and process logs outside the directory under inspection.
unset OKIRO_STATUS_FILE OKIRO_SOUND_LOG
mkdir "$TMP/runtime"
OKIRO_SOCKET="$TMP/runtime/s"
OKIRO_LID_FILE="$ROOT/$TMP/runtime/lid"
for mode in unset empty; do
    if [ "$mode" = empty ]; then export OKIRO_STATUS_FILE=""; fi
    start_daemon
    [ "$(ls -A "$TMP/runtime")" = s ]
    "$BIN" --toggle
    check_assertion "$PID" PreventUserIdleSystemSleep
    [ "$(ls -A "$TMP/runtime")" = s ]
    "$BIN" --toggle
    check_assertion "$PID" none
    [ "$(ls -A "$TMP/runtime")" = s ]
    stop_daemon
    [ -z "$(ls -A "$TMP/runtime")" ]
done
echo "daemon-lifecycle passed (invocation, duplicate rejection, expiry, sync, atomic snapshots, failed publication and socket-only operation)"
