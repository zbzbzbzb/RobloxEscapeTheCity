# Task 11 – Zone-based monster spawner
Files: SpawnConfig.luau, SpawnRules.luau, MonsterSpawnerService.luau, tests/MonsterSpawner.spec.luau, Main.server.luau call, README section.
Tests (Lua 5.4 on stripped copies, NOT real Luau): MonsterSpawner 20, MonsterAi 16, SuperWeapons 18, MonsterDamage 10, Weapons 19, WeaponTiers 14; 0 failed. Service not executed. Details in test-run.txt.
Patch: monster-spawner.patch (git diff main).

## Fix round (reviewer feedback)
- Spawn points are now generated on the 45-110 stud ring around the target player (`SpawnRules.ringCandidates`), raycast to ground and zone-checked, so outer zones no longer lose most attempts. `SPAWN_ATTEMPTS` is 16.
- `pickSpawnPoint(..., targetIndex)` only uses the target's ring, so co-op players standing together are no longer starved.
- Tests: MonsterSpawner.spec now has 24 tests (ring, per-zone hit rate, co-op).
- Runtime: specs now run on the real Luau VM (luau-web WASM) via `output/luau_run.mjs`; `output/test-run.txt` lists every test by name. MonsterSpawner 24, MonsterAi 16, SuperWeapons 18, MonsterDamage 10, Weapons 19, WeaponTiers 14 passed, 0 failed.
- Not done: no Lune/Luau CLI or analyzer available, so `--!strict` was NOT type-checked. `MonsterSpawnerService` and the Main call were compiled by Luau but not executed (Roblox-only).
- SuperWeapons.spec: the `_G.Color3` stub is now wrapped in pcall (read-only `_G` in sandboxed runners).
