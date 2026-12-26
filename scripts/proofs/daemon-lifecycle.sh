#!/bin/sh
# shellcheck source=scripts/proof-lib.sh
. "$(dirname "$0")/../proof-lib.sh"

reject() {
    if "$BIN" "$@" >"$TMP/error" 2>&1; then echo "unexpected success for $*" >&2; exit 1; fi
    grep -q '^okiro:' "$TMP/error"
}

echo '{"low_battery_percent":0}' >"$OKIRO_CONFIG"
start_daemon
reject_daemon "already listening"
status_matches '.state == "idle"'

reject start 0m
reject start 1h1h
reject extend 20m
reject start 1h --lid wrong
reject start --keep-display --keep-display
reject reload extra
reject status --bad

"$BIN" start 2s
status_matches '.state == "active_timed" and .remaining_secs > 0'
await_status '.state == "idle" and .stats.session_durations == [2] and .assertions == []'
"$BIN" stats | grep -q 'Total seconds · 2'
"$BIN" reset-stats
status_matches '.stats.session_count == 0 and .stats.session_durations == []'
jq -e '.session_count == 0' "$OKIRO_STATE_DIR/stats.json" >/dev/null

"$BIN" start 1h --keep-display --lid ac
"$BIN" extend 30m
status_matches '.elapsed_secs + .remaining_secs == 5400 and (.effective.allow_display_sleep | not) and .effective.lid_mode == "ac" and .config.allow_display_sleep and .config.lid_mode == "battery"'
"$BIN" start indefinite
status_matches '.state == "active_indefinite" and .remaining_secs == 0 and .effective.lid_mode == "ac"'
"$BIN" reload
status_matches '.effective.allow_display_sleep and .effective.lid_mode == "battery" and .disable_sleep_active'
echo '{"lid_mode":"off","low_battery_percent":0,"sounds":false,"show_bar_timer":true}' >"$OKIRO_CONFIG"
"$BIN" reload
"$BIN" bar-sync
status_matches '.state == "active_indefinite" and (.disable_sleep_active | not) and .config.lid_mode == "off" and .config.show_bar_timer and (.config.sounds | not)'
await_status '.elapsed_secs >= 1'
"$BIN" toggle
status_matches '.state == "idle" and .assertions == [] and .effective == null and .stats.session_count == 1'
stop_daemon
reject status

start_daemon --socket "$OKIRO_SOCKET" --state-dir "$OKIRO_STATE_DIR"
status_matches '.config.show_bar_timer and .stats.session_count == 1'
stop_daemon
printf '{"session_count":' >"$OKIRO_STATE_DIR/stats.json"
start_daemon
status_matches '.config.show_bar_timer and .stats.session_count == 0 and .config_error == null'
stop_daemon
echo "daemon-lifecycle passed (expiry, extension, overrides, reload, bar, duplicate rejection, persistence and recovery)"
