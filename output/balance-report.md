# Task 30 - Balance report

**Scope: this is a numbers model (`Shared/BalanceSim.luau`, checked by `tests/Balance.spec.luau` on the real Luau VM). No Roblox Studio play-through was done and none can be done on this machine.** "Time to death" is the model's estimate of how long a 100-hp player in the zone's average armour lasts against the steady spawn pressure, using the assumptions in `Configs/Balance/BalanceSimConfig` (accuracy 0.7, hit uptime 0.5, 6 s approach time, best weapon tier per zone). Real play will differ; use the [HUMAN] checklist in the README to correct it.

"Before" = commit `c4ec952` (the sim added, no tuning). "After" = current branch. All targets: `Configs/Balance/BalanceTargetsConfig.luau`. 1 player.

## Per zone, before -> after

Columns: avg monster hp / damage per second are the spawn-weighted averages for that phase at the zone's mean level (damage = attack damage / cooldown, incl. level and night buffs). Zones with no spawns in a phase (Downtown, Suburbs and Industrial by day; Downtown and Suburbs at dusk) show 0 spawn rate and TTK from the night roster.

### Night

| Zone | Best tier | Avg monster hp (b -> a) | Avg monster dmg/s (b -> a) | Armour (b -> a) | Spawn rate /s (b -> a) | TTK s (b -> a) | Time to death s (b -> a) |
|---|---|---|---|---|---|---|---|
| Downtown | Uncommon | 69 -> 65 | 5.9 -> 4.2 | 20 -> 20 (unchanged) | 0.100 -> 0.067 | 0.66 -> 0.55 | 61.4 -> 132.1 |
| Suburbs | Rare | 99 -> 144 | 14.5 -> 8.2 | 35 -> 35 (unchanged) | 0.188 -> 0.125 | 0.79 -> 1.00 | 14.6 -> 37.5 |
| Industrial | Epic | 376 -> 286 | 18.3 -> 10.1 | 50 -> 50 (unchanged) | 0.308 -> 0.200 | 2.64 -> 2.04 | 6.2 -> 18.5 |
| Wastes | Legendary | 954 -> 819 | 62.5 -> 20.0 | 65 -> 65 (unchanged) | 0.600 -> 0.250 | 4.49 -> 3.83 | 0.8 -> 6.7 |
| DeadZone | Super | 19738 -> 11352 | 95.0 -> 24.7 | 90 -> 90 (unchanged) | 0.625 -> 0.375 | 47.68 -> 24.24 | 0.5 -> 3.1 |

### Dusk

| Zone | Best tier | Avg monster hp (b -> a) | Avg monster dmg/s (b -> a) | Armour (b -> a) | Spawn rate /s (b -> a) | TTK s (b -> a) | Time to death s (b -> a) |
|---|---|---|---|---|---|---|---|
| Downtown | Uncommon | 69 -> 65 | 5.9 -> 4.2 | 20 -> 20 (unchanged) | 0.000 -> 0.000 | 0.66 -> 0.55 | never (no spawns) -> never (no spawns) |
| Suburbs | Rare | 99 -> 144 | 14.5 -> 8.2 | 35 -> 35 (unchanged) | 0.000 -> 0.000 | 0.79 -> 1.00 | never (no spawns) -> never (no spawns) |
| Industrial | Epic | 348 -> 272 | 17.2 -> 9.8 | 50 -> 50 (unchanged) | 0.154 -> 0.100 | 2.42 -> 1.91 | 13.4 -> 38.8 |
| Wastes | Legendary | 619 -> 641 | 43.4 -> 16.6 | 65 -> 65 (unchanged) | 0.300 -> 0.167 | 2.89 -> 2.99 | 2.8 -> 13.3 |
| DeadZone | Super | 17236 -> 10939 | 84.4 -> 24.1 | 90 -> 90 (unchanged) | 0.375 -> 0.250 | 42.99 -> 23.48 | 0.6 -> 3.2 |

