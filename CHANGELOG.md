# Changelog

## Unreleased

- Start, extend and end keep-awake sessions from the terminal. Timed sessions count time asleep and expire on wake if their deadline has passed. Low battery can end a session silently.
- Set the default toggle duration, display sleep, lid mode, battery cutoff, sounds and bar timer in `~/.config/okiro/config.json`. Settings apply automatically on save, including when an editor replaces the file. Use `okiro reload` to force a reread and `okiro status --json` to inspect errors and effective policy. A failed reload keeps the running session intact.
- Override display and lid settings for one session with `start`. Battery lid mode checks helper availability every 30 seconds. Review or reset completed history stored separately in `stats.json`.
- Toggle a session from a single SketchyBar icon and optionally display remaining or elapsed time.
- The launchd template supports login startup. The optional user-run helper installer supports checking, installing and removing permission to change closed-display sleep on battery. Uninstall restores sleep before removing permission and keeps the rule if restoration fails.
