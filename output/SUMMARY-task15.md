# Task 15 - The Warden (Gate_Warden boss)

Added `WardenConfig`, pure `Shared/Warden`, `WardenService` (started in Main), `BossHud.client`, remotes `BossState` / `GameWon`, `MapBuilder.buildWardenArena`, hooks in `WeaponService` (hit + ram), `MonsterAiService` (enrage attrs), `MonsterSpawnerService.spawnAt` (summons). `Gate_Warden` id unchanged in CombatBalanceConfig and MonsterAiConfig.

## Ran on the real Luau VM (`output/test-run.txt`)
`node output/luau_run.mjs /tmp/lw "$PWD" DayNightMath HealthMath MonsterAi MonsterDamage MonsterRoster MonsterRosterWiring WastesRoster DeadZoneRoster DeadZoneElites MonsterSpawner SuperWeapons WeaponTiers Weapons Warden`: 14 specs, 0 failures. The runner bundles every file in src/ (services and client scripts included), so all of them compile.
Warden.spec (12 tests, incl. inArena and the killing blow): scaledHp rises and stops at the cap; phaseFor 1/2/3 at 66%/33%; P1 Legendary does 0 to plates and hp, Super drains plates then overflows to hp; P2 Legendary > 0 but < Super; summonPlan only in P2, only DeadZone elite ids, never over MAX_PER_PLAYER / MAX_PER_SERVER / live cap / interval; enrageStats raises damage and speed only in P3; isVictory true only at hp 0.

## Untested without Studio
- WardenService (spawn, Humanoid sync, phase changes, summons via the spawner, gate opening, escape touch, reset), the WeaponService/AI/spawner hooks, MapBuilder arena, BossHud: compile-checked only. No strict type-check, selene or Rojo build.
- Block-rig boss, placeholder art; hp/plate/summon/enrage numbers are untuned. Hp is scaled once at fight start. Summons are spawned at level 12 and may be removed by the spawner's distance despawn. Splash/pierce/chain damage goes through `applyToTarget`, so it uses the same Warden path.
- No vehicle system exists, so rams on the Warden are unexercised.

## Docs
README section "Final boss: The Warden (Gate)": phases, numbers, hp table for 1-6 players, API, remotes (BossState now `{active, shown, name, hp, maxHp, plates, plateHp, maxPlates, phase}`), [HUMAN] Studio checklist (arena, plates, summons, enrage, HUD, door and win screen, multiplayer scaling). Arena is `Map.GateArena` with EntryTrigger/EntryBarriers; the barriers close in the fight, but the EntryTrigger is not read yet (the fight starts from a radius check). BossHud has an enrage colour and an "escaped" screen, also untested in Studio.