### Day

| Zone | Best tier | Avg monster hp (b -> a) | Avg monster dmg/s (b -> a) | Armour (b -> a) | Spawn rate /s (b -> a) | TTK s (b -> a) | Time to death s (b -> a) |
|---|---|---|---|---|---|---|---|
| Downtown | Uncommon | 69 -> 65 | 5.9 -> 4.2 | 20 -> 20 (unchanged) | 0.000 -> 0.000 | 0.66 -> 0.55 | never (no spawns) -> never (no spawns) |
| Suburbs | Rare | 99 -> 144 | 14.5 -> 8.2 | 35 -> 35 (unchanged) | 0.000 -> 0.000 | 0.79 -> 1.00 | never (no spawns) -> never (no spawns) |
| Industrial | Epic | 348 -> 272 | 17.2 -> 9.8 | 50 -> 50 (unchanged) | 0.000 -> 0.000 | 2.42 -> 1.91 | never (no spawns) -> never (no spawns) |
| Wastes | Legendary | 503 -> 537 | 35.8 -> 13.8 | 65 -> 65 (unchanged) | 0.300 -> 0.167 | 2.21 -> 2.38 | 3.7 -> 17.2 |
| DeadZone | Super | 17236 -> 10939 | 84.4 -> 24.1 | 90 -> 90 (unchanged) | 0.375 -> 0.250 | 42.99 -> 23.48 | 0.6 -> 3.2 |

Armour per zone (average armour pickup roll) was not changed: loot armour ranges in `LootTablesConfig` stay as they were, and no armour-class values were touched. Only the `hp` and `resistance` of monsters were reviewed; only `hp` changed.

### Loot odds (weapon roll from a container, level 1) - unchanged

Loot tables were **not** changed (`LootTablesConfig` only gained a `PICKUPS` block of moved constants). The odds already met the targets (rarer tiers rise by zone, Super 0).

| Zone | Rare or better | Epic or better | Legendary | Super |
|---|---|---|---|---|
| Downtown | 0.000 | 0.000 | 0.000 | 0 |
| Suburbs | 0.250 | 0.050 | 0.000 | 0 |
| Industrial | 0.500 | 0.200 | 0.030 | 0 |
| Wastes | 0.720 | 0.400 | 0.120 | 0 |
| DeadZone | 1.000 | 1.000 | 0.400 | 0 |

## Per monster / config changes, with reasons

| Config value | Before | After | Why |
|---|---|---|---|
| `SpawnConfig` Downtown interval, night mult | 20 s, x1.5 | 30 s, x2 | Fewer, night-only: Downtown must stay easy (survival 61 -> 132 s) |
| `SpawnConfig` Suburbs interval | 16 s | 24 s | Pressure was too close to Industrial; keeps the ramp steady |
| `SpawnConfig` Industrial interval | 13 s | 20 s | Survival 6 s was Wastes-like; now 18.5 s |
| `SpawnConfig` Wastes interval / batch / night mult / level mult | 10 s / 3 / x2 / x1.3 | 12 s / 2 / x1.5 / x1.1 | Wastes night killed in 0.8 s even with Legendary; night still clearly worse than day (6.7 s vs 17 s) |
| `SpawnConfig` Dead Zone batch / night level mult | 3 / x1.2 | 2 / x1.1 | Same; Dead Zone is hard through elite hp, not through swarm size |
| `SpawnConfig.MAX_PER_PLAYER` | 8 | 5 | Eight elites at once was an instant death; the cap now bites only in the Dead Zone |
| `SpawnConfig.HP_PER_LEVEL` / `DAMAGE_PER_LEVEL` | 0.15 / 0.10 | 0.08 / 0.04 | Levels stacked on top of zone hp and made the top levels unfair |
| `MonsterAiConfig` attackDamage (13 monster entries; full list in `git diff 88c4180..HEAD`) | 8-70 (Shambler 8, Brute 25, Dead Zone 40-70) | 6-30 (Shambler 6, Brute 18, Dead Zone 18-30); each roughly 0.43-0.75x | Damage was 2x too high for a 100-hp player; the Wastes and Dead Zone still hit hard |
| `CombatBalanceConfig` Suburbs_Runner / Crawler hp | 65 / 75 | 110 / 130 | Suburbs must be clearly harder than Downtown (TTK 0.55 -> 1.0 s) |
| `CombatBalanceConfig` Wastes Ghoul / Stalker / Howler / Hound / Wraith hp | 200/350/180/150/450 | 300/480/260/230/600 | Wastes TTK must sit above Industrial |
| `CombatBalanceConfig` DeadZone_HiveMother hp | 5000 | 3000 | Dead Zone TTK with Super was 43-48 s per monster, above the 8-30 s target window |
| `CombatBalanceConfig` Gate_Warden hp | 6000 | 20000 | Super weapons killed it in 42 s; target is 90-240 s (now 124 s solo, 102 s with 4) |
| `MonsterRosterConfig` Wastes `nightBuff` | hp 1.2-1.35, dmg 1.15-1.3 | hp 1.2-1.3, dmg 1.15-1.25 | Night still worse than day, but not a one-second death |
| `WardenConfig.SUMMON_MAX_LIVE` | 4 | 3 | Phase 2 summons killed a fighter in 1.1 s; now 3.6 s |

