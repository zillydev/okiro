# Okiro keep-awake daemon

Okiro runs as a background process without arguments. The host sends `--toggle` for a click and `--bar-sync` to replay the icon. Any other argument list exits with code 2 before touching the socket. The client sends a JSON array containing one flag to the same-user Unix socket selected by `OKIRO_SOCKET` or `/tmp/okiro-<uid>.sock`. The server also validates requests. SIGTERM and SIGINT stop the session and close the socket.

The daemon sends one `--set okiro` batch over Mach to `git.felix.<BAR_NAME>`, where the default bar name is `sketchybar`. Idle uses 󰒲 in `0xffa6adc8` and active uses 󰅶 in `0xfff9e2af`. Both set `label=` and `label.drawing=off`. The host controls width, visibility and position.

## Configuration

The daemon reads `OKIRO_CONFIG` or `~/.config/okiro/config.json`. A missing file or empty object selects these defaults.

```json
{
  "default_duration": "indefinite",
  "allow_display_sleep": true,
  "lid_mode": "battery",
  "low_battery_percent": 10,
  "lid_warning_sound": true,
  "lid_warning_repeat": "1h"
}
```

Each member is optional. Durations accept positive totals in descending hours, minutes and seconds, such as `5s`, `10m` or `1h30m`. Only the session duration accepts `indefinite`. Only the warning interval accepts `off`. Both switches require JSON booleans. The lid policy accepts `off`, `ac` or `battery`. The battery threshold must be an integer from 0 through 99.

The parser checks decoded keys for duplicates and rejects unknown names. Read, encoding and validation failures set the engine’s `config_error` and log to stderr. The engine retains its last valid configuration, session and alarm deadline. At startup it defaults to the configuration above. A valid edit clears the error and applies the power and warning policies immediately. A new default duration affects the next session.

### File watching

The disk reader and the native event loop share one resolved path. The daemon creates neither the file nor its directory. The kqueue loop watches the parent directory, or the nearest existing ancestor while it is missing. A separate file watch catches in-place writes. Registration verifies the descriptor’s device and inode against the path immediately after arming. The loop also checks whether a deeper directory appeared during registration. This closes the race where an atomic save unlinks an inode before the watch is active.

Each notification refreshes the watches. A change in existence, device, inode, size or nanosecond modification time starts a 90 ms one-shot timer. The loop reads the config after the signature settles. Sibling activity leaves the timer and active policy alone. The daemon records the signature before reading, so a concurrent replacement can still trigger another read. A failed parse consumes that signature and preserves the last valid policy. The 30-second power sweep also verifies the watches and signature to recover from missed events such as a move of an unwatched ancestor.

## Sessions and power

The engine applies elapsed whole seconds with fractional carry from the monotonic clock. The engine polls the battery and helper every 30 seconds. It also reads the battery at startup, before starting a session and before applying a valid configuration. A positive cutoff ends a session only if an internal battery is present, AC is disconnected and the percentage is strictly below the threshold. Zero disables the cutoff.

| Session | IOKit assertions | System sleep override |
|---|---|---|
| Idle | None | Off |
| Active with lid mode `off` | Idle system or idle display | Off |
| Active with lid mode `ac` | Idle system or idle display plus system sleep | Off |
| Active with lid mode `battery` | Idle system or idle display plus system sleep | On only with helper access and successful assertions |

Allowing display sleep selects `PreventUserIdleSystemSleep`. Keeping the display awake selects `PreventUserIdleDisplaySleep`. Both closed-display modes request `PreventSystemSleep`. The optional helper supports `pmset disablesleep` on battery. The engine restores sleep on exit, policy changes and orphan recovery. Failed releases and uncertain restoration remain pending for retry. `OKIRO_DRY_PMSET=1` substitutes an in-memory switch.

## Lid warnings

The engine samples the lid at startup, before starting a session and on each tick. The IOKit layer matches `IOPMrootDomain`, checks the Core Foundation type of `AppleClamshellState` and treats absent or invalid readings as open. `IOServiceGetMatchingService` consumes the matching dictionary. The sensor releases its service, key and property references after each sample. A nonempty `OKIRO_LID_FILE` selects file readings. Opening cancels a burst before a repeat can fire. The engine charges elapsed time before handling a fresh close.

