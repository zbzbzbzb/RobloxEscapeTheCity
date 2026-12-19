# Task 21 - Escape-room puzzles, keys and zone gates

Added `ZoneGatesConfig` (4 gates: keycard, 4-digit code from notes, substation power, bridge control room), pure `GateRules`, server `ZoneGateService` (started from `Main.server.luau`, enforcement via `ZoneService.ZoneChanged`, vehicles moved back), `GateKeypad.client.luau`, remotes `OpenGateKeypad`/`SubmitGateCode`, README section "Zone gates and escape-room puzzles". `SuperWeaponService`/`SuperWeaponSources` untouched. `luau_run.mjs` only gained the Color3 stub for `ZoneGates`.

## Verified
- Real Luau VM: 20 specs, 291 PASS, 0 failed, including 25 ZoneGates ZoneGates tests (`output/test-run.txt`). All `src` files compiled.
- `GateRules.validate(config)` returns no errors, also with real zone bounds.

## NOT verified
- Nothing ran in Roblox: prompts, keypad UI, barrier tweens, vehicle push-back, remotes, rate limits are untested. `--!strict` not type-checked.
- The code is readable from ReplicatedStorage; gate progress is not saved. See README [HUMAN] checklist.
- No `docker`/Supabase involved; no live system contacted.

## Step 4: ZoneGateService update
- One barrier per arterial road (+X, -X, -Z, +Z) at each boundary (16 parts) in `workspace.Map.ZoneGates`.
- Power gate: 3 `Part_Fuse_n` pickups, fuse panel, separate main switch (`GateRules.powerStep`).
- Bridge lever: `HoldDuration` = leverHoldSeconds, server re-checks hold time, `canOperate` dependency on power.
- World gates set Workspace attribute `GateOpen_<id>`; keycard/code gates stay per player (Gate_<id>).
- Enforcement on `ZoneChanged` returns the player to their last allowed position, with "The <kind> is locked." Prompts not run in Studio.
