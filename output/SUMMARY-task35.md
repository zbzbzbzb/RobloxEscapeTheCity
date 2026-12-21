# Task 35: map halved (150/350/550/750/900, wall inner 900)
Result: all 33 specs pass (550 PASS lines in output/test-run.txt); all 128 src files compile with output/luau_run.mjs.

## Re-tuned distances
| Item | Old | New |
|---|---|---|
| Zone half-sizes | 300/700/1100/1500/1800 | 150/350/550/750/900 |
| Monster spawn min / max | 45 / 110 | 45 / 90 |
| Despawn / idle despawn | 260 / 170 | 200 / 130 |
| AI active radius / give-up | 220 / up to 300 | 180 / max 180 |
| Streaming target radius | 1024 | 512 (also default.project.json) |
| Vehicle abandon | 150 | 100 |
| Lamp spacing | 120 | 60 |
| ROAD_CLEARANCE | 20 | 20 (player-sized) |
| Warden arena | centre 1650, r 110 | centre 830, r 60 |

## Changed files (whole task, tasks steps 1-5)
- Zone configs, `Shared/ZoneMap`, new `Shared/MapLayout`, `Shared/FixedPositions`, `Shared/BuildingLayout`
- `VehicleSpawnConfig`, `ZoneGatesConfig`, `SafehouseConfig`, `SuperWeaponSources`, `TutorialConfig`, `WardenConfig`, `HudRules`, `SliceRules`, `MapBuilder`
- `SpawnConfig`, `MonsterAiConfig`, `PerformanceConfig`, `SpawnRules` (refuses spawns near players/safehouses), vehicle abandon, lamp spacing
- Save record unchanged (v1, no position); old saves respawn at their named safehouse (checked in MapDistances / MapLayout specs)
- Specs: new `MapLayout`, `MapDistances`; updated Hud, MapArt, MapDetail, Safehouses, VerticalSlice, ZoneGates, Tutorial, Performance; `output/luau_run.mjs` stubs
- README (sizes, position tables, [HUMAN] checklist), output/task35-*.md

Not run: Studio (MapBuilder and services are compiled, not executed). SaveService does not record live positions yet.
