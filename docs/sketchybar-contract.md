# Okiro and SketchyBar

## Daemon and click handling

Launch `bin/okiro` without arguments. The process stays in the foreground and owns the session, Unix socket, power assertions, lid monitoring and warning playback. The [launchd template](../launchd/dev.zilly.okiro.plist.in) uses the executable as the only element of `ProgramArguments`. Substitute XML-escaped absolute paths for `@OKIRO_BIN@` and `@HOME@`. The template directs errors to `~/Library/Logs/okiro.err.log`.

The host creates one item named `okiro`. It runs the same executable with a single internal flag for each event.

| Host event | Flag | Behavior |
|---|---|---|
| Left or right click | `--toggle` | Start the configured session if idle, or stop it if active. |
| Item creation or bar restart | `--bar-sync` | Replay the current icon without changing the session. |

Success is silent and returns 0. An invalid argument list returns 2 before connecting. Startup, connection, protocol, power reconciliation and battery cutoff failures return 1 with a diagnostic on stderr. A failed bar send sets `bar_ok` to false and leaves the session running. A sync request acknowledges the replay attempt. SIGINT and SIGTERM cancel playback, release assertions, restore system sleep and close the socket.

Clients and the daemon must run as the same user with the same socket path. Messages contain a four-byte big-endian byte count followed by JSON. A request is a one-element array such as `["--toggle"]`. A reply contains `ok` and `output`. The request limit is 4096 bytes and the reply limit is 1 MiB.

## Icon projection

The daemon sends a single Mach message to `git.felix.<BAR_NAME>`. The following rows show the six arguments in wire order.

| Operation | Item | Glyph | Color | Label | Label visibility |
|---|---|---|---|---|---|
| `--set` | `okiro` | `icon=󰒲` | `icon.color=0xffa6adc8` | `label=` | `label.drawing=off` |
| `--set` | `okiro` | `icon=󰅶` | `icon.color=0xfff9e2af` | `label=` | `label.drawing=off` |

Use the first row for idle or offline initialization and the second for either active state. The host controls placement, fixed width, click actions and item visibility. There are no popup items.

## Read-only configuration

The daemon reads one JSON object at startup and watches the file and its directory for changes. It never creates the file or its parent. A missing file and omitted keys select the defaults below.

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

| Key | Accepted values and effect |
|---|---|
| `default_duration` | `"indefinite"` or a positive duration string. Applies to the next start. |
| `allow_display_sleep` | Boolean. False keeps the display awake too. |
| `lid_mode` | `"off"`, `"ac"` or `"battery"`. Battery mode falls back to AC-only operation without helper access. |
| `low_battery_percent` | Integer from 0 through 99. Zero disables the cutoff. A positive value ends the session when an internal battery falls strictly below it while unplugged. |
| `lid_warning_sound` | Boolean. True enables a warning when the lid closes during a session. False cancels playback and future repeats. |
| `lid_warning_repeat` | `"off"` for one burst or a positive duration string for the interval between bursts. |

Durations combine integer hours, minutes and seconds in descending order without spaces, for example `5s`, `10m` and `1h30m`. The total must fit in an unsigned 64-bit number of seconds. Duplicate or unknown keys, invalid values, malformed JSON and read failures produce an error and preserve the last valid settings. A successful save reconciles power and warning policy without resetting the session clock.

The sensor samples the lid at startup, before starting a session and on each one-second tick. Starting with a closed lid stays quiet until the lid opens and closes again. A warning consists of three dual-tone pulses on the default audio output. Output volume and mute settings apply. Opening the lid, ending a session or disabling warnings cancels playback. After a warning, enabling repeats or changing `lid_warning_repeat` to a new duration makes the next burst wait at least that long from the save, rounded up to the next one-second tick.

## Environment

| Variable | Meaning |
|---|---|
| `OKIRO_CONFIG` | Configuration path. Defaults to `$HOME/.config/okiro/config.json`. |
| `OKIRO_SOCKET` | Unix socket path, at most 103 bytes with an existing parent. Defaults to `/tmp/okiro-<effective uid>.sock`. The socket mode is 0600. |
| `BAR_NAME` | Mach service suffix. Defaults to `sketchybar`. |
| `OKIRO_LID_FILE` | A nonempty path substitutes file input for hardware. ASCII whitespace is trimmed. Case-insensitive `closed`, `true` and `1` mean closed. `open`, `false`, `0`, missing, unreadable or invalid input mean open. |
| `OKIRO_DRY_PMSET` | `1` simulates helper access and the sleep override in memory. IOKit assertions still operate. |
| `OKIRO_NO_SOUND` | `1` skips all audio device calls. The warning scheduler and diagnostics remain active. |
| `OKIRO_SOUND_LOG` | A nonempty path appends one `alarm <monotonic_ms>` line for each trigger, including muted triggers. |
| `OKIRO_STATUS_FILE` | A nonempty path enables atomic JSON snapshots on startup and changes. Unset or empty disables snapshot writes. |

Provide separate paths with existing parent directories for diagnostics and test inputs. By default the daemon creates only its socket.

## Snapshot fields

| Fields | Interpretation |
|---|---|
| `state`, `remaining_secs` | `idle`, `active_indefinite` or `active_timed`. Seconds remaining is an integer only in the timed state and null otherwise. |
| `lid_closed`, `alarm_count`, `alarm_armed` | Latest reading, cumulative triggers since launch and whether a repeat is scheduled. |
| `config`, `config_error` | The six effective settings with durations in compact units, plus the last error string or null. |
| `battery`, `helper_available` | A snapshot with `has_battery`, `percent` and `on_ac`, plus current helper availability. |
| `assertions`, `disable_sleep_active` | Held IOKit assertion names and whether a sleep override is active or awaiting confirmed restoration. |
| `power_ok`, `bar_ok` | Whether power reconciliation and the latest bar send succeeded. |

A publication failure leaves the session running and retries on the next event. The [lid proof](../scripts/proofs/lid-alarm.sh) and [lifecycle proof](../scripts/proofs/daemon-lifecycle.sh) exercise this contract with playback muted.
