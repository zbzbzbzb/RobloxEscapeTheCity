# Task 30 - Difficulty balancing pass

**No Roblox Studio play-through was done, and none can be done on this machine.** Every number here is a result of `Shared/BalanceSim.luau`, a numbers model. The README has a [HUMAN] per-zone checklist to do the real play-through.

## Done
- Step 1 (`6613d8b`): moved stray hp/damage/spawn/drop constants from Systems/Shared into Configs. No values changed. Leftovers (poll intervals, hit-validation lag, geometry, default WalkSpeed) are listed with reasons in `output/task30-config-audit.md`.
- Step 2 (`c4ec952`): `Shared/BalanceSim.luau` and `Configs/Balance/BalanceSimConfig`.
- Step 3 (`9c2e801`): tuning only under `src/ReplicatedStorage/Configs` (SpawnConfig, MonsterAiConfig, CombatBalanceConfig, MonsterRosterConfig, WardenConfig) toward `Configs/Balance/BalanceTargetsConfig`. Weapon values, armour values and loot odds were reviewed and left as they were.
- Step 4 (`93a2afc`): `tests/Balance.spec.luau`. No existing spec needed changing.
- Step 5 (this commit): `output/balance-report.md` (before/after per zone and per phase, per weapon, Warden, with a reason per change), the README "Balance" section with the [HUMAN] checklist, this summary. Two stale comments in `SpawnConfig` (`HP_PER_LEVEL`, `DAMAGE_PER_LEVEL` said +15%/+10%) were corrected; no value changed.

## Model results (1 player, best weapon tier per zone, night)
- Time to kill: 0.55, 1.0, 2.0, 3.8, 24 s (Downtown to Dead Zone).
- Time to death: 132, 38, 18.5, 6.7, 3.1 s. Wastes day is 17 s.
- Downtown has 0 spawns by day (Suburbs and Industrial too, by design).
- Dead Zone elites: Legendary at most 10% damage, Super full damage.
- Warden: Super alone 124 s (1 player), 102 s (4 players). Legendary alone cannot kill it (plates). Super then Legendary: 1692 s for 1 player, no kill in the model's shot cap for 4 players.
- Loot: Rare-or-better odds 0, 0.25, 0.5, 0.72, 1 by zone; Super is never rolled.

## Run
- All specs on the real Luau VM through `node output/luau_run.mjs`: 29 specs, 0 failed, all 122 src files compiled. Log: `output/test-run.txt` (re-run in this step after the two comment fixes).
- The before/after numbers in the report come from running the sim at `c4ec952` and at the current tree (scratch worktree, removed).

## NOT run
- Any Roblox Studio play-through, solo or with 2-4 players.
- Real spawn behaviour, pathfinding, hit registration, vehicles, or performance under the new caps.
- `supabase`, Docker or other containers (not needed and not available).

## Caveats
- The sim's assumptions (accuracy 0.7, hit uptime 0.5, 6 s approach) are guesses. Expect real survival times to differ.
- Day and dusk "strictly rising" only compares zones that spawn in that phase.
- Dead Zone survival (3.1 s) is already limited by the cap of 5 monsters per player.
