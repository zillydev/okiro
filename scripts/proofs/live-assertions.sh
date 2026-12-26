#!/bin/sh
# shellcheck source=scripts/proof-lib.sh
. "$(dirname "$0")/../proof-lib.sh"

check_assertion() {
    /usr/bin/pmset -g assertions >"$TMP/assertions"
    awk -v pid="$owner" -v kind="$1" '
        $1 == "pid" && ($2 == pid || index($2, pid "(") == 1) {
            count++
            if (index($0, kind) && index($0, "okiro keep-awake session")) found=1
        }
        END { exit (kind == "none" ? count != 0 : !found) }
    ' "$TMP/assertions" || {
        echo "unexpected assertions for pid $owner, expected $1" >&2
        grep -F "$owner(" "$TMP/assertions" >&2 || :
        exit 1
    }
}

start_daemon --socket "$OKIRO_SOCKET"
owner=$PID
"$BIN" start 1h
check_assertion PreventUserIdleSystemSleep
"$BIN" set display-sleep prevent
check_assertion PreventUserIdleDisplaySleep
check_assertion PreventUserIdleSystemSleep
"$BIN" end
check_assertion none
"$BIN" bar-click right
check_assertion PreventUserIdleSystemSleep
stop_daemon
check_assertion none
echo "live-assertions passed (pid $owner, idle and display assertions, end and SIGTERM cleanup)"
