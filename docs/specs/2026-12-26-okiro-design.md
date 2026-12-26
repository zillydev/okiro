# okiro — Keep-Awake Daemon & SketchyBar Integration in Blood — v1 Specification

## What it is

**`okiro`** (起きろ — "wake up!") is a lightweight, native macOS keep-awake daemon and CLI built from scratch in Blood (`blood 0.0.19`), tailored to the user's real Amphetamine usage ([usage-audit.md](usage-audit.md)) and integrated directly into **SketchyBar** (`kuukan`, placed on `q` left of the notch beside `theme`) instead of the native macOS menu bar. It runs as a background `launchd` user agent (`dev.zilly.okiro`) with zero Dock icon, zero menu bar icon, and zero AppKit overhead, pushing live state straight to SketchyBar over Mach IPC (`git.felix.sketchybar`).

## First version scope (v1)

### SketchyBar widget & interaction (wired into `kuukan`)

- **Bar placement & visual style:**
  - Placed on `q` (left of the notch, beside `theme`) in `kuukan`'s Catppuccin Mocha palette (`$SURFACE0`, `$SURFACE1`, `$TEXT`, `$SUBTEXT`, `$PEACH`, `$YELLOW`, `$GREEN`, `$BLUE`, `$RED`), configurable under `widgets.okiro` in `kuukan/config.default.json`.
  - Quiet Nerd Font icon on SketchyBar (`$SUBTEXT` when inactive, bright `$PEACH`/`$YELLOW` when active), with optional compact countdown text beside the icon (off by default, matching `Show Session Time In Status Bar = 0`).
  - **Right-click:** instant quick-toggle (starts an **Indefinite** session when off; ends the active session when on).
  - **Left-click:** toggles a SketchyBar popup harmonized with `kuukan`'s `close_popups_except` and auto-dismissed on `mouse.exited.global`.
