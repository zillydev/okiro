#!/bin/sh
# shellcheck source=scripts/proof-lib.sh
. "$(dirname "$0")/../proof-lib.sh"

TMPDIR="$ROOT/$TMP" clang -Wall -Wextra -Werror tests/mach_timeout.c -o "$TMP/mach-timeout"
"$TMP/mach-timeout"