```mermaid
stateDiagram-v2
    [*] --> Quiet
    Quiet --> Warned: Active enabled close with repeats off / trigger
    Quiet --> Armed: Active enabled close with repeats on / trigger
    Warned --> Armed: Enable repeats / wait full interval
    Armed --> Warned: Set repeats off
    Armed --> Armed: Deadline / trigger and rearm
    Armed --> Quiet: Open, disable warnings or end / cancel
    Warned --> Quiet: Open, disable warnings or end / cancel
```

A closed lid alone never arms the alarm. Starting closed and enabling warnings while closed stay quiet until a fresh closing edge. Only a close that triggers a burst qualifies for subsequent repeats. The daemon accounts for elapsed ticks before applying a save. Enabling repeats or changing `lid_warning_repeat` after a burst schedules the next warning at least one full interval from the save, rounded up to the next one-second tick. Equal intervals preserve the remaining time. Delayed ticks coalesce missed bursts into one and keep the next deadline aligned. Expiry and cutoff take precedence over a due burst. The warning count saturates at the unsigned 64-bit limit.

## Playback and diagnostics

The audio worker generates one 48 kHz mono signed 16-bit PCM buffer. Each of three 130 ms pulses combines 2000 Hz and 2637 Hz at up to 92% of full scale, with 5 ms fades and 70 ms gaps. AudioQueue uses the default output. The worker owns allocation, playback, draining and disposal. Overlapping triggers coalesce. The engine reconciles power before canceling playback. Cancellation signals the detached worker and waits up to one second. If an audio call stalls, the worker retains ownership of the queue and clears the busy flag after disposal. The output callback holds no references to the worker state.

`OKIRO_NO_SOUND=1` skips queue creation. A nonempty `OKIRO_SOUND_LOG` records every trigger before the mute check. The [integration contract](../sketchybar-contract.md) defines the environment and JSON snapshot schema. A nonempty `OKIRO_STATUS_FILE` enables publication after startup, event processing and shutdown. The daemon compares serialized snapshots, publishes changes with same-directory atomic replacement and retries failed writes. A brief lock on the socket parent serializes stale-socket recovery through listen. The runtime directory needs only the socket.

## Verification

The finite safety model explores a three-second session and an indefinite session, intervals of two and three seconds and disabled repeats. It checks full transition results before normalizing absolute time and cumulative counters. A separate countdown model checks liveness under one-second ticks and compares its observations with the real state machine. Property tests sample the unsigned duration range. Mutation tests require specific failures for incorrect power, recovery, battery, alarm, reload and icon behavior.

## Decisions with evidence

| Decision | Evidence |
|---|---|
| Name `okiro` | User-selected Japanese romaji name (起きろ, "wake up!") matching `kuukan`, `kabe`, and `asa`. |
| SketchyBar Mach IPC (`git.felix.sketchybar`) on `q` left of notch, for `kuukan` | User uses auto-hidden native menu bar with SketchyBar (`kuukan`). The reference implementation in `kuukan/spacesd/src/bar.c` reports updates in under 1 ms without subprocesses. This figure is unverified for Okiro. |
| Pure Blood `extern service` for IOKit power assertions and battery reading | Verified in [scratch/spike-check/main.blood](file:///Users/zillydev/my/Dev/Personal/w/01a2b223-ade0-7b53-a768-17c55ee076e9/scratch/spike-check/main.blood) with `IOPMAssertionCreateWithName` (`rc=0`), `IOPMAssertionRelease` (`rc=0`), and `IOPSCopyPowerSourcesInfo` (`pct=80, on_ac=true`). |
| Closed-display mode on battery via guarded `sudo pmset -a disablesleep` helper (Option B) | The user installs the narrow sudoers rule. Without permission the engine retains AC-only `PreventSystemSleep`. Startup recovery requests `disablesleep 0` for an orphaned override. |
| Thin C shims via `Ffi.macos.c_sources` | The Blood 0.0.19 probe in KB `platforms/blood-macos-ffi-objc.md` reports that `pkg/objc` fails external dependency checking and `@objc` fails LLVM lowering. `Ffi.macos.c_sources` builds cleanly. The prototype measured ~167 KB and `0.01s` startup. Those figures are unverified for the current binary. |
| `pkg/verify` for formal state-machine verification | Verified `test_deps: [Dep { name: "verify", source: .Blood }]` resolves and passes in `blood 0.0.19`. |
