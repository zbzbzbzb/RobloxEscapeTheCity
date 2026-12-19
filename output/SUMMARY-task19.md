# Task 19 - Loot system and spawn tables (step 2: wiring and docs)

Changes: `LootService` spawns Crate/Locker/Car/Body containers (ProximityPrompt, server roll, apply once, respawn timer) in every `<Zone>Region_<n>`; existing weapon pickups kept. `dropMonsterLoot(monsterId, position, level?)` uses `LootTables.rollMonsterDrop`; `MonsterSpawnerService` passes `stats.level`. New `HealthService.addHealingItem` (count attribute `Item_<Name>`). README "Loot containers" section with zone tables and a [HUMAN] checklist.

## Verified
- Real Luau VM, `output/test-run.txt`: all 18 specs in `tests/` (incl. LootTables, 15 tests), 0 failed. The runner also compiles every file under `src/`, so syntax of the edited services is checked.
- Pure rules (zone tier limits, Gate/unknown rolls nothing, item ids exist, respawn times, `isRespawnReady` boundaries, level scaling) are covered by the LootTables spec.

## NOT verified (no Roblox runtime here)
- Nothing ran in Roblox: container spawning, prompts, range/claim checks, respawn, tools, attributes, armour, and the monster drop path are untested.
- `--!strict` is not type-checked (no selene/stylua/luau-analyze). `LootTables.Item` as a type annotation in LootService is unchecked.
- Container placement uses the same random-spot raycast as old pickups; not checked against map blockouts.
- Healing items are only counted in `Item_<Name>`; `useHealingItem` does not consume or require them. Ammo has no consumer yet either.
- Attributes are not saved (no persistence); containers are plain Parts, no art.
