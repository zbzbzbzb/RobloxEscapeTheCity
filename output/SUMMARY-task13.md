# Task 13 - Wastes monsters (always-on)

Added Howler, Mutant Hound and the dusk/night-only Night Wraith next to the existing Ghoul and Stalker. All five share ids across CombatBalanceConfig, MonsterAiConfig, SpawnConfig and MonsterRosterConfig, and `MonsterRoster.validate` passes. Ghoul, Stalker, Howler and Hound spawn in every phase. The Wraith spawns at dusk and night only.

- `MonsterRoster.phaseStats`: base stats by day, `nightBuff` (hp, damage and speed above 1x) at night.
- Wastes monsters are Medium or Heavy armour. A Pistol does at most 10% of raw damage, and Rifle (Rare) and LMG (Epic) do more. Every loot table has a Rare or Epic weapon.
- Stalker hidden/reveal and x2 ambush, Howler calls clamped by caps and cooldown, Hound seated-target preference and vehicle chase speed. All are pure functions in `MonsterRoster`, called from `MonsterAiService` and `MonsterSpawnerService`.
- Old behaviour changed: Stalker now spawns by day, so two MonsterSpawner spec assertions were updated.

## Run
`node output/luau_run.mjs /tmp/lw "$PWD" DayNightMath HealthMath MonsterAi MonsterDamage MonsterRoster MonsterRosterWiring WastesRoster MonsterSpawner SuperWeapons WeaponTiers Weapons` on the real Luau VM. 0 failures in all 11 specs, output in `output/test-run.txt`.

## Not run
- Not in Roblox Studio. The cloak, howl spawning, hound targeting and night-buff code in the two services only compiles on the VM. There is no strict type-check, selene or Rojo build.
- Asset ids are placeholders. Balance numbers are untested by feel.

## [HUMAN]
Art and audio, plus the Studio play-test checklist in README ("The Wastes").

## Night buff (data-driven)
- `SpawnConfig.ZONES.Wastes.nightStatMult = { hp = 1.3, damage = 1.25, speed = 1.1 }` (all > 1). A roster entry's `nightBuff` overrides it.
- `SpawnRules.phaseStats(zone, phase, base, multOverride?)` is pure: buffs only in "night", only for zones with a valid mult. `MonsterRoster.phaseStats` now calls it.
- Spawner sets `NightBuffed` and rescales MaxHealth; the AI service reads it for speed/damage. New spec test added (10 tests in WastesRoster). Studio-untested.

## Review fixes
- Night buff is limited to roster Wastes monsters: `MonsterRoster.phaseStats` returns unbuffed stats for every other zone (Downtown, Suburbs, Industrial, DeadZone) and for `Wastes_Broodmother`. New spec: "non-Wastes monsters and the Broodmother boss are never buffed" (WastesRoster, 11 tests).
- Howler bookkeeping: `spawnMonster` now returns the new model, and `onHowl` marks only that model as `CalledBy` and adds it to the Howler's `called` list. Naturally spawned Ghouls and Hounds are no longer counted. Roblox-only, not run in Studio.
- `Wastes_Broodmother` is the separate Daybreaker boss from task 12. It is in CombatBalanceConfig and MonsterAiConfig only, and is not in SpawnConfig or MonsterRosterConfig. It is not part of the roster and gets no night buff.
- All 11 specs re-run on the Luau VM, 0 failures (`output/test-run.txt`).
