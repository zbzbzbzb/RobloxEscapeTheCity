# Task 25 - Audio and atmosphere

## What was added
- `Configs/Atmosphere/AtmosphereConfig.luau`: every sound id (all placeholders `rbxassetid://0`, so there is no real audio yet) and the per-zone fog and colour numbers.
- `Shared/AtmosphereRules.luau`: pure logic (no Roblox globals) for track choice, fog/colour blending, howl timing, monster warnings, engine pitch and fades.
- `StarterPlayerScripts/Audio/AtmosphereController.client.luau`: reacts to Zone and DayPhase. It does music and ambience crossfades, howls, monster warnings (scans `Workspace` and the `Workspace.Monsters` folder), engine pitch, horn (H) and crash sounds, and fog plus ColorCorrection. It never writes `Lighting.ClockTime`.
- `Systems/AtmosphereSounds.luau`: looping 3D sounds on spawned monsters and vehicles. Horn and Crash one-shots go on vehicles.
- All 16 weapon configs and the monster roster read their sounds from `AtmosphereConfig`.
- README "Audio and atmosphere": config fields, how to replace ids, and the [HUMAN] Studio checklist.

## Verified (real Luau VM, `node output/luau_run.mjs`; see output/test-run.txt)
- All 24 specs pass with 0 failed. `tests/Atmosphere.spec.luau` has 29 tests.
- The Atmosphere tests check:
  - every zone has music and atmosphere entries;
  - the Dead Zone fog and tint are red-dominant, and its fog is darker than Downtown by day;
  - night tracks differ from day tracks (with temporary test ids);
  - the blend clamps at night amount 0 and 1;
  - howls stay silent by day and dawn in the safe zones and play at night;
  - every roster monster has a warning profile;
  - every weapon has fire, reload and hit ids, and every vehicle has engine, horn and crash ids;
  - every id is well-formed.
- `grep ClockTime` under StarterPlayerScripts finds no write.

## Only compiled (all 102 src files compile on the Luau VM), not run
- `AtmosphereController.client.luau`, `AtmosphereSounds.luau`, and the `MonsterSpawnerService`, `VehicleService` and `CarService` edits. They need Roblox.
- Horn and crash behaviour, the actual crossfades, 3D falloff and fog rendering have not been seen or heard.

## Not done / open
- No real audio ids. Nothing was uploaded or chosen.
- Known limit: server fog writes at dusk and dawn may flicker against the client's fog.
- At night the Dead Zone fog is not darker than Downtown's, because Downtown's is already near-black. It is red-dominant, and that is tested.
- The client's day/night amount is stepped by phase (dusk/dawn = 0.5), not smooth.
