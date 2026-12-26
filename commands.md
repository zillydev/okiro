# Command and SketchyBar contract

Run `make build` in the checkout. The executable is `bin/okiro`. Start `bin/okiro daemon` in the foreground and issue commands from a second terminal using the same socket. SIGTERM and SIGINT end the session, save completed statistics and remove the socket. Ordinary commands contact the daemon once and return a nonzero status on failure.

## Commands

`okiro [--config PATH] [--socket PATH] [--state-dir DIR] COMMAND` accepts the following commands. Flags take precedence over environment variables. The config path and state directory belong to the daemon. A client locates the daemon by socket.

| Command | Effect |
|---|---|
| `daemon` | Listen in the foreground. A second daemon on that socket exits with an error. |
| `toggle` | Start with the configured default duration when idle, otherwise end. |
| `start [indefinite\|DURATION] [--keep-display] [--lid off\|ac\|battery]` | Default to indefinite. On an active session, indefinite preserves elapsed time and a timed start fails. Display and lid flags apply to this session until it ends or a valid reload arrives. |
| `end` | End the current session. Repeated ends are harmless. |
| `extend DURATION` | Add positive time to a timed session. |
| `reload` | Force an immediate reread even if the file appears unchanged. |
| `status [--json]` | Show session, power and battery status. |
| `stats` / `reset-stats` | Show completed durations or clear them and persist the reset. |
| `bar-sync` | Replay the icon, color, label and label visibility. |
| `--help` / `-h` / `--version` / `-V` | Print usage or version without connecting. |

Durations use positive totals in descending hours, minutes and seconds, such as `45m`, `1h30m` or `90s`.

## Configuration

The daemon reads one JSON object at startup and watches for saves, replacements and deletion. It never creates the config directory or writes the file. A missing file or an empty object selects the following defaults.

```json
{
  "default_duration": "indefinite",
  "allow_display_sleep": true,
  "lid_mode": "battery",
  "low_battery_percent": 10,
  "ignore_battery_on_ac": true,
  "sounds": true,
  "show_bar_timer": false
}
```

Each key is optional. Use `"indefinite"` or a positive duration for `default_duration`, and `"off"`, `"ac"` or `"battery"` for `lid_mode`. The battery threshold is an integer from 0 through 99. Zero disables the cutoff. A reading below a positive threshold silently ends the session unless the Mac is on AC and `ignore_battery_on_ac` is true. All other values must be JSON booleans.

Save the file to apply edits automatically after about 90 ms. If the directory is missing, create it and save the file there. Deleting the file restores defaults. Changes to neighboring files leave the session alone.

A valid reload preserves the session clock, clears command-line overrides and rechecks the battery immediately. The duration setting applies to the next toggle from idle. A read error, malformed JSON, unknown or duplicate key, or invalid value leaves the last valid policy and session intact. Startup uses defaults if the file is invalid.

`status --json` returns `config` with the seven settings above, `effective` with the session’s `allow_display_sleep` and `lid_mode` after overrides (null while idle), and `config_error` with the last error or null. It also reports `state` (`idle`, `active_indefinite`, `active_timed`), `elapsed_secs`, `remaining_secs` (zero outside timed sessions), `stats`, `battery`, `helper_available`, `assertions` (held IOKit type names), `disable_sleep_active`, `power_ok`, `persist_pending` and `bar_ok`. Battery lid mode falls back to AC only without helper access. Missing SketchyBar does not stop a session. `bar_ok` indicates whether the latest send succeeded.

## Paths and environment

| Setting | Behavior |
|---|---|
| `OKIRO_CONFIG` | Defaults to `$HOME/.config/okiro/config.json`. |
| `OKIRO_SOCKET` | Defaults to `/tmp/okiro-<effective uid>.sock` with mode 0600. Use an existing parent directory and at most 103 path bytes. A sibling `.lock` file serializes startup. |
| `OKIRO_STATE_DIR` | Defaults to `$HOME/Library/Application Support/okiro`. The daemon atomically saves completed history in `stats.json` here. |
| `OKIRO_DRY_PMSET=1` | Simulate the helper and sleep override in memory. IOKit assertions still operate. |
| `OKIRO_NO_SOUND=1` | Suppress sound playback. |
| `BAR_NAME` | Select the Mach service `git.felix.<BAR_NAME>`. The default name is `sketchybar`. |

The launchd template at `launchd/dev.zilly.okiro.plist.in` requires XML-escaped absolute values for `@OKIRO_BIN@` and `@HOME@`. The template supplies `HOME` to the login daemon so its config and history resolve under the same home directory. Config errors go to `~/Library/Logs/okiro.err.log`. Builds and proofs leave the template uninstalled.

## SketchyBar

The host creates one item named `okiro`, runs `toggle` on either click and calls `bar-sync` after creating the item. The daemon sends a single `--set okiro` batch. The idle icon is 󰒲 in muted blue-gray. The active icon is 󰅶 in yellow. With `show_bar_timer` enabled, the label shows time remaining for a timed session or elapsed time for an indefinite session. The host controls visibility of the item itself.
