#!/bin/sh
# shellcheck source=scripts/proof-lib.sh
. "$(dirname "$0")/../proof-lib.sh"

set_lid() {
    printf '%s\n' "$1" >"$TMP/lid.new"
    mv "$TMP/lid.new" "$OKIRO_LID_FILE"
}

warnings() {
    period=${2:-2s}
    printf '{"lid_warning_repeat":"%s","lid_warning_sound":%s,"low_battery_percent":0}\n' "$period" "$1" >"$TMP/config.new"
    saved_ms=$(python3 - "$TMP/config.new" "$OKIRO_CONFIG" <<'PY'
import os, sys, time
os.replace(sys.argv[1], sys.argv[2])
print(time.clock_gettime_ns(time.CLOCK_MONOTONIC) // 1000000)
PY
    )
    if [ -n "$PID" ]; then
        await_status ".config.lid_warning_sound == $1 and .config.lid_warning_repeat == \"$period\" and .config_error == null"
    fi
}

count() {
    status_matches ".alarm_count == $1 and .alarm_armed == $2"
    [ "$(wc -l <"$OKIRO_SOUND_LOG")" -eq "$1" ]
}

reload_repeat() {
    sleep 0.5
    warnings true "${1}s"
    await_status ".alarm_count == $2"
    count "$2" true
    awk -v line="$2" -v saved="$saved_ms" -v interval="$1" '
        NR == line - 1 { previous = $2 }
        NR == line {
            printf "Reload to %ds took %.0f ms since save, %.0f ms since last burst\n", interval, $2 - saved, $2 - previous
            if ($2 - saved < interval * 1000 || $2 - previous < interval * 1000 + 500) exit 1
        }
    ' "$OKIRO_SOUND_LOG"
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
await_status '.alarm_count == 2'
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
reload_repeat 3 3
warnings true off
count 3 false
reload_repeat 2 4

set_lid open
await_status '.lid_closed == false'
count 4 false
sleep 2.6
count 4 false

"$BIN" --toggle
set_lid closed
"$BIN" --toggle
status_matches '.state == "active_indefinite" and .lid_closed'
sleep 2.6
count 4 false

warnings false
set_lid open
await_status '.lid_closed == false'
set_lid closed
await_status '.lid_closed'
count 4 false
warnings true
count 4 false
set_lid open
await_status '.lid_closed == false'
set_lid closed
await_status '.alarm_count == 5'
count 5 true
"$BIN" --toggle
status_matches '.state == "idle" and .lid_closed'
count 5 false
sleep 2.6
count 5 false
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
