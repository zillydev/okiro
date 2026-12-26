#!/bin/sh
# shellcheck source=scripts/proof-lib.sh
. "$(dirname "$0")/../proof-lib.sh"

TMPDIR="$ROOT/$TMP" clang -Wall -Wextra -Werror tests/alarm_audio.c -o "$TMP/alarm-audio"
"$TMP/alarm-audio"
grep -Eq '^alarm [0-9]+$' "$OKIRO_SOUND_LOG"
[ "$(wc -l <"$OKIRO_SOUND_LOG")" -eq 1 ]
