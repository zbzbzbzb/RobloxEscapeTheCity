# Task 14 - Dead Zone elites

Replaced the placeholder `DeadZone_Elite` with `DeadZone_Juggernaut`, `DeadZone_Wraith`, `DeadZone_HiveMother` and the minion `DeadZone_Hiveling`. All four ids are in CombatBalanceConfig, MonsterAiConfig, SpawnConfig (DeadZone, all phases; Hiveling weight 0) and MonsterRosterConfig. `MonsterRoster.validate` passes. `Gate_Warden` is unchanged. No file in src/, tests/, README.md or NAMING.md contains the old id.

- Juggernaut: 9000 hp, Elite, resistance 0. Legendary does <=10% of raw, Super 100%. Back hit x2.5, vehicle ram x3 (ram ignores the armour penalty).
- Wraith: 2400 hp, `energyOnly`: 0 damage unless `ammoType == "EnergyCells"` (Tesla, Plasma, Daybreaker hurt it; Railgun, Minigun, vehicles do 0). Blinks behind its target.
- Hive Mother: 5000 hp, spawns 3 Hivelings every 12 s, max 8 alive per mother, clamped by the spawner caps.
- Loot: every elite drops EnergyCells and a Legendary weapon (enforced by `validate`).
- Pure logic: `MonsterDamage.apply(.., hit?)`, `isBackHit`, `ramRaw`, `ram`; `MonsterRoster.hiveSpawn`, `teleportPlan`.
- Wiring: WeaponService (profile fields, back-hit detection, `ramMonster`), MonsterAiService (Wraith blink), MonsterSpawnerService (Hive Mother brood tick).
- Old specs (MonsterDamage, SuperWeapons, MonsterSpawner, MonsterRoster) updated; new `tests/DeadZoneRoster.spec.luau` (10 tests).

## Step 2: pure elite rules (`Shared/EliteRules.luau`)
- Juggernaut plate pool (`plateHp = 3000` in CombatBalanceConfig): front hits and rams drain it first, back hits bypass it (x2.5), rams x3. Wired into `WeaponService` (`applyToTarget`, `ramMonster`) via the `PlateHp` model attribute.
- Wraith: `UV_WEAPON_IDS` (Daybreaker) added next to EnergyCells in `MonsterDamage.apply`; `EliteRules.blink` clamps the landing to `teleportMaxDistance` and is used by `MonsterAiService`.
- Hive Mother: `EliteRules.hiveSpawn` used by `MonsterSpawnerService`; `EliteRules.timeToKill` estimates solo kill time (Legendary rifle vs Juggernaut ~367 s, Plasma Cannon ~51 s).
- `tests/DeadZoneElites.spec.luau`: 9 tests, all pass. Ran on the Luau VM: all 13 specs, 0 failures (`output/test-run.txt`).
- Not run in Studio: the three service wirings (compile-checked on the VM only), plate attribute behaviour, plates never regenerate, ttk is an estimate that assumes every shot hits.

## Run
`node output/luau_run.mjs /tmp/lw "$PWD" DayNightMath HealthMath MonsterAi MonsterDamage MonsterRoster MonsterRosterWiring WastesRoster DeadZoneRoster DeadZoneElites MonsterSpawner SuperWeapons WeaponTiers Weapons` on the real Luau VM. 0 failures in all 12 specs, output in `output/test-run.txt`.

## Studio-untested
- All service code (WeaponService back-hit and `ramMonster`, MonsterAiService blink, MonsterSpawnerService `hiveStep`) compiles on the VM only. No Studio run, strict type-check, selene or Rojo build.
- Back-hit detection assumes the monster `PrimaryPart` LookVector is its front.
- `WeaponService.ramMonster` is not called by anything: there is no vehicle system in this repo. It needs a per-vehicle hit cooldown.
- Hivelings are not despawned when their mother dies; they follow the normal distance despawn.
- Hp, damage, ram and blink numbers are untuned.
- Splash/explosive damage does not get the back-hit bonus differently from other hits (same code path, shooter position used).

## Placeholder assets
Every animation and sound is `rbxassetid://0`. Models are block rigs from `model.size/color` (templates `Juggernaut`, `DeadZoneWraith`, `HiveMother`, `Hiveling` do not exist yet). Extra animation names with no art: `slam`, `blink`, `spawn`.

## [HUMAN]
Checklist is in README ("Dead Zone elites"): art/audio, Studio play-tests, vehicle wiring, tuning.
