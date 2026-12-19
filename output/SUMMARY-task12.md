# Task 12 - Monster roster, zones 1-3

Shambler, Runner, Crawler, Brute and Spitter now exist with matching ids in CombatBalanceConfig, MonsterAiConfig, SpawnConfig and the new MonsterRosterConfig. Each has model, animations, sounds, special data and a loot table that uses only real weapon or ammo ids. Roster logic is in `Shared/MonsterRoster.luau`. The spawner and AI services use it (Brute knock-back, Spitter acid, Crawler cover, loot drops).

Runner HP is now 65 (below Crawler 75, above Shambler 60 which stays the lowest).

**Asset ids are placeholders (`rbxassetid://0`).** No real meshes, animations or sounds exist. The spawner falls back to a block rig.

## What was run
- `node output/luau_run.mjs /tmp/lw "$PWD" DayNightMath HealthMath MonsterAi MonsterDamage MonsterRoster MonsterRosterWiring MonsterSpawner SuperWeapons WeaponTiers Weapons` on the real Luau VM (luau-web). 0 failures (all 10 specs, 139 tests). Output is in `output/test-run.txt`.
- Specs check: ids in all 4 configs, the brief's stat rules, no armour above Medium, Pistol kills in 30 shots or fewer, and Rifle/Sniper needing no more shots than Pistol.
- Shots to kill in the README table come from `timeToKill`.

## What was not run
- Not in Roblox Studio. `MonsterSpawnerService`, `MonsterAiService` and `LootService` only compile on the VM. Spitting, knock-back, loot drops, Crawler hiding and animations or sounds are untested in-game.
- No strict type-check. The VM treats `--!strict` as a comment, so selene, luau-analyze and Rojo builds were not run.
- The static weapon list in `MonsterRoster` is hand-synced and no spec checks it against the files in `Configs/Weapons`.
- Ammo drops go to a player attribute `Ammo_<id>`, which `WeaponService` does not read yet.

## [HUMAN] work
- Real meshes, animations and sound asset ids, made or uploaded in Studio (suggest a separate [HUMAN] art task).
- Studio play-test of Brute knock-back, Spitter acid and Crawler hiding under `CarCover`, plus loot and time-to-kill feel.
