# Command and SketchyBar contract

Run `make build` in the checkout. The executable is `bin/okiro`. Start `bin/okiro daemon` in the foreground and issue commands from a second terminal using the same socket. SIGTERM and SIGINT end the session, save state and remove the socket. Ordinary commands contact the daemon once and return a nonzero status on failure.

## Commands

`okiro [--socket PATH] [--state-dir DIR] COMMAND` accepts the following commands. Flags take precedence over environment variables. The state directory belongs to the daemon. A client locates the daemon by socket.

| Command | Effect |
|---|---|
| `daemon` | Listen in the foreground. A second daemon on that socket exits with an error. |
| `toggle` | Start indefinitely when idle, otherwise end. |
| `start [indefinite\|DURATION] [--keep-display] [--lid off\|ac\|battery]` | Default to indefinite. On an active session, indefinite preserves elapsed time and a timed start fails. The display and lid flags update saved settings. |
| `end` | End the current session. Repeated ends are harmless. |
| `extend DURATION` | Add positive time to a timed session. |
| `set KEY VALUE` | Apply and save a preference immediately. |
| `status [--json]` | Show session, power and battery status. |
| `stats` / `reset-stats` | Show completed durations or clear them and persist the reset. |
| `bar-sync` / `bar-click left` | Replay all current item labels, colors and visibility. The host controls popup opening and dismissal. |
| `bar-click right` | Same operation as `toggle`. |
| `--help` / `-h` / `--version` / `-V` | Print usage or version without connecting. |

Durations use positive totals in descending hours, minutes and seconds, such as `45m`, `1h30m` or `90s`. `inf` is an alias for `indefinite`.

| Key | Values |
|---|---|
| `display-sleep` | `allow`, `prevent`, `true`, `false`, `toggle` |
| `lid` | `off`, `ac`, `battery`, `cycle` |
| `low-battery-threshold` | `5`, `10`, `15`, `20`, `25`, `cycle` |
| `low-battery`, `ignore-battery-on-ac`, `sounds`, `bar-timer` | `on`, `off`, `true`, `false`, `toggle` |

`status --json` returns `state` (`idle`, `active_indefinite`, `active_timed`), `elapsed_secs`, `remaining_secs` (zero outside timed sessions), `prefs`, `stats`, `battery`, `helper_available`, `assertions` (held IOKit type names), `disable_sleep_active`, `power_ok`, `persist_pending` and `bar_ok`. The stored lid values are `Off`, `AcOnly` and `Battery`. Missing SketchyBar does not stop a session. `bar_ok` indicates whether the latest send succeeded.

## Paths and environment

| Setting | Behavior |
|---|---|
| `OKIRO_SOCKET` | Defaults to `/tmp/okiro-<effective uid>.sock` with mode 0600. Use an existing parent directory and at most 103 path bytes. A sibling `.lock` file serializes startup. |
| `OKIRO_STATE_DIR` | Defaults to `$HOME/Library/Application Support/okiro`. Only preferences and completed history go into `state.json`. |
| `OKIRO_DRY_PMSET=1` | Simulate the helper and sleep override in memory. IOKit assertions still operate. |
| `OKIRO_NO_SOUND=1` | Suppress sound playback. |
| `BAR_NAME` | Select the Mach service `git.felix.<BAR_NAME>`. The default name is `sketchybar`. |
| `OSASCRIPT`, `OKIRO_BIN` | Override the dialog program and executable in the prompt script. It inherits `OKIRO_SOCKET`. |

The launchd template at `launchd/dev.zilly.okiro.plist.in` requires XML-escaped absolute values for `@OKIRO_BIN@` and `@HOME@`. It runs the daemon at login and writes separate logs under `Library/Logs`. Builds and proofs leave the template uninstalled.

## Item names and actions

The host creates `okiro` and the following rows under `popup.okiro`. The daemon sends one Mach batch of `--set` operations. On left click, run `bar-click left` and toggle the popup in SketchyBar. Right click runs `bar-click right`. Run `bar-sync` after creating or reloading items. The daemon closes the popup at startup and shutdown and leaves its visibility to the host during updates.

| Item | Command or role |
|---|---|
| `okiro.header`, `okiro.status_meta` | Session and power details |
| `okiro.act.indefinite` | `start indefinite` |
| `okiro.act.15m`, `okiro.act.30m`, `okiro.act.1h`, `okiro.act.2h`, `okiro.act.3h`, `okiro.act.5h` | `start` with the duration suffix |
| `okiro.act.custom` | `scripts/custom_duration_prompt.sh` |
| `okiro.act.end` | `end` |
| `okiro.act.ext30m`, `okiro.act.ext1h`, `okiro.act.ext2h` | `extend 30m`, `extend 1h`, `extend 2h` respectively |
| `okiro.act.to_indef` | `start indefinite` |
| `okiro.act.display`, `okiro.opt.display` | `set display-sleep toggle` |
| `okiro.sep.settings` | Settings heading |
| `okiro.opt.lid` | `set lid cycle` |
| `okiro.opt.lowbat` | `set low-battery toggle` |
| `okiro.opt.lowbat_pct` | `set low-battery-threshold cycle` |
| `okiro.opt.sounds` | `set sounds toggle` |
| `okiro.opt.bartimer` | `set bar-timer toggle` |
| `okiro.footer` | Completed session count and total hours |
