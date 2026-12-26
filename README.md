# okiro

Minimal native macOS keep-awake daemon written in [Blood](https://github.com/anomalyco/blood) for [SketchyBar](https://github.com/FelixKratz/SketchyBar).

Okiro runs silently in the background with no Dock icon, no macOS menu bar icon, no popover, no user-facing CLI, and no disk writes during normal operation. One fixed-width icon on SketchyBar toggles a keep-awake session, and all behavior is controlled by a live-watched `~/.config/okiro/config.json` file.

## Features

- **Native IOKit power assertions:** Holds `PreventUserIdleSystemSleep`, `PreventUserIdleDisplaySleep`, and `PreventSystemSleep` directly through Apple's `IOKit` and `CoreFoundation` frameworks with zero subprocesses.
- **Direct SketchyBar Mach IPC:** Pushes icon updates (`󰒲` muted idle / `󰅶` yellow active) directly to `git.felix.sketchybar` without spawning `sketchybar` on ticks.
- **Live-watched configuration:** Watches `~/.config/okiro/config.json` and its parent directory via `kqueue`, surviving atomic editor save-and-rename and directory creation. Unknown keys and invalid values fail loudly to stderr while preserving the active policy and session.
- **Closed-lid warning alarm:** Reads macOS clamshell state (`IOPMrootDomain` `AppleClamshellState`) and plays three sharp synthesized dual-tone pulses on the default audio output via CoreAudio `AudioQueue` when the lid closes during an active session, optionally repeating at a configured interval until the lid opens or the session ends. Normal toggling is silent.
- **Low-battery cutoff:** Polls internal battery charge via IOKit Power Sources every 30 seconds and silently ends an active session when running on battery below the configured percentage.
- **Optional closed-lid awake on battery:** Supports `pmset -a disablesleep` via a narrowly scoped, user-installed `sudoers` rule, falling back cleanly to AC-only `PreventSystemSleep` without it and restoring normal sleep on exit, low battery, or crash recovery.
- **Tiny native footprint:** ~577 KB arm64 binary linking only Apple's `IOKit`, `CoreFoundation`, `AudioToolbox`, and `libSystem`.

## Prerequisites

- **macOS 15+ on Apple Silicon (arm64)** with Xcode Command Line Tools (`xcode-select --install`)
- **[Blood](https://github.com/anomalyco/blood) `0.0.19`** (pre-alpha compiler; on `PATH` or installed at `~/.blood/bin/blood`)
- **[SketchyBar](https://github.com/FelixKratz/SketchyBar)** and a [Nerd Font](https://www.nerdfonts.com/) (for the `󰒲` and `󰅶` glyphs)
- **`jq` and `python3`** (only needed for running `make proofs`)

## Build & Install

```sh
git clone https://github.com/zillydev/okiro.git
cd okiro
make build
install -d "$HOME/.local/bin"
install -m 755 bin/okiro "$HOME/.local/bin/okiro"
```

### Start at login (`launchd`)

Render [launchd/dev.zilly.okiro.plist.in](launchd/dev.zilly.okiro.plist.in) into `~/Library/LaunchAgents/` and load it:

```sh
install -d "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
sed -e "s|@OKIRO_BIN@|$HOME/.local/bin/okiro|g" -e "s|@HOME@|$HOME|g" \
  launchd/dev.zilly.okiro.plist.in > "$HOME/Library/LaunchAgents/dev.zilly.okiro.plist"
launchctl bootstrap "gui/$(id -u)" "$HOME/Library/LaunchAgents/dev.zilly.okiro.plist"
```

Config errors and daemon diagnostics are written to `~/Library/Logs/okiro.err.log`.

## SketchyBar Integration

Okiro pushes updates to one SketchyBar item named `okiro` (`icon=󰒲` in `0xffa6adc8` when idle, `icon=󰅶` in `0xfff9e2af` when active, `label.drawing=off`) and leaves placement, width, click actions, and visibility to your `sketchybarrc`. See [docs/sketchybar-contract.md](docs/sketchybar-contract.md) for the full wire contract.

Minimal standalone example:

```sh
# In your sketchybarrc:
sketchybar --add item okiro q \
           --set okiro icon="󰒲" \
                       icon.color=0xffa6adc8 \
                       icon.font="JetBrainsMono Nerd Font:Medium:18.0" \
                       width=32 \
                       align=center \
                       label.drawing=off \
                       script="$HOME/.config/sketchybar/plugins/okiro.sh" \
           --subscribe okiro mouse.clicked

"$HOME/.local/bin/okiro" --bar-sync >/dev/null 2>&1 &
```

```sh
#!/usr/bin/env sh
# ~/.config/sketchybar/plugins/okiro.sh (chmod +x)
OKIRO="${OKIRO_BIN:-$HOME/.local/bin/okiro}"
if [ "${SENDER:-}" = "mouse.clicked" ]; then
  if [ -x "$OKIRO" ]; then
    "$OKIRO" --toggle >/dev/null 2>&1 && exit 0
    "$OKIRO" --bar-sync >/dev/null 2>&1 && exit 0
  fi
  sketchybar --set "$NAME" icon="󰒲" icon.color=0xffa6adc8 label="" label.drawing=off
fi
```

## Configuration

Create or edit `~/.config/okiro/config.json`. Okiro watches the file live and reloads automatically after saving (~90 ms debounce). Missing files and omitted keys use the defaults below; unknown or duplicate keys are rejected so typos never fail silently:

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

| Key | Default | Values |
|---|---|---|
| `default_duration` | `"indefinite"` | `"indefinite"` or a positive duration (`"30m"`, `"1h"`, `"1h30m"`, `"90s"`) |
| `allow_display_sleep` | `true` | `true` allows display sleep while keeping the system awake; `false` keeps the display awake too |
| `lid_mode` | `"battery"` | `"off"` (normal lid sleep), `"ac"` (awake with lid closed on AC / external display), `"battery"` (also on battery via optional `pmset` helper) |
| `low_battery_percent` | `10` | Integer `0`–`99`; ends an active session silently when unplugged on battery below this percent (`0` disables) |
| `lid_warning_sound` | `true` | Play a sharp dual-tone warning burst on the default audio output when the lid closes during an active session |
| `lid_warning_repeat` | `"1h"` | `"off"` or a positive duration to repeat the warning while the lid stays closed and the session stays active |

### Optional: stay awake with lid closed on battery

macOS requires root privileges to prevent lid-close sleep while running on battery. If you want `lid_mode: "battery"` to work unplugged, install the narrow `/etc/sudoers.d/okiro-pmset` rule (allowing only `/usr/bin/pmset -a disablesleep 0|1` for your account):

```sh
sudo ./scripts/install-pmset-helper.sh --install
```

Without this rule, `lid_mode: "battery"` automatically falls back to AC-only `PreventSystemSleep`, and checks every 30 seconds so installing the rule takes effect without restarting the daemon.

## Uninstall

```sh
# 1. Stop and remove the LaunchAgent and binary
launchctl bootout "gui/$(id -u)/dev.zilly.okiro" 2>/dev/null || true
rm -f "$HOME/Library/LaunchAgents/dev.zilly.okiro.plist" "$HOME/.local/bin/okiro"

# 2. If you installed the optional pmset sudoers rule, restore sleep and remove it
sudo ./scripts/install-pmset-helper.sh --uninstall

# 3. Optionally remove your config and log
rm -rf "$HOME/.config/okiro" "$HOME/Library/Logs/okiro.err.log"
```

## Development & Verification

```sh
make lint    # blood check, blood lint, clang -Werror, shellcheck, plutil -lint
make test    # lint + 63 unit, property, mutation, and formal pkg/verify tests (38,880 states)
make proofs  # release build + 12 formal proofs + 7 isolated end-to-end proofs (including real pmset assertions)
```

All tests and proofs run fully isolated (`OKIRO_DRY_PMSET=1`, `OKIRO_NO_SOUND=1`, disposable config/socket/lid paths, and a non-live `BAR_NAME`) without touching your running bar, system sleep settings, or speakers. See [docs/specs/2026-12-26-okiro-design.md](docs/specs/2026-12-26-okiro-design.md) for the architecture and state-machine invariants.

## License

MIT — see [LICENSE](LICENSE).
