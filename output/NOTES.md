# Weapon framework notes

Code is in `repos/RobloxEscapeTheCity` on branch `ai/1amrm0y3zpm`. Nothing is pushed.

## Status (read first)
- **The Roblox Studio playtest is still to be done.** The Roblox-side scripts (`WeaponService.server.lua`, `WeaponController.client.lua`) were NOT run in Studio or anywhere else here. That covers Rojo sync, the Fire/Reload/HitConfirm remotes, the server `workspace:Raycast` and melee overlap check, muzzle flash, sounds and hit markers. They need a manual playtest. The sound ids are placeholders (`rbxassetid://000000NN`).
- The shared logic is tested with `lua tests/run.lua` (20 passed, 0 failed). Output is in `output/test-run.txt`. No interpreter was installed. Lua 5.4.6 was extracted from Ubuntu .deb packages into /tmp. It is not Lua 5.1 or Luau, so 5.1-only behaviour is untested.
- The tests only grep the server script (one `Damage.apply` call, no `headshotMultiplier`). They don't execute it.
- Rojo: `default.project.json` was only checked as valid JSON. Rojo was not run.

## File layout
- `default.project.json`: `src/shared` -> `ReplicatedStorage.Shared`, `src/server` -> `ServerScriptService.Server`, `src/client` -> `StarterPlayer.StarterPlayerScripts.Client`.
- `src/shared/Weapons/` (pure Lua 5.1 style, no Roblox globals, vectors are `{x,y,z}` tables):
  - `WeaponConfig.lua`: weapon table, `validate`, `validateAll`, `get`.
  - `AmmoTypes.lua`: class -> ammo type (pistol_ammo, rifle_ammo, shells, none).
  - `WeaponState.lua`: fire-rate cooldown, mag/reserve accounting, reload state.
  - `HitValidator.lua`: server check of a client-reported hit.
  - `Damage.lua`: the single damage pipeline (falloff, headshot multiplier, pellet count).
- `src/server/WeaponService.server.lua`: creates the remotes, holds server-owned state per player and weapon, and applies damage.
- `src/client/WeaponController.client.lua`: input (mouse 1 fires, R reloads), local raycast, muzzle flash, sounds, ammo counter, hit marker.
- `tests/run.lua`: dependency-free test runner.

## Adding a weapon
Add one entry to `WeaponConfig.weapons` in `src/shared/Weapons/WeaponConfig.lua`:
```lua
smg = {
  name = "SMG", class = "rifle", tier = 2, ammoType = "rifle_ammo",
  damage = 14, fireRate = 12, range = 150, magSize = 25, reloadTime = 1.8,
  spread = 3, headshotMultiplier = 1.5,
  sounds = { fire = "rbxassetid://...", reload = "rbxassetid://...", hit = "rbxassetid://..." },
},
```
- Required numbers: damage, fireRate, range, magSize, reloadTime, spread, tier. Also needed: class (pistol/rifle/shotgun/melee) and ammoType.
- Optional: `pellets` (shotgun), `headshotMultiplier`, `sounds`.
- Melee: class `melee`, magSize 0, reloadTime 0, ammoType `none`, a short range.
- In Studio, make a Tool with attribute `WeaponId = "smg"` and a `Muzzle` attachment. The tests check that every entry passes `validate`.
- No server or client code changes are needed.

## Anti-exploit checks
The client only reports weapon id, aim direction and the claimed target. The server decides everything else:
1. Argument types are checked (string id, finite non-zero Vector3, Instance target).
2. The shooter's character must be alive and hold a Tool whose `WeaponId` attribute matches.
3. The server-owned `WeaponState:fire` enforces the fire-rate cooldown, mag contents and the reload lock. A shot at nothing still costs ammo.
4. The target must be alive and not the shooter.
5. `HitValidator.validate` checks that the weapon exists, the shooter is alive, the target isn't the shooter, the fire rate is respected, the range is within range + 3 units, and the angle is within spread + 3 degrees. The timing tolerance is 10%.
6. The server runs its own `workspace:Raycast` from the shooter's head with a server-chosen spread. Shotgun pellets each get their own ray. Melee uses a short ray, then `GetPartBoundsInRadius`. The client's hit claim is never trusted. The server decides headshots from the part name `Head`.
7. Damage comes only from `Damage.apply`, then `Humanoid:TakeDamage`. Guns and melee share that one path.
8. Reload is timed on the server. The client can't set ammo.

## Known limitations
- `WeaponState:fire` enforces the cooldown exactly, with no jitter tolerance, so network jitter could drop a legitimate shot.
- There is no wall or line-of-sight check beyond the server raycast hitting the target.
- Server-side per-player remote flood limiting is not implemented beyond the fire-rate state.
