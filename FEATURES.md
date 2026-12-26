# Okiro

Okiro keeps a Mac awake for a timed or indefinite session. SketchyBar displays one icon. The [design](docs/specs/2026-12-26-okiro-design.md) describes configuration and the daemon interface.

| Feature | Reach | Proof |
|---|---|---|
| Toggle a session and show its state | The host invokes `--toggle` on click and `--bar-sync` on bar creation | [Icon and socket](src/plumbing_tests.blood), [expiry](src/timer_tests.blood), [daemon lifecycle](scripts/proofs/daemon-lifecycle.sh) |
| Choose display and closed-lid sleep policy | Set `allow_display_sleep` and `lid_mode` in the configuration file | [Power reconciliation](src/core_tests.blood), [IOKit assertions](scripts/proofs/live-assertions.sh) |
| End a session below a battery threshold | Set `low_battery_percent` from 0 to 99 | [Battery boundaries](src/domain_tests.blood) |
| Apply settings on save and preserve the last valid policy | Edit `~/.config/okiro/config.json` | [Schema](src/config_tests.blood), [file watching](scripts/proofs/config-reload.sh) |
| Warn when the lid closes during a session | Set `lid_warning_sound` and `lid_warning_repeat` | [Lid and alarm](scripts/proofs/lid-alarm.sh), [audio samples and cancellation](scripts/proofs/alarm-audio.sh) |
| Inspect session and power diagnostics | Set `OKIRO_STATUS_FILE` as described in the [SketchyBar contract](docs/sketchybar-contract.md) | [Atomic snapshots](scripts/proofs/daemon-lifecycle.sh) |
