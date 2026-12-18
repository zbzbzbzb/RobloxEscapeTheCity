# Day/night cycle – notes
Added: DayNightConfig + DayNightMath (shared), DayNightService (server, started in Main.server.luau), `PhaseChanged` remote, StreetLight lamps in MapBuilder, DayNightHud client script, tests/DayNightMath.spec.luau, README "Day/night cycle" section.
Cycle = 480 day + 30 dusk + 300 night + 30 dawn (840s).

## Not verified
- No luau/lune: the spec and all Luau code have never been run (see test-run.txt).
- stylua/selene not installed: no format/lint check.
- Lighting, fog, lamps, HUD and banner need a **[HUMAN]** Studio play-test.
- Zone-based night monster spawning is not part of this task; only `isNightDanger` is provided.

# Health, armour, death and respawn – notes
Added: HealthConfig, HealthMath, HealthService (started in Main.server.luau), remotes (UseHealingItem, HealingStarted/Finished/Cancelled, HealthChanged, PlayerDowned, ReviveRequest), `Checkpoint` markers in MapBuilder, HealthHud client (health/armour bars, Downed banner with bleed-out countdown, keys 4 = Bandage, 5 = Medkit), tests/HealthMath.spec.luau, README section. Loot is kept on death (reasons in README).
## Not verified
- No luau/lune: the spec and all Luau were NOT run (see test-run.txt). stylua/selene not run.
- HUD, healing, downed/revive and checkpoint respawn need the **[HUMAN]** Studio checklist in README.
- Revive hold timer is not cancelled if the rescuer is hit; healing items are not consumed (no inventory).
