# Task 27 - Multiplayer co-op and server size
- `CoopConfig` (MAX_PLAYERS 8 with reason, scaling, party limits); README says to set MaxPlayers 8 in Game Settings.
- `CoopScaling` (pure): count/cap and hp multipliers; 1 at one player, monotonic, clamped, bad input = 1.
- `MonsterSpawnerService` uses it for batch/caps (via `SpawnRules.spawnPlan`, `counts.players`) and monster hp.
- `VehicleSpawnRules.canRide` + `VehicleAccess`: keyless passenger rides with a keyed party member; solo keyless and keyless drivers refused.
- `PartyRules` (pure) + `PartyService` + 4 remotes (no client UI yet).
- Tests: `tests/Coop.spec.luau` 18 passed; all 26 specs run, 0 failed; 113 src files compiled (output/test-run.txt). Runner stubs Color3 for Coop.
- Not run: Studio multi-client test (cannot here); see README [HUMAN] checklist.

## Party join (step 4)
- `PartyRules.canJoinTeammate` (pure, tested), `PartyService` handles `PartyJoin` (teleport next to a living, not-downed teammate, 20 s cooldown). Party max = `MAX_PLAYERS`.
- `PartyHud.client.luau`: invite accept/decline, Join buttons, Leave, "Invite friends" (`SocialService:PromptGameInvite`). Not run in Studio.
- Reserved-server cross-server teleport: future work (README).
