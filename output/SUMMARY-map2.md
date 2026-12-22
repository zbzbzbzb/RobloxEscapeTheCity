# Map 2 of 4: buildings in rows and planned loot

## Changes (commits eb5e72c, 0365f73, 96c26e6, plus the README commit)
- `Shared/BuildingLayout`: pure, seeded rows of buildings facing the roads. Side streets for Downtown (4) and Suburbs (12), set in zone configs and read by `ZoneMap.getSideStreets`. Counts: Downtown 35, Suburbs 55, Industrial 38, Wastes 24 and Dead Zone 19 in config (low-LOD zones are scaled down by `PerfRules.buildingCount`).
- `Shared/LootSpots`: pure, seeded spots by doors, in alleys, by wrecks and in yards, with a pavement fallback. Downtown 51-53 spots, Suburbs 106-107 (3 seeds). Worst street-point to spot distance is 32.3-36.6 studs (target 50).
- `LootService.randomSpot`: skips building and detail parts, rejects hits higher than 2 studs above ground, and rejects roads and footprints. Planned spots are used in Downtown and Suburbs.
- `FixedPositions.avoidRects` keeps the whole safehouse sanctuary radius free of buildings.
- `PICKUPS.TIER_WEIGHTS` is untouched (the repo has no such key; per-zone `weaponTiers` are unchanged). `PerformanceConfig` limits are unchanged.

## Balance (`output/balance-report.md`, numbers model only, no Studio play-through)
Planned spots multiply respawn times: Downtown x3, Suburbs x1.25 (`LootTablesConfig.PLANNED_RESPAWN_MULT`). Container contents are unchanged.

| Zone | Items/h old | Untuned | Tuned | Growth |
|---|---|---|---|---|
| Downtown | 266.8 | 1331.1 (x4.99) | 443.7 | x1.66 (1.66-1.73 over 3 seeds) |
| Suburbs | 1157.1 | 2645.6 (x2.29) | 2116.5 | x1.83 (1.83-1.87) |

The target `LOOT_MAX_SUPPLY_GROWTH = 2.0` is checked by `LootSupply.spec`. The monster targets in `Balance.spec` still pass.

## Parts per zone (estimate from the spec's stand-in layout)
Downtown 1305 (105 from buildings), Suburbs 1420 (220), Industrial 814, Wastes 392, Dead Zone 333. Detail parts sit exactly at their limits.

## Test output (`output/map2-final-run.txt`)
`node output/luau_run.mjs`: 595 PASS lines, 0 FAIL. Last lines:
```
25 passed, 0 failed
All 129 src files compiled on the real Luau VM
```
Earlier step runs: `map2-baseline-run.txt`, `map2-loot-spots-run.txt`, `map2-balance-run.txt`, `map2-specs-run.txt`.

## Not done
Nothing was run in Studio or on a device. The README has a [HUMAN] checklist for that.

## Final check after recovery
Checked against the task item by item: all items are present and passing. Latest full run: `output/test-run-map2.txt` (610 PASS, 0 FAIL, all 132 src files compile). The 595/129 figures above are from before the recovery merge. `TIER_WEIGHTS` has no diff from b206a2d.

## Recovery and final run
- Recovered: 5 commits from `prev-1797907359223327381` (branch fetched as `prev-attempt1`) were cherry-picked onto `ai/1amrm0y5cc4`. The only conflict was in `output/luau_run.mjs` (kept the current spec list, added the 3 new specs). Commit 1b0da4d gives BuildingLayout, LootSpots, LootSupply and Performance the Enum stub in the runner. The Baseplate/SpawnLocation removal in MapBuilder is kept.
- Fixed in this step: nothing in code. README table and checklist were checked and match the spec numbers above.
- Final run (`output/test-run-map2.txt`): exit 0, 610 PASS, 0 FAIL/ERROR, all 132 src files compile.
- Per-zone counts (buildings / loot spots / total parts): Downtown 35 / 51-53 / 1305; Suburbs 55 / 106-107 / 1420; Industrial 38 / region loot / 814; Wastes 14 / region loot / 392; Dead Zone 11 / region loot / 333. Part counts are stand-in estimates, not Studio counts.
