#!/bin/sh
# shellcheck source=scripts/proof-lib.sh
. "$(dirname "$0")/../proof-lib.sh"

echo '{"low_battery_percent":0}' >"$OKIRO_CONFIG"
start_daemon --socket "$OKIRO_SOCKET"
owner=$PID
"$BIN" start 1h --lid off
check_assertion "$owner" PreventUserIdleSystemSleep
check_assertion "$owner" PreventSystemSleep absent
"$BIN" end
check_assertion "$owner" none
"$BIN" start --keep-display --lid ac
check_assertion "$owner" PreventUserIdleDisplaySleep
check_assertion "$owner" PreventSystemSleep
check_assertion "$owner" PreventUserIdleSystemSleep absent
"$BIN" end
check_assertion "$owner" none
"$BIN" toggle
check_assertion "$owner" PreventUserIdleSystemSleep
stop_daemon
check_assertion "$owner" none
echo "live-assertions passed (pid $owner, idle, display and lid assertions, end and SIGTERM cleanup)"
