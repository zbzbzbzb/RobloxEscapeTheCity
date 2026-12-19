# Task 22 - Safehouses and checkpoints

Safehouses are the existing `Checkpoint_<Zone>` markers (one respawn system). Added `SafehouseConfig` (exactly 5 houses), pure `SafehouseRules`, server `SafehouseService` (unlock, stash, barter trader), `SafehouseHud.client.luau`, 6 remotes in `Remotes.NAMES`. `HealthService` respawns at the last unlocked safehouse, else `DowntownSpawn` (its touch handler was removed). `MonsterSpawnerService` refuses spawn points inside a radius and `MonsterAiService` ignores, will not attack and pushes out of safehouses, both via `SafehouseRules`. README section "Safehouses and checkpoints" with a [HUMAN] checklist.

## Verified
- Real Luau VM: 21 specs, 319 PASS, 0 failed, incl. 28 Safehouses tests (`output/test-run.txt`). The runner now ends with "All 93 src files compiled on the real Luau VM" (every src file is defined in each bundle, so a syntax error fails the run). `SafehouseRules.validate` returns no errors (also with real zone bounds).

## NOT verified
- **Nothing ran in Roblox Studio.** Prompts, unlock polling, respawn, monster avoidance/push-out, remotes, rate limits and the panel are untested. `--!strict` not type-checked.
- Stash and unlocks are not saved; no live service or Docker involved.

Step 3 follow-up: added SafehouseNotice remote (unlock banner) and renamed the panel to UI/SafehouseHud.client.luau (banner, stash, trader). Nothing ran in Studio.
- No pure `trade` function exists; only `canTrade` is tested, exact trade amounts are not. Function names differ from the brief (`houseAt`, `protects`, `pushOut`, `respawnName`, `blocksSpawn`, `stashAdd`, `stashTake`). Push-out same-zone check not confirmed.
- Trader is barter-only (no currency).

Review fix: `MonsterAiService.spitAt` now checks `SafehouseRules.areaDamageAllowed` when damage is applied (glob landing and every puddle tick), so a player who steps into a safehouse after being targeted takes no acid damage. 3 new spec tests cover that pure function. The service wiring itself (a Roblox-only file) is only compiled, not executed; nothing ran in Studio.
