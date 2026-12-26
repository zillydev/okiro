#!/bin/sh
# shellcheck source=scripts/proof-lib.sh
. "$(dirname "$0")/../proof-lib.sh"

parent="$ROOT/$TMP/settings/okiro"
export OKIRO_CONFIG="$parent/config.json"
atomic_save() {
    printf '%s\n' "$1" >"$parent/editor.tmp"
    mv "$parent/editor.tmp" "$OKIRO_CONFIG"
}

await_error() {
    attempt=0
    until grep -q "$1" "$TMP/daemon.log"; do
        [ "$attempt" -lt 80 ] || exit 1
        sleep 0.05
        attempt=$((attempt + 1))
    done
    check_assertion "$PID" PreventUserIdleDisplaySleep
}

start_daemon
status_matches '.config.default_duration == "indefinite" and .config.low_battery_percent == 10 and .config_error == null'
[ ! -e "$ROOT/$TMP/settings" ]
mkdir -p "$parent"
echo '{"low_battery_percent":0,"allow_display_sleep":false}' >"$OKIRO_CONFIG"
await_status '.config.low_battery_percent == 0 and .config.allow_display_sleep == false'
"$BIN" --toggle
await_assertion PreventUserIdleDisplaySleep
atomic_save '{"allow_display_sleep":true,"low_battery_percent":0}'
await_assertion PreventUserIdleSystemSleep
check_assertion "$PID" PreventUserIdleDisplaySleep absent
echo '{"allow_display_sleep":false,"low_battery_percent":0}' >"$OKIRO_CONFIG"
await_assertion PreventUserIdleDisplaySleep
check_assertion "$PID" PreventUserIdleSystemSleep absent

[ ! -s "$TMP/daemon.log" ]
atomic_save '{"allowDisplaySleep":false}'
await_error "unknown config key 'allowDisplaySleep'"
await_status '(.config_error | contains("allowDisplaySleep")) and .config.allow_display_sleep == false and .state == "active_indefinite"'
atomic_save '{"lid_warning_sound":'
await_error 'invalid config JSON'
await_status '(.config_error | contains("invalid config JSON")) and .config.allow_display_sleep == false'
touch "$parent/sibling"
rm "$parent/sibling"
sleep 0.25
[ "$(wc -l <"$TMP/daemon.log")" -eq 2 ]

"$BIN" --toggle
rm "$OKIRO_CONFIG"
rmdir "$parent"
await_status '.config_error == null and .config.low_battery_percent == 10'
[ ! -e "$parent" ]
mkdir "$parent"
atomic_save '{"lid_mode":"off","low_battery_percent":0}'
await_status '.config.lid_mode == "off" and .config.low_battery_percent == 0'
"$BIN" --toggle
check_assertion "$PID" PreventUserIdleSystemSleep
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
tmp.write_text('{"allow_display_sleep":false,"low_battery_percent":0}')
tmp.replace(path)
PY
await_assertion PreventUserIdleDisplaySleep
printf '%s\n' '{"default_duration":"5h","low_battery_percent":0}' >"$TMP/expected"
cat "$TMP/expected" >"$OKIRO_CONFIG"
inode=$(stat -f '%i' "$OKIRO_CONFIG")
await_assertion PreventUserIdleSystemSleep
[ "$(wc -l <"$TMP/daemon.log")" -eq 2 ]
stop_daemon
cmp "$TMP/expected" "$OKIRO_CONFIG"
[ "$inode" = "$(stat -f '%i' "$OKIRO_CONFIG")" ]
echo "config-reload passed (ancestor creation, atomic and in-place writes, invalid recovery, sibling filtering, recreation and burst)"
