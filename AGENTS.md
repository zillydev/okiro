# okiro (起きろ)

The Blood 0.0.19 controller coordinates macOS keep-awake sessions, configuration, statistics, sound and SketchyBar. The [design](docs/specs/2026-12-26-okiro-design.md) describes the full application. The [command contract](commands.md) lists the live CLI, environment, JSON fields and SketchyBar item names.

## Commands

The Makefile uses `$HOME/.blood/bin/blood` and prepends its directory to `PATH`. Tests and proofs use disposable paths under `.blood`. Proofs require macOS, jq and Python 3.

| Command | What it does |
|---|---|
| `make lint` | Typecheck and lint Blood, check both native shims, shell scripts and launch agent template |
| `make test` | Run lint and the full Blood test suite |
| `make proofs` | Build the release binary, run model and property checks, and execute all isolated daemon proofs |
| `make build` | Build the release CLI and daemon at `bin/okiro` |
| `make clean` | Remove local compiler output and binaries |

## Domain contract

- Keep `src/domain.blood` and `parse_config` pure. Only the test batch depends on `verify`.
- Seed `now_secs` with the clock origin. Each tick advances the clock by the full delta. A timed session accrues only the interval through its deadline. While active, the CLI rejects timed starts and routes indefinite starts through `SwitchIndefinite`, which preserves elapsed time and merges supplied flags with existing overrides. Extensions apply only to timed sessions.
- Pass ownership of the state to `step`. Use the returned state to derive the complete power request and bar projection. The effects describe sound, persistence, startup cleanup and unrepresentable statistics. Counters saturate at the unsigned 64-bit limit.
- Project one `okiro` item. Set only its icon, icon color, label and label visibility.

## Platform boundaries

- `Controller.startup()` loads configuration and statistics independently and reconciles orphaned system sleep state before polling the battery. Keep a single controller for the session. Supply ticks and battery updates via `dispatch`. Check `power_ok`, `persist_pending` and the return value of `shutdown()`. A failed release stays tracked for retry.
- `src/main.blood` wires real platform layers for `daemon` only. `InMemory` supplies deterministic services for controller and command tests. CLI clients send one JSON argument array per connection. Each request and reply has a four-byte big-endian length prefix. Requests are limited to 4096 bytes and replies to 1 MiB.
- `native/ipc.c` manages socket ownership, bounded frame I/O and kqueue. It watches the nearest existing config directory plus the file, verifies inode identity after registration and debounces signature changes for 90 ms. The 30-second power sweep also checks the config path. `src/daemon.blood` applies whole monotonic seconds with fractional carry, polls battery every 30 seconds and handles signal cleanup. The host owns item visibility.
- Every test and proof uses isolated config, state and socket paths, `BAR_NAME=okiro-test-nonexistent`, `OKIRO_DRY_PMSET=1` and `OKIRO_NO_SOUND=1`. Proofs exercise actual IOKit assertions and read `pmset -g assertions`. Stop and reap every daemon through the proof cleanup trap. Never touch the live bar, modify system settings, run the user-only installer or install launch agents in tests.
- Resolve the config path once in `main` and pass the same path to the disk reader and native watcher. Config and stats locations use flags, environment variables and home defaults in that order. `ConfigStore` is read-only. `StatsStore` atomically replaces `stats.json` when history changes.

## Verification

The safety model explores 42,048 reachable states with 37 actions per state. It checks the exact power policy and six bar arguments, and audits transitions against a nonempty statistics history before reducing elapsed time to zero or one second and remaining time to one or two seconds. Battery cases include no battery and 9%, 10% and 99% on both power sources with thresholds of 0%, 10% and 99%. Domain tests check all integer thresholds and battery readings. The independent countdown model checks one-second ticks for starts of one through sixty seconds. Property tests cover larger values, config round trips and sequences of sessions.

The [live config proof](scripts/proofs/config-reload.sh) exercises the release binary with missing directories, editor saves, error recovery and read-only inspection of IOKit assertions.

Before handing over a change, run `make test` and `make proofs` and verify that no proof processes remain. Report the checks and any untested behavior.
