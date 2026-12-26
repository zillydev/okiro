# okiro — Keep-Awake Daemon & SketchyBar Integration in Blood — v1 Specification

## What it is

**`okiro`** (起きろ — "wake up!") is a lightweight, native macOS keep-awake daemon and CLI built from scratch in Blood (`blood 0.0.19`), tailored to the user’s Amphetamine workflow and integrated directly into **SketchyBar** (`kuukan`, placed on `q` left of the notch beside `theme`) instead of the native macOS menu bar. It runs as a background `launchd` user agent (`dev.zilly.okiro`) with zero Dock icon, zero menu bar icon, and zero AppKit overhead, pushing live state straight to SketchyBar over Mach IPC (`git.felix.sketchybar`).

## First version scope (v1)

### SketchyBar and configuration

The host places a single `okiro` item on `q` beside `theme`. Both clicks invoke `toggle`. SketchyBar controls item visibility. The daemon sets the glyph and icon color (󰒲 in `0xffa6adc8` while idle, 󰅶 in `0xfff9e2af` while active), the label and `label.drawing`. A visible timer shows elapsed time for indefinite sessions and remaining time for timed sessions.

The daemon reads [seven optional settings](../../commands.md#configuration) from `~/.config/okiro/config.json` at startup, after saves and on `reload`. The path resolves from `--config`, `OKIRO_CONFIG`, then the home default. JSON object members retain their decoded names and duplicates through validation. Missing files select defaults. Invalid files yield a diagnostic on stderr and in `status --json`. The controller keeps the last valid configuration, or defaults at startup.

The domain stores configuration separately from the session’s display and lid overrides. A successful reload clears the overrides, applies the policy, checks the battery guard and leaves the clock intact for any continuing session. Ending the session also clears overrides. Changing `default_duration` affects the next toggle from idle.

### File watching

The disk reader and the native event loop share one resolved path. The daemon creates neither the file nor its directory. The kqueue loop watches the parent directory, or the nearest existing ancestor while it is missing. A separate file watch catches in-place writes. Registration verifies the descriptor’s device and inode against the path immediately after arming. The loop also checks whether a deeper directory appeared during registration. This closes the race where an atomic save unlinks an inode before the watch is active.

Each notification refreshes the watches. A change in existence, device, inode, size or nanosecond modification time starts a 90 ms one-shot timer. The loop reads the config after the signature settles. Sibling activity leaves the timer and active policy alone. The daemon records the signature before reading, including on unconditional manual reloads, so a concurrent replacement can still trigger another read. A failed parse consumes that signature and preserves the last valid policy. The 30-second power sweep also verifies the watches and signature to recover from missed events such as a move of an unwatched ancestor.

### Power management, closed-display mode (Option B), battery guard, and lifecycle

- **Pure-Blood IOKit power assertions:** calls `IOPMAssertionCreateWithName` / `IOPMAssertionRelease` directly from Blood (zero subprocesses):
  - `Allow Display Sleep = true` (default): holds `PreventUserIdleSystemSleep`.
  - `Allow Display Sleep = false`: holds `PreventUserIdleDisplaySleep`.
  - `Closed-display mode` (`ac` or `battery`): holds `PreventSystemSleep` while active.
- **Closed-display mode on battery (Option B — `pmset disablesleep`):**
  - Supports keeping the MacBook awake with the lid closed even on battery via a narrowly scoped, passwordless `sudoers` rule for `/usr/bin/pmset -a disablesleep 0|1` (installed ONLY by an explicit user-run setup script `scripts/install-pmset-helper.sh`, never automatically by agents or tests).
  - **Fail-safe guarantees:**
    - The daemon checks for the helper rule at `/etc/sudoers.d/okiro-pmset` and gracefully falls back to `PreventSystemSleep` (AC-only) with a clear status indicator when not installed.
    - Always restores `pmset -a disablesleep 0` on session end, low-battery auto-end, `SIGTERM`/`SIGINT` clean shutdown, and startup recovery if `SleepDisabled == 1` was left behind after a crash with no active session!
    - A positive cutoff also applies while the lid is closed. Zero disables it.
    - Never invokes real `sudo`/`pmset -a disablesleep` during `make test` or `make proofs` (tested through an injectable `SystemSleepControl` service layer + fake backend).
- **Low-battery guard (Pure-Blood IOKit Power Sources):** reads battery percentage and AC/Battery state via `IOPSCopyPowerSourcesInfo` / `IOPSGetPowerSourceDescription` on a 30s timer — zero `pmset` subprocesses. Defaults: enabled, `< 10%` cutoff, ignore on AC power, silent auto-end.
- **Session sounds:** plays a subtle macOS system sound on start, end, and extend when enabled (default on).
- **Statistics and persistence** — `StatsStore` atomically replaces `~/Library/Application Support/okiro/stats.json` on history changes. The directory resolves from `--state-dir`, `OKIRO_STATE_DIR`, then the home default. Failed saves stay pending for retry.
- **Launch at login:** standard user `LaunchAgent` template (`launchd/dev.zilly.okiro.plist.in`, `RunAtLoad = true`, `KeepAlive = true`), matching `kuukan`'s `dev.zilly.spacesd.plist.in`.
- **Daemon and CLI** — The [client commands](../../commands.md) talk to the foreground daemon over a Unix domain socket selected by `--socket` or `OKIRO_SOCKET`.

## Non-goals (explicitly excluded from v1)

- Native macOS menu bar icon / AppKit `.app` bundle (SketchyBar is the sole visual surface).
- "Until [clock time]" and "While App is Running" sessions (confirmed unused).
- Triggers, Drive Alive, Mouse Movement, system notification banners, global hotkeys (bindable in `kuukan`'s `skhdrc` via `okiro` CLI), and AppleScript SDEF.

## Stack and architecture

- **Language & compiler:** Blood (`blood 0.0.19`, arm64 macOS).
- **Minimal C footprint:** pure Blood for all domain logic, IOKit power assertions, IOKit battery telemetry, JSON persistence, and CLI; tiny C shims in `Ffi.macos.c_sources` only for macOS C-macro/struct APIs (`mach_msg` OOL send to SketchyBar's `git.felix.sketchybar` Mach port mirroring `kuukan/spacesd/src/bar.c`, plus Unix domain socket / `kqueue` / signal bridge if needed beyond Blood's stdlib). Zero AppKit, zero GPU frameworks, zero third-party dylibs.
- **Four-layer separation:**
  1. **`domain` (`src/domain.blood`, pure Blood, `caps: []`):** explicit session state machine, timer/expiry math, assertion + `disablesleep` policy derivation, low-battery cutoff rules, statistics accumulator, and declarative SketchyBar single-item render model. Exhaustively verified via `pkg/verify` (`Model<S, A>`, `Spec.explore`, `Spec.liveness`, `Spec.conform`, `verify.property`, and `verify.breaks` mutation gates).
  2. **`core` (`src/core.blood`, `src/darwin_power.blood`, `src/pmset.blood`, `src/config.blood`, `src/store.blood`, `src/bar.blood`):** Blood services (`PowerAssertions`, `SystemSleepControl`, `BatteryMonitor`, `BarSink`, `SoundPlayer`, `ConfigStore`, `StatsStore`), real pure-Blood IOKit layers, guarded `pmset` helper layer, Mach-IPC SketchyBar renderer, atomic JSON store, and deterministic in-memory fake layers for headless tests.
  3. **`daemon` & `cli` (`src/daemon.blood`, `src/ipc.blood`, `src/main.blood`, `native/`):** `kqueue`-driven event loop (1s session tick + 30s battery poll + vnode and debounce events + Unix socket IPC + `SIGTERM`/`SIGINT` cleanup + startup `SleepDisabled` orphan recovery) and CLI client commands.
  4. **Host integration** — The launch agent template and user-only helper installer support deployment. The SketchyBar plugin invokes `toggle` and the host can replay the projection with `bar-sync`.

### Session state machine (verified in L1)

```mermaid
stateDiagram-v2
    [*] --> Idle
    Idle --> Idle: ReloadConfig
    Idle --> ActiveIndefinite: Start indefinite / Toggle indefinite
    Idle --> ActiveTimed: Start timed / Toggle timed
    ActiveIndefinite --> Idle: End / QuickToggle / Battery cutoff / Shutdown
    ActiveTimed --> Idle: End / QuickToggle / TickExpired / Battery cutoff / Shutdown
    ActiveTimed --> ActiveTimed: Tick(rem > 0) / Extend(delta)
    ActiveTimed --> ActiveIndefinite: SwitchIndefinite
    ActiveIndefinite --> ActiveIndefinite: ReloadConfig
    ActiveTimed --> ActiveTimed: ReloadConfig
```

Core invariants to model-check exhaustively with `pkg/verify`:

1. **Assertion exactness:** `Idle` holds `0` active IOKit assertions; every `Active*` state holds the exact assertion set implied by `(allow_display_sleep, lid_mode)` with zero leaked assertion IDs across toggles or transitions.
2. **System sleep safety (`pmset disablesleep`):** `disablesleep` is enabled ONLY while an active session has `lid_mode == Battery` AND the helper is available; every transition to `Idle` (End, QuickToggle, TickExpired, Battery cutoff, Shutdown) and startup recovery guarantees `disablesleep == false`.
3. **Low-battery safety:** when `low_battery_percent > 0` and `(!on_ac || !ignore_battery_on_ac)` and `battery_pct < threshold`, any active session transitions to `Idle`, releases all assertions, restores `disablesleep = 0`, and records elapsed duration once.
4. **Statistics monotonicity:** every ended session with elapsed `> 0` increments `session_count` by 1 and adds exact elapsed seconds to `total_run_time` (never double-counted).
5. **Liveness:** every `ActiveTimed` session reaches `Idle` within `remaining` ticks unless extended or switched to indefinite.
6. **Bar projection purity:** SketchyBar render output is a pure deterministic function of the session and `show_bar_timer` and replays cleanly after any SketchyBar restart.

## Decisions with evidence

| Decision | Evidence |
|---|---|
| Name: `okiro` | User-selected Japanese romaji name (起きろ, "wake up!") matching `kuukan`, `kabe`, and `asa`. |
| SketchyBar Mach IPC (`git.felix.sketchybar`) on `q` left of notch, wired into `kuukan` | User uses auto-hidden native menu bar with SketchyBar (`kuukan`); `kuukan/spacesd/src/bar.c` proves direct Mach OOL sends update SketchyBar in <1 ms with zero subprocesses. |
| Pure Blood `extern service` for IOKit power assertions and battery reading | Verified in [scratch/spike-check/main.blood](file:///Users/zillydev/my/Dev/Personal/w/01a2b223-ade0-7b53-a768-17c55ee076e9/scratch/spike-check/main.blood): `IOPMAssertionCreateWithName` (`rc=0`), `IOPMAssertionRelease` (`rc=0`), and `IOPSCopyPowerSourcesInfo` (`pct=80, on_ac=true`). |
| Closed-display mode on battery via guarded `sudo pmset -a disablesleep` helper (Option B) | User explicitly chose Option B; narrow sudoers setup script stays user-only while runtime falls back cleanly to AC-only `PreventSystemSleep` and enforces crash-recovery restore to `disablesleep 0`. |
| Thin C shims via `Ffi.macos.c_sources` instead of `pkg/objc` / `@objc` / `pkg/ui` | Verified in `blood 0.0.19` (KB `platforms/blood-macos-ffi-objc.md`): `pkg/objc` fails `blood check` as an external dep and `@objc` fails LLVM lowering, while `Ffi.macos.c_sources` builds cleanly. The prototype measured ~167 KB and `0.01s` startup. Those figures are unverified for the current binary. |
| `pkg/verify` for formal state-machine verification | Verified `test_deps: [Dep { name: "verify", source: .Blood }]` resolves and passes in `blood 0.0.19`. |
