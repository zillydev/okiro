#!/bin/sh
set -eu
ROOT=$(CDPATH='' cd "$(dirname "$0")/../.." && pwd)
cd "$ROOT"
BIN=$ROOT/bin/okiro
mkdir -p .blood
TMP=$(mktemp -d .blood/proof.XXXXXX)
export OKIRO_CONFIG="$ROOT/$TMP/config.json" OKIRO_LID_FILE="$ROOT/$TMP/lid" OKIRO_STATUS_FILE="$ROOT/$TMP/status" OKIRO_SOCKET="$TMP/s"
export OKIRO_SOUND_LOG="$ROOT/$TMP/sound.log"
export OKIRO_DRY_PMSET=1 OKIRO_NO_SOUND=1 BAR_NAME=okiro-test-nonexistent
PID=
SECOND=

stop_child() {
    child=$1
    kill -"${2:-TERM}" "$child" 2>/dev/null || :
    i=0
    while kill -0 "$child" 2>/dev/null && [ "$i" -lt 100 ]; do
        sleep 0.05
        i=$((i + 1))
    done
    if kill -0 "$child" 2>/dev/null; then kill -KILL "$child" 2>/dev/null || :; fi
    wait "$child"
}

cleanup() {
    result=$?
    trap - EXIT
    trap '' HUP INT TERM
    if [ -n "$SECOND" ]; then stop_child "$SECOND" || :; fi
    if [ -n "$PID" ]; then stop_child "$PID" || result=1; fi
    if [ "$result" -ne 0 ]; then cat "$TMP"/*.log >&2 2>/dev/null || :; fi
    rm -rf "$TMP"
    exit "$result"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

start_daemon() {
    "$BIN" >>"$TMP/daemon.log" 2>&1 &
    PID=$!
    i=0
    until [ -S "$OKIRO_SOCKET" ] && "$BIN" --bar-sync 2>/dev/null; do
        kill -0 "$PID" 2>/dev/null && [ "$i" -lt 100 ] || { echo "daemon failed to start" >&2; exit 1; }
        sleep 0.05
        i=$((i + 1))
    done
    check_assertion "$PID" none
    [ "$(stat -f %Lp "$OKIRO_SOCKET")" = 600 ]
}

stop_daemon() {
    old=$PID
    stop_child "$PID" "${1:-TERM}"
    PID=
    [ ! -e "$OKIRO_SOCKET" ]
    if kill -0 "$old" 2>/dev/null; then echo "daemon $old still running" >&2; exit 1; fi
}

await_assertion() {
    attempt=0
    while [ "$attempt" -lt 80 ]; do
        kill -0 "$PID"
        if (check_assertion "$PID" "$@") 2>/dev/null; then return; fi
        sleep 0.05
        attempt=$((attempt + 1))
    done
    check_assertion "$PID" "$@"
}

check_assertion() {
    /usr/bin/pmset -g assertions >"$TMP/assertions"
    awk -v pid="$1" -v kind="$2" -v want="${3:-present}" '
        $1 == "pid" && ($2 == pid || index($2, pid "(") == 1) {
            count++
            if (index($0, kind) && index($0, "okiro keep-awake session")) found=1
        }
        END { exit (kind == "none" ? count != 0 : (want == "present") != (found == 1)) }
    ' "$TMP/assertions" || {
        echo "unexpected assertions for pid $1, expected $2 ${3:-present}" >&2
        grep -F "$1(" "$TMP/assertions" >&2 || :
        exit 1
    }
}

reject_daemon() {
    reason=$1
    "$BIN" >"$TMP/duplicate.log" 2>&1 &
    SECOND=$!
    i=0
    while kill -0 "$SECOND" 2>/dev/null && [ "$i" -lt 40 ]; do
        sleep 0.05
        i=$((i + 1))
    done
    if kill -0 "$SECOND" 2>/dev/null || wait "$SECOND"; then echo "unexpected daemon accepted" >&2; exit 1; fi
    SECOND=
    grep -q "$reason" "$TMP/duplicate.log"
}

status_matches() {
    if ! jq -e "$1" "$OKIRO_STATUS_FILE" >/dev/null; then
        echo "unexpected snapshot, expected $1" >&2
        cat "$OKIRO_STATUS_FILE" >&2
        exit 1
    fi
}

await_status() {
    attempt=0
    while [ "$attempt" -lt 100 ]; do
        kill -0 "$PID"
        if jq -e "$1" "$OKIRO_STATUS_FILE" >/dev/null; then return; fi
        sleep 0.05
        attempt=$((attempt + 1))
    done
    status_matches "$1"
}
