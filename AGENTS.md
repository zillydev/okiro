# okiro

Okiro is a Blood 0.0.19 keep-awake daemon. The [SketchyBar contract](docs/sketchybar-contract.md) covers invocation and diagnostics. The [design](docs/specs/2026-12-26-okiro-design.md) defines the six settings, power policy, lid warnings and SketchyBar integration.

## Commands

The Makefile resolves `blood` from `PATH` (prepending `$HOME/.blood/bin`) or `BLOOD=...`. Tests and proofs use disposable paths under `.blood`. Proofs require macOS, jq and Python 3.

| Command | What it does |
|---|---|
| `make lint` | Typecheck and lint Blood, check native code, shell scripts and launch agent template |
| `make test` | Run lint and the full Blood test suite |
| `make proofs` | Build the release binary, run the proof subset and exercise the isolated daemon |
| `make build` | Build the release daemon at `bin/okiro` |
| `make clean` | Remove local compiler output and binaries |

## Domain contract

- Keep `src/domain.blood` and `parse_config` pure. Only the test batch depends on `verify`.
- Pass ownership of the state to `step`. Derive power requests and the bar projection from the returned state. Apply alarm effects immediately. A closing edge during an enabled session is the only way to leave `Quiet`.
- Initialize `now_secs` from the monotonic clock. Preserve fractional carry between ticks. A timed session expires before a simultaneous repeat. Session edits preserve the current clock.
- Project one `okiro` item. The host owns visibility, width and placement.

## Platform boundaries

- `Engine.startup()` reads the lid and configuration, reconciles orphaned system sleep state and polls the battery. Keep one engine for the daemon lifetime. Check `power_ok` and the return value of `shutdown()`. Failed releases stay tracked for retry.
- `src/main.blood` wires platform layers for the no-argument daemon. The IOKit sensor reads a typed clamshell property unless a lid file is set. Only the audio worker owns the AudioQueue. Keep cancellation and disposal outside the output callback. `InMemory` supplies deterministic lid and alarm services for tests.
- The two internal flags send a single-element JSON array over a Unix socket. Request and reply frames use four-byte big-endian lengths. Limits are 4096 bytes for requests and 1 MiB for replies. `native/ipc.c` owns the socket, file watches and event loop.
- Resolve the config path once for both the read-only disk layer and native watcher. Keep tests isolated with disposable config, lid, sound log, status and socket paths, `BAR_NAME=okiro-test-nonexistent`, `OKIRO_DRY_PMSET=1` and `OKIRO_NO_SOUND=1`. Proofs exercise actual IOKit assertions and read `pmset -g assertions`. Reap every daemon through the cleanup trap. Never touch the live bar, modify system settings, run the user-only installer or install launch agents in tests.

## Verification

The [safety model](src/safety_tests.blood) checks all 31 actions at each of 38,880 reachable states. The [countdown model](src/timer_tests.blood) checks progress and conformance for one through sixty seconds. The [engine tests](src/core_tests.blood) track actual fake assertion handles, sleep restoration, warning playback and reload errors. The [config proof](scripts/proofs/config-reload.sh) exercises editor saves and invalid edits against the release binary.

The [lid proof](scripts/proofs/lid-alarm.sh) checks muted triggers and cancellation. The [audio proof](scripts/proofs/alarm-audio.sh) links against a simulated queue and checks the generated samples and worker lifetime. The [lifecycle proof](scripts/proofs/daemon-lifecycle.sh) checks atomic snapshots, recovery from failed writes and operation with only a socket.

Before handing over a change, run `make test` and `make proofs` and verify that no proof processes remain. Report the checks and any untested behavior.
