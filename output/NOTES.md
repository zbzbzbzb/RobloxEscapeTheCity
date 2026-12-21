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

# Task 07 - Weapon tiers and roster
Added: 7 configs (Knife, Revolver, SMG, Sniper, LMG, GrenadeLauncher, Flamethrower; final tiers per task: Shotgun Uncommon, Sniper Rare (SniperAmmo), LMG Epic; flamethrower has 5 pellets but the splash path ignores pellets (one splash per shot)), `Shared/{WeaponTiers,WeaponSplash,LootRules}`, `WeaponDamage.splash`, `splashRadius` validation, new classes in `AmmoTypes`, `Systems/LootService` (started in Main), splash path in `WeaponService`, tier-coloured name in `WeaponController`, `tests/WeaponTiers.spec.luau`, README "Weapon tiers and loot" with [HUMAN] checklist. `output/strip_run.py` is the Lua 5.4 test runner.

Unverified (no Studio, no Luau/Lune):
- Tests ran under Lua 5.4 on stripped copies only (see test-run.txt); real Luau and `--!strict` type checking never ran. stylua/selene not run.
- LootService, WeaponService splash path, WeaponController HUD never executed: pickup placement (ground raycast, ring boxes), BillboardGui look, ProximityPrompt behaviour, Tool pickup, GetPartBoundsInRadius splash, flamethrower feel (it is a short-range splash weapon, not a particle cone), colours on screen.
- Flamethrower/launcher have no projectile, ammo pickup or burn effect; splash ignores walls between blast and target. No ammo items exist yet.
- Generic Tool handles are plain parts; sounds are placeholders. Balance numbers and zone weights are first guesses.
- Super weapons are not implemented (separate task). Nothing pushed.

## LootService step (unverified)
- LootService now spawns `LootRules.PICKUPS_PER_REGION` pickups inside each `<Zone>Region_<n>` part of workspace.Map.Regions; label is "<Tier> <Name>"; HUD name uses `WeaponTiers.colorOf`. Not run in Studio (no Roblox runtime); tests were not re-run for this step as it touches only Roblox-API code.

## Step 6 (Task 07) - Docs
README "Weapon tiers and loot" rewritten: tier/colour table, roster table, zone weights, LootService behaviour, LootTemplates `<Tier>_<Id>` how-to, [HUMAN] Studio checklist. Docs only; nothing new was run. Latest test run: 33 tests (Weapons 19, WeaponTiers 14) under Lua 5.4 on stripped copies, not real Luau.
Still unverified (no Studio): LootService spawning/placement/prompt/Tool give, WeaponService splash, flamethrower feel, WeaponController HUD colour, the Color3 branch of colorOf, stylua/selene, HealthMath/DayNightMath specs. Unused `PICKUPS_PER_ZONE` remains in LootRules. Nothing pushed.

# Task 08 - Monster damage scaling and armour classes
Added: `Configs/Monsters/CombatBalanceConfig.luau` (all numbers), `Shared/MonsterDamage.luau`, optional `penetration` in `WeaponConfigCheck`, NPC scaling in `WeaponService` (single-hit and splash), `tests/MonsterDamage.spec.luau`, README section with [HUMAN] checklist.

Unverified:
- Tests ran under Lua 5.4 on type-stripped copies, not Luau/Lune (MonsterDamage 10, Weapons 19, WeaponTiers 14, 0 failures; see test-run.txt). `--!strict` never type-checked.
- WeaponService wiring (monsterProfile, applyToTarget, DamageDealt amounts) never ran: no Studio.
- stylua and selene not run.
- `MONSTERS.hp` is not applied to Humanoids by any code yet; no monster spawner exists. Numbers are first guesses. Nothing pushed.

# Task 09 - Super weapons (endgame) and how to obtain them
Added: 5 Super configs (Railgun, PlasmaCannon, TeslaRifle, Daybreaker, Minigun), `Configs/Weapons/SuperWeaponSources`, `Shared/{SuperWeaponMath,SuperWeaponUnlock}`, `Systems/SuperWeaponService` (started in Main), `UI/SuperWeaponHud.client`, remote `SuperWeaponNotice`, `tests/SuperWeapons.spec.luau`, README "Super weapons" (table + [HUMAN] checklist), `output/super-weapons-design.md`.
Changed: `WeaponConfigCheck` validates `pierce`/`chain`/`nightMultiplier`; `AmmoTypes` has 5 new classes; `WeaponConfigs` loads only `*Config` modules (the sources file lives in the same folder); `WeaponService` applies night bonus, pierce, chain and records boss damage; `CombatBalanceConfig` gets the `Wastes_Broodmother` boss profile.
Sources: Bunker (Railgun, Minigun), Puzzle (Tesla), BossDrop (Daybreaker), Crafting (Plasma). Rocket Launcher omitted on purpose (Grenade Launcher covers it).
Unverified: tests ran under Lua 5.4 on stripped copies, not Luau/Lune (SuperWeapons 18, MonsterDamage 10, Weapons 19, WeaponTiers 14, all 0 failed; see test-run.txt). `SuperWeaponService`, the `WeaponService` pierce/chain/night hooks, the HUD and `WeaponConfigs` filter never ran (no Studio); `--!strict` never type-checked; stylua/selene not run. Placeholders: bunker interiors, boss model, sounds, coordinates, `NightMonster` tagging (no spawner yet), ammo supply, saving. Nothing pushed.

# Task 10 - Monster AI base
Added: `Configs/Monsters/MonsterAiConfig`, `Shared/MonsterBrain` (pure), `Systems/MonsterAiService` (started in Main), `tests/MonsterAi.spec.luau`, README "Monster AI" with [HUMAN] checklist. `WeaponService` calls `MonsterAiService.reportNoise` on each shot.

Unverified:
- Tests ran under Lua 5.4 on stripped copies, not Luau (MonsterAi 16, SuperWeapons 18, MonsterDamage 10, Weapons 19, WeaponTiers 14, 0 failed; see test-run.txt). `--!strict` never type-checked; stylua/selene not run.
- `MonsterAiService`, the Main and WeaponService hooks never ran (no Studio): PathfindingService behaviour, waypoint following, line-of-sight raycasts, sound aggro, attacks, dormancy and performance with ~100 monsters are all untested.
- No spawner exists yet, so nothing calls `register` (or tags `Monster`). Monster templates are empty. Balance numbers are first guesses. Possible circular require WeaponService -> MonsterAiService -> HealthService is none (no cycle), but is unchecked at runtime.
- Nothing pushed.

## Follow-up: same PlayerRemoving-vs-save race (stash fix)
- ZoneGateService: PlayerRemoving clears takenKeys[player] (read by its save export, likely the same race); should move to a release callback.
- TutorialService: PlayerRemoving clears entries[p], which its export reads (same race); should move to a release callback.
- SuperWeaponService: PlayerRemoving clears taken[player] and puzzleProgress[player], likely read by its export (same race); should move to a release callback.
