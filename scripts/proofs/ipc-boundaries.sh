#!/bin/sh
# shellcheck source=scripts/proof-lib.sh
. "$(dirname "$0")/../proof-lib.sh"

printf 'protected\n' >"$OKIRO_SOCKET"
reject_daemon "unsafe or inaccessible"
grep -qx protected "$OKIRO_SOCKET"
rm "$OKIRO_SOCKET"
reject_daemon "103 bytes" --socket "$TMP/$(printf '%0104d' 0)"

python3 - <<'PY'
import os, socket
with socket.socket(socket.AF_UNIX) as stale:
    stale.bind(os.environ["OKIRO_SOCKET"])
PY
start_daemon --socket "$OKIRO_SOCKET"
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
    peer.sendall(struct.pack("!I", 10) + b'["status"]')
PY
status_matches '.state == "idle"'
OSASCRIPT=/usr/bin/false scripts/custom_duration_prompt.sh
OSASCRIPT=/usr/bin/true scripts/custom_duration_prompt.sh
status_matches '.state == "idle"'
cat >"$TMP/prompt" <<'EOF'
#!/bin/sh
printf '%s\n' "$PROMPT_RESPONSE"
EOF
chmod +x "$TMP/prompt"

run_prompt() {
    PROMPT_RESPONSE="$1" OSASCRIPT="$TMP/prompt" OKIRO_BIN="$BIN" scripts/custom_duration_prompt.sh
}

run_prompt '   '
status_matches '.state == "idle"'
run_prompt '1h 30m'
status_matches '.state == "active_timed" and .remaining_secs + .elapsed_secs == 5400'
"$BIN" end
run_prompt '  30m  '
status_matches '.state == "active_timed" and .remaining_secs + .elapsed_secs == 1800'
"$BIN" end
status_matches '.state == "idle" and .prefs.allow_display_sleep == true'
for input in '--keep-display' '  --keep-display  '; do
    if run_prompt "$input" 2>"$TMP/prompt-error"; then
        echo "prompt accepted an option as a duration" >&2
        exit 1
    fi
    grep -Fxq "okiro: invalid duration '--keep-display'" "$TMP/prompt-error"
    status_matches '.state == "idle" and .prefs.allow_display_sleep == true'
done
run_prompt indefinite
status_matches '.state == "active_indefinite"'
"$BIN" end
run_prompt '1h30m'
status_matches '.state == "active_timed" and .remaining_secs + .elapsed_secs == 5400'
stop_daemon INT
echo "ipc-boundaries passed (path safety, stale recovery, bounded frames, prompt and SIGINT cleanup)"
