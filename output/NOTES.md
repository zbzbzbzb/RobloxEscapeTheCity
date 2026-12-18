# Day/night cycle – notes
Added: DayNightConfig + DayNightMath (shared), DayNightService (server, started in Main.server.luau), `PhaseChanged` remote, StreetLight lamps in MapBuilder, DayNightHud client script, tests/DayNightMath.spec.luau, README "Day/night cycle" section.
Cycle = 480 day + 30 dusk + 300 night + 30 dawn (840s).

## Not verified
- No luau/lune: the spec and all Luau code have never been run (see test-run.txt).
- stylua/selene not installed: no format/lint check.
- Lighting, fog, lamps, HUD and banner need a **[HUMAN]** Studio play-test.
- Zone-based night monster spawning is not part of this task; only `isNightDanger` is provided.
