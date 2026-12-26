# okiro — Features

`bin/okiro` is a native macOS keep-awake daemon and client. The daemon owns sessions, power requests and persistence. The client sends commands to the running daemon.

## Sessions and power

- **Keep awake** — Start an indefinite or timed session, extend it or switch to indefinite. Reach: `okiro start [indefinite|DURATION]`, `okiro extend DURATION`, `okiro toggle`, `okiro end`. Proof: scripts/proofs/daemon-lifecycle.sh
- **Display and lid** — Allow the display to sleep or keep it awake, and request closed-display operation on AC or battery. Battery mode falls back to AC only without the optional helper. Reach: `okiro start --keep-display --lid ac`, `okiro set display-sleep toggle`, `okiro set lid cycle`. Proof: scripts/proofs/live-assertions.sh for the real idle and display assertions, scripts/proofs/daemon-lifecycle.sh for dry battery mode.
- **Preferences and history** — Inspect status, change the battery guard and sounds, and review or clear completed session durations. Reach: `okiro status [--json]`, `okiro set KEY VALUE`, `okiro stats`, `okiro reset-stats`. Proof: scripts/proofs/daemon-lifecycle.sh

## SketchyBar

- **Bar commands** — Refresh preconfigured items, quick-toggle by right click and optionally show session time. Reach: `okiro bar-sync`, `okiro bar-click left|right`, `okiro set bar-timer toggle`. Proof: scripts/proofs/live-assertions.sh and scripts/proofs/daemon-lifecycle.sh exercise the commands with an absent bar.
- **Custom duration prompt** — Enter a duration or cancel without starting a session. Reach: `scripts/custom_duration_prompt.sh`. Proof: scripts/proofs/ipc-boundaries.sh uses a substitute prompt.

See the [command and item contract](commands.md) and [application design](docs/specs/2026-12-26-okiro-design.md).
