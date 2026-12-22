# Day/night countdown to daytime

## What changed
- `DayNightMath.secondsUntilDay(t)`: pure, wraps by modulo. Day 0; dawn = remaining dawn; night = remaining night + DAWN_SECONDS; dusk = remaining dusk + NIGHT + DAWN.
- `DayNightService`: publishes Workspace attribute `DayStartsAt` (GetServerTimeNow() + secondsUntilDay(t)) in start(), setPhase() and step() (refreshed every tick, including day). `NightStartsAt` logic is unchanged.
- `DayNightHud.client.luau` (existing HUD, no second HUD): night "Night: survive! Day in m:ss", dawn "Dawn - day in m:ss", both from `DayStartsAt`. Day and dusk texts unchanged. If `DayStartsAt` is missing, falls back to the old texts. Label widened from 280 to 340px (judged by eye, not rendered).
- `tests/DayNightMath.spec.luau`: new secondsUntilDay specs (phase starts/middles, boundaries, wrapping, cycle maths). Full spec run on the Luau VM had 0 failures; `output/test-run.txt` updated. Not type-checked under `--!strict`.
- README documents `DayStartsAt`, `secondsUntilDay`, the new HUD text, and a [HUMAN] Studio check.

## Not run
The [HUMAN] Studio check was NOT run. Nothing (service or HUD) has run in Roblox Studio. It still needs confirming that the night and dawn countdowns reach 0:00 exactly when day starts, and that the 340px label fits.

Nothing was pushed.
