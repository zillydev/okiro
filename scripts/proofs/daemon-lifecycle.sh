#!/bin/sh
# shellcheck source=scripts/proof-lib.sh
. "$(dirname "$0")/../proof-lib.sh"

reject() {
    if "$BIN" "$@" >"$TMP/error" 2>&1; then echo "unexpected success for $*" >&2; exit 1; fi
    grep -q '^okiro:' "$TMP/error"
}

start_daemon
reject_daemon "already listening"
status_matches '.state == "idle"'

reject start 0m
reject start 1h1h
reject extend 20m
reject set low-battery-threshold 17
reject set unknown true
reject bar-click middle
reject status --bad

"$BIN" start 2s
status_matches '.state == "active_timed" and .remaining_secs > 0'
sleep 3
status_matches '.state == "idle" and .stats.session_durations == [2] and .assertions == []'
"$BIN" stats | grep -q 'Total seconds · 2'
"$BIN" reset-stats
status_matches '.stats.session_count == 0 and .stats.session_durations == []'
jq -e '.stats.session_count == 0' "$OKIRO_STATE_DIR/state.json" >/dev/null

"$BIN" start 1h --keep-display --lid ac
"$BIN" extend 30m
status_matches '.elapsed_secs + .remaining_secs == 5400 and (.prefs.allow_display_sleep | not) and .prefs.lid_mode == "AcOnly"'
"$BIN" start indefinite
status_matches '.state == "active_indefinite" and .remaining_secs == 0'
"$BIN" set lid cycle
status_matches '.prefs.lid_mode == "Battery" and .disable_sleep_active'
"$BIN" set lid off
"$BIN" set display-sleep toggle
"$BIN" set low-battery off
"$BIN" set low-battery-threshold cycle
"$BIN" set ignore-battery-on-ac false
"$BIN" set sounds toggle
"$BIN" set bar-timer on
"$BIN" bar-sync
"$BIN" bar-click left
status_matches '.state == "active_indefinite" and (.disable_sleep_active | not) and (.prefs | .allow_display_sleep and .lid_mode == "Off" and .low_battery_threshold == 15 and .show_bar_timer and ((.end_on_low_battery or .ignore_battery_on_ac or .sounds_enabled) | not))'
"$BIN" toggle
status_matches '.state == "idle" and .assertions == []'
stop_daemon
reject status

start_daemon --socket "$OKIRO_SOCKET" --state-dir "$OKIRO_STATE_DIR"
status_matches '.prefs.show_bar_timer and .prefs.low_battery_threshold == 15'
stop_daemon
printf '{"prefs":' >"$OKIRO_STATE_DIR/state.json"
start_daemon
status_matches '.prefs.low_battery_threshold == 10 and (.prefs.show_bar_timer | not) and .stats.session_count == 0'
stop_daemon
echo "daemon-lifecycle passed (expiry, extension, preferences, bar, duplicate rejection, persistence and recovery)"
