# Task 06 - Weapon framework (Luau port)
Ported the earlier plain-Lua attempt to the Luau layout (`--!strict`, tabs, NAMING.md names).

Added: `Configs/Weapons/{Pistol,Rifle,Shotgun,Bat}Config`, `Shared/{AmmoTypes,WeaponConfigCheck,WeaponDamage,WeaponState,HitValidator,WeaponConfigs}`, `Systems/WeaponService`, `Input/WeaponController.client`, 4 remotes, `WeaponService.start()` in Main, `tests/Weapons.spec.luau`, README Weapons section.

Changes from the earlier attempt:
- Client sends an aim point (not just a direction); the server aims from the Head toward it, which fixes the third-person camera/head origin mismatch the reviewer noted.
- Cone check adds the target's body radius (3 studs), so close head/limb shots are not rejected (the old root-point check would reject a head shot at 5 studs).
- Server-chosen spread is only for shotgun pellets; single shots follow the client aim bounded by the cone check (README now says so).
- Damage goes through `HealthService.damage` for players (armour/downed) and `Humanoid:TakeDamage` for NPCs; downed players cannot fire.
- Classes/ammo/tier names follow NAMING.md (tiers are strings).

Not verified: Roblox scripts never ran (no Studio). Tests ran under Lua 5.4 on type-stripped copies, not Luau (see test-run.txt). stylua/selene not run. Sound ids are placeholders. Melee overlap uses GetPartBoundsInRadius, untested.

## Step 6 - Docs
README Weapons section now has: config fields, how to add a weapon, remotes table, anti-exploit checks and the [HUMAN] Studio play-test checklist (Rojo sync, armour/monster damage, VFX, sounds, hit markers, remote spam, through-wall shots, first/third person). Docs only; nothing new was run. Earlier notes above predate steps 2-5 (AmmoTypes/WeaponConfigs names, AmmoChanged/WeaponFired remotes, server spread on all shots, automatic fire, 16 tests); where they differ, README and test-run.txt are current. Nothing pushed.

## Review fixes
- meleeHits now builds an OverlapParams (same filter) for GetPartBoundsInRadius.
- Single-shot guns use the client aim (cone-checked); only multi-pellet weapons get server spread.
- WeaponService.start() hooks CharacterAdded for players already in the game.
- Removed strip_run.py and extra patches from the repo; output/ keeps NOTES, test-run, one patch.
- Tests still NOT run under Luau; WeaponService/WeaponConfigs/WeaponController have never been executed. The last test run (Lua 5.4 on stripped copies) predates these edits, and the runner script was removed.