## Per weapon (damage, DPS)

**No weapon value was changed.** Weapons were left as they are because the monster side could meet every target: Super weapons already do full damage to elites and Legendary does at most 10% (resistance, not weapon damage). Burst DPS = damage x pellets x fire rate; sustained DPS includes reloads (same for before and after).

| Weapon | Tier | Damage/shot (x pellets) | Fire rate /s | Mag | Reload s | Burst DPS | Sustained DPS (with reload) |
|---|---|---|---|---|---|---|---|
| Bat | Common | 30 | 1.5 | - | 0 | 45 | 45 |
| Knife | Common | 22 | 2.5 | - | 0 | 55 | 55 |
| Pistol | Common | 18 | 4 | 12 | 1.4 | 72 | 49 |
| Revolver | Uncommon | 45 | 1.8 | 6 | 2.6 | 81 | 46 |
| SMG | Uncommon | 13 | 13 | 32 | 1.9 | 169 | 95 |
| Shotgun | Uncommon | 72 | 1.2 | 6 | 2.8 | 86 | 55 |
| Rifle | Rare | 24 | 9 | 30 | 2.2 | 216 | 130 |
| Sniper | Rare | 110 | 0.8 | 5 | 3.2 | 88 | 58 |
| LMG | Epic | 22 | 11 | 100 | 5 | 242 | 156 |
| GrenadeLauncher | Legendary | 90 | 0.8 | 6 | 3 | 72 | 51 |
| Flamethrower | Legendary | 40 | 10 | 100 | 4 | 400 | 286 |
| Daybreaker | Super | 60 | 12 | 150 | 4 | 720 | 545 |
| Minigun | Super | 45 | 20 | 300 | 6 | 900 | 643 |
| PlasmaCannon | Super | 450 | 0.7 | 8 | 4 | 315 | 233 |
| Railgun | Super | 900 | 0.5 | 4 | 3.5 | 450 | 313 |
| TeslaRifle | Super | 120 | 4 | 40 | 3 | 480 | 369 |

## Warden (boss)

| Fight | Before | After |
|---|---|---|
| Super only, 1 player | 42.4 s | 123.6 s |
| Super only, 4 players | 40.0 s | 102.3 s |
| Legendary only | cannot kill (plates only take Super hits) | cannot kill |
| Super in phase 1, Legendary after, 1 player | 507.6 s | 1692.2 s |
| Super in phase 1, Legendary after, 4 players | 424.5 s | cannot kill within the sim's 20000-shot cap |
| Time to death per phase 1 / 2 / 3 (damage taker) | 10.1 / 1.1 / 6.8 s | 10.1 / 3.6 / 6.8 s |

