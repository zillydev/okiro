#!/bin/sh
# shellcheck source=scripts/proof-lib.sh
. "$(dirname "$0")/../proof-lib.sh"

echo '{"lid_mode":"off","low_battery_percent":0}' >"$OKIRO_CONFIG"
start_daemon
owner=$PID
"$BIN" --toggle
check_assertion "$owner" PreventUserIdleSystemSleep
check_assertion "$owner" PreventSystemSleep absent
"$BIN" --toggle
check_assertion "$owner" none
echo '{"allow_display_sleep":false,"lid_mode":"ac","low_battery_percent":0}' >"$OKIRO_CONFIG"
"$BIN" --toggle
await_assertion PreventUserIdleDisplaySleep
check_assertion "$owner" PreventSystemSleep
check_assertion "$owner" PreventUserIdleSystemSleep absent
"$BIN" --toggle
check_assertion "$owner" none
"$BIN" --toggle
check_assertion "$owner" PreventUserIdleDisplaySleep
stop_daemon
check_assertion "$owner" none
echo "live-assertions passed (pid $owner, idle, display and lid assertions, end and SIGTERM cleanup)"