- **Popup layout:**
  - **Header row:** live session state (`Inactive`, `Awake · Indefinitely · 1h 24m`, or `Awake · 2h 41m left`, plus display-sleep, closed-display, and battery state).
  - **Session actions (when Inactive):** clickable rows for `Indefinitely`, `15 min`, `30 min`, `1 hour`, `2 hours`, `3 hours`, `5 hours`, and `Custom…` (lightweight dialog script matching `kuukan`'s `create_prompt.sh`, accepting durations like `45m`, `2h`, `1h30m`).
  - **Session actions (when Active):** `End Session`, `+30 min`, `+1 hour`, `+2 hours`, `Switch to Indefinite` (when timed), and live `Display Sleep: Allowed / Prevented` toggle (switches live power assertion without dropping the session).
  - **Quick Settings rows (live toggles):**
    - `Display sleep`: Allowed (default) / Prevented.
    - `Closed-display (lid)`: Off / AC only / On battery (`pmset`). Shows setup hint if battery lid-closed helper is not yet installed.
    - `Low battery (<10%)`: On (default, ignores AC) / Off, with threshold presets (`5%`, `10%`, `15%`, `20%`, `25%`).
    - `Sounds`: On (default) / Off.
    - `Bar timer`: Hidden (default) / Shown.
  - **Footer row:** statistics summary (`N sessions · X.Xh total`).

### Power management, closed-display mode (Option B), battery guard, and lifecycle

- **Pure-Blood IOKit power assertions:** calls `IOPMAssertionCreateWithName` / `IOPMAssertionRelease` directly from Blood (zero subprocesses):
  - `Allow Display Sleep = true` (default): holds `PreventUserIdleSystemSleep`.
  - `Allow Display Sleep = false`: holds `PreventUserIdleDisplaySleep` (plus system idle sleep).
  - `Closed-display mode` (`AcOnly` or `Always`): holds `PreventSystemSleep` while active.
- **Closed-display mode on battery (Option B — `pmset disablesleep`):**
  - Supports keeping the MacBook awake with the lid closed even on battery via a narrowly scoped, passwordless `sudoers` rule for `/usr/bin/pmset -a disablesleep 0|1` (installed ONLY by an explicit user-run setup script `scripts/install-pmset-helper.sh`, never automatically by agents or tests).
  - **Fail-safe guarantees:**
    - Daemon checks whether the helper is installed (`sudo -n /usr/bin/pmset` capability check or sentinel) and gracefully falls back to `PreventSystemSleep` (AC-only) with a clear status indicator when not installed.
    - Always restores `pmset -a disablesleep 0` on session end, low-battery auto-end, `SIGTERM`/`SIGINT` clean shutdown, and startup recovery if `SleepDisabled == 1` was left behind after a crash with no active session!
    - Always honors the low-battery guard (`< 10%` on battery) to prevent draining/overheating with the lid closed.
    - Never invokes real `sudo`/`pmset -a disablesleep` during `make test` or `make proofs` (tested through an injectable `SystemSleepControl` service layer + fake backend).
- **Low-battery guard (Pure-Blood IOKit Power Sources):** reads battery percentage and AC/Battery state via `IOPSCopyPowerSourcesInfo` / `IOPSGetPowerSourceDescription` on a 30s timer — zero `pmset` subprocesses. Defaults: enabled, `< 10%` cutoff, ignore on AC power, silent auto-end.
- **Session sounds:** plays a subtle macOS system sound on start, end, and extend when enabled (default on).
- **Statistics & persistence:** stores preferences and completed session durations (seconds + total runtime) in JSON under `~/Library/Application Support/okiro/state.json` (overridable via `OKIRO_STATE_DIR` / `--state-dir` for hidden-copy/test isolation) via atomic write-and-rename; flushes on session end and shutdown.
- **Launch at login:** standard user `LaunchAgent` template (`launchd/dev.zilly.okiro.plist.in`, `RunAtLoad = true`, `KeepAlive = true`), matching `kuukan`'s `dev.zilly.spacesd.plist.in`.
- **Single-binary daemon + CLI:** `okiro daemon` runs the `kqueue` event loop; CLI subcommands (`toggle`, `start [indefinite|15m|1h|3h|5h|...] [--keep-display] [--lid off|ac|battery]`, `end`, `extend <dur>`, `set <key> <val>`, `status [--json]`, `stats`, `reset-stats`, `bar-sync`) talk to the daemon over a Unix domain socket (`OKIRO_SOCKET` / default in runtime dir) in `< 1 ms`.

## Non-goals (explicitly excluded from v1)

- Native macOS menu bar icon / AppKit `.app` bundle (SketchyBar is the sole visual surface).
- "Until [clock time]" and "While App is Running" sessions (confirmed unused).
- Triggers, Drive Alive, Mouse Movement, system notification banners, global hotkeys (bindable in `kuukan`'s `skhdrc` via `okiro` CLI), and AppleScript SDEF.

## Stack and architecture

- **Language & compiler:** Blood (`blood 0.0.19`, arm64 macOS).
- **Minimal C footprint:** pure Blood for all domain logic, IOKit power assertions, IOKit battery telemetry, JSON persistence, and CLI; tiny C shims in `Ffi.macos.c_sources` only for macOS C-macro/struct APIs (`mach_msg` OOL send to SketchyBar's `git.felix.sketchybar` Mach port mirroring `kuukan/spacesd/src/bar.c`, plus Unix domain socket / `kqueue` / signal bridge if needed beyond Blood's stdlib). Zero AppKit, zero GPU frameworks, zero third-party dylibs.
- **Four-layer separation:**
  1. **`domain` (`src/domain.blood`, pure Blood, `caps: []`):** explicit session state machine, timer/expiry math, assertion + `disablesleep` policy derivation, low-battery cutoff rules, statistics accumulator, and declarative SketchyBar item/popup render model. Exhaustively verified via `pkg/verify` (`Model<S, A>`, `Spec.explore`, `Spec.liveness`, `Spec.conform`, `verify.property`, and `verify.breaks` mutation gates) with a generated Mermaid statechart.
  2. **`core` (`src/core.blood`, `src/darwin_power.blood`, `src/pmset.blood`, `src/store.blood`, `src/bar.blood`):** Blood services (`PowerAssertions`, `SystemSleepControl`, `BatteryMonitor`, `BarSink`, `SoundPlayer`, `StateStore`, `Clock`), real pure-Blood IOKit layers, guarded `pmset` helper layer, Mach-IPC SketchyBar renderer, atomic JSON store, and deterministic in-memory fake layers for headless tests.
  3. **`daemon` & `cli` (`src/daemon.blood`, `src/ipc.blood`, `src/main.blood`, `native/`):** `kqueue`-driven event loop (1s session tick + 30s battery poll + Unix socket IPC + `SIGTERM`/`SIGINT` cleanup + startup `SleepDisabled` orphan recovery) and CLI client commands.
  4. **Packaging, SketchyBar, & `kuukan` wiring:**
     - `scratch/okiro/`: `Makefile` (`lint`, `test`, `build`, `proofs`), `AGENTS.md`, `FEATURES.md`, `CHANGELOG.md`, `docs/specs/2026-12-26-okiro-design.md`, `launchd/dev.zilly.okiro.plist.in`, `scripts/install-pmset-helper.sh`, `scripts/custom_duration_prompt.sh`, `scripts/proofs/`.
     - `worktrees/kuukan/` (feature branch): `widgets.okiro` in `config.default.json`, SketchyBar item + popup on `q` left of notch beside `theme` in `sketchybar/sketchybarrc` integrated with `close_popups_except` and `mouse.exited.global`, plugin script `sketchybar/plugins/okiro.sh`, unit tests, and hidden-VM screenshot proof in `scripts/proofs/` + `FEATURES.md`.

### Session state machine (verified in L1)

```mermaid
stateDiagram-v2
    [*] --> Idle
    Idle --> ActiveIndefinite: StartIndefinite / QuickToggle
    Idle --> ActiveTimed: StartTimed(d > 0)
    ActiveIndefinite --> Idle: End / QuickToggle / LowBatteryOnBat / Shutdown
    ActiveTimed --> Idle: End / QuickToggle / TickExpired / LowBatteryOnBat / Shutdown
    ActiveTimed --> ActiveTimed: Tick(rem > 0) / Extend(delta)
    ActiveTimed --> ActiveIndefinite: SwitchIndefinite
    ActiveIndefinite --> ActiveIndefinite: ToggleDisplaySleep / CycleLidMode
    ActiveTimed --> ActiveTimed: ToggleDisplaySleep / CycleLidMode
```

Core invariants to model-check exhaustively with `pkg/verify`:

1. **Assertion exactness:** `Idle` holds `0` active IOKit assertions; every `Active*` state holds the exact assertion set implied by `(allow_display_sleep, lid_mode)` with zero leaked assertion IDs across toggles or transitions.
2. **System sleep safety (`pmset disablesleep`):** `disablesleep` is enabled ONLY while an active session has `lid_mode == Battery` AND the helper is available; every transition to `Idle` (End, QuickToggle, TickExpired, LowBatteryOnBat, Shutdown) and startup recovery guarantees `disablesleep == false`.
3. **Low-battery safety:** when `end_on_low_battery` is enabled and `(!on_ac || !ignore_battery_on_ac)` and `battery_pct < threshold`, any active session transitions to `Idle`, releases all assertions, restores `disablesleep = 0`, and records elapsed duration once.
4. **Statistics monotonicity:** every ended session with elapsed `> 0` increments `session_count` by 1 and adds exact elapsed seconds to `total_run_time` (never double-counted).
5. **Liveness:** every `ActiveTimed` session reaches `Idle` within `remaining` ticks unless extended or switched to indefinite.
6. **Bar projection purity:** SketchyBar render output is a pure deterministic function of `(SessionState, Prefs, Stats, BatterySnapshot, PopupOpen)` and replays cleanly after any SketchyBar restart.

## Decisions with evidence

| Decision | Evidence |
|---|---|
| Name: `okiro` | User-selected Japanese romaji name (起きろ, "wake up!") matching `kuukan`, `kabe`, and `asa`. |
| SketchyBar Mach IPC (`git.felix.sketchybar`) on `q` left of notch, wired into `kuukan` | User uses auto-hidden native menu bar with SketchyBar (`kuukan`); `kuukan/spacesd/src/bar.c` proves direct Mach OOL sends update SketchyBar in <1 ms with zero subprocesses. |
| Pure Blood `extern service` for IOKit power assertions and battery reading | Verified in [scratch/spike-check/main.blood](file:///Users/zillydev/my/Dev/Personal/w/01a2b223-ade0-7b53-a768-17c55ee076e9/scratch/spike-check/main.blood): `IOPMAssertionCreateWithName` (`rc=0`), `IOPMAssertionRelease` (`rc=0`), and `IOPSCopyPowerSourcesInfo` (`pct=80, on_ac=true`). |
| Closed-display mode on battery via guarded `sudo pmset -a disablesleep` helper (Option B) | User explicitly chose Option B; narrow sudoers setup script stays user-only while runtime falls back cleanly to AC-only `PreventSystemSleep` and enforces crash-recovery restore to `disablesleep 0`. |
| Thin C shims via `Ffi.macos.c_sources` instead of `pkg/objc` / `@objc` / `pkg/ui` | Verified in `blood 0.0.19` (KB `platforms/blood-macos-ffi-objc.md`): `pkg/objc` fails `blood check` as an external dep and `@objc` fails LLVM lowering, while `Ffi.macos.c_sources` builds cleanly to a ~167 KB binary (`0.01s` startup). |
| `pkg/verify` for formal state-machine verification | Verified `test_deps: [Dep { name: "verify", source: .Blood }]` resolves and passes in `blood 0.0.19`. |