Target window for Super: 90-240 s. Legendary-assisted: at least 5x longer.

## Known limits

- Model numbers only. Dusk and day rows for Downtown / Suburbs / Industrial show 0 spawns by design, so "strictly rising" is checked among zones that spawn in that phase.
- Dead Zone time to death (3.1 s) is already at the per-player cap of 5; it is meant to be a place where you need cover, vehicles or co-op.
- Raw numbers: `output/balance-sim-dump.txt` (before) and `output/task30-tuning-step3.md`.

---

# Map 2 addendum - loot density (before / after)

**Same scope caveat: numbers model only (`BalanceSim.lootSupply`, `tests/LootSupply.spec.luau`); no Studio play-through.**

Map 2 replaced the random region loot in Downtown and Suburbs with planned spots (`Shared/LootSpots`, about every 40-50 studs). Before tuning that gave Downtown about 5x and Suburbs about 2.3x the refill income of the old system (the old Downtown was one region: 4 pickups + 8 containers).

Metric: items per hour if every spot is cleared and waits for its respawn, with a split for "gear" (weapon + armour + medkit share of the zone's category weights). Stock = items on the map at the start. Three seeds (20240601, 11, 2024); the seed-20240601 row is shown, the others are within 5%.

| Zone | Stock (old -> new) | Items/h, old | Items/h, new untuned | Items/h, new tuned | Gear/h old -> tuned | Growth tuned |
|---|---|---|---|---|---|---|
| Downtown | 18.5 -> 81.0 | 266.8 | 1331.1 (x4.99) | 443.7 | 82.6 -> 137.3 | x1.66 (seeds: 1.66-1.73) |
| Suburbs | 80.0 -> 163.0 | 1157.1 | 2645.6 (x2.29) | 2116.5 | 462.9 -> 846.6 | x1.83 (seeds: 1.83-1.87) |

Target added to `BalanceTargetsConfig`: `LOOT_MAX_SUPPLY_GROWTH = 2.0` (tuned items/h and gear/h at most 2x the old). It is checked by the spec for 3 seeds x 2 zones.

## Changes and reasons

| Value | Before | After | Why |
|---|---|---|---|
| `LootTablesConfig.PLANNED_RESPAWN_MULT` (new) | none (1) | Downtown 3, Suburbs 1.25 | Multiplies the respawn time of planned spots (pickups 120 s and every container kind). Cuts refill income to <= 2x the old. The first sweep still finds 2-4.4x more loot, which fixes the "empty map" problem; replenishment is what is slowed. |
| Effective respawn, Downtown | pickup 120 s; Crate/Locker/Car/Body 300/420/600/240 s | 360 s; 900/1260/1800/720 s | x3 |
| Effective respawn, Suburbs | same as above | 150 s; 375/525/750/300 s | x1.25 |
| Industrial, Wastes, Dead Zone | unchanged | unchanged | They still use region loot; their times are untouched. |
| Container contents (`items`, `categories`) | unchanged | unchanged | Not needed; the respawn multiplier was enough, and changing categories would shift the loot odds. |
| Tier weights (`weaponTiers` per zone, Rare-or-better odds table above) | - | **unchanged** | `git diff` shows no change; loot odds table above still holds. The repo has no `PICKUPS.TIER_WEIGHTS` key; per-zone tier odds live in `ZONES[zone].weaponTiers`, and these were not edited. |

Code: `LootTables.plannedRespawnMult(zone)` and an optional `mult` on `LootTables.isRespawnReady`; `LootService` applies it to planned pickups (those with a `FixedSpot`) and planned containers (attribute `Planned`).

Monster balance (the tables above) is unchanged: all `Balance.spec` targets still pass. Full run: `output/map2-balance-run.txt` (587 PASS, 0 FAIL, 129 src files compile).
