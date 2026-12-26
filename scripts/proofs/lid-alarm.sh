#!/bin/sh
# shellcheck source=scripts/proof-lib.sh
. "$(dirname "$0")/../proof-lib.sh"

set_lid() {
    printf '%s\n' "$1" >"$TMP/lid.new"
    mv "$TMP/lid.new" "$OKIRO_LID_FILE"
}

warnings() {
    printf '{"lid_warning_repeat":"2s","lid_warning_sound":%s,"low_battery_percent":0}\n' "$1" >"$TMP/config.new"
    mv "$TMP/config.new" "$OKIRO_CONFIG"
    if [ -n "$PID" ]; then await_status ".config.lid_warning_sound == $1 and .config_error == null"; fi
}

count() {
    status_matches ".alarm_count == $1 and .alarm_armed == $2"
    [ "$(wc -l <"$OKIRO_SOUND_LOG")" -eq "$1" ]
}

[ "$OKIRO_NO_SOUND" = 1 ] && [ "$OKIRO_DRY_PMSET" = 1 ] || exit 1
: >"$OKIRO_SOUND_LOG"
warnings true
set_lid open
start_daemon
status_matches '.state == "idle" and .remaining_secs == null and .lid_closed == false and .config.lid_warning_repeat == "2s"'
"$BIN" --toggle
status_matches '.state == "active_indefinite" and .disable_sleep_active and .power_ok and .assertions == ["PreventUserIdleSystemSleep","PreventSystemSleep"]'
count 0 false
"$BIN" --toggle
status_matches '.state == "idle" and .assertions == [] and .disable_sleep_active == false'
count 0 false

"$BIN" --toggle
set_lid closed
await_status '.lid_closed and .alarm_count == 1'
count 1 true
await_status '.alarm_count >= 2'
count 2 true
awk '
    NF != 2 || $1 != "alarm" || $2 !~ /^[0-9]+$/ { exit 1 }
    NR == 1 { first = $2 }
    NR == 2 {
        delta = $2 - first
        printf "Alarm interval %.0f ms\n", delta
        if (delta < 1600 || delta > 2400) exit 1
    }
' "$OKIRO_SOUND_LOG"
set_lid open
await_status '.lid_closed == false'
count 2 false
sleep 2.6
count 2 false

"$BIN" --toggle
set_lid closed
"$BIN" --toggle
status_matches '.state == "active_indefinite" and .lid_closed'
sleep 2.6
count 2 false

warnings false
set_lid open
await_status '.lid_closed == false'
set_lid closed
await_status '.lid_closed'
count 2 false
warnings true
count 2 false
set_lid open
await_status '.lid_closed == false'
set_lid closed
await_status '.alarm_count == 3'
count 3 true
"$BIN" --toggle
status_matches '.state == "idle" and .lid_closed'
count 3 false
sleep 2.6
count 3 false
stop_daemon

: >"$OKIRO_SOUND_LOG"
start_daemon
status_matches '.state == "idle" and .lid_closed'
"$BIN" --toggle
count 0 false
set_lid open
await_status '.lid_closed == false'
set_lid closed
await_status '.alarm_count == 1 and .alarm_armed'
warnings false
count 1 false
sleep 2.6
count 1 false
stop_daemon
status_matches '.state == "idle" and .alarm_armed == false and .assertions == []'
echo "lid-alarm passed (silent toggles, closing edge, repeat, open, startup, reload, end and shutdown)"
