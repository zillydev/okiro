# Changelog

## Unreleased

- Toggle a timed or indefinite keep-awake session through one SketchyBar icon. The icon changes color and shape without displaying text.
- Choose the default duration, display sleep, lid mode, battery cutoff and lid warning settings in `~/.config/okiro/config.json`. Saves apply automatically. Invalid edits preserve the current settings and session.
- Closing the lid during a session plays three sharp pulses through the default audio output. Warnings repeat hourly by default. Choose another interval or set `lid_warning_repeat` to `"off"` for a single burst. Opening the lid, ending the session or disabling warnings cancels playback.
- Opt in to atomic JSON diagnostics with `OKIRO_STATUS_FILE`. Normal operation creates only the socket.
- A low battery ends a session silently only when the Mac is running on battery. Zero disables the cutoff.
- The optional user-run helper installer supports checking, installing and uninstalling permission to change closed-display sleep on battery. Uninstall restores sleep before revoking permission and keeps the rule if restoration fails.
