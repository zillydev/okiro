#!/bin/sh
# shellcheck source=scripts/proof-lib.sh
. "$(dirname "$0")/../proof-lib.sh"

printf 'protected\n' >"$OKIRO_SOCKET"
reject_daemon "unsafe or inaccessible"
grep -qx protected "$OKIRO_SOCKET"
rm "$OKIRO_SOCKET"
short_path=$OKIRO_SOCKET
OKIRO_SOCKET="$TMP/$(printf '%0104d' 0)"
reject_daemon "103 bytes"
OKIRO_SOCKET=$short_path

python3 - <<'PY'
import os, socket
with socket.socket(socket.AF_UNIX) as stale:
    stale.bind(os.environ["OKIRO_SOCKET"])
PY
echo '{"default_duration":"1h30m","low_battery_percent":0}' >"$OKIRO_CONFIG"
start_daemon
python3 - <<'PY'
import json, os, socket, struct

def connect():
    peer = socket.socket(socket.AF_UNIX)
    peer.settimeout(2)
    peer.connect(os.environ["OKIRO_SOCKET"])
    return peer

for size in (0, 4097, 0xffffffff):
    with connect() as peer:
        peer.sendall(struct.pack("!I", size))
        assert peer.recv(1) == b""
with connect() as peer:
    peer.sendall(b"\x00")
    assert peer.recv(1) == b""
for body in (b"\xff", b"not-json", b"[]", b'["daemon"]'):
    with connect() as peer:
        peer.sendall(struct.pack("!I", len(body)) + body)
        with peer.makefile("rb") as stream:
            length, = struct.unpack("!I", stream.read(4))
            assert 0 < length <= 1048576
            assert json.loads(stream.read(length))["ok"] is False
with connect() as peer:
    body = b'["--bar-sync"]'
    peer.sendall(struct.pack("!I", len(body)) + body)
PY
"$BIN" --bar-sync
check_assertion "$PID" none
"$BIN" --toggle
check_assertion "$PID" PreventUserIdleSystemSleep
stop_daemon INT
echo "ipc-boundaries passed (path safety, stale recovery, bounded frames and SIGINT cleanup)"
