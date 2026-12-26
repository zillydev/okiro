# okiro (起きろ)

The pure Blood 0.0.19 domain models macOS keep-awake sessions and the SketchyBar popup. The [design](docs/specs/2026-12-26-okiro-design.md) describes the full application. The executable runs an in-memory smoke check and exits silently.

## Commands

The Makefile adds `$HOME/.blood/bin` to `PATH` and selects isolated state, socket and bar names.

| Command | What it does |
|---|---|
| `make lint` | Typecheck and lint the package sources |
| `make test` | Run lint and the full Blood test suite |
| `make proofs` | Run the model, mutation and property tests |
| `make build` | Build the headless `okiro` executable |

## Domain contract

- Keep `src/domain.blood` pure. Package capabilities are empty. Only the test batch depends on `verify`. No test may touch system power settings, the live bar, user state or launch agents.
- Seed `now_secs` with the clock origin. Each tick advances the clock by the full delta. A timed session accrues only the interval through its deadline. Starts while active and extensions outside a timed session have no effect.
- Pass ownership of the state to `step`. Use the returned state to derive the complete power request and bar projection. The effects describe sound, persistence, startup cleanup and unrepresentable statistics. Counters saturate at the unsigned 64-bit limit.
- Each popup projection includes all named rows. Apply visibility for each row even when closing the popup.

## Verification

The safety model explores all combinations reachable under its 41 actions. It represents elapsed time by zero or one second and positive remaining time by one or two seconds. It compares the actual next statistics with a known nonempty history before reducing time for the next step. Battery inputs include no battery and 4%, 5%, 10%, 15%, 20% and 25% on each power source. Both open and closed popup states are checked at every state. The independent countdown model checks one-second ticks for starts of one through sixty seconds. Property tests cover larger values and sequences of sessions.

Before handing over a change, run `make test`, `make proofs` and the built executable. Report the checks and any untested behavior.
