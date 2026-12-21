# Task 31 · Pre-launch static sweep

Date: 2026-12-21 · branch `ai/1amrm0y3zqd` · no live services touched.

Sweep scope (per step instruction): placeholder `rbxassetid://0` ids, `warn`/`print` spam, TODOs, and `CoopConfig.MAX_PLAYERS`.

## 0. Fresh full test run (gate for this step)

`node output/luau_run.mjs` (no args now defaults to luau-web in `/tmp/lw`, repo = cwd, all 29 specs; the runner had crashed on missing args, fixed in this step) → **509 PASS, 0 FAIL/ERROR**, "All 122 src files compiled on the real Luau VM", exit 0.
Output: `output/test-run.txt`. No spec failed and no src file failed to compile, so **no src/ bug fix was required** this step.

## 1. Placeholder `rbxassetid://0` ids

All occurrences in `src/` are **intentional, documented placeholders** for assets that must be uploaded to Roblox by a human. Runtime code guards against them (no silent `Sound` instances, no empty models spawned).

| Location | What it holds | Guard |
|---|---|---|
| `src/ReplicatedStorage/Configs/Atmosphere/AtmosphereConfig.luau` (32 ids, `local P = "rbxassetid://0"`, `TODO[HUMAN]` line 3) | Ambient/monster/weapon audio ids | `AtmosphereSounds.luau` and `AtmosphereRules.luau` skip `"rbxassetid://0"` |
| `src/ReplicatedStorage/Configs/Monsters/MonsterRosterConfig.luau` (line 7 `local P = "rbxassetid://0"`, `TODO[HUMAN]` line 4) | Monster model ids | `MonsterSpawnerService.luau:220-223` treats it as "not real" and skips playback |
| `src/StarterPlayer/StarterPlayerScripts/UI/BossHud.client.luau:110` | Warden win-screen emblem image (commented "placeholder asset") | Renders blank; no error path |
| `src/StarterPlayer/StarterPlayerScripts/Input/WeaponController.client.luau:2`, `src/StarterPlayer/StarterPlayerScripts/Audio/AtmosphereController.client.luau:6` | Comments only | n/a |

**Status: [HUMAN].** Replacing them requires uploading real audio/model assets in Roblox Studio and pasting real ids — an online, human step. Leaving them as-is is safe: the README ("Replacing placeholder ids") documents that `rbxassetid://0` fields are skipped silently at runtime. No code bug.

## 2. `warn` / `print` spam

Every `print(` / `warn(` call in `src/` (19 total) was reviewed. **None are in hot loops** (no per-frame heartbeat prints, no per-shot or per-spawn prints). They are all one-shot startup banners or diagnostic/config-validation warnings:

- Startup banners: `Main.server.luau:6,12` (server started, vertical-slice mode), `Client.client.luau:5`.
- Config validation (fires once, only when a config is actually broken): `VehicleSpawnerService.luau:324`, `CarService.luau:687`, `VehicleService.luau:533`, `ZoneGateService.luau:515`, `LootService.luau:348`, `WeaponConfigs.luau:25`.
- Rare event diagnostics (per failure, not per tick): `MonsterAiService.luau:100,106`, `SaveService.luau:83,130,161,166,197,215`, `SuperWeaponService.luau:285`, `InventoryService.luau:167`.

**Status: OK — no fix needed.** These are appropriate developer diagnostics, not spam.

## 3. TODOs

Only two TODO markers exist in `src/`, both `TODO[HUMAN]` tags on the placeholder configs from section 1 (`AtmosphereConfig.luau:3`, `MonsterRosterConfig.luau:4`). No code TODO/FIXME. **Status: [HUMAN]** (same asset-upload step as section 1).

## 4. `CoopConfig.MAX_PLAYERS`

`src/ReplicatedStorage/Configs/Coop/CoopConfig.luau:3` → `local MAX_PLAYERS = 8`. Still **8**, matching the README's "Set `MaxPlayers` to 8" rule and the passing `Coop` spec (range 4–12). **Status: OK.** Launch checklist item: set Studio Game Settings > Players > Max Players to 8 (matches `CoopConfig.MAX_PLAYERS`) — [HUMAN].

## 5. Verdict

No pre-launch code bugs found. All findings are either OK (no action) or [HUMAN] (asset upload in Studio). No src/ change was committed for this sweep.
