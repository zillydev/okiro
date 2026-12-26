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
[ ! -e "$ROOT/$TMP/settings" ]
mkdir -p "$parent"
echo '{"low_battery_percent":0,"allow_display_sleep":false}' >"$OKIRO_CONFIG"
# The first toggle can race the watcher if the battery is below the default cutoff.
attempt=0
until "$BIN" --toggle 2>"$TMP/toggle.log"; do
    grep -q "blocked by low battery" "$TMP/toggle.log"
    [ "$attempt" -lt 80 ] || exit 1
    sleep 0.05
    attempt=$((attempt + 1))
done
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
atomic_save '{"lid_warning_sound":'
await_error 'invalid config JSON'
touch "$parent/sibling"
rm "$parent/sibling"
sleep 0.25
[ "$(wc -l <"$TMP/daemon.log")" -eq 2 ]

"$BIN" --toggle
rm "$OKIRO_CONFIG"
rmdir "$parent"
sleep 0.25
[ ! -e "$parent" ]
mkdir "$parent"
atomic_save '{"lid_mode":"off","low_battery_percent":0}'
sleep 0.25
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
