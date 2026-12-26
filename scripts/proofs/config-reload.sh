#!/bin/sh
# shellcheck source=scripts/proof-lib.sh
. "$(dirname "$0")/../proof-lib.sh"

parent="$ROOT/$TMP/settings/okiro"
export OKIRO_CONFIG="$parent/config.json"
atomic_save() {
    printf '%s\n' "$1" >"$parent/editor.tmp"
    mv "$parent/editor.tmp" "$OKIRO_CONFIG"
}

start_daemon
status_matches '.config_error == null and .config == {"default_duration":"indefinite","allow_display_sleep":true,"lid_mode":"battery","low_battery_percent":10,"ignore_battery_on_ac":true,"sounds":true,"show_bar_timer":false}'
[ ! -e "$ROOT/$TMP/settings" ]
[ ! -e "$OKIRO_CONFIG" ]
mkdir -p "$parent"
printf '%s\n' '{"default_duration":"2m","low_battery_percent":0}' >"$OKIRO_CONFIG"
await_status '.config.default_duration == "2m" and .config_error == null'
"$BIN" toggle
status_matches '.state == "active_timed" and .elapsed_secs + .remaining_secs == 120 and .disable_sleep_active'
check_assertion "$PID" PreventUserIdleSystemSleep

atomic_save '{"allow_display_sleep":false,"low_battery_percent":0}'
await_status '.state == "active_timed" and .effective.allow_display_sleep == false and .power_ok'
check_assertion "$PID" PreventUserIdleDisplaySleep
check_assertion "$PID" PreventUserIdleSystemSleep absent
atomic_save '{"allow_display_sleep":true,"low_battery_percent":0}'
await_status '.effective.allow_display_sleep and .power_ok'
check_assertion "$PID" PreventUserIdleSystemSleep
check_assertion "$PID" PreventUserIdleDisplaySleep absent

printf '%s\n' '{"show_bar_timer":true,"low_battery_percent":0}' >"$OKIRO_CONFIG"
await_status '.config.show_bar_timer and .config_error == null'
jq -S '{config, effective, assertions, state}' "$TMP/status" >"$TMP/good"
[ ! -s "$TMP/daemon.log" ]
atomic_save '{"allowDisplaySleep":false}'
await_status '(.config_error // "") | contains("allowDisplaySleep")'
grep -q "unknown config key 'allowDisplaySleep'" "$TMP/daemon.log"
jq -S '{config, effective, assertions, state}' "$TMP/status" | cmp "$TMP/good" -
check_assertion "$PID" PreventUserIdleSystemSleep
atomic_save '{"sounds":'
await_status '(.config_error // "") | contains("invalid config JSON")'
grep -q 'invalid config JSON' "$TMP/daemon.log"
jq -S '{config, effective, assertions, state}' "$TMP/status" | cmp "$TMP/good" -
check_assertion "$PID" PreventUserIdleSystemSleep
touch "$parent/sibling"
rm "$parent/sibling"
sleep 0.25
[ "$(wc -l <"$TMP/daemon.log")" -eq 2 ]

rm "$OKIRO_CONFIG"
rmdir "$parent"
await_status '.config_error == null and .config.low_battery_percent == 10 and .config.show_bar_timer == false'
[ ! -e "$parent" ]
mkdir "$parent"
atomic_save '{"default_duration":"3h","low_battery_percent":0,"lid_mode":"off"}'
await_status '.config.default_duration == "3h" and .config_error == null and .disable_sleep_active == false'
check_assertion "$PID" PreventSystemSleep absent

# A burst must settle on the final inode, including its subsequent in-place write.
python3 - <<'PY'
import os
from pathlib import Path
path = Path(os.environ["OKIRO_CONFIG"])
tmp = path.with_suffix(".tmp")
for _ in range(100):
    tmp.write_text("{")
    tmp.replace(path)
tmp.write_text('{"default_duration":"4h","low_battery_percent":0}')
tmp.replace(path)
PY
await_status '.config.default_duration == "4h" and .config_error == null'
printf '%s\n' '{"default_duration":"5h","low_battery_percent":0}' >"$TMP/expected"
cat "$TMP/expected" >"$OKIRO_CONFIG"
inode=$(stat -f '%i' "$OKIRO_CONFIG")
await_status '.config.default_duration == "5h" and .config_error == null'
[ "$(wc -l <"$TMP/daemon.log")" -eq 2 ]
await_status '.state == "active_timed" and .elapsed_secs >= 1 and .remaining_secs + .elapsed_secs == 120'
"$BIN" end
jq -e 'keys == ["session_count","session_durations","total_run_time_secs"] and .session_count == 1 and .total_run_time_secs > 0 and .session_durations == [.total_run_time_secs]' "$OKIRO_STATE_DIR/stats.json" >/dev/null
stop_daemon
cmp "$TMP/expected" "$OKIRO_CONFIG"
[ "$inode" = "$(stat -f '%i' "$OKIRO_CONFIG")" ]

# A manual reload must consume pending notifications without erasing a later override.
override="$ROOT/$TMP/explicit.json"
printf '%s\n' '{"badKey":1}' >"$override"
start_daemon --config "$override"
status_matches '((.config_error // "") | contains("badKey")) and .config.default_duration == "indefinite"'
grep -q "unknown config key 'badKey'" "$TMP/daemon.log"
printf '%s\n' '{"default_duration":"8m","low_battery_percent":0}' >"$override"
"$BIN" reload
"$BIN" start --lid off --keep-display
touch "$ROOT/$TMP/other"
sleep 0.25
status_matches '.config.default_duration == "8m" and .config_error == null and .effective == {"allow_display_sleep":false,"lid_mode":"off"}'
"$BIN" reload
status_matches '.effective.allow_display_sleep and .effective.lid_mode == "battery"'
printf '%s\n' '{"default_duration":"9m","low_battery_percent":0}' >"$override"
await_status '.config.default_duration == "9m"'
stop_daemon
echo "config-reload passed (ancestor creation, atomic and in-place writes, real assertions, invalid recovery, sibling filtering, recreation, burst, stats and explicit reload)"
