# Changelog

## Unreleased

- Start, extend and end keep-awake sessions from the terminal. Timed sessions count time asleep and expire on wake if their deadline has passed. Low battery can end a session silently.
- Adjust display sleep, lid mode, battery preferences, sounds and the bar timer during a session. Battery lid mode detects helper availability on each 30-second battery poll. Inspect status as text or JSON and review or reset saved history.
- Refresh SketchyBar items, quick-toggle by right click and enter custom durations through the optional prompt. The prompt accepts spaces in durations such as `1h 30m` and rejects command options without changing session settings.
- The launchd template supports login startup. The optional user-run helper installer supports checking, installing and removing permission to change closed-display sleep on battery. Uninstall restores sleep before removing permission and keeps the rule if restoration fails.
