# okiro — Features

`bin/okiro` is a native macOS keep-awake daemon and client. The daemon owns sessions, power requests and persistence. The client sends commands to the running daemon.

## Sessions and power

- **Keep awake** — Start an indefinite or timed session, extend it or switch to indefinite. Reach: `okiro start [indefinite|DURATION]`, `okiro extend DURATION`, `okiro toggle`, `okiro end`. Proof: [countdown and expiry](src/timer_tests.blood) and [daemon lifecycle](scripts/proofs/daemon-lifecycle.sh)
- **Display and lid** — Override the display and lid settings for one session. Battery mode falls back to AC only without the optional helper. Reach: `okiro start --keep-display --lid ac`. Proof: [controller reconciliation](src/core_tests.blood) and [live assertions](scripts/proofs/live-assertions.sh)
- **Live configuration** — Save the toggle duration, display and lid policy, battery guard, sounds or timer to apply settings automatically. A failed reload preserves the active policy. Reach: edit [config.json](commands.md#configuration), optionally force a reread with `okiro reload` and inspect `okiro status --json`. Proof: [live config reload](scripts/proofs/config-reload.sh), [validation](src/config_tests.blood) and [status](src/cli_tests.blood)
- **History** — Review or clear completed session durations. Reach: `okiro stats`, `okiro reset-stats`. Proof: [session accounting](src/domain_tests.blood)

## SketchyBar

- **Bar icon** — Toggle a session with either click and optionally show its timer. Reach: `okiro toggle`, `okiro bar-sync` and `show_bar_timer` in the config file. Proof: [single-item projection](src/safety_tests.blood)

See the [command and item contract](commands.md) and [application design](docs/specs/2026-12-26-okiro-design.md).
