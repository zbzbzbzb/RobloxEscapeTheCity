# Map 3 of 4: buildings players can go inside

## What changed
- `Configs/Zones/InteriorsConfig.luau`: all room layouts as plain data (16 templates over 5 types, 12 furniture kinds, 5 loot themes, doorway 6 x 9, windows, dim lamp).
- `Shared/InteriorBuilder.luau` (one shared builder) and `Shared/InteriorPlan.luau` (seeded choice of buildings, keycard/key spots, themed loot roll, footprint registry). `MapBuilder.buildInterior` is the only place interiors become parts.
- Services: `ZoneGateService` puts the Police Keycard on the police-station locker; `VehicleSpawnerService` puts each Garage/House key on furniture in its building; `LootService` spawns themed indoor containers; `SpawnRules`/`MonsterSpawnerService` never spawn on any building footprint; `MapDetailRules` skips painted Door/Window/Porch on enterable buildings.
- `PerformanceConfig.interiorPartLimits` + `PerfRules.interiorLimit`. Other limits, LOD, StreamingEnabled and the vertical slice switch are unchanged.

## Enterable buildings and parts (the spec's stand-in layout, same seed as the map; not Studio counts)
| Zone | Buildings | Enterable | shop | house | garage | clinic | police | Interior parts (limit) |
|---|---|---|---|---|---|---|---|---|
| Downtown | 35 | 13 | 5 | 2 | 3 | 2 | 1 | 424 (560) |
| Suburbs | 55 | 18 | 3 | 10 | 3 | 2 | 0 | 522 (680) |
| Industrial / Wastes / Dead Zone | 38 / 14 / 11 | 0 | | | | | | 0 |

Total parts per zone, estimated (Map 2 estimate minus the replaced solid block and painted door, plus interiors; the skipped Door/Window/Porch decor is not subtracted): Downtown about 1700 (was 1305), Suburbs about 1900 (was 1420), Industrial 814, Wastes 392, Dead Zone 333. Detail limits (1200/1200/700/350/300) are unchanged and unaffected.
The spec runs 4 seeds: enterable share 25-40% per zone, exactly one police station, every type present in each zone, parts at most 90% of the limit.

## Checks (`tests/Interiors.spec.luau`, 17 tests)
Doorway at least 6 x 9 and clear of any collidable part (biggest Downtown/Suburbs monster is the Brute, 3.5 x 7.5); every room and inner doorway reachable from outside by a flood fill at the pathfinding agent size (radius 2), for every template, 4 facings and 9 sizes plus the real layouts of 4 seeds; loot inside its room, not in a wall, on the floor or on a furniture top; themes match the type; keycard in the Downtown police station; every Garage/House key spot of Downtown and Suburbs in a garage/house; no spawn on or inside any footprint; part limits; same seed gives the same layout; lamps dim, one per room.

## Test output
`output/test-run-map3.txt`: exit 0, 628 PASS, 0 FAIL/ERROR, 25 specs passed, `All 136 src files compiled on the real Luau VM`. Baseline before the change: `output/map3-baseline-run.txt` (132 files).
`output/luau_run.mjs` now gives the Interiors spec the Enum and Color3 stubs it needs.

## Not done / limits
- Nothing was run in Studio. Decision: the doorway check uses only Downtown/Suburbs monsters (Juggernaut and HiveMother are wider than 6 but spawn only in outer zones, which have no interiors). The README has the [HUMAN] checklist (each type, a fight indoors, night look, camera indoors).
- A key lies in the nearest free building to its configured spot, up to 150 studs away, because fixed positions keep buildings off the spot itself. The configured x/z of the keycard and keys is now only the fallback.
- With the vertical slice off, Industrial and beyond stay solid (their keys keep the configured spots).
- Only the Downtown/Suburbs interiors have lamps; real Roblox pathfinding was not run (the spec flood fill stands in for it).
