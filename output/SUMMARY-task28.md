# Task 28 - Vertical slice (Downtown + Suburbs)

## Done
- `VerticalSliceConfig.luau`: the config, with the allowlists (2 zones, 4 guns plus Bat, 2 night monsters, Bicycle and Car, 1 open gate).
- `Shared/SliceRules.luau`: pure rules with no Roblox globals. They pass input through unchanged when `ENABLED = false`.
- LootService, MonsterSpawnerService, VehicleSpawnerService, ZoneGateService and `Main.server.luau` call SliceRules. SuburbsIndustrial stays sealed.
- `tests/VerticalSlice.spec.luau`: 23 tests.
- README: "Vertical slice (Downtown + Suburbs)" section with a [HUMAN] fun-test checklist.

## What was run
- `node output/luau_run.mjs` in an earlier step. It runs all 27 specs on the real Luau VM and compiles all 115 src files. The result is 0 failures, and the output is in `output/test-run.txt`.
- Ported onto the current branch and re-ran `node output/luau_run.mjs /tmp/lw . <all specs>`: 0 failures (451 PASS lines in the final run), all 115 src files compiled; `output/test-run.txt` is that fresh run.

## Not run
- Nothing was run in Roblox Studio. The service wiring (LootService, MonsterSpawnerService, VehicleSpawnerService, ZoneGateService, Main) has been compiled but never run in-game. The checklist in the README is for a human.
- No Docker, Supabase or live service was used.

## Gaps closed in this step
- Loot: `rollContainer` and `rollMonsterDrop` take the slice config; weapons outside the list are swapped for an allowed one. Tested over all zones, kinds and monsters.
- Map: MapBuilder uses `SliceRules.filterZoneConfigs` / `clipRoads` / `buildsOuterWorld`. Industrial and beyond, the outer wall, the Gate and the Warden arena are not built. The `SuburbsIndustrial` barrier stays sealed with the end-of-slice message. The pure parts are tested. The Instance building itself was not run.
- WeaponService guard: it calls WardenService / SuperWeaponService only if their new `isStarted()` is true (Warden hits return 0, boss damage is not recorded). Nothing was run in Studio.
- `output/test-run.txt` is a fresh run: 0 failures, 451 PASS lines, all 115 src files compiled.
