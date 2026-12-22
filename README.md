# Escape the City (Roblox)

An escape-room survival game: spawn in the centre of a walled city and fight outwards through six zones (Downtown, Suburbs, Industrial, Wastes, Dead Zone, Gate). Code lives in Git and is synced into Studio with [Rojo](https://rojo.space). See [NAMING.md](NAMING.md) for conventions.

## Layout
| Path | Roblox service | Contents |
|---|---|---|
| `src/ServerScriptService` | ServerScriptService | Server game logic: `Main.server.luau`, `Systems/` |
| `src/ReplicatedStorage` | ReplicatedStorage | `Shared/` modules (Constants), `Configs/{Weapons,Monsters,Zones}`, `Remotes/` |
| `src/StarterPlayer/StarterPlayerScripts` | StarterPlayer.StarterPlayerScripts | Client code: `Client.client.luau`, `UI/`, `Input/` |
| `src/StarterPlayer/StarterCharacterScripts` | StarterPlayer.StarterCharacterScripts | Per-character scripts |
| `src/ServerStorage` | ServerStorage | `MonsterTemplates/`, `LootTemplates/` (server-only) |

Models, maps and terrain are built in Studio and are not stored in `src/`.

## Map greybox
`MapBuilder` (`src/ServerScriptService/Systems/MapBuilder.luau`, called from `Main.server.luau`) generates `workspace.Map` in code on server start. It does nothing if `workspace.Map` already exists. Every part is anchored. `Map` holds `Ground`, `Roads`, `Blockouts`, `Wall`, `Gate`, `Regions` and a `DowntownSpawn` SpawnLocation. Layout maths lives in `ReplicatedStorage/Shared/ZoneMap.luau`.

Zones are concentric squares, measured as half-size in studs (max of |x|, |z|):

| Zone | Half-size range |
|---|---|
| Downtown | 0-150 |
| Suburbs | 150-350 |
| Industrial | 350-550 |
| Wastes | 550-750 |
| DeadZone | 750-900 |
| Wall | 900-930 (Gate: 40-stud opening in the +X wall, centred on z=0) |

Four 24-stud arterial roads run from the centre to the wall (the +X one passes through the Gate), and a ring road lies on each zone boundary. `Map.Regions` holds invisible `<Zone>Region_<n>` parts with a `ZoneName` attribute for spawning and UI. `default.project.json` enables StreamingEnabled (target radius 512, min radius 256); `Wall`, `Gate` use Persistent streaming.

**[HUMAN]** Open the place in Studio (Rojo connected), press Play, and check the map visually (zones, roads, gate opening, spawn) and its performance (streaming, memory, frame rate with several players). This can't be done on the Linux dev machine.

## Zone detection
`ServerScriptService/Systems/ZoneService.luau` tracks each player's zone (Downtown, Suburbs, Industrial, Wastes, DeadZone, Gate) using `ZoneMap.getZoneAt`, polled every `CHECK_INTERVAL` (0.35s). A nil zone (solid wall, dead, no character) never fires; the last known zone is kept.

API:
- `ZoneService.start()` - begins polling; safe to call twice (called from `Main.server.luau` after `MapBuilder.build()`).
- `ZoneService.getZoneAt(pos: Vector3): string?`
- `ZoneService.getPlayerZone(player): string?`
- `ZoneService.getPlayersInZone(zone): {Player}`
- `ZoneService.ZoneChanged:Connect(function(player, newZone, oldZone) ... end)` - server signal.
- `ZoneService._computeTransition(prev, new) -> (changed, zone)` - pure decision function.

On change it sets player attribute `Zone`, fires the signal and calls `Remotes.ZoneChanged:FireClient(player, newZone, oldZone)`.

Events (both carry `newZone: string, oldZone: string?`; the server signal also passes `player` first):
- Server signal `ZoneService.ZoneChanged` -> `(player, newZone, oldZone)`. Use it in server code.
- Client remote `Remotes.ZoneChanged` (RemoteEvent) -> client receives `(newZone, oldZone)` via `OnClientEvent`.
- Attribute `Zone` on the Player, readable on both sides (`GetAttributeChangedSignal("Zone")`).

Consumers:
- Monster spawner (server): call `getPlayersInZone(zone)` each spawn tick, and/or `ZoneService.ZoneChanged:Connect` to start/stop spawning when players enter or leave a zone.
- Difficulty scaling (server): subscribe to the server signal and rescale per player from `newZone`.
- UI "Entering the Wastes" (client): `Remotes.ZoneChanged.OnClientEvent:Connect(function(newZone, oldZone) if newZone == "Wastes" then ... end end)`.
- Music (client): use the same remote, or `GetAttributeChangedSignal("Zone")`, to crossfade tracks.

**[HUMAN] Studio play-test:** run `rojo serve`, connect, press Play, walk from Downtown outwards (e.g. along the +X road) and check the player's `Zone` attribute in the Explorer changes at each ring boundary and the Output shows no errors. Not verified on this machine.

## Day/night cycle
Server-controlled clock. One cycle = day 480s + dusk 30s + night 300s + dawn 30s = 840s.

- **Config** (`Configs/Atmosphere/DayNightConfig.luau`): `DAY_SECONDS`, `NIGHT_SECONDS`, `DUSK_SECONDS`, `DAWN_SECONDS`, `CLOCK` ranges, `DAY_LIGHTING`/`NIGHT_LIGHTING` (Ambient, OutdoorAmbient, Brightness, fog), `DAY_DENSITY`/`NIGHT_DENSITY`, `DANGER_ZONES_AT_NIGHT`.
- **Pure maths** (`Shared/DayNightMath.luau`): `getPhase(t)`, `getClockTime(t)`, `secondsUntilNight(t)`, `secondsUntilDay(t)` (0 in day; remaining dawn in dawn; remaining night + dawn at night; remaining dusk + night + dawn in dusk), `isNightDanger(zone, phase)`, `lerpLighting(nightAmount)`, `nightAmount(t)`. `t` wraps by modulo.
- **Service** (`Systems/DayNightService.luau`, started from `Main.server.luau`): `start()` (idempotent), `getPhase()`, `isNight()`, `isDangerFor(zone)`, signal `PhaseChanged:Connect(function(new, old) end)`. Only the server writes `Lighting.ClockTime`; clients never do.
- **Events:** `Remotes.PhaseChanged` (FireAllClients with `'day'|'dusk'|'night'|'dawn'`) and the server signal above.
- **Attributes on Workspace:** `DayPhase` (string) `NightStartsAt` and `DayStartsAt` (server times, compare with `workspace:GetServerTimeNow()`). `DayStartsAt` is when the next day begins (now, in day).
- **Danger:** `isNightDanger` is true for Downtown, Suburbs and Industrial at night only.
- **Street lights:** `MapBuilder` places lamps tagged `StreetLight` with a disabled `PointLight`. The service enables them at dusk/night and disables them at dawn/day, including lamps added later.
- **HUD:** `UI/DayNightHud.client.luau` shows the countdown and a phase banner.
- **Tests:** `tests/DayNightMath.spec.luau` (needs Lune or Luau; output in `output/test-run.txt`).

**[HUMAN] Studio play-test:** run `rojo serve`, press Play and wait through a full cycle (or lower `DAY_SECONDS`/`NIGHT_SECONDS`). Check that the sky, ambient and fog darken at dusk, street lights switch on and off at the right phases, the HUD countdown matches, and the banner appears. Lighting, fog and lights cannot be checked on this machine.

**[HUMAN] Studio check:** at night the HUD reads `Night: survive! Day in m:ss`, and at dawn `Dawn - day in m:ss`. Both counts must reach 0:00 exactly when day starts (the phase changes to day and the banner/lighting switch). Check that `workspace:GetAttribute("DayStartsAt")` matches the end of dawn. Not verifiable on this machine.

## Health, armour, death and respawn
- **Config** (`Configs/Health/HealthConfig.luau`): `MAX_HEALTH` 100, `MAX_ARMOUR` 100, `HEALING_ITEMS` (Bandage heal 25 / 2s, Medkit heal 75 / 5s), `HEAL_COOLDOWN`, `RESPAWN_DELAY`, `LOOT_ON_DEATH = "keep"`, and `DOWNED` (`ENABLED`, `BLEEDOUT_SECONDS`, `REVIVE_SECONDS`, `REVIVE_RANGE`, ...).
- **Pure maths** (`Shared/HealthMath.luau`): `applyDamage(health, armour, dmg) -> (health, armour, absorbed)` (armour first, floor 0, negative/NaN damage ignored), `heal`, `addArmour` (clamped), `shouldGoDowned`, `pickRespawnPoint` (falls back to `DowntownSpawn`).
- **Service** (`Systems/HealthService.luau`, `HealthService.start()` from `Main.server.luau`, idempotent). Any drop in `Humanoid.Health` is re-run through armour. Server API: `damage(player, amount)`, `addArmour(player, amount)`, `revive(target, rescuer?)`.
- **HUD:** `UI/HealthHud.client.luau` (bars, heal progress, downed text; keys 4 = Bandage, 5 = Medkit; Downed banner with bleed-out countdown).
- **Checkpoints:** `MapBuilder` makes one `Checkpoint_<Zone>` safehouse marker per zone (Downtown to DeadZone) in `Map.Checkpoints`, tagged `Checkpoint`. `SafehouseService` unlocks a safehouse when you get near it and sets `LastCheckpoint`; on respawn `HealthService` moves the character to the last unlocked safehouse (`SafehouseRules.respawnName`), or to `DowntownSpawn` if none. See 'Safehouses and checkpoints'.

**Loot is kept on death (`LOOT_ON_DEATH = "keep"`).** Why: there is no inventory system yet, so dropping has nothing to drop; the map is huge and the core loop is pushing outwards, so losing a legendary gun to a far-away corpse would punish players harshly; and a respawn at the last safehouse already costs time and distance. Armour is worn gear and resets to 0 on respawn. Revisit when inventory exists (`"drop"` is not implemented). Healing items are consumed: `useHealingItem` refuses the heal when `InventoryService.countOf` is 0, and a completed heal removes one item via `InventoryService.consume`. A cancelled heal consumes nothing.

Healing: `UseHealingItem` is accepted only if the name is whitelisted in `HEALING_ITEMS`, the player is alive and not downed, no heal is in progress (busy), the cooldown has passed and health is below max. Any damage (even fully absorbed by armour) cancels a heal in progress.

Downed (co-op, `DOWNED.ENABLED`): a lethal hit while another living, non-downed player exists leaves the player at 1 HP, WalkSpeed 0, with attribute `Downed = true`. A teammate holds the `RevivePrompt` (ProximityPrompt on the root part, `REVIVE_SECONDS`, `REVIVE_RANGE`) to revive them at `REVIVE_HEALTH`. After `BLEEDOUT_SECONDS` they die. A hit while already downed kills. Solo players die normally.

Remotes (`ReplicatedStorage/Remotes`, all in `NAMES`):
| Remote | Direction | Args |
|---|---|---|
| `UseHealingItem` | client -> server | `itemName: string` (validated against the whitelist) |
| `HealingStarted` | server -> client | `itemName, useTime` |
| `HealingFinished` | server -> client | `itemName` |
| `HealingCancelled` | server -> client | `reason: "damaged"\|"downed"\|"died"` |
| `HealthChanged` | server -> client | `health, armour` |
| `PlayerDowned` | server -> all clients | `userId, downed: bool` |
| `ReviveRequest` | client -> server | `target: Player`; server runs the `REVIVE_SECONDS` timer and re-checks range/state |

Server API: `HealthService.damage(player, amount, source?)`, `useHealingItem(player, itemName)`, `addArmour(player, amount)`, `revive(target, rescuer?)`. Healing needs at least one item and consumes one when the heal completes. Requests are rate-limited to one per `REQUEST_MIN_INTERVAL`. Checkpoint parts carry a `CheckpointName` attribute.

Attributes on Player: `Armour` (number), `Downed` (bool), `Healing` (item name or nil), `LastCheckpoint` (checkpoint part name or nil).

**Tests:** `tests/HealthMath.spec.luau` (see `output/test-run.txt` for whether it ran).

**[HUMAN] Studio play-test checklist** (not verifiable on this machine):
- [ ] Press Play: first spawn is at DowntownSpawn; HUD shows HP 100 and Armour 0.
- [ ] Walk onto `Checkpoint_Suburbs`; `LastCheckpoint` appears on the player in Explorer; reset the character (or die) and confirm you respawn on that marker after `RESPAWN_DELAY`.
- [ ] Press 4 and 5: heal bar text counts down, health rises by 25 / 75 and clamps at 100; re-pressing mid-heal or during cooldown does nothing.
- [ ] Take damage during a heal: it is cancelled and no health is restored.
- [ ] Set Armour to 50 in Explorer, take a 30 hit: armour 20, health unchanged; take 40: armour 0, health -10 more.
- [ ] Two-player test: lethal hit downs one player (red Downed banner counts down); the other holds the prompt and revives; letting `BLEEDOUT_SECONDS` pass kills them.
- [ ] Solo: a lethal hit kills and respawns normally. No errors in Output.

## Weapons
Config-driven, server-authoritative guns and melee.
- **Configs** (`Configs/Weapons/<Name>Config.luau`): the weapon configs (see the roster under "Weapon tiers and loot"). Fields: `id, name, class, tier, ammoType, damage, fireRate, range, magSize, reloadTime, spread, pellets, headshotMultiplier, sounds`. `tier` must be in NAMING.md's list; `ammoType` follows the class (`Shared/AmmoTypes.luau`: Pistol -> PistolAmmo, Rifle -> RifleAmmo, Shotgun -> Shells, Melee -> None). `WeaponConfigs` loads and validates every config via `WeaponConfigCheck`; invalid ones are skipped with a warning.
- **Pure modules** (`Shared/`): `WeaponDamage` (the only damage arithmetic: falloff, headshot, pellets), `WeaponState` (ammo, cooldown, reload lock), `HitValidator` (rate, range, cone, self-hit, NaN checks).
- **Service** (`Systems/WeaponService.luau`, `WeaponService.start()` from `Main.server.luau`): the client sends `RequestFireWeapon(weaponId, origin, aimPoint, targetModel)` / `RequestReloadWeapon(weaponId)`. The server checks the player holds a Tool with attribute `WeaponId`, runs `WeaponState` (ammo, cooldown, reload lock), `HitValidator`, then its own `workspace:Raycast` from the client origin if within 5 studs of the Head (else the Head) toward `aimPoint` (shotgun pellets get server-chosen spread, single shots follow the client aim bounded by the cone check; melee adds an OverlapParams-based a `GetPartBoundsInRadius` overlap), then `WeaponDamage.compute`, then `HealthService.damage` (players) or `Humanoid:TakeDamage` (NPCs). Guns and melee share this path.
- **Client** (`StarterPlayerScripts/Input/WeaponController.client.luau`): click to fire, R to reload, muzzle flash (PointLight/ParticleEmitter on an Attachment named `Muzzle`), sounds, hit marker and ammo HUD. Server replies via `AmmoChanged`, `DamageDealt` (hit markers) and `WeaponFired` (other players' flash/sound).
- **Limits:** the magazine is per player per weapon; the reserve is the carried ammo stack (`InventoryService.countOf(player, ammoId)`, ammo id from `AmmoTypes.AMMO_BY_CLASS`, melee uses none). A finished reload moves `min(magSize - mag, carried)` rounds and consumes exactly that many with `InventoryService.consume`; with 0 carried a reload is refused (`no_reserve`). **Respawn rule:** weapon state is not reset on respawn and carried ammo is kept (loot is kept on death), so dying never refills ammo; loaded + carried can only stay equal or fall. A newly picked-up gun starts with one full magazine, once per session (the state is kept, so dropping, re-equipping or dying never refills it); all spare rounds come only from carried ammo, so guns with scarce ammo (Railgun RailSlugs, EnergyCells guns) still fire. The server sends `AmmoChanged` when a gun is equipped so the HUD shows the real magazine and reserve. The HUD refreshes (`AmmoChanged`) when an `Ammo_<id>` attribute changes. The cone check uses a 3-stud body radius so close limb hits pass. Sound ids are placeholders (`rbxassetid://0`).
- **Tests:** `tests/Weapons.spec.luau` (see `output/test-run.txt` for how it was run).

### Adding a weapon
1. Add `src/ReplicatedStorage/Configs/Weapons/<Name>Config.luau` returning `id, name, class, tier, ammoType, damage, fireRate, range, magSize, reloadTime, spread` (plus optional `pellets, automatic, headshotMultiplier, sounds`). `WeaponConfigs` picks it up on its own; a bad config is skipped with a warning.
2. In Studio make a Tool with the attribute `WeaponId = "<id>"`, a `Handle`, and an Attachment named `Muzzle` (optionally with a ParticleEmitter).

### Remotes (`ReplicatedStorage.Remotes`)
| Remote | Direction | Payload |
|---|---|---|
| `RequestFireWeapon` | client -> server | weaponId, origin, aimPoint, targetModel |
| `RequestReloadWeapon` | client -> server | weaponId |
| `AmmoChanged` | server -> shooter | weaponId, mag, reserve |
| `WeaponFired` | server -> other clients | shooter, weaponId, muzzle position (flash and sound) |
| `DamageDealt` | server -> shooter | weaponId, amount, headshot, killed (hit marker) |

### Anti-exploit checks
- Argument types are checked (string weaponId, finite vectors, Model target). The player must be alive, not downed, and hold a Tool whose `WeaponId` attribute matches.
- Ammo, fire-rate cooldown (small jitter tolerance) and the reload lock are owned by the server (`WeaponState`); the client never reports ammo.
- `HitValidator`: rate, range, cone (3-stud body radius), self-hit and origin-distance checks.
- A client ray origin is used only within 5 studs of the Head, otherwise the Head is used. The server picks spread and runs its own `workspace:Raycast` (melee also uses an overlap check), so a claimed hit through a wall does nothing.
- Damage is computed once, in `WeaponDamage`, then applied through `HealthService.damage` (players, armour) or `Humanoid:TakeDamage` (monsters).

**[HUMAN] Studio play-test checklist** (not verifiable on this machine):
- [ ] Rojo sync: `rojo serve` and connect; the Weapons modules and `WeaponController` appear with no sync errors.
- [ ] Make Tools named like the config ids with attribute `WeaponId` (e.g. `Pistol`), a `Handle` and an Attachment `Muzzle` (optionally a ParticleEmitter); put them in StarterPack or ServerStorage.
- [ ] Replace the `rbxassetid://0` sounds in the configs with real ids.
- [ ] Hold mouse 1 with the Rifle (`automatic = true`) keeps firing; Pistol, Shotgun and Bat fire once per click. R reloads; ammo counter bottom-right; hit marker on damage; a second client sees muzzle flash and hears the shot.
- [ ] Press Play: the `RequestFireWeapon`, `RequestReloadWeapon`, `WeaponFired`, `AmmoChanged` remotes exist under `ReplicatedStorage.Remotes`; Output shows no errors and no "rejected" warnings.
- [ ] Shoot a dummy NPC (a Model with Humanoid) with each gun: health drops by the expected amount; headshots hit harder; hit marker and flash show.
- [ ] Shoot another player: armour absorbs first (HealthService), then health; a downed player cannot fire.
- [ ] Shoot a monster: `Humanoid:TakeDamage` applies and the kill shows on the hit marker.
- [ ] Try first person and third person (and shoulder/near-cover shots): server-confirmed hits match what you see. Shots through walls do nothing.
- [ ] VFX and sounds: muzzle flash, fire, reload and hit sounds play for you, and flash and fire sound play for a second client.
- [ ] Empty a magazine: firing stops, R reloads after `reloadTime`, firing during the reload does nothing; ammo HUD matches.
- [ ] Bat swing damages a target within 7 studs, not further.
- [ ] Remote spam: fire `RequestFireWeapon` in a loop faster than `fireRate`; only the rate-allowed shots deal damage and there are no errors.
- [ ] Exploit tries (e.g. a command-bar `FireServer` loop, far or self targets, fake weaponId): no damage, no errors.

## Weapon tiers and loot

### Tiers and colours (`Shared/WeaponTiers.luau`)
| Tier | Colour | RGB | Rolled in loot |
|---|---|---|---|
| Common | grey | 158,158,158 | yes |
| Uncommon | green | 76,175,80 | yes |
| Rare | blue | 33,150,243 | yes |
| Epic | purple | 156,39,176 | yes |
| Legendary | gold | 255,193,7 | yes |
| Super | red | 255,23,68 | never (see "Super weapons") |

`colorOf(tier)` returns a `Color3` in Roblox, else the RGB table. `rollTier(zone, rand01)` is deterministic for a number in [0,1) and returns nil for an unknown zone or the Gate. `weaponsForTier(tier, configs)` lists the ids of a tier.

### Roster (`Configs/Weapons`)
| Id | Class | Tier | Ammo |
|---|---|---|---|
| Bat | Melee | Common | None |
| Knife | Melee | Common | None |
| Pistol | Pistol | Common | PistolAmmo |
| Revolver | Pistol | Uncommon | PistolAmmo |
| Shotgun | Shotgun | Uncommon | Shells |
| SMG | SMG | Uncommon | PistolAmmo |
| Rifle (assault rifle) | Rifle | Rare | RifleAmmo |
| Sniper | Sniper | Rare | SniperAmmo |
| LMG | LMG | Epic | RifleAmmo |
| GrenadeLauncher | Launcher | Legendary | Grenades |
| Flamethrower | Flamethrower | Legendary | Fuel |

Optional `splashRadius` (studs, > 0) is validated by `WeaponConfigCheck`: GrenadeLauncher 12, Flamethrower 6. `WeaponService` damages each model within the radius of the server-raycast impact once, never the shooter. Flamethrower pellets are ignored by splash (one splash per shot); there is no projectile, burn effect or wall check.

### Zone tier weights (`ZONE_TIER_WEIGHTS`, relative)
| Zone | Common | Uncommon | Rare | Epic | Legendary |
|---|---|---|---|---|---|
| Downtown | 70 | 25 | 5 | 0 | 0 |
| Suburbs | 40 | 35 | 20 | 5 | 0 |
| Industrial | 20 | 30 | 30 | 17 | 3 |
| Wastes | 8 | 20 | 32 | 28 | 12 |
| DeadZone | 0 | 5 | 30 | 40 | 25 |
| Gate | no loot roll | | | | |

### LootService (`Systems/LootService.luau`)
- `start()` is called from `Main.server.luau` after the map is built and is safe to call twice.
- For each `<Zone>Region_<n>` part in `workspace.Map.Regions` it spawns `LootRules.PICKUPS_PER_REGION` (4) pickups at random points inside it. Zones without weights (Gate) are skipped; a missing Regions folder gives a warning.
- Each pickup rolls a tier for its zone (Common if the roll is nil), then picks a weapon of that tier. It is an anchored Neon part in the tier colour with a tier-coloured light, a BillboardGui label `<Tier> <Name>`, attributes `WeaponId` and `Tier`, and a ProximityPrompt.
- On `Triggered` the server re-checks that the player is alive, not downed, within `LootRules.PICKUP_RANGE` and that the pickup is not already claimed. It then gives a Tool (attributes `WeaponId`, `Tier`, tinted `Handle`, `Muzzle` Attachment) and removes the pickup. A replacement is rolled after `RESPAWN_SECONDS` (120).
- The HUD (`WeaponController`) shows the held weapon's name in its tier colour.

### Adding a LootTemplates model
1. Build a Tool with a `Handle` part and an Attachment named `Muzzle` on it.
2. Name it `<Tier>_<Id>`, e.g. `Legendary_GrenadeLauncher`. The tier must match the config's tier.
3. Put it in `ServerStorage/LootTemplates`. `LootService` clones it instead of generating a Tool, and still sets `WeaponId` and `Tier` and tints nothing it didn't generate.

### Tests
`tests/Weapons.spec.luau` and `tests/WeaponTiers.spec.luau`. `output/test-run.txt` records the runtime (Lua 5.4 on stripped copies, not real Luau).

### [HUMAN] Studio play-test checklist
- [ ] Rojo sync shows `LootService`, `WeaponTiers`, `WeaponSplash`, `LootRules` and the 11 configs, with no "rejected" warnings from `WeaponConfigs`.
- [ ] Press Play: pickups are visible in each zone, glow and are coloured per tier (grey/green/blue/purple/gold), with a readable `<Tier> <Name>` label.
- [ ] Outer zones (Wastes, DeadZone) show clearly better tiers than Downtown; Downtown shows no purple/gold.
- [ ] Hold the prompt: you get a working Tool with `WeaponId` and `Tier`; you can equip and fire it. The pickup disappears and returns after ~2 minutes. A second player cannot take the same pickup.
- [ ] The HUD weapon name is in the tier colour.
- [ ] Grenade launcher: damages every dummy in the blast once, never you, less at the edge.
- [ ] Flamethrower: short range, automatic, damages targets in front.
- [ ] Pickups sit on the ground on the real map; tune `randomSpot` and `PICKUPS_PER_REGION` if not.
- [ ] Replace the placeholder handles with `LootTemplates` models, and the `rbxassetid://0` sounds.

## Monster damage scaling and armour classes
All numbers live in `src/ReplicatedStorage/Configs/Monsters/CombatBalanceConfig.luau`. `Shared/MonsterDamage.luau` and `WeaponService` only read it.

### Formula
`MonsterDamage.apply(raw, weaponConfig, profile)`:
1. `resistance` is clamped to `[0, MAX_RESISTANCE]` (0.95).
2. `damage = raw * (1 - resistance)`.
3. If weapon penetration `<` the monster's armour class, `damage *= UNDER_PENETRATION_MULTIPLIER` (0.1, i.e. 90% less).
4. Rounded to 2 decimals. NaN, negative or zero input gives 0 (never heals).

Penetration is the config's optional numeric `penetration`, else `TIER_PENETRATION[tier]`.

### Armour classes and penetration
| Armour class | Value | | Tier | Penetration |
|---|---|---|---|---|
| None | 0 | | Common | 1 |
| Light | 1 | | Uncommon | 2 |
| Medium | 2 | | Rare | 3 |
| Heavy | 3 | | Epic | 4 |
| Elite | 6 | | Legendary | 5 |
| | | | Super | 6 |

### Monster profiles (`MONSTERS`)
| Id | Zone | HP | Resistance | Armour |
|---|---|---|---|---|
| Downtown_Shambler | Downtown | 60 | 0 | None |
| Suburbs_Runner | Suburbs | 65 | 0.05 | Light |
| Industrial_Brute | Industrial | 220 | 0.15 | Medium |
| Wastes_Stalker | Wastes | 350 | 0.25 | Heavy |
| DeadZone_Juggernaut | DeadZone | 9000 | 0 | Elite |
| Gate_Warden | Gate | 6000 | 0.6 | Elite |

Elite is 6, so Legendary (5) does at most 10% of raw damage to DeadZone elites (under-penetration x0.1 times resistance); only Super weapons do full damage.

### Rebalancing
Edit only `CombatBalanceConfig.luau` (values, new armour classes, new monster ids). Do not copy numbers into `MonsterDamage` or `WeaponService`. Re-run the specs afterwards (`tests/MonsterDamage.spec.luau`; runtime in `output/test-run.txt`).

### Monster attributes read by `WeaponService`
Applies to NPC hits only (single-hit and splash). Players still go through `HealthService`.
- `MonsterId` (string): looks up `MONSTERS[id]` for armour and resistance.
- Otherwise `ArmourClass` (number or `ARMOUR_CLASSES` key) and `DamageResistance` (0-1); a missing one counts as 0.
- None of these: no reduction.
`MONSTERS.hp` is not applied by `WeaponService`; set the Humanoid's health from it when spawning monsters.

### Config fields (`Configs/Atmosphere/AtmosphereConfig.luau`)
- `MUSIC[zone] = {day, night, volume}` and `MUSIC_FADE_SECONDS`: zone music crossfade.
- `AMBIENCE.cityDay / nightBed / windWastes / deadHum = {id, volume}` and `AMBIENCE_FADE_SECONDS`.
- `HOWL_IDS`, `HOWL_VOLUME`, `HOWL_MIN_SECONDS`, `HOWL_MAX_SECONDS`, `HOWL_DISTANCE`, `ALWAYS_HOWL` (Wastes, DeadZone).
- `ZONES[zone] = {fogColor, fogWeight, fogScale, tint, saturation, brightness}` and `ZONE_BLEND_SECONDS`: fog and ColorCorrection per zone.
- `MONSTERS[monsterId] = {idle, aggro, attack, hurt, death, loop, warn, warnRadius}`, plus `MONSTER_FALLBACK`, `MONSTER_LOOP_MAX_DISTANCE`, `WARN_COOLDOWN`, `WARN_VOLUME`.
- `VEHICLES[kind] = {engine, horn, crash, volume, minPitch, maxPitch}` and `VEHICLE_LOOP_MAX_DISTANCE`.
- `WEAPONS[weaponId] = {fire, reload, hit}`.

### Replacing placeholder ids
1. Upload audio you have the rights to (Creator Hub > Audio), or pick one from the Toolbox. Copy the asset id.
2. In `AtmosphereConfig.luau`, replace `rbxassetid://0` with `rbxassetid://<id>` in the field you want. It is the only file that holds ids. Don't edit the weapon, roster or vehicle configs, because they read from it.
3. Leave fields you don't have audio for as `rbxassetid://0`. They are skipped silently.
4. Run `node output/luau_run.mjs`. The "well-formed rbxassetid" test fails on a malformed id.
5. Music and ambience must be set to loop. Day and night tracks of a zone should differ.

### [HUMAN] Studio checklist
- [ ] Make two dummies (Model + Humanoid, MaxHealth/Health 2000). Set `MonsterId` = `DeadZone_Juggernaut` on one and `Downtown_Shambler` on the other.
- [ ] Shoot each with a Common weapon (e.g. 20 raw): Downtown takes 20; the Juggernaut takes 2 (20 x 0.1).
- [ ] Repeat with a Legendary weapon: the elite still takes at most 10% of raw.
- [ ] Give a config `penetration = 6` (or a Super tier): the elite takes raw x 0.5 (10 for 20 raw).
- [ ] Splash weapon (grenade launcher): the same reductions apply per target, and `DamageDealt` shows the reduced numbers.
- [ ] Set `ArmourClass`/`DamageResistance` attributes with no `MonsterId`: they take effect; a dummy with no attributes takes full damage.
- [ ] Shooting a player is unchanged (armour/health via `HealthService`).
- [ ] Change a number in `CombatBalanceConfig` only, re-sync, and confirm the in-game damage changes.

## Super weapons
Five endgame weapons (tier `Super`, penetration 6) are the only guns that fully hurt Dead Zone elites and the Gate Warden. They are **never rolled as loot** (`WeaponTiers.ROLLABLE` has no Super, no zone weights for it); each is found through a source listed in `Configs/Weapons/SuperWeaponSources.luau`. Design notes: `output/super-weapons-design.md`.

| Id | Class / ammo | Dmg x rate | Special (config field) | Obtain | Where |
|---|---|---|---|---|---|
| Railgun | Railgun / RailSlugs | 900 x 0.5/s, range 600 | pierces up to 4 monsters, x0.75 per extra (`pierce`) | **Bunker**: hidden manhole hatch, needs `WastesKeycard` (a pickup in the Wastes) | Wastes (-1250, 1300) |
| Minigun | Minigun / HeavyAmmo | 45 x 20/s, 300 rounds | none (raw firepower) | **Bunker**: Foundry hatch, needs `FoundryKeycard` | Industrial (-950, 900) |
| Tesla Rifle | Tesla / EnergyCells | 120 x 4/s | arcs to 4 more monsters within 25 studs, x0.7 per jump (`chain`) | **Puzzle** (escape room): pull 4 substation breakers in the order on the wall note (3, 1, 4, 2); a wrong one resets | Industrial (-1000, -300) |
| Daybreaker | Beam / EnergyCells | 60 x 12/s, 150 rounds | x2.5 damage to monsters with attribute `NightMonster` (`nightMultiplier`) | **Boss drop**: `Wastes_Broodmother`; everyone who dealt >= 15% of the damage gets it | Wastes (-1300, -1250) |
| Plasma Cannon | Plasma / EnergyCells | 450 x 0.7/s | 14-stud splash (`splashRadius`) | **Crafting**: PlasmaCore + 2 CoolantCell + FocusLens at the Salvage Workbench | Workbench Wastes (1150, 600); parts in Wastes, Industrial (2) and Suburbs |

Four source types are used (Bunker x2, Puzzle, BossDrop, Crafting).

### Pieces
- **Configs**: `Configs/Weapons/{Railgun,PlasmaCannon,TeslaRifle,Daybreaker,Minigun}Config.luau` (checked by `WeaponConfigCheck`, which now also validates the optional `pierce`, `chain` and `nightMultiplier` fields). `SuperWeaponSources.luau` holds sources, keycard and part spots, `INTERACT_RANGE`, `BOSS_MIN_SHARE`, `BOSS_RESPAWN_SECONDS`. `WeaponConfigs` loads only modules named `*Config`.
- **Pure maths** `Shared/SuperWeaponMath.luau`: `nightMultiplier`, `scaleForNight`, `pierceLimit`, `pierceDamage`, `chainPlan`. **Pure rules** `Shared/SuperWeaponUnlock.luau`: `canClaim`, `hasKeys`, `advancePuzzle`, `bossDropRecipients`, `canCraft`, `craft`.
- **Service** `Systems/SuperWeaponService.luau` (`start()` from `Main.server.luau`): builds `workspace.Map.SuperWeapons` (hatches, puzzle levers, workbench, keycard/part pickups, a placeholder boss), validates every prompt on the server (alive, not downed, in range, not already owned) and gives the Tool via `LootService.makeTool`. Per-player state lives in Player attributes `Key_<Name>`, `Part_<Name>`, `Super_<WeaponId>`; keys and parts are one-time per player (the pickup stays for others). Not saved yet (DataStore task).
- **Hooks in `WeaponService`**: night bonus before armour scaling, railgun pierce (walls stop the slug, players are skipped), tesla chain (monsters only), and damage tracking for the boss drop. Monsters are "night monsters" when the model has attribute `NightMonster = true`; the monster spawner (later task) must set it.
- **HUD**: `UI/SuperWeaponHud.client.luau` shows messages from the `SuperWeaponNotice` remote.
- **Damage rule**: Super penetration 6 >= Elite 6, so an elite takes raw x 0.5 from every super weapon; Legendary takes at most 5% x 0.5.

### Tests
`tests/SuperWeapons.spec.luau` (18 tests) plus the existing `MonsterDamage`, `Weapons`, `WeaponTiers`. It asserts Super is never rolled, super weapons do full penetration damage to `DeadZone_Juggernaut` while Legendary does <= 10%, every weapon has a source (>= 3 types, positions in the right zone), and the pierce/chain/puzzle/crafting/boss-share rules. `output/test-run.txt` has the exact command (Lua 5.4 on stripped copies, **not real Luau**).

### [HUMAN] Studio checklist
- [ ] Rojo sync: the 5 configs, `SuperWeaponSources`, `SuperWeaponService`, `SuperWeaponHud` appear; `WeaponConfigs` prints no "rejected" warning and does not try to load `SuperWeaponSources` as a weapon.
- [ ] Press Play: `workspace.Map.SuperWeapons` exists with two `ManholeCover` hatches, four `Breaker_*` levers and a `ClueNote`, a `Workbench`, keycard/part pickups and a `Wastes_Broodmother` dummy. Pickups sit on the ground (tune the x/z in `SuperWeaponSources`).
- [ ] Railgun: the hatch without `WastesKeycard` says it is locked; take the keycard in the Wastes, return, and the Railgun arrives in the Backpack. Same for Minigun with `FoundryKeycard`. A second player can take the keycard too; the hatch does nothing once you hold the weapon.
- [ ] Tesla: pull levers 3, 1, 4, 2 to get the weapon; a wrong lever shows "The breakers trip" and restarts.
- [ ] Boss: with two players, hit the Broodmother (2500 HP); both who did >= 15% get the Daybreaker, a bystander does not. It returns after 10 minutes.
- [ ] Crafting: collect PlasmaCore, 2 CoolantCell, FocusLens; the workbench says what is missing until all are held, then gives the Plasma Cannon and consumes the parts.
- [ ] Dead Zone dummy (`MonsterId = DeadZone_Juggernaut`, 2000 HP): each super weapon does 100% of its raw damage; Legendary weapons barely scratch it.
- [ ] Railgun shot lined up through 3 dummies hurts all (75%, 56%); a wall in between stops it. Tesla arcs to nearby dummies. Daybreaker does 2.5x to a dummy with `NightMonster = true`. Plasma cannon blast hits all in 14 studs once.
- [ ] Build real bunker interiors, a real substation room and the real boss model; replace placeholder sounds (`rbxassetid://0`), tool models (`LootTemplates/Super_<Id>`), ammo supply (no ammo pickups exist yet).
- [ ] Exploit tries: fire the prompts from far away or while downed (nothing happens); no errors in Output.

## Monster AI

Server-side, throttled monster controller. Pure logic: `Shared/MonsterBrain.luau`. Settings: `Configs/Monsters/MonsterAiConfig.luau`. Runner: `Systems/MonsterAiService.luau` (started from `Main.server.luau`). hp/resistance/armour stay in `CombatBalanceConfig.MONSTERS` (not duplicated).

### Config fields
- Global: `TICK_RATE` (5-10 updates/monster/s), `SCHEDULER_HZ`, `ACTIVE_RADIUS`, `REPATH_INTERVAL`, `REPATH_MOVE_DISTANCE`, `WAYPOINT_REACHED`, `HOME_REACHED`, `IDLE_MIN/MAX`, `WANDER_TIMEOUT`, `ATTACK_HYSTERESIS`, `MAX_UPDATES_PER_FRAME`, `NOISE_DECAY`, loudness presets, `PATH_AGENT`.
- Per monster id (same ids as `MONSTERS`): `walkSpeed`, `chaseSpeed`, `sightRange`, `sightAngle`, `hearingRange`, `attackRange`, `attackDamage`, `attackCooldown`, `giveUpDistance`, `loseSightTime`, `wanderRadius`.

### State machine
Idle -> Wander -> Idle; Idle/Wander/Return -> Chase when a living, non-downed player is seen (cone + range + raycast) or heard; Chase <-> Attack by `attackRange` (with hysteresis); attacks respect `attackCooldown`; Chase/Attack -> GiveUp when the target is past `giveUpDistance`, unseen for `loseSightTime`, dead or downed; GiveUp -> Return (walk home) -> Idle.

### Throttling and activity radius
One Heartbeat loop runs at `SCHEDULER_HZ`; each monster is updated every `period` frames (staggered by index), giving about `TICK_RATE` updates/s, capped by `MAX_UPDATES_PER_FRAME`. Monsters farther than `ACTIVE_RADIUS` from every living player are dormant: they stop and cost nothing. Sight raycasts are only done for players inside `sightRange`. Paths are recomputed at most every `REPATH_INTERVAL` and only if the target moved `REPATH_MOVE_DISTANCE`.

### API
- `MonsterAiService.start()` (idempotent).
- `register(model, monsterId)`: needs a Humanoid and HumanoidRootPart/PrimaryPart. Sets MaxHealth/Health from `MONSTERS[id].hp`, WalkSpeed, and the `MonsterId` attribute. Returns false for unknown ids.
- `unregister(model)`; also automatic on death or Destroying.
- `reportNoise(position, loudness?, sourcePlayer?)`: audible within `hearingRange * loudness` for `NOISE_DECAY` s. `WeaponService` calls it on every shot.
- Chase uses `PathfindingService:CreatePath` + `ComputeAsync` inside `pcall`, falling back to `Humanoid:MoveTo` straight at the target. Attacks call `HealthService.damage(player, attackDamage, model.Name)`.

### How a spawner registers a monster
```lua
local model = template:Clone()
model:PivotTo(CFrame.new(spawnPos))
model.Parent = workspace
MonsterAiService.register(model, "Suburbs_Runner")
```
Alternative: set the `MonsterId` attribute and add the `Monster` CollectionService tag; the service registers it. Set `PrimaryPart`/anchoring so the model can walk (not Anchored).

### Tests
`tests/MonsterAi.spec.luau` (16 tests: pure logic and config). The service itself is not covered by tests.

### [HUMAN] Studio play-test checklist
- [ ] Pathfinding: a monster chases you around walls, through gaps and up jumps; no stuck loops; straight-line fallback works when the path is blocked.
- [ ] Chase/attack/give-up: it chases at `chaseSpeed`, hits only inside `attackRange` at the `attackCooldown` rate, damages armour first via HealthService, ignores downed players, and gives up beyond `giveUpDistance` or after `loseSightTime`, then walks home and wanders.
- [ ] Sound aggro: a gunshot outside sight but inside `hearingRange` pulls the monster; a far shot does not.
- [ ] Sight: no detection behind the monster or through walls.
- [ ] Dormancy: beyond `ACTIVE_RADIUS` monsters stand still; they wake when you approach.
- [ ] Performance: spawn about 100 monsters; check MicroProfiler / Script Performance for MonsterAiService and the server Heartbeat; tune `TICK_RATE`, `MAX_UPDATES_PER_FRAME`, `ACTIVE_RADIUS`.
- [ ] Death/Destroy: killing or deleting a monster leaves no errors and no leaked updates.

## Monster spawner

Zone-based spawner: `SpawnConfig` (data), `SpawnRules` (pure logic, no Roblox APIs), `MonsterSpawnerService` (Roblox glue, started from `Main.server.luau` after `MonsterAiService.start()`).

### Config fields (`Configs/Monsters/SpawnConfig.luau`)
- Global: `MAX_PER_PLAYER` (8), `MAX_PER_SERVER` (80), `MIN_SPAWN_DISTANCE` (45), `MAX_SPAWN_DISTANCE` (110), `DESPAWN_DISTANCE` (260), `SPAWN_ATTEMPTS`, `PHASE_ORDER`.
- Per zone in `ZONES`: `monsters` (`{id, phases, weight}`), `interval` (s), `batch`, `levelMin`/`levelMax`, `nightCountMult`, `nightLevelMult`.
- Every id must exist in `CombatBalanceConfig.MONSTERS` and `MonsterAiConfig.MONSTERS`.

### Rules
- Downtown, Suburbs: night only. Industrial: dusk and night. Wastes: Ghoul, Stalker, Howler and Mutant Hound in all phases, Night Wraith at dusk/night only; more and higher-level at night. DeadZone: Juggernaut, Wraith and Hive Mother always (Hiveling only from the Hive Mother). Gate: none.
- Caps per player and per server are never exceeded. Candidate points are generated on the 45-110 stud ring around the target player (`SpawnRules.ringCandidates`, then raycast to the ground and kept only if `ZoneService.getZoneAt` says they are in the player's zone), so the hit rate does not depend on zone size. A point must be no closer than the minimum to any player and not visible to any player; in co-op it is credited to the target player (`pickSpawnPoint(..., targetIndex)`) even when other players' rings overlap.
- Night-only types despawn on dawn/day; any monster despawns beyond `DESPAWN_DISTANCE` of every player.
- Spawned models get attributes `NightMonster` (true for night-only types), `MonsterLevel`, `SpawnZone`, `OwnerUserId`.
- Rate and level rise from Downtown to DeadZone. `levelStats` gives +15% hp and +10% damage per level above 1 (my choice, tune freely).

### API
- `SpawnRules`: `canSpawn`, `isNightOnly`, `spawnPlan`, `ringCandidates`, `pickSpawnPoint`, `shouldDespawn`, `levelStats`.
- `MonsterSpawnerService.start()` (idempotent).

### Adding templates
Put a model in `ServerStorage/MonsterTemplates/` named after the roster entry's `model.template` (e.g. `Brute`, not `Industrial_Brute`) (needs a Humanoid and PrimaryPart/HumanoidRootPart). Without one, a block placeholder rig is built. Add new ids to SpawnConfig, `CombatBalanceConfig.MONSTERS` and `MonsterAiConfig.MONSTERS`.

### Tests
`tests/MonsterSpawner.spec.luau` (24 tests) covers the rules above. `output/test-run.txt` lists every test by name. It was run on the real Luau VM (luau-web WASM) through `output/luau_run.mjs`, which also compiles every file under `src/` (so the services are syntax-checked). It is not Lune, and `--!strict` is not type-checked. `MonsterSpawnerService` and the `Main.server.luau` call were compiled but **not executed** (they need Roblox).

### [HUMAN] Studio play-test checklist
- [ ] `workspace.Map.Regions` parts exist with `ZoneName` matching each zone.
- [ ] Downtown by day: no monsters; at night: weak monsters appear out of sight.
- [ ] Industrial spawns at dusk; Suburbs does not.
- [ ] Wastes spawns by day, visibly more and stronger at night.
- [ ] DeadZone elites always spawn.
- [ ] Per-player (8) and server (80) caps hold with several players.
- [ ] Night-only monsters vanish at dawn; Wastes/DeadZone ones stay.
- [ ] Monsters far from all players despawn; leaving players' monsters are cleaned up.
- [ ] Spawned models have the attributes and chase/attack via MonsterAiService.
- [ ] No errors in Output; performance acceptable.

## Tooling
`aftman.toml` pins rojo 7.4.4, stylua and selene. Run `aftman install`, then:
```
stylua src
selene src
```

## Rojo workflow
1. `aftman install`
2. `rojo serve` in the repo root.
3. In Studio, open the Rojo plugin and click **Connect**.
4. Edit files in `src/`. Changes sync live.
5. To build a place file: `rojo build default.project.json -o EscapeTheCity.rbxl`

## Loot containers

Task 19. Data: `Configs/Loot/LootTablesConfig.luau`. Pure rules (no Roblox globals): `Shared/LootTables.luau` (`rollContainer`, `rollMonsterDrop`, `isRespawnReady`, `validate`). Server wiring: `Systems/LootService.luau`.

- `LootService.start()` spawns, inside every `workspace.Map.Regions.<Zone>Region_<n>` part, the containers listed below (Crate, Locker, Car, Body) as Parts with a `ProximityPrompt`. The old weapon pickups still spawn.
- Opening is server-side: the Triggered handler re-checks `LootRules.canPickUp` (range, alive, not downed, not already opened), rolls once, applies each item once, then hides the container. It refills after its kind's timer (`isRespawnReady` is re-checked).
- Respawn: Crate 300 s, Locker 420 s, Car 600 s, Body 240 s.
- Items: weapon -> Tool via `makeTool`; ammo -> player attribute `Ammo_<id>`; medkit/bandage -> `HealthService.addHealingItem` (count attribute `Item_<Name>`; a completed heal consumes one item and healing with 0 is refused); armour -> `HealthService.addArmour`; key -> `Key_<id>`; crafting part -> `Part_<name>` (read by `SuperWeaponService`).
- Monster drops: `dropMonsterLoot(monsterId, position, level)`. `MonsterSpawnerService` passes the spawned level. The roster drop always applies; higher levels raise ammo quantities, add `floor((level-1)/2)` zone-table items and shift weapon tiers up. Zero tier weights stay zero.
- Rules: Downtown weapons only Common/Uncommon; DeadZone weapons only Epic/Legendary; Super never rolls; Gate and unknown zones roll nothing.

| Zone | Containers per region | Weapon tier weights | Category weights |
|---|---|---|---|
| Downtown | Crate = 3, Locker = 2, Car = 2, Body = 1 | Common = 75, Uncommon = 25 | weapon = 18, ammo = 30, medkit = 4, bandage = 24, armour = 4, key = 4, part = 0 |
| Suburbs | Crate = 3, Locker = 2, Car = 2, Body = 2 | Common = 40, Uncommon = 35, Rare = 20, Epic = 5 | weapon = 20, ammo = 28, medkit = 8, bandage = 18, armour = 8, key = 5, part = 3 |
| Industrial | Crate = 3, Locker = 2, Car = 2, Body = 2 | Common = 20, Uncommon = 30, Rare = 30, Epic = 17, Legendary = 3 | weapon = 20, ammo = 24, medkit = 12, bandage = 12, armour = 12, key = 6, part = 6 |
| Wastes | Crate = 2, Locker = 1, Car = 3, Body = 3 | Common = 8, Uncommon = 20, Rare = 32, Epic = 28, Legendary = 12 | weapon = 22, ammo = 22, medkit = 16, bandage = 6, armour = 14, key = 6, part = 8 |
| DeadZone | Crate = 2, Locker = 1, Car = 2, Body = 3 | Epic = 60, Legendary = 40 | weapon = 26, ammo = 20, medkit = 20, bandage = 2, armour = 18, key = 6, part = 8 |

### [HUMAN] Studio checklist for loot
- [ ] Run the place with Rojo; confirm `workspace.Loot` holds `Container_<Zone>_<Kind>` parts in every region.
- [ ] Open a Downtown crate: only Common/Uncommon weapons ever show. Open a Dead Zone body: Epic/Legendary only.
- [ ] Check `Ammo_*`, `Key_*`, `Part_*`, `Item_*` attributes on the Player and that armour rises in the HUD.
- [ ] Open a container, wait its respawn time, confirm it refills; check two players cannot both take one roll.
- [ ] Kill a high-level monster vs a low-level one: more/better drops.
- [ ] Check containers are not buried in or floating over map blockouts, and replace the plain Parts with art if wanted.

## Manual steps (HUMAN)
These need the Roblox Studio GUI and a Roblox account. They cannot be done on the Linux dev machine or by automation.
1. Install Roblox Studio (Windows/macOS) and sign in.
2. Create a new Baseplate place, or open `EscapeTheCity.rbxl` from `rojo build`. The game removes the template's `Baseplate` and `SpawnLocation` when it starts, because they clash with its own ground and spawn point.
3. Install the Rojo plugin (Rojo 7.4.x, matching `aftman.toml`).
4. Run `rojo serve`, then click Connect in the plugin.
5. Save the place, then **File > Publish to Roblox** to create or update the experience.
6. Set up place settings (Studio API access for DataStores, max players) as needed.

## Night monsters zones 1-3

Data: `Configs/Monsters/MonsterRosterConfig.luau` (model, animations, sounds, special, loot) plus stats in `CombatBalanceConfig`, `MonsterAiConfig` and `SpawnConfig`. Logic: `Shared/MonsterRoster.luau` (`validate`, `rollLoot`, `timeToKill`, `attackKind`, `knockbackVelocity`, `projectilePlan`, `pickCover`). Spec: `tests/MonsterRoster.spec.luau`, `tests/MonsterRosterWiring.spec.luau`.

**All model, animation and sound asset ids are placeholders (`rbxassetid://0`).** Until real assets exist, the spawner builds a coloured block rig and plays no sounds or animations.

| Monster (zone, spawns) | HP / armour | Chase speed | Attack | Special | Loot (chance) | Pistol / Rifle / Shotgun / Sniper shots to kill |
|---|---|---|---|---|---|---|
| Shambler (Downtown, night) | 60 / None | 10 | 8 dmg, range 5 | Slow and weak | PistolAmmo 50%, Bat 5% | 4 / 3 / 1 / 1 |
| Runner (Suburbs, night) | 65 / Light | 20 | 12 dmg, range 5 | Fastest | PistolAmmo 50%, Knife 6% | 4 / 3 / 1 / 1 |
| Crawler (Suburbs, night) | 75 / Light | 14 | 14 dmg, range 4.5 | Hides under `CarCover` parts, ambush radius 12 | PistolAmmo 45%, Shells 30%, Revolver 4% | 5 / 4 / 2 / 1 |
| Brute (Industrial, dusk and night) | 220 / Light | 15 | 25 dmg, range 6.5 | Knock-back 40 | RifleAmmo 60%, Shells 40%, Shotgun 8% | 15 / 11 / 4 / 3 |
| Spitter (Industrial, dusk and night) | 110 / Light | 12 | 10 dmg, range 28 | Acid glob (range 40, 10 dmg), puddle 4 dps for 5 s, radius 5 | RifleAmmo 50%, SniperAmmo 20%, SMG 5% | 7 / 5 / 2 / 2 |

Shots to kill come from `MonsterRoster.timeToKill` (damage scaling and armour penetration, no misses or headshots). Pistol is Common, Rifle and Sniper are Rare. Ammo drops go into the inventory (`Ammo_<id>` mirror) and `WeaponService` reloads from and consumes them.

### [HUMAN] checklist (suggest a separate art task)
- [ ] Make or upload real meshes for the 5 monsters. Save them as `ServerStorage/MonsterTemplates/<Shambler|Runner|Crawler|Brute|Spitter>`, each with a Humanoid and HumanoidRootPart.
- [ ] Make or upload animations (idle, walk, run, attack, death, plus Crawler hide/emerge and Spitter spit) and sounds (idle, aggro, attack, hurt, death), then replace every `rbxassetid://0` in `MonsterRosterConfig`.
- [ ] Studio play-test: Brute knock-back strength and direction, with no flinging out of the map.
- [ ] Studio play-test: Spitter acid (line of sight, glob hit, puddle damage over time, puddle cleanup).
- [ ] Studio play-test: Crawler hiding under tagged `CarCover` cars, and whether the ambush reads fairly.
- [ ] Play-test the loot drops and the feel of the time to kill.

## Wastes monsters (zone 4)

> `Wastes_Broodmother` (task 12 boss) is deliberately separate: it is in the balance and AI configs only, not in SpawnConfig or the roster, and never gets the night buff. The night buff applies only to roster Wastes monsters.

Same pattern as zones 1-3: stats in `CombatBalanceConfig`, `MonsterAiConfig`, `SpawnConfig`; assets, specials, `nightBuff` and loot in `MonsterRosterConfig`; logic in `Shared/MonsterRoster.luau`. Spec: `tests/WastesRoster.spec.luau`. Asset ids are placeholders (`rbxassetid://0`).

| Monster | Spawns | HP / armour | Chase | Attack | Special | Night buff (hp / dmg / speed) | Pistol / Rifle / LMG shots to kill |
|---|---|---|---|---|---|---|---|
| Ghoul | all phases | 200 / Medium | 16 | 20 | basic | 1.3 / 1.25 / 1.1 | 131 / 10 / 11 |
| Stalker | all phases | 350 / Heavy | 24 | 30 | Invisible until a player is within 14 studs or for 3 s after it attacks or is hurt; first hit from hidden does x2 | 1.35 / 1.3 / 1.15 | 260 / 20 / 22 |
| Howler | all phases | 180 / Medium | 14 | 14 | On starting a chase it calls 2 Ghouls or Hounds within 45 studs; cooldown 20 s, max 4 alive per Howler, never past `MAX_PER_PLAYER` / `MAX_PER_SERVER` | 1.3 / 1.25 / 1.1 | 112 / 9 / 10 |
| Mutant Hound | all phases | 150 / Medium | 26 (34 vs a seated target) | 18 | Prefers a player in a vehicle seat (within 60 studs) over a nearer one on foot | 1.3 / 1.25 / 1.12 | 93 / 7 / 8 |
| Night Wraith | dusk and night only | 450 / Heavy | 22 | 38 | Night-only variant (despawns at dawn) | 1.25 / 1.2 / 1.1 | 358 / 27 / 30 |

- **Night:** `MonsterRoster.phaseStats(id, phase)` gives base stats in every phase except `"night"`, where `nightBuff` multiplies hp, damage and speed. The spawner sets attribute `NightBuffed` on phase change (hp keeps its ratio); `MonsterAiService` reads it for speed and damage.
- **Weapons:** all Wastes monsters have Medium or Heavy armour. A Common Pistol (penetration 1) does about 8% of raw damage (at most 10%, checked by spec). A Rare Rifle (3) and Epic LMG (4) get through. Pistol shots in the table are theoretical. Every loot table has a Rare or Epic weapon (Rifle, Sniper or LMG); `validate()` enforces it.
- **API:** `phaseStats`, `damageFraction`, `stalkerHidden`, `revealUntil`, `ambushMultiplier`, `howlerCall`, `houndPickTarget`, `houndChaseSpeed`.
- **Tests:** 9 new tests; two older MonsterSpawner tests were updated because the Stalker now spawns by day and `Wastes_Wraith` is the night-only variant. Run on the Luau VM only. The service code (cloak, howl spawns, hound targeting, night buff) was compiled, **not executed**.

### [HUMAN] checklist
- [ ] Make or upload meshes, animations (incl. Stalker cloak/reveal, Howler howl) and sounds, then replace the `rbxassetid://0` values. Templates go in `ServerStorage/MonsterTemplates/<Ghoul|Stalker|Howler|MutantHound|Wraith>`.
- [ ] Studio: Stalker turns invisible far away, shows within 14 studs and after attacking, and the ambush hit feels fair.
- [ ] Studio: Howler calls reinforcements near it, respects the 20 s cooldown, and the 8 and 80 caps hold with several players.
- [ ] Studio: Hounds go for a player in a car or bike and keep pace with it; check that 34 studs/s is right against your vehicle speeds.
- [ ] Studio: at night all Wastes monsters get tougher, the Wraith appears only at dusk/night, and day play is survivable with Rare weapons.
- [ ] Tune hp, damage and drop chances by feel. Pistol-only play is intended to be hopeless here (about 100+ shots).

## Dead Zone elites (zone 5)

Same pattern as the Wastes. Stats in `CombatBalanceConfig`, `MonsterAiConfig`, `SpawnConfig`; assets, specials and loot in `MonsterRosterConfig` (placeholder `rbxassetid://0`); logic in `Shared/MonsterRoster.luau` and `Shared/MonsterDamage.luau`. Spec: `tests/DeadZoneRoster.spec.luau`. No night buff. All three elites spawn in every phase. `Gate_Warden` is unchanged.

| Monster | HP / armour | Chase | Attack | Rule |
|---|---|---|---|---|
| Juggernaut | 9000 / Elite, resistance 0 | 14 | 70 + knockback 55 | Legendary does at most 10% of raw, Super 100%. **Back hit x2.5**, **vehicle ram x3** (a ram ignores the armour penalty). |
| Wraith | 2400 / Elite, resistance 0.2 | 24 | 45 | `energyOnly`: **0 damage unless ammoType is EnergyCells** (Tesla, Plasma, Daybreaker). Railgun, Minigun and vehicles do 0. Blinks behind its target (6 s cooldown, 15-60 studs). |
| Hive Mother | 5000 / Elite, resistance 0.3 | 11 | 40 | While hunting it spawns 3 Hivelings every 12 s, max 8 alive per mother, never past `MAX_PER_PLAYER` / `MAX_PER_SERVER`. Back hit x1.5. |
| Hiveling | 45 / Light | 24 | 10 | Minion. SpawnConfig weight 0 (never natural). |

- **Loot:** every elite drops EnergyCells and a Legendary weapon (Flamethrower or Grenade Launcher); `validate()` enforces it.
- **API:** `MonsterDamage.apply(raw, weapon, profile, hit?)` with `hit = { back?, ram? }`, `isBackHit`, `ramRaw`, `ram`; `MonsterRoster.hiveSpawn`, `teleportPlan`. Vehicles: `WeaponService.ramMonster(driver, model, speed)` exists but no vehicle code in this repo calls it yet.
- **Pure rules (`Shared/EliteRules.luau`):** Juggernaut `plateHp` 3000 (config): front hits and rams drain the plate pool first, back hits bypass it and take x2.5, rams x3. `EliteRules.damage` is the NPC damage path used by `WeaponService` (pool kept in the `PlateHp` model attribute). Wraith: `hurtsWraith` = EnergyCells ammo or a `UV_WEAPON_IDS` weapon (Daybreaker); `blink` clamps the landing to `teleportMaxDistance`. Hive Mother: `hiveSpawn` (cooldown, `maxLive`, spawner caps) and `timeToKill` (solo estimate incl. broods; a Legendary rifle needs about 6 min on a Juggernaut, a Plasma Cannon about 50 s). Spec: `tests/DeadZoneElites.spec.luau` (9 tests).
- **Tests:** 10 new tests in `DeadZoneRoster.spec.luau`; older specs now filter DeadZone checks to Elites and skip the Wraith for non-energy supers. Run on the Luau VM only. The service code (back-hit detection, Hive Mother spawning, Wraith blink, ram) was compiled, **not executed**.

### [HUMAN] checklist
- [ ] Studio: Juggernaut front hits chip the `PlateHp` attribute to 0 before hp drops; back hits leave it untouched; plates do not refill (decide if they should).
- [ ] Studio: Wraith blink never exceeds 60 studs and never lands inside walls or the void; Daybreaker hurts it.
- [ ] Studio: Hive Mother brood respects 12 s cooldown / 8 live with 1 and with 4 players.
- [ ] Art, animations (slam, blink, spawn) and sounds; templates in `ServerStorage/MonsterTemplates/<Juggernaut|DeadZoneWraith|HiveMother|Hiveling>`. Replace `rbxassetid://0`.
- [ ] Studio: dummy with `MonsterId = DeadZone_Wraith`: a Rifle and a Railgun do nothing, Tesla/Plasma/Daybreaker hurt it.
- [ ] Studio: shooting the Juggernaut from behind hurts clearly more; check the `PrimaryPart` faces forward so `LookVector` is the front.
- [ ] Studio: Hive Mother broods stop at 8 alive and resume as you kill them; Hivelings follow the owner's despawn rules.
- [ ] Studio: Wraith blink lands on solid ground and is not unfair at close range.
- [ ] Wire your vehicles to `WeaponService.ramMonster` (with a per-vehicle hit cooldown) and tune `RAM_*` in `CombatBalanceConfig`.
- [ ] Tune hp, damage and drop chances by feel; a squad with one Plasma Cannon should need minutes, not seconds.

## Final boss: The Warden (Gate)
Id `Gate_Warden` (unchanged; hp 6000 / resistance 0.6 / Elite in `CombatBalanceConfig`, movement and attack in `MonsterAiConfig`). Tuning in `Configs/Monsters/WardenConfig.luau`, pure rules in `Shared/Warden.luau`, Roblox side in `Systems/WardenService.luau` (started from `Main.server.luau`), HUD in `StarterPlayerScripts/UI/BossHud.client.luau`, spec `tests/Warden.spec.luau`.

- **Arena:** `MapBuilder.buildWardenArena` makes `Map.GateArena (EntryTrigger, EntryBarriers close during the fight, open on reset or win)` in the Dead Zone before the gate (centre x=1650): floor marker, ring wall with four entrances, six cover pillars. The Warden stands there, dormant (takes no damage) until a player is within `TRIGGER_RADIUS`.
- **HP scaling:** `maxHp = base * (1 + 0.75 * (n - 1))`, n = players in the arena when the fight starts, capped at `MAX_SCALED_PLAYERS` (6). Plates scale the same way (2500 per player). Not rescaled when players join later.

| Players | Max hp | Plate pool |
|---|---|---|
| 1 | 6000 | 2500 |
| 2 | 10500 | 5000 |
| 3 | 15000 | 7500 |
| 4 | 19500 | 10000 |
| 5 | 24000 | 12500 |
| 6+ | 28500 (cap) | 15000 (cap) |

- **Phase 1 (hp > 66%):** armour plates. Only `Super` tier weapons hurt it; anything else does 0 to plates and hp. Plates drain first, overflow reaches hp.
- **Phase 2 (66-33%):** summons `SUMMON_PER_WAVE` Dead Zone elites (Juggernaut, Wraith, Hive Mother; never Hivelings) every 25 s, never over `SpawnConfig.MAX_PER_PLAYER` / `MAX_PER_SERVER` or `SUMMON_MAX_LIVE`. Normal damage rules apply (Elite armour, resistance 0.6).
- **Phase 3 (< 33%):** enrage, damage x1.5 and speed x1.4 (model attributes `EnrageDamage` / `EnrageSpeed`, read by `MonsterAiService`). No more summons (`SUMMON_IN_PHASE3`), existing ones are kept.
- **Win:** hp 0 clears summons, opens the gate (`GateDoor` stops colliding), sets `Workspace.WardenDefeated`, fires `GameWon("WardenDefeated")` to all; a player who then touches `GateTrigger` gets `GameWon("Escaped")` and the player attribute `Escaped`. If nobody is in the arena for 20 s the fight resets.
- **Controls per platform:**

| | PC | Gamepad | Mobile |
|---|---|---|---|
| Ride / passenger | E on prompt | X on prompt | tap prompt |
| Drive | W/S throttle, A/D steer | left stick | thumbstick |
| Exit | F (or jump) | ButtonB | on-screen Exit button |

- **API:** `VehicleService.start()` (called from `Main.server.luau`); pure rules in `BikeMath` (`validate`, `seatFor`, crash/ram helpers); config in `BikeConfig` (`Bicycle`, `Motorbike`, `SPAWNS`, `DEFAULT_CAR`). Server calls `WeaponService.ramMonster(driver, monster, speed)`.
- **Remotes:** `BossState` (server -> all clients, every 0.25 s while fighting: `{ active, shown, name, hp, maxHp, plates, plateHp, maxPlates, phase }`, `{ active = false, shown = false }` hides the bar) and `GameWon` (`reason: "WardenDefeated" | "Escaped"`).
- **API (`Shared/Warden`, pure):** `scaledHp(players)`, `platePool(players)`, `phaseFor(hp, maxHp)` -> 1/2/3, `applyHit(raw, weaponConfig, state)` (state `{hp, maxHp, plates}`, mutated, returns hp damage), `summonPlan(phase, state, counts, now, rand?)` -> elite ids, `enrageStats(phase, base)` -> `{damage, speed}`, `inArena(pos)`, `isVictory(hp)`. Roblox side: `WardenService.start()`, `WardenService.hit(...)`.
- Weapon hits and vehicle rams on the Warden go through `WardenService.hit` (called from `WeaponService`).

**[HUMAN] Studio play-test checklist** (not verifiable on this machine):
- [ ] Rojo sync, Play: `Map.GateArena (EntryTrigger, EntryBarriers close during the fight, open on reset or win)` exists, a block-rig `Gate_Warden` stands in it, no Output errors; `BossState` and `GameWon` remotes exist.
- [ ] Arena layout: entrances, six pillars give usable cover, barriers close on fight start and open on reset/win.
- [ ] Walk in: the bar appears with phase text; shooting from outside the radius does nothing.
- [ ] Phase 1: Rifle/Legendary shots show 0 and no plate loss; a Super weapon (e.g. Plasma Cannon) drains the plate bar, then hp.
- [ ] Phase 2 at 66% hp: elites appear around it every 25 s, count stays within the caps; Phase 3 at 33%: it visibly speeds up and hits harder.
- [ ] Kill it: banner, gate door goes see-through and passable, walking into the gate shows "YOU ESCAPED THE CITY".
- [ ] HUD: top-centre bar, phase label, plate bar in P1 only, orange-red in P3, hidden outside the fight; victory screen layout.
- [ ] Multiplayer scaling, 1, 2 and 4 players: bar max hp matches `scaledHp`. Leave the arena for 20 s mid-fight: it resets.
- [ ] Art/audio: replace the block rig with `ServerStorage/MonsterTemplates/Warden`; tune hp, plates, summon interval, enrage numbers and arena size.

## Vehicles: bikes
`Bicycle` (1 seat) and `Motorbike` (2 seats). Data in `Configs/Vehicles/BikeConfig.luau`, pure rules in `Shared/BikeMath.luau` (validation, motor/steer targets, crash, ram cooldown, seats), Roblox side in `Systems/VehicleService.luau` (started from `Main.server.luau`), client in `StarterPlayerScripts/Input/BikeController.client.luau`, spec `tests/Bikes.spec.luau` (16 tests, real Luau VM).

| | maxSpeed | hp | seats |
|---|---|---|---|
| Bicycle | 38 | 60 | 1 |
| Motorbike | 95 | 150 | 2 |
| `DEFAULT_CAR` (reference only, no car system yet) | 70 | 400 |

- **Chassis (own build, no toolbox kit, no BodyVelocity/BodyGyro):** `Frame` -> `RearWheel` by a `HingeConstraint` Motor; `Frame` -> `Fork` by a `HingeConstraint` Servo about Y (steering, lock shrinks with speed); `Fork` -> `FrontWheel` by a free hinge; an `AlignOrientation` (PrimaryAxisParallel) keeps the frame upright while yaw stays free. Wheels are Cylinders with the axle on X. Bike faces -Z.
- **Input:** the driver sits in a `VehicleSeat` (HeadsUpDisplay off) that only supplies `ThrottleFloat`/`SteerFloat`; Roblox default controls feed it (WASD/arrows, gamepad stick, touch thumbstick). The server turns that into a motor target speed and servo angle each tick. The driver owns the physics (`SetNetworkOwner`).
- **Enter:** `Ride` ProximityPrompt (E / gamepad X / tap) and, on the Motorbike, `Ride as passenger`. The server re-checks distance, seat free, player alive and not already seated. Prompts hide while the seat is taken.
- **Exit:** F, gamepad ButtonB, on-screen Exit button on touch, or jump. Client fires `RequestExitVehicle`; the server unseats and places the player beside the bike. HUD (speed, seat, bike hp, hint) comes from `VehicleState`.
- **Crash:** a speed drop of 28 studs/s or more in one tick ejects everyone, damages riders through `HealthService.damage(..., "BikeCrash")` and the bike. Flipped for 3 s: riders ejected, bike stood up. hp 0: explosion, model removed, respawns at its spawn after 20 s. Empty bikes away from spawn go home after 90 s.
- **Ramming:** the frame's `Touched` calls `WeaponService.ramMonster(driver, monster, speed)` with a 1.2 s cooldown per monster per bike; the bike takes 5% of the damage dealt. Below `RAM_MIN_SPEED` (25) it does nothing, so the Bicycle (38) rams weakly, the Motorbike hard. Dead Zone armour and the Warden follow the existing ram rules.
- **Spawns:** `BikeConfig.SPAWNS`: Bicycles in Downtown and Suburbs, Motorbikes in Industrial and Wastes.
- **Remotes:** `VehicleState` (server -> rider: `{active, kind, seat, speed, maxSpeed, hp, maxHp}` or `{active=false}`), `RequestExitVehicle` (client -> server, no arguments).

**[HUMAN] Studio checklist** (nothing here was run in Studio):
- [ ] Rojo sync, Play: four bikes appear, no Output errors, `VehicleState` / `RequestExitVehicle` exist.
- [ ] Wheels roll the right way: W drives forward (-Z). If it goes backward flip `BikeMath.FORWARD_SIGN`.
- [ ] The bike stays upright and steers. If it falls over or won't turn, check the `AlignOrientation` axis (`PrimaryAxis` in OneAttachment mode) and tune `Responsiveness`, `MaxTorque`, wheel friction and `motorTorque`.
- [ ] Ride prompt works with E, gamepad X and touch; passenger prompt on the Motorbike only; two players on one bike.
- [ ] Exit with F, ButtonB, touch Exit button and jump; player lands beside the bike, HUD hides.
- [ ] Drive into a wall: eject, rider damage, bike damage; drive into a monster at speed: it takes ram damage once per 1.2 s.
- [ ] Destroy a bike: respawn after 20 s; flip it: righted after 3 s; abandon it: it goes home.
- [ ] Hound chase: Hound `vehicleChaseSpeed` is 34; the Bicycle (38) barely outruns it and the Motorbike (95) clearly does. Check it feels fair, and that a seated rider is chased at the vehicle speed.
- [ ] Passenger: on the Motorbike a second player boards, is carried, ejected on crash, and can exit alone.
- [ ] Mobile and console devices: thumbstick/stick control feel, button sizes.
- [ ] Art, sounds, tune speeds, hp, crash and ram numbers. Bikes are block placeholders.

## Vehicles: cars and trucks
`Car` and `ArmouredTruck`, both with 4 seats (seat 1 driver in a `VehicleSeat`, seats 2-4 passengers in `Seat`s). Data in `Configs/Vehicles/CarConfig.luau`, pure rules in `Shared/CarMath.luau` (no Roblox APIs), Roblox side in `ServerScriptService/Systems/CarService.luau` (started from `Main.server.luau`), HUD in `Input/BikeController.client.luau`, spec `tests/Cars.spec.luau` (24 tests, real Luau VM).

### Configs
| | maxSpeed | hp | seats | ramMultiplier | ram self-damage reduction | tank / burn per s |
|---|---|---|---|---|---|---|
| Car | 70 | 400 | 4 | 1 | 0 | 100 / 1.5 |
| ArmouredTruck | 48 | 1400 | 4 | 2.5 | 80% | 160 / 3 |

Shared constants (`CarConfig`): `RAM_COOLDOWN`, `RAM_SELF_DAMAGE`, `MONSTER_DAMAGE_FACTOR` (0.6), `OCCUPANT_DAMAGE_FACTOR` (0), `EXPLODE_RADIUS` (28), `EXPLODE_DAMAGE` (120), `EXPLODE_EDGE_FRACTION` (0.25), `RESPAWN_SECONDS` (30), `ABANDON_SECONDS`. `CarConfig.SPAWNS` places Cars in Suburbs/Industrial and trucks in Industrial/Wastes. `CarMath.validateAll()` must return `{}`.

### API
- `CarMath`: `validate`, `validateAll`, `fuelEnabled`, `fullTank`, `burnFuel(fuel, throttle, cfg, dt)`, `targetSpeed(current, throttle, cfg, dt, fuel)`, `steerAngle`, `motorAngularVelocity`, `seatNames`, `freeSeat`, `canShootFromSeat`, `seatNameFromPart`, `canShootFromPart`, `canEnter`, `applyDamage`, `monsterDamage`, `occupantDamage`, `ramDamage`, `ramSelfDamage`, `ramReady`, `explosionDamage(distance)`, `isFlipped`.
- `CarService`: `start()`, `spawnCar(kind, cframe)`, `damageCar(car, amount)`.
- `MonsterAiService.setVehicleHitHandler(fn)`: `CarService.start` registers it (hook avoids a circular require).
- Remotes: `VehicleState` (server -> occupant: `active, kind, seat, speed, maxSpeed, hp, maxHp, fuel, maxFuel, fuelEnabled, canShoot`) and `RequestExitVehicle`. Model attributes: `CarKind`, `Hp`, `MaxHp`, `Fuel`, `MaxFuel`.

### Fuel (optional)
Each kind has `fuel = {enabled, tankSize, burnPerSecond}`. Burn is `burnPerSecond * |throttle| * dt`. With fuel enabled and an empty tank, `targetSpeed` is 0 (the vehicle coasts to a stop). Set `fuel.enabled = false` and fuel is never burnt and never stops the vehicle. Both are asserted in `Cars.spec`.

### Network ownership rule
When the driver seat gets an occupant, `CarService` calls `body:SetNetworkOwner(driver)`, so the driver simulates the physics locally. When the seat empties (exit, death, eject, explosion) it calls `body:SetNetworkOwner(nil)` (server owned). Passengers never own the vehicle.

### Monster damage and explosions
- A melee monster hitting a player seated in a car damages the vehicle by `CarMath.monsterDamage` (attack x 0.6). The player takes `CarMath.occupantDamage` (attack x 0 by default). Spitter acid still hits the player directly.
- Ramming: the body's `Touched` calls `WeaponService.ramMonster(driver, monster, speed * ramMultiplier)`, once per `RAM_COOLDOWN` per monster, ignored below `RAM_MIN_SPEED`. The vehicle takes `ramSelfDamage` back (truck 80% less).
- At 0 hp: everyone is ejected, a real `Explosion` goes off, and splash damage uses `CarMath.explosionDamage` (full at the centre, 25% at the edge, 0 outside) through `HealthService` for players and `TakeDamage` for monsters. The vehicle respawns after 30 s.
- Window shooting: `WeaponService.onFire` allows a seated player to fire only from a passenger seat; the driver is refused before ammo is spent. Server raycasts ignore the shooter's own vehicle.

### Tests
`node output/luau_run.mjs /tmp/lw "$PWD" <specs...>` runs them on the real Luau VM; the output is in `output/test-run.txt`. See `output/SUMMARY-task17.md`.

### [HUMAN] Studio play-test checklist (nothing here was run in Studio)
- [ ] Rojo sync, Play: cars and trucks appear at their spawns, no Output errors.
- [ ] Driving feel: W drives forward (flip `CarMath` forward sign if not), steering lock shrinks with speed, no flipping on turns. Tune `motorTorque`, `acceleration`, wheel friction. Truck feels slow and heavy, Car balanced.
- [ ] Four players fit: driver on Drive prompt, three on Passenger prompts; exit with F / ButtonB / touch / jump.
- [ ] Fuel: the HUD bar drops while driving, an empty tank stops the vehicle; with `fuel.enabled = false` it never drops.
- [ ] Truck ramming: ram a monster at speed. The truck hits harder than the Car and loses little hp; under `RAM_MIN_SPEED` nothing happens.
- [ ] Monster hits: monsters attacking a seated player lower the vehicle hp, not the player's.
- [ ] Explosion: destroy a vehicle; occupants are ejected, nearby players and monsters take falloff damage, the vehicle respawns after 30 s.
- [ ] Network ownership, 2-player test: the driver sees smooth physics; the second player's view stays smooth as a passenger. Check in Output/`GetNetworkOwner()` that the driver owns the body when seated and it is server owned (nil) after exit, and that ownership hands over when a new driver sits.
- [ ] Window shooting: a passenger can fire at monsters, bullets don't hit the own vehicle, the driver can't fire.
- [ ] Hound/monster chase at vehicle speed, flip recovery, abandoned vehicle goes home.
- [ ] Art, sounds, tune hp/speed/fuel numbers. Vehicles are block placeholders.

## Vehicle spawns, keys and fuel
All world vehicles come from `Configs/Vehicles/VehicleSpawnConfig.luau` via `Systems/VehicleSpawnerService.luau` (started last in `Main.server.luau`, `start()` is idempotent). `VehicleService`/`CarService` no longer spawn anything themselves. Pure rules: `Shared/VehicleSpawnRules.luau`; spec `tests/VehicleSpawn.spec.luau`.

- **Spawns:** each zone has slots and a weighted table (outer zones: better/tougher kinds; the Gate has none). `MAX_VEHICLES_PER_SERVER` (24) is checked against live bikes + cars before every spawn.
- **Abandoned / destroyed:** every `RESPAWN_CHECK_INTERVAL` s a vehicle empty for `ABANDON_SECONDS` with no player within `ABANDON_MIN_PLAYER_DIST` is despawned (no explosion). A destroyed vehicle also frees its slot (the old per-service respawn and teleport-home are gone). Free slots refill with a fresh roll after `RESPAWN_DELAY`.
- **Keys:** a locked vehicle has the model attribute `RequiredKey = <id>`. `Systems/VehicleAccess.luau` refuses the Ride/Drive/Passenger prompts without the player attribute `Key_<id>` (notice via `SuperWeaponNotice`) and stands up anyone who sits some other way (walking into a seat). Keys are yellow pickups at random House/Garage spots; the prompt checks alive, not downed, in range (as `SuperWeaponService`).
- **Fuel:** red jerry cans refuel the car the player sits in or stands next to (14 studs), clamped to `tankSize`, then vanish and return after `FUEL_PICKUP.respawnSeconds`. Bikes use no fuel.

### [HUMAN] Studio checklist
- [ ] Play: vehicles appear in every zone ring except the Gate, never more than 24 (`#CollectionService:GetTagged("Car")` + `"Bike"`).
- [ ] A locked vehicle (attribute `RequiredKey`): prompt and walking into the seat both refuse without the key, with a notice; after taking the key pickup it works.
- [ ] Key and jerry-can spots sit inside real houses/garages (not in walls/underground); move the x/z in the config if not.
- [ ] Leave a vehicle > 2 min away from all players: it disappears and another spawns in a free slot after ~30 s. Blow one up: same.
- [ ] Jerry can: fills a half-empty car, a full tank is refused, fuel never exceeds `MaxFuel`; the can respawns.

## Inventory and hotbar

Limited slots force a choice about what to carry. The server owns the state; the client only displays it and sends requests.

**Config** (`Configs/Inventory/InventoryConfig.luau`): `HOTBAR_SLOTS = 4` (weapons only), `BACKPACK_SLOTS = 8` (ammo, healing items, crafting parts), and a max stack size per ammo id, healing item and part (anything else stacks to 1).

**Rules** (`Shared/InventoryRules.luau`, pure, no Roblox globals, tested in `tests/Inventory.spec.luau`): `canAdd`/`add`, `swapIn`, `move`, `drop`, `consume`, count helpers and `ammoLabel(mag, reserve)`. A weapon added to a full hotbar returns `status = "full"` with a `swapSlot` and changes nothing; `swapIn` then replaces it and returns the displaced weapon. Items stack up to the max and return `partial`/`full` when the backpack is out of room. Tier colours come from `WeaponTiers.colorOf`.

**Server** (`Systems/InventoryService.luau`): `LootService` and `SuperWeaponService` grant weapons/items only through `addWeapon`/`addItem`; a Tool that reaches a Backpack without a hotbar slot is destroyed. The backpack is mirrored into `Item_<Name>`, `Ammo_<id>` and `Part_<name>` attributes so HealthService and SuperWeaponService keep working. A full hotbar refuses the pickup or swaps with the held weapon (the old one drops as a pickup); `LootService.start()` runs a 0.5 s loop (`refreshPromptText`) that sets the weapon pickup prompt ActionText to "Swap" when the nearest player (within 40 studs) has a full hotbar, otherwise "Take". The loop is Roblox-only and has not been run.

**Remotes:** `EquipSlot(slot)`, `MoveSlot(area, from, to)`, `DropSlot(area, slot, qty?)` (client -> server, type-checked, one per 0.15 s per player per remote) and `InventoryChanged(snapshot)` (server -> client).

**HUD** (`StarterPlayerScripts/UI/InventoryHud.client.luau`): disables the CoreGui Backpack; tier-coloured hotbar slots with the equipped one outlined; backpack panel (Tab or on-screen "Bag" button) with stack counts and Drop buttons; the single ammo counter (name, mag / reserve, "Carried N"). `WeaponController` publishes `HudWeaponId`, `HudMag`, `HudReserve`, `HudReloading` as client attributes for it.

**Mobile layout:** all sizes are Scale with `UIAspectRatioConstraint`s; the only pixel values are `UISizeConstraint` minimums of 44 px for tap targets. The hotbar sits bottom-centre between the thumbstick and jump button, the Bag button on the right edge. Nothing needs hover or a keyboard (keys 1-3 and Tab are extras).

### [HUMAN] Studio checklist (none of this has run in Roblox)
- [ ] `rojo serve`, Play: the default Roblox backpack bar is gone and the custom hotbar shows.
- [ ] Pick up weapons: slots fill 1-4 in tier colours; a 5th pickup shows "Swap", swaps, and the old weapon appears on the ground.
- [ ] Keys 1-3 / click equip a slot (4 and 5 heal); the equipped slot is outlined and the Tool is in hand.
- [ ] Tab and the Bag button open/close the panel; Drop works on backpack and hotbar slots; items stack to their max.
- [ ] Ammo counter shows mag / reserve and Carried; fire and reload update it; there is no second ammo label.
- [ ] Loot a crate with a full backpack: the overflow drops at your feet, nothing is lost. Die and respawn: hotbar weapons return.
- [ ] Healing items and super weapon crafting still work (attributes mirror the backpack).
- [ ] Device emulator (Test > Device) with a phone (e.g. iPhone SE, Pixel) and a tablet, portrait and landscape: nothing overlaps the thumbstick or jump button, slots and buttons are comfortable to tap (>= 44 px), the panel fits the screen.
- [ ] On a real phone: tap to equip, Bag opens, Drop works, no hover or keyboard needed.
- [ ] Two players: each sees only their own inventory; spamming the remotes does not lag the server.

## Zone gates and escape-room puzzles

Each zone boundary has one barrier. A gate is only passable after its puzzle is solved; the zone behind it is enforced on the server, so walking, driving or riding a bike through the hologram does not help.

| Gate | Boundary | Kind | Puzzle | Opens for |
|---|---|---|---|---|
| DowntownSuburbs "Police Checkpoint" | Downtown / Suburbs (z = -300) | Keycard | take `PoliceKeycard` from the police station locker (120, -90), swipe at the reader | that player |
| SuburbsIndustrial "Suburb Lockdown Gate" | Suburbs / Industrial (z = 700) | Code | 4 notes `CodeNote_1..4` in Suburbs houses each show one digit (random code per server start); type the code on the keypad | that player |
| IndustrialWastes "Industrial Blast Door" | Industrial / Wastes (z = 1100) | Power | collect 3 `Part_Fuse_n` (900,300), (600,850), (300,-900), insert them at the fuse panel, then throw the `GridSubstation` main switch (850, -850); switch before all fuses = no power | everyone (`GateOpen_IndustrialWastes`) |
| WastesDeadZone "Collapsed Bridge" | Wastes / DeadZone (z = -1500) | Bridge | take `ControlRoomKey` (-400, -1250), hold the `BridgeControlRoom` lever (400, -1300) for 5 s (server re-checks); locked until the power gate is open: the deck lowers | everyone (`GateOpen_WastesDeadZone`) |

- **Data:** `Configs/Zones/ZoneGatesConfig.luau` (exactly 4 gates, range 14, rate 0.5 s, 5 wrong codes -> 15 s lockout, push-back margin 20). **Pure rules:** `Shared/GateRules.luau` (`validate`, `isValidCode`, `codeMatches`, `noteText`, `canInteract`, `codeAttempt`, `checkZone`, `highestAllowedZone`, `pushBack`). **Service:** `Systems/ZoneGateService.luau`, started from `Main.server.luau`. **UI:** `UI/GateKeypad.client.luau` (display and input only); messages reuse the `SuperWeaponNotice` HUD.
- **Remotes:** `OpenGateKeypad` (server to client), `SubmitGateCode` (client to server, 4-digit string only), `SuperWeaponNotice` for hints. Workspace attributes `GateOpen_<id>` for world gates; per-player `Gate_<id>` and `Key_<Name>`.
- **Bunkers:** the existing super weapon bunkers (Railgun, Minigun, Tesla) are the super-weapon puzzles; this task did not change them.
- **State:** items are player attributes `Key_<Name>` (same pattern as the super weapon keycards; they do not clash with `SuperWeaponSources.KEYS`); Player-scope gates set `Gate_<GateId>`; World-scope gates are server memory (not saved yet).
- **Enforcement:** `ZoneService.ZoneChanged:Connect(...)` in `ZoneGateService.start()` calls `enforce`, which re-reads the zone from the character's position, and if a closed gate lies between the centre and that zone puts the player back on the same ray inside the highest allowed ring. A seated player moves with their vehicle (`PivotTo`, velocities zeroed; Car/Bike tagged model), otherwise they are stood up and teleported.
- **Poll enforcement:** `ZoneGateService.start()` also runs a loop every `ZoneService.CHECK_INTERVAL` (0.35 s) that calls `enforce` for every living player, zone change or not, so a player pushed back who re-crosses is caught on the next poll. The lock notice is rate-limited to once per 2 s per player (cleared on `PlayerRemoving`). The push-back target falls back to the ring position if `lastSafe` is not in an allowed zone. `tests/ZoneGates.spec.luau` checks that a point past each boundary is locked and the push-back lands at least `PUSHBACK_MARGIN` inside it.
- **Server checks:** every prompt and `SubmitGateCode` check alive, not `Downed`, distance to the control (<= 14) and a 0.5 s rate limit. `SubmitGateCode(gateId, code)` drops anything that is not a string of exactly 4 ASCII digits before touching state. Wrong codes are counted per player and gate.
- **Super weapon bunkers** (`SuperWeaponService`, `SuperWeaponSources`) are unchanged: Railgun needs `WastesKeycard`, Minigun `FoundryKeycard`, Tesla the breaker order. The Wastes/Industrial bunkers sit behind these gates by zone, so they are reached in order.
- **Known limits:** `ZoneGatesConfig` lives in ReplicatedStorage, so a cheater can read the code (move it to ServerStorage before launch). Player-scope barriers are a non-colliding hologram; only the zone push-back stops the player (a short flicker inside the zone is possible, one `CHECK_INTERVAL` = 0.35 s). Gate progress is not saved. Spawn/respawn is in Downtown so gates never trap a player.
- **Tests:** `tests/ZoneGates.spec.luau` (25 tests; 291 PASS over 20 specs); `node output/luau_run.mjs /tmp/lw "$PWD" <specs>`; results in `output/test-run.txt`.

### [HUMAN] Studio checklist (none of this has run in Roblox)
- [ ] Rojo sync, Play: `workspace.Map.ZoneGates` has 4 barriers, 4 controls, 3 key pickups and 4 notes; nothing floats or sits in a wall (move x/z in `ZoneGatesConfig`).
- [ ] Walk into Suburbs without the keycard: you are put back with the hint. Take the keycard, swipe, walk through. A second player still needs their own keycard.
- [ ] Hold forward against a locked gate for 10+ s on foot, in a car and on a bike: you never get through (pushed back every poll, notice not spammed).
- [ ] Drive a car and ride a bike into a locked zone: vehicle and passengers are moved back, no flipping or stuck seat.
- [ ] Keypad: opens from the prompt, digits only, closes. Wrong codes say "Wrong code", the 5th locks it for 15 s. Exploit try: `SubmitGateCode:FireServer("x", 12)` / `"12345"` / from far away / while downed does nothing.
- [ ] Substation: switch without the fuse shows the hint; with the fuse the blast door opens for all players; bridge deck lowers and can be driven over.
- [ ] Mobile keypad tap targets >= 44 px, fits phone portrait.
- [ ] Art: real checkpoint, keypad, substation room, control room, bridge model; barrier heights across the whole ring road width.

## Safehouses and checkpoints

One safehouse per zone (Downtown, Suburbs, Industrial, Wastes, DeadZone). A safehouse **is** the existing `Map.Checkpoints/Checkpoint_<Zone>` marker, so there is still only one respawn system (`HealthService`). Safehouses give a respawn point, a monster-free circle, a per-player stash and a Scrap trader (all 5).

- **Data:** `Configs/Zones/SafehouseConfig.luau` (5 houses at x = mid-ring, z = 60, radius 40; `UNLOCK_RADIUS` 18, `INTERACT_RANGE` 22, `RATE_SECONDS` 0.4, `STASH_SLOTS` 16, `SPAWN_MARGIN` 6). **Pure rules:** `Shared/SafehouseRules.luau` (`validate`, `blocksSpawn`, `filterSpawnPoints`, `protects`, `pushOut`, `reached`, `unlock`, `respawnName`, `canUse`, stash and trader helpers). **Service:** `Systems/SafehouseService.luau` (started from `Main.server.luau`). **UI:** `UI/SafehouseHud.client.luau`.
- **Unlock:** a living player within 18 studs of the marker unlocks that house (player attribute `SafehouseUnlocked`, comma list) and `LastCheckpoint` is set to it, also when re-visiting an unlocked one. The old touch handler in `HealthService` was removed, so only one thing sets `LastCheckpoint`.
- **Respawn:** `HealthService.placeAtRespawn` asks `SafehouseRules.respawnName`: `LastCheckpoint` if it is unlocked, else the most recently unlocked house, else `DowntownSpawn`.
- **Monsters:** `MonsterSpawnerService` drops candidate points inside radius + margin (`SafehouseRules.filterSpawnPoints`, plus a check in `spawnMonster` that also covers `spawnAt`). `MonsterAiService` treats a player inside a radius as not alive/not visible (`SafehouseRules.protects`), re-checks before every attack, and pushes a monster that ends up inside back to the edge (`pushOut`). There is no physical wall.
- **Stash / trader:** prompts on `Map.Safehouses/Stash_<Zone>` and `Trader_<Zone>` fire `OpenSafehouse`. Stash is per player, shared by all houses, backpack items only (no weapons), in server memory (not saved). Every house has a trader that sells fixed items for **Scrap** (see "Scrap and the trader" below). Scrap and owned cosmetics are saved; the stash is not.
- **Remotes (all 6 in `NAMES`):** `OpenSafehouse`, `SafehouseNotice` (unlock banner), `StashChanged` (server to client); `StashDeposit(backpackSlot, qty)`, `StashWithdraw(stashSlot, qty)`, `TraderBuy(entryIndex)` (client to server); `ScrapChanged(balance)` (server to client). The server checks: character alive, not Downed, inside an unlocked house (radius + `INTERACT_RANGE`), whole-number slot/qty in range, one request per 0.4 s per player, then what the stash/backpack can hold. Refusal messages reuse `SuperWeaponNotice`.
- **Tests:** `tests/Safehouses.spec.luau` (25 tests); `output/test-run.txt` has all 21 specs on the real Luau VM, 0 failed (the run output has no per-file compile lines, so "every `src` file compiled" is not confirmed). The services and UI were compiled, **not executed**.
- **Scrap and the trader (M1):** all numbers are in `Configs/Economy/ScrapConfig.luau`, all rules in `Shared/ScrapRules.luau`, the wallet in `Systems/ScrapService.luau`. Monsters pay the killer by tier x zone multiplier; the Gate Warden pays split by damage share; loot containers add a ranged amount (`LootService`). The save record has `scrap` (0..`MAX_SCRAP`) and `cosmetics` (known ids only); v1 records migrate to scrap 0. `TraderBuy(entryIndex)` goes through `gate()`, the rate limit and an int 1..50 argument check; the server picks the catalogue entry, takes the price, then grants the item and refunds if delivery fails. Armour plates apply at once; repair kits are plain inventory items (no repair mechanic exists yet). Scrap is never sold for Robux; there are no random rewards or timers.
- **Known limits:** unlocks and stash are lost when the player leaves (saving belongs to the DataStore task); trades are Scrap-only (`ScrapRules.canBuy/applyBuy`); `SafehouseConfig` is readable by clients; the props are greybox parts.

**[HUMAN] Scrap and trader Studio play-test checklist** (not verifiable on this machine; only the pure rules and save maths run on the Luau VM):
- [ ] Kill a weak and a tough monster in Downtown, then the same type further out: the Scrap gained rises with tier and with zone.
- [ ] Open a Crate, Locker, Car and Body: each adds Scrap within its range, and only once per container.
- [ ] In each of the 5 safehouses (DeadZone "Last Light" too) open the trader: name, quantity and price show before buying, and the list matches `ScrapConfig`.
- [ ] Buy each kind (ammo, medkit, armour, weapon, repair kit, cosmetic): Scrap drops by exactly the price; with too little Scrap, a full backpack or an owned cosmetic the server refusal text appears and Scrap is unchanged.
- [ ] Spam the trader prompt: the rate limit refuses extra requests; Scrap never goes below 0.
- [ ] Leave and rejoin (real DataStore, Studio API access on): Scrap and cosmetics persist; an old save loads with Scrap 0.
- [ ] Co-op Gate Warden fight: Scrap is split by damage share.
- [ ] Confirm no Robux prompt, random reward or countdown appears anywhere in the trader.

### [HUMAN] Studio checklist (none of this has run in Roblox)
- [ ] Rojo sync, Play: `workspace.Map.Safehouses` has 5 stash chests and 5 traders next to the green markers, not inside walls or floating.
- [ ] Walk to each marker: "unlocked" notice, `SafehouseUnlocked` and `LastCheckpoint` attributes update. Die: you respawn at the last unlocked one; a fresh player respawns at DowntownSpawn.
- [ ] At night stand inside each circle: no monster spawns in it, none walks in, none hits you; step out and they attack again. Check a ranged Spitter and a Wraith blink near the edge.
- [ ] Stash: open, store a stack, take it back; fill the stash and the backpack, nothing is lost or duplicated. Trade each offer; refused when short of items or the backpack is full.
- [ ] Exploits: fire `StashDeposit/StashWithdraw/TraderBuy` from far away, from a locked house, while downed, with bad/huge/non-number args and spammed: nothing happens.
- [ ] Phone UI: panel fits, rows >= 44 px. Art: real safehouse buildings, lights and a visible boundary.

## Saving progress

Design for the DataStore save (task 23). This section is the contract: what lives in the save record and what is rebuilt on every join. The code (`SaveConfig`, `SaveRules`, `SaveService`) follows it. **Nothing here has run in Roblox Studio and no live DataStore was used.**

A run is one life in the world from join to leave. Progress is what lets a returning player continue where the story left off; loadout is what makes each run a fresh scramble.

| State | Where it lives now | Saved? | Notes |
|---|---|---|---|
| Unlocked safehouses | Player attribute `SafehouseUnlocked` (comma list, `SafehouseService`) | **Persists** | Saved as a list of zone names. Restored before the first respawn, so `SafehouseRules.respawnName` works on join. |
| Last checkpoint | Player attribute `LastCheckpoint` | **Persists** | Only kept if that house is also in the unlocked list; otherwise falls back to the most recently unlocked house, then `DowntownSpawn`. |
| Zone gates opened (player-scope: Police Checkpoint, Suburb Lockdown Gate) | Player attribute `Gate_<id>` | **Persists** | List of gate ids. |
| Zone gates opened (world-scope: Industrial Blast Door, Collapsed Bridge) | Workspace attribute `GateOpen_<id>` and server memory | **Persists per player** | A player who opened or passed it gets `Gate_<id>` on join, which `ZoneGateService.isGateOpen` already honours. The world flag itself is not saved, so a new server starts closed until someone who opened it joins. |
| Zones reached / best zone | Derived from the gates and `ZoneService` | **Persists** | `bestZone` = highest zone index entered (stat, never lowers). Unlocked zones are the gates above; there is no separate zone list. |
| Stash (safehouse chests) | Server memory in `SafehouseService` (16 slots, backpack items only, no weapons) | **Persists** | List of `{id, count}`; validated against `InventoryConfig` stack limits on load. |
| Owned super weapons | Player attributes `Super_<WeaponId>` | **Persists** | List of weapon ids. On join the Tool is re-granted through `InventoryService`/`LootService.makeTool` (a super weapon is never lost: if the hotbar has no free slot it stays owned and saved, but is not held until a slot is free; it is not moved to the stash). |
| Keycards (`Key_<Name>`) and crafting parts (`Part_<Name>`) | Player attributes | **Resets** | One-time pickups for a run. Gates and weapons they unlocked stay unlocked, so the key has no further use. |
| Super weapon puzzle progress (breaker order, boss damage share) | Server memory | **Resets** | |
| Lifetime stats: kills, deaths, escapes, best zone, play time | Not tracked yet (`Escaped` attribute is set by `WardenService`) | **Persists** | Counters only increase; `SaveService` increments them from server events, never from client values. |
| Carried hotbar weapons and backpack (ammo, healing items) | `InventoryService` | **Resets** | Fresh start each join; an escape-room survival run is about what you find. Only the stash and super weapons carry over. |
| Ammo in hand (magazine, reserve, reloading) | `WeaponState`, `Ammo_<id>` attributes | **Resets** | Per join only; death keeps both the magazine and carried ammo (no refill, no loss). |
| Health, armour, downed state | `HealthService` attributes | **Resets** | Join with full health and no armour. |
| Vehicles, fuel, vehicle keys | `CarService`, `VehicleSpawnerService` | **Resets** | Vehicles are world objects respawned by the spawner. |
| Day/night clock | `DayNightService` | **Resets** | Server-wide, not a player property. |
| Monsters, loot containers, boss state | Server | **Resets** | The Warden respawns each server start. |
| Session lock, save version, last save time | Save record only | Persists (internal) | Not game state; used by `SaveService` (see below). |

### Save record (data shape)
One key per player, `Player_<UserId>`, in the store `EscapeTheCityProgress`. One plain table, no Instances:

```lua
{
  version = 2,                       -- SaveConfig.SCHEMA_VERSION (v2 adds scrap + cosmetics)
  lock = { jobId = "...", time = 0 },-- nil when released
  safehouses = { "Suburbs", ... },   -- unlocked safehouse zone names
  lastCheckpoint = "DowntownSpawn",
  gates = { "PoliceCheckpoint", ... },
  stash = { { id = "Bandage", count = 3 }, ... }, -- max 16 slots
  superWeapons = { "<WeaponId>", ... },
  stats = { kills, deaths, escapes, bestZone, playTime },
}
```

Every field is validated and clamped on load by `SaveRules.sanitize`: unknown safehouse, gate, super weapon and item ids are dropped, stash counts are clamped to the stack limit, the stash to 16 slots, and stats to `0..MAX_STAT`. A missing, older, or corrupt record becomes defaults (`migrate` returns `new`, `ok`, `migrated`, `future` or `corrupt`). A record written by a **newer** version loads as a read-only default profile and is never overwritten. Per-run state (hotbar, backpack, ammo, health, armour, keys, vehicles) is not in the record at all.

### Lock and retry behaviour
- All reads and writes use `UpdateAsync` only (never `SetAsync`), so the transform sees the stored record and can refuse to write. The transforms live in `SaveRules` and return `(record or nil, reason)`; `nil` cancels the write.
- **Join:** `acquireLock` takes the lock if it is empty, ours, or stale (older than 30 min); a fresh lock from another `JobId` returns `locked`. If it is still locked after all retries, the player is kicked with a message. Any other load failure means that session never saves, so a failed load cannot overwrite stored progress.
- **Save:** `saveTransform` refuses with `lost lock` unless the stored lock is ours, and with `future version` for newer records. A `lost lock` stops saving for that session and is not retried. Each save refreshes the lock time.
- **Release:** the final save on `PlayerRemoving` clears the lock in the same write; `releaseLock` clears it only if it is ours.
- **Retries:** `withRetry(fn, 5, wait)` waits 1, 2, 4, 8 s (cap 16 s) between tries, then gives up and returns the last error. The in-memory profile is kept and the next autosave (every 120 s) tries again.
- **Shutdown:** `BindToClose` saves every player and waits at most 25 s.
- **Release hooks (stash fix):** `SaveService.registerHook(name, apply, export, release?)` takes an optional 4th argument. `release(player)` runs once per leaving player, **after** the final `save(player, true)` has returned (or right away when no save happens: no session, left while loading, failed load). Services must free per-player data there, not in their own `PlayerRemoving` handler, because Roblox does not guarantee handler order. This fixes a race where `SafehouseService` could clear the stash before `SaveService` exported it, saving an empty stash over the stored one. `SafehouseService` now clears `stashes` only in its release callback, and its export keeps the loaded `profile.stash` if the in-memory stash is missing. Compiled on the Luau VM but **not run in Roblox**; see `output/test-run-stash-fix.txt`.
- Kills, deaths, escapes and best zone are counted on the server only (`SaveService.addStat`, `noteZone`); `playTime` is accumulated by `SaveService`.
- `SaveConfig` and `SaveRules` use no Roblox services, so they run in the Luau test harness (`tests/SaveData.spec.luau`) against a fake `UpdateAsync` store.

### [HUMAN] Studio checklist (none of this has run in Roblox)
- [ ] Use a **test place only** (not the live experience). In Game Settings > Security turn on *Enable Studio Access to API Services*. Turn it off again afterwards.
- [ ] Studio with API access on: unlock a safehouse, open a gate, store a stash item, earn a super weapon, leave and rejoin: all return; hotbar, backpack, health and ammo do not.
- [ ] Join the same account from two servers: the second refuses while the first holds the lock; after the first leaves it works.
- [ ] Shut the server down (`BindToClose`) and confirm the save landed. 
- [ ] Throttling: simulate DataStore errors (API access off, or many rapid saves) and confirm retries with growing waits, then a clear warning, with no data loss and no overwrite of the stored record.
- [ ] Check that a super weapon with a full hotbar stays owned and appears after a slot frees; check kills from splash, pierce and chain hits count.

## HUD
Each HUD element has exactly one owner script (all under `StarterPlayer/StarterPlayerScripts/UI`). `ZoneHud` adds only what was missing; it does not duplicate health, ammo, the clock or the boss bar. Rules (pure, no Roblox services): `Shared/HudRules.luau` (`dangerLevel`, `zoneBanner`, `compassHeading`, `exitHint`); spec `tests/Hud.spec.luau`.

| Element | Script | Source of data | Screen position |
|---|---|---|---|
| Health + armour bars, downed/healing status | `HealthHud` | Humanoid.Health, player attr `Armour`/`Downed` | bottom-left |
| Ammo counter (the only one), weapon name, hotbar | `InventoryHud` | player attrs `HudWeaponId/HudMag/HudReserve` | bottom-centre |
| Clock: `Day/Dusk - night in m:ss`, `Night: survive! Day in m:ss`, `Dawn - day in m:ss` (both count to the start of day) | `DayNightHud` | Workspace attrs `DayPhase`, `NightStartsAt`, `DayStartsAt` | top-right (y 8) |
| Phase banner (Dusk falls...) | `DayNightHud` | `Remotes.PhaseChanged` | 20% height |
| Zone-name banner on entering | `ZoneHud` | `Remotes.ZoneChanged(zone, old)` | 30% height |
| Danger pill (1-5, "Zone - Danger: High (4/5)") | `ZoneHud` | zone + Workspace attr `DayPhase` | top-right (y 46) |
| Compass + exit direction/distance marker | `ZoneHud` | camera look vector, character position | top-right (y 78) |
| Boss (Warden) health, plates, phase | `BossHud` | `Remotes.BossState` | top-centre |

- **Danger:** base = ring number (Downtown 1 ... Dead Zone 5, Gate 5); night +1 (max 5); the night-only zones (Downtown/Suburbs/Industrial) are -1 by day/dawn (min 1). Wastes and Dead Zone never go below 4.
- **Compass:** -Z is north (0°), +X east. The exit marker shows the Gate (+X wall, z = 0) within ±90° of where you look.
- **Changes to existing HUDs:** the clock moved from top-centre to top-right (it overlapped the boss bar) and now names the phase ("Day - night in", "Dusk - night in"). `ZoneHud` hides the default Roblox player list (`SetCoreGuiEnabled`), because the top-right stack uses that space.
- **Not done:** no minimap (compass only); no per-zone art.

### [HUMAN] Studio checklist (none of this has run in Roblox)
- [ ] Rojo sync, press Play: `ZoneHud` loads without Output errors and no old HUD vanished.
- [ ] Walk Downtown to Suburbs and on: the zone banner shows once per entry and fades after ~3.5 s; it does not repeat when staying in the zone.
- [ ] Danger pill changes at dusk/night (use `Workspace:SetAttribute("DayPhase", "night")` in the server console) and when crossing zones.
- [ ] Compass turns with the camera; the exit marker points toward the +X Gate and the distance falls as you approach.
- [ ] Nothing overlaps at 1280x720, a phone-size emulator and 4K: clock/pill/compass top-right, boss bar top-centre while the Warden fights, health bottom-left, hotbar/ammo bottom-centre.
- [ ] Spawn the Warden: the boss bar is not covered by the clock; the zone banner and the Warden banner (40%) are readable.
- [ ] Respawn after death: the pill and compass still show the right zone (late-join uses the `Zone` player attribute).
- [ ] Hiding the default player list is acceptable (or move the stack).

## Audio and atmosphere
Zone music, day/night ambience, howls, monster warnings, vehicle engines, gun sounds, and per-zone fog/colour (Dead Zone = dark red).

- **One config for all sound ids:** `Configs/Atmosphere/AtmosphereConfig.luau` (music per zone day/night, ambience beds, howls, monster sounds, vehicle engines, weapon sounds) plus the per-zone fog/colour numbers. `MonsterRosterConfig` and every `Configs/Weapons/*Config` take their `sounds` from it. **Every id is still the silent placeholder `rbxassetid://0`**: no real audio was added (none could be chosen or uploaded here). The code skips placeholder ids, so it runs silently without errors until real ids are pasted in.
- **Pure rules:** `Shared/AtmosphereRules.luau` (fog/colour per zone and phase, music and ambience choice, howl timing, warning level and cooldown, engine pitch, fade step, id validation).
- **Client:** `StarterPlayerScripts/Audio/AtmosphereController.client.luau` reacts to the player's `Zone` attribute / `Remotes.ZoneChanged` and the Workspace `DayPhase` attribute / `Remotes.PhaseChanged`. It crossfades music and ambience, schedules howls (night, or always in Wastes/Dead Zone), plays a warning stinger when a monster (model with attribute `MonsterId`, in `Workspace` or the `Workspace.Monsters` folder the spawner uses) comes within its `warnRadius`, pitches vehicle engines by speed (H = horn, big speed drop = crash sound), and blends fog and a `ColorCorrectionEffect` per zone. It never sets the time of day; only `DayNightService` does.
- **Server:** `Systems/AtmosphereSounds.luau` attaches a looping 3D `Sound` (`AtmosphereLoop`) to each spawned monster (`MonsterSpawnerService`) and to each bike/car/truck (`VehicleService`, `CarService`; tagged `VehicleEngine`). `MonsterSpawnerService` now also sets the `MonsterId` attribute.
- **Dead Zone:** fog colour is red-dominant and dark (tested by day, dusk and night), thicker than every other zone.
- **Known limits:** fog is set on the client each frame, but the server also writes `Lighting` fog during dusk/dawn, so a slight flicker is possible there (not tested; fix would be to give `DayNightService` the zone fog). Day/night amount on the client is stepped by phase (dusk/dawn = 0.5), not smooth. No reverb, no footsteps, no gun sounds for other players beyond the existing `WeaponFired` path.

### Lighting, sky and fog per zone and time of day (task 34)
Extends the existing system. There is no new module or service, no Sky object and no asset ids. **Nothing here has been seen in Studio.** Only the maths specs and the Luau compile were run, on a machine with no Roblox.

**Config knobs** (all numbers live in the two Atmosphere configs):
- `Configs/Atmosphere/DayNightConfig.luau`: `DAY_LIGHTING`, `DUSK_LIGHTING`, `NIGHT_LIGHTING`; `PHASE_FX` (Atmosphere, Bloom, SunRays and contrast per day/dusk/night/dawn); `EXPOSURE` (ExposureCompensation per phase); `RANGES` (min/max per property); night floors `MIN_NIGHT_BRIGHTNESS`, `MIN_NIGHT_AMBIENT`, `MIN_NIGHT_OUTDOOR_AMBIENT`, `MIN_FOG_END`, `MIN_CC_BRIGHTNESS`.
- `Configs/Atmosphere/AtmosphereConfig.luau` `ZONES`: per-zone mood (fog, tint, ambient tint, haze/density, contrast, bloom and sun-ray scale, atmosphere colour) plus a `phases` table with day/dusk/night overrides. Dawn uses the dusk override.

**Code:**
- `Shared/DayNightMath`: `phaseTarget`/`targetAtTime` give the global look and ease day, dusk, night, dawn, day.
- `Shared/AtmosphereRules`: `zoneMood(zone, phase)` and `lookAt(zone, phase, k)` blend per zone and clamp into `RANGES` and above the night floors.
- `DayNightService` writes the global look in its existing 0.25s step and sets `CycleStartedAt`.
- `AtmosphereController` has one Heartbeat connection. ColorCorrection, Bloom and SunRays are made once at startup. Dusk and dawn retarget in its existing 0.5s block, not every frame.
- Specs: `tests/Atmosphere.spec.luau` covers every zone x day/dusk/night/dawn at several blend points (fields, `RANGES`, night floors, zone moods, continuity). Run `node output/luau_run.mjs /tmp/lw "$PWD" <specs>`; the result is in `output/test-run.txt`.

### [HUMAN] Lighting checklist (not verifiable on this machine)
Test each zone at each time of day on **Low** (Graphics Quality 1-3) and **High** (8-10). Jump phases by setting `DayNightConfig` seconds short. For every box check all of these:
(a) mood matches the zone; (b) at night, monsters, loot and the road are readable; (c) no flicker, banding or fog popping; (d) frame rate holds on a phone or low-end device (no new dips from the effects).

**Downtown** (clear, neutral, safe-feeling)
- [ ] Downtown / day / low: mood, no flicker, FPS holds.
- [ ] Downtown / day / high: mood, no flicker, FPS holds.
- [ ] Downtown / dusk / low: mood, no flicker, FPS holds.
- [ ] Downtown / dusk / high: mood, no flicker, FPS holds.
- [ ] Downtown / night / low: mood, no flicker, FPS holds. Night: monsters, loot and road visible.
- [ ] Downtown / night / high: mood, no flicker, FPS holds. Night: monsters, loot and road visible.
- [ ] Downtown / dawn / low: mood, no flicker, FPS holds.
- [ ] Downtown / dawn / high: mood, no flicker, FPS holds.

**Suburbs** (quiet and misty (grey, soft, thick low haze))
- [ ] Suburbs / day / low: mood, no flicker, FPS holds.
- [ ] Suburbs / day / high: mood, no flicker, FPS holds.
- [ ] Suburbs / dusk / low: mood, no flicker, FPS holds.
- [ ] Suburbs / dusk / high: mood, no flicker, FPS holds.
- [ ] Suburbs / night / low: mood, no flicker, FPS holds. Night: monsters, loot and road visible.
- [ ] Suburbs / night / high: mood, no flicker, FPS holds. Night: monsters, loot and road visible.
- [ ] Suburbs / dawn / low: mood, no flicker, FPS holds.
- [ ] Suburbs / dawn / high: mood, no flicker, FPS holds.

**Industrial** (hazy and orange (warm smog))
- [ ] Industrial / day / low: mood, no flicker, FPS holds.
- [ ] Industrial / day / high: mood, no flicker, FPS holds.
- [ ] Industrial / dusk / low: mood, no flicker, FPS holds.
- [ ] Industrial / dusk / high: mood, no flicker, FPS holds.
- [ ] Industrial / night / low: mood, no flicker, FPS holds. Night: monsters, loot and road visible.
- [ ] Industrial / night / high: mood, no flicker, FPS holds. Night: monsters, loot and road visible.
- [ ] Industrial / dawn / low: mood, no flicker, FPS holds.
- [ ] Industrial / dawn / high: mood, no flicker, FPS holds.

**Wastes** (cold blue-grey, drained colour)
- [ ] Wastes / day / low: mood, no flicker, FPS holds.
- [ ] Wastes / day / high: mood, no flicker, FPS holds.
- [ ] Wastes / dusk / low: mood, no flicker, FPS holds.
- [ ] Wastes / dusk / high: mood, no flicker, FPS holds.
- [ ] Wastes / night / low: mood, no flicker, FPS holds. Night: monsters, loot and road visible.
- [ ] Wastes / night / high: mood, no flicker, FPS holds. Night: monsters, loot and road visible.
- [ ] Wastes / dawn / low: mood, no flicker, FPS holds.
- [ ] Wastes / dawn / high: mood, no flicker, FPS holds.

**DeadZone** (dark and red (red fog, harsh contrast))
- [ ] DeadZone / day / low: mood, no flicker, FPS holds.
- [ ] DeadZone / day / high: mood, no flicker, FPS holds.
- [ ] DeadZone / dusk / low: mood, no flicker, FPS holds.
- [ ] DeadZone / dusk / high: mood, no flicker, FPS holds.
- [ ] DeadZone / night / low: mood, no flicker, FPS holds. Night: monsters, loot and road visible.
- [ ] DeadZone / night / high: mood, no flicker, FPS holds. Night: monsters, loot and road visible.
- [ ] DeadZone / dawn / low: mood, no flicker, FPS holds.
- [ ] DeadZone / dawn / high: mood, no flicker, FPS holds.

**Gate** (dim red-brown, ominous)
- [ ] Gate / day / low: mood, no flicker, FPS holds.
- [ ] Gate / day / high: mood, no flicker, FPS holds.
- [ ] Gate / dusk / low: mood, no flicker, FPS holds.
- [ ] Gate / dusk / high: mood, no flicker, FPS holds.
- [ ] Gate / night / low: mood, no flicker, FPS holds. Night: monsters, loot and road visible.
- [ ] Gate / night / high: mood, no flicker, FPS holds. Night: monsters, loot and road visible.
- [ ] Gate / dawn / low: mood, no flicker, FPS holds.
- [ ] Gate / dawn / high: mood, no flicker, FPS holds.

General checks:
- [ ] Cross each zone boundary by day and by night: the change blends over about 3 s with no snap.
- [ ] Dusk and dawn ramp smoothly on the client, with no jump when the phase changes.
- [ ] Sun rays are gone at night. Lamps and muzzle flashes glow, and Bloom/SunRays do not wash out the screen on Low.
- [ ] Explorer shows exactly one `ZoneColorCorrection`, `ZoneBloom`, `ZoneSunRays` and one Atmosphere under Lighting, and no Sky.
- [ ] If a night cell is too dark, raise the `MIN_NIGHT_*` floors in `DayNightConfig`.
- **Tests:** `tests/Atmosphere.spec.luau` (29 tests); `output/test-run.txt` has all 24 specs, 0 failed, 102 src files compiled on the real Luau VM (`node output/luau_run.mjs /tmp/lw "$PWD" <specs>`). The controller and server helper were compiled but **not run** (they need Roblox).

### [HUMAN] Studio checklist (none of this has run in Roblox)
- [ ] Upload or choose real audio and replace the `rbxassetid://0` values in `AtmosphereConfig` (music, ambience, howls, monsters, vehicles, weapons). Check licences.
- [ ] Rojo sync, Play: no Output errors from `AtmosphereController`; a `ZoneColorCorrection` effect appears in Lighting.
- [ ] Cross each zone border by day and by night, and across dusk and dawn: the music and ambience crossfade audibly, with no hard cut or overlap.
- [ ] Walk Downtown to Dead Zone: fog thickens and turns dark red, music crossfades at each ring, no cut or overlap.
- [ ] Day: city ambience in Downtown/Suburbs/Industrial. Night: night bed and distant howls. Wastes/Dead Zone: howls by day too.
- [ ] Dead Zone fog looks red and dark, thicker than other zones, by day and at night.
- [ ] Hear a monster growl or its warning stinger before it is in sight (behind a building, in fog). Then approach: the warning stinger plays once, then not again for about 12 s.
- [ ] Spawned monsters have an audible 3D growl that fades with distance; vehicles have an engine loop whose pitch rises with speed.
- [ ] Vehicles: engine pitch rises with speed, H plays the horn, and a hard collision plays the crash sound.
- [ ] Each weapon fires, reloads and hits with its own sound; levels are balanced against music.
- [ ] Check the dusk/dawn fog for flicker (server and client both write fog) and the look on low graphics settings.

## Movement (sprint and crouch)

Sprint and crouch for every player. **None of this has run in Roblox Studio.**

| Piece | File | Role |
|---|---|---|
| Settings | `Configs/Movement/MovementConfig.luau` | speeds, crouch hip-height multiplier, stamina numbers |
| Rules (pure, no Roblox globals) | `Shared/MovementRules.luau` | `speedFor(mode, downed)`, `nextMode(...)`, `tickStamina(...)` |
| Client | `Input/MovementController.client.luau` | binds input, sets `WalkSpeed`/`HipHeight`/`CameraOffset` each Heartbeat, stamina bar |

### Keys
| Action | Keyboard | Gamepad | Touch |
|---|---|---|---|
| Sprint (hold) | Left Shift | L3 (left stick click) | `Sprint` button |
| Crouch (toggle) | C | R3 (right stick click) | `Crouch` button |

Crouch beats sprint (pressing crouch cancels sprint). Sprint needs movement and stamina. Player attributes: `MovementMode` (`Walk`/`Sprint`/`Crouch`) and `Stamina`. The controller does not set `WalkSpeed` while the `Downed` attribute is true (HealthService sets the crawl speed and restores `MovementConfig.WALK_SPEED`) or while the humanoid is seated. Everything resets on `CharacterAdded`.

### Settings (`MovementConfig`)
`WALK_SPEED` 16, `SPRINT_SPEED` 24, `CROUCH_SPEED` 8, `CROUCH_HIP_HEIGHT_MULT` 0.6, `STAMINA_MAX` 100, `STAMINA_DRAIN_PER_SEC` 20, `STAMINA_REGEN_PER_SEC` 15, `STAMINA_REGEN_DELAY` 1.5 s, `STAMINA_MIN_TO_SPRINT` 15.

### Shift-lock clash
Roblox's default Shift-lock also uses Left Shift. Either set `StarterPlayer.EnableMouseLockOption = false` in Studio, or change the sprint key in `MovementController.client.luau` (the `BindAction` call for `Sprint`) and the `Sprint` tooltip in `TutorialConfig`.

### [HUMAN] Studio checklist (none of this has run in Roblox)
- [ ] Hold Left Shift while moving: speed rises to 24 and the stamina bar appears and drains; release: speed returns to 16 and the bar refills after about 1.5 s.
- [ ] Shift-lock is off (or the key was changed) and sprint still works.
- [ ] At 0 stamina sprint stops and cannot restart until stamina is 15 or more.
- [ ] C toggles crouch: speed 8, body and camera lower; C again stands up. Pressing C while sprinting stops the sprint. Note what happens when you stand up under a low ceiling (not handled).
- [ ] Gamepad: hold L3 sprints, R3 toggles crouch. Touch emulator: `Sprint` and `Crouch` buttons show and do not overlap jump, hotbar or the other action buttons.
- [ ] Get downed: crawl speed is unchanged by Shift or C; after revive speed is 16 and stance is normal.
- [ ] Sit on a bike: Shift and C change nothing; after leaving the seat movement works again.
- [ ] Respawn: stamina is full, mode is Walk, camera offset is normal. Check the `MovementMode` and `Stamina` attributes on the Player.
- [ ] Tutorial controls list shows Sprint and Crouch for each device.

## Main menu, tutorial and onboarding

First minutes in Downtown: a title screen, then three guided steps (find a weapon, survive one night, find a bike), with control tooltips for keyboard/mouse, touch and gamepad. **None of the UI or the server service has run in Roblox Studio.**

| Piece | File | Role |
|---|---|---|
| Data | `Configs/Tutorial/TutorialConfig.luau` | step titles and hints, title-screen text, every tooltip per scheme |
| Rules (pure, no Roblox globals) | `Shared/TutorialRules.luau` | `apply(state, event)`, `skip`, `view`, `schemeFor`, `tooltip`, `tooltipList` |
| Server | `Systems/TutorialService.luau` | polls pickups, `Workspace.DayPhase`, deaths and bike seats; sends `Remotes.TutorialUpdate`; takes `RequestSkipTutorial`/`TutorialSkip`/`TutorialStart`; started last in `Main.server.luau` |
| Client | `UI/TitleScreen.client.luau` | Play, Controls page, Skip tutorial |
| Client | `UI/TutorialHud.client.luau` | step panel with the relevant controls, skip button, "done" banner |
| Client module | `UI/ControlTooltips.luau` | detects the active scheme (follows the last input type) and draws tooltip rows |

- **Steps:** weapon = any Tool with a `WeaponId` in the Backpack or hand. Night = `DayPhase` reaches `night`, then `dawn`/`day` without dying in between (a downing or death resets that night). Bike = seated in a vehicle model with a `BikeKind` attribute. Events for later steps are ignored until their turn.
- **Saving:** `tutorialDone` (boolean) is in the save record (`SaveRules`). Records without the field load as `false` (schema version unchanged; tested). Completion or skip calls `SaveService.markDirty` and saves at once. A returning player with `tutorialDone` gets no panel and no Skip button.
- **Controls added so that every tooltip is true:** previously only mouse and keyboard were bound. Now: fire = mouse 1 / tap / R2; reload = R / on-screen button / L1 (X is the default prompt key); bandage = 4 / button / D-pad down; medkit = 5 / button / D-pad up; bag = Tab / Bag button / Y; equip = 1-3 or click / tap slot / D-pad left-right (cycles); exit bike = F / Exit button / B.
- **Known limits:** keys 4 and 5 are bandage and medkit, so the keyboard equips slots 1-3 only (slot 4 by click, tap or D-pad); this removed the old key-4 overlap. `TutorialService` always keeps a tutorial bicycle at the marker. Touch "tap to fire" shoots at any unhandled tap.
- **Tests:** `tests/Tutorial.spec.luau` (28 tests): steps, night/death rules, skip, tooltips for every action and scheme, keys vs. controller bindings (the bound-key list is written by hand in the spec, since the VM cannot read controller scripts), old-save loading and `tutorialDone` round trip.

### Config fields, remotes and attributes
- **`TutorialConfig`:** `STEPS` (ordered FindWeapon, SurviveNight, FindBike; each has id, title, hint, optional `marker` x/z near DowntownSpawn; SurviveNight has none), `DONE_TITLE`, `DONE_HINT`, `POLL_SECONDS` (1), `HINT_SECONDS` (8), `SKIP_ALLOWED`, `TITLE` (title-screen text), `SCHEMES` (KeyboardMouse, Touch, Gamepad), `ACTIONS`, `TOOLTIPS` (text per scheme and action).
- **Remotes** (`Remotes/init.luau`): `TutorialUpdate` (server to client, current state), `RequestSkipTutorial` and `TutorialSkip` (client to server, skip; saved at once), `TutorialStart` (client to server, re-sends state; rate-limited to once a second, payload ignored).
- **Player attribute `TutorialStep`:** `FindWeapon`, `SurviveNight`, `FindBike` or `Done`. Read by `TutorialHud` for the waypoint.
- **Spawns:** while any player is on FindWeapon or FindBike the service keeps one Common Pistol pickup (`LootService.spawnFixedPickup`) and one Bicycle (`VehicleSpawnerService.spawnTutorialBike`) at the step markers.
- **Save:** `SaveConfig.DEFAULT_TUTORIAL_DONE = false`.

### [HUMAN] Studio checklist (none of this has run in Roblox)
- [ ] Rojo sync, Play: title screen shows over the world; Play closes it; Controls shows the list for the device and Back returns.
- [ ] Skip tutorial (title and panel): the panel disappears; rejoin, panel stays gone (needs a live DataStore, API access on in Studio).
- [ ] Pick up a weapon: step 1 -> 2. Set `Workspace:SetAttribute("DayPhase","night")` then `"dawn"` in the server console: step 3. Sit on a bicycle: "You are ready" banner.
- [ ] Get downed during the night: the night restarts.
- [ ] Device emulator (phone, tablet) and a gamepad: tooltips switch with the last input; touch Reload/Bandage/Medkit buttons appear and do not overlap the thumbstick, jump or hotbar; tap-to-fire works and does not fire when tapping UI.
- [ ] Gamepad: R2 fires, L1 reloads, D-pad left/right cycles weapons, up/down heals, Y opens bag, B leaves the bike.
- [ ] PC: all tooltips show R reload, 4/5 heal, Tab bag, F exit bike; they switch to touch/gamepad text when you use that input.
- [ ] Gamepad: title screen opens with a button selected (SelectedObject) and A presses it.
- [ ] Touch emulator: title buttons are large enough to tap.
- [ ] The tutorial pistol and bicycle appear at the markers, `TutorialStep` changes in the Player's attributes, and the waypoint beam points at the marker.
- [ ] Other HUDs stay hidden until Play or Skip, then appear.
- [ ] Panel does not overlap the zone banner, hotbar or compass at 1280x720 and on a phone.
- [ ] Two players: each has their own progress.

## Multiplayer co-op

**Server size: 8 players** (`CoopConfig.MAX_PLAYERS`, allowed range 4-12). Reason: monsters run pathfinding on the server and are capped, cars seat 4-5 (8 players fill two cars), and the city feels empty below 4. **Set `MaxPlayers` to 8 in Game Settings > Players** (Studio setting, not set by code); keep it equal to `CoopConfig.MAX_PLAYERS`.

- **Scaling** (`Shared/CoopScaling.luau`, pure): `n` = players in the same zone, clamped to 1..MAX_PLAYERS (bad input = 1). `countMult = 1 + 0.2(n-1)` scales spawn batch size, `MAX_PER_PLAYER` and `MAX_PER_SERVER` (server cap never above `HARD_MONSTER_CAP` 150); `hpMult = 1 + 0.25(n-1)` scales monster max hp. Both are 1 at one player and never decrease. `MonsterSpawnerService` passes the zone's player count to `SpawnRules.spawnPlan` and applies the hp scale at spawn. The Warden keeps its own `Warden.scaledHp`.
- **Revive:** already in `HealthService` (Downed, `RevivePrompt`, bleed-out). Solo players die normally.
- **Shared vehicles:** a vehicle with `RequiredKey` needs the key for the **driver** seat. A **passenger** without the key may ride when a party member who has the key is already aboard (`VehicleSpawnRules.canRide`, called by `VehicleAccess`). A solo player without the key is refused.
- **Party** (`Shared/PartyRules.luau` pure, `Systems/PartyService.luau`, UI `StarterPlayerScripts/UI/PartyHud.client.luau`): max size `PARTY.MAX_SIZE` = `MAX_PLAYERS` (8), invites expire after `INVITE_TIMEOUT`, `JOIN_COOLDOWN` after leaving, only the leader invites. **Join teammate:** `PartyJoin(target)` teleports you next to a teammate in the same server if both of you are alive and not downed, with `TELEPORT_COOLDOWN` (20 s) (`PartyRules.canJoinTeammate`). Remotes: `PartyInvite(target)`, `PartyRespond(accept)`, `PartyLeave`, `PartyJoin(target)` (client to server), `PartyUpdate(members, leader, reason?, fromUserId?)` (server to client). Player attribute `PartyId`. The panel's "Invite friends" button calls `SocialService:PromptGameInvite` (friends join the game from another server; they are not auto-grouped).
- **Future work:** cross-server parties via reserved servers (`TeleportService:ReserveServer`) are not implemented.
- **Tests:** `tests/Coop.spec.luau` (real Luau VM; scaling, party rules, key gate). Nothing here has run in Studio.

### [HUMAN] Multi-client checklist (Studio > Test > Clients and Servers, 2-4 players)
- [ ] Game Settings > Players > Max Players is 8.
- [ ] Two clients in the same zone at night: monsters per wave and their hp are higher than solo (Output / Health in Explorer); one client leaves and it drops back.
- [ ] One client is downed; the other holds the revive prompt and revives; waiting out the bleed-out kills.
- [ ] Locked car: client A (key) drives, client B (no key) is refused alone, but can board as passenger after A and B are in a party (fire `PartyInvite` / `PartyRespond` from the command bar); B is refused the driver seat.
- [ ] Party: invite, accept, 9th member refused (8 clients), leave then re-join inside 10 s refused, leader leaves and leadership passes on.
- [ ] Party join: client B presses "Join <A>" and lands next to A; refused while A is downed/dead, and again within 20 s. "Invite friends" opens the Roblox invite prompt (needs a published place).
- [ ] 8 clients (or as many as the machine allows): server stays smooth, monster count stays under the caps.

## Vertical slice (Downtown + Suburbs)

A first-playable mode that limits the existing game to Downtown and Suburbs, so the loop can be fun-tested before the outer zones are built. It sits on top of the existing systems. No code path was deleted.

### Toggle
- Edit `src/ReplicatedStorage/Configs/VerticalSliceConfig.luau` and set `ENABLED = true` (slice) or `false` (full six-zone game).
- All decisions live in the pure module `Shared/SliceRules.luau`, which has no Roblox globals. With `ENABLED = false` it passes everything through unchanged.
- `Main.server.luau` prints one `VERTICAL SLICE MODE ON` line when the slice is on, and skips `SuperWeaponService.start()` and `WardenService.start()`.

### Contents
- Zones: Downtown and Suburbs.
- Guns: Pistol, Shotgun, SMG, Rifle (plus Bat as melee).
- Night monsters: `Downtown_Shambler` and `Suburbs_Runner`. They spawn at night only, in those two zones.
- Vehicles: Bicycle and Car.
- Gate: only `DowntownSuburbs` (Police Checkpoint, needs `PoliceKeycard`) can open. `SuburbsIndustrial` stays sealed and shows the "End of the playable slice" notice.
- Services that call SliceRules: LootService, MonsterSpawnerService, VehicleSpawnerService, ZoneGateService.
- Loot: `LootTables.rollContainer` and `rollMonsterDrop` take the slice config as a last argument (LootService passes it). A weapon outside the slice list is swapped for a random allowed weapon.
- Map: `MapBuilder` builds only Downtown and Suburbs (ground, blockouts, regions, checkpoints), clips roads to the Suburbs edge, and skips the outer wall, Gate and Warden arena. The `SuburbsIndustrial` barrier (ZoneGateService) stays a sealed wall with the end-of-slice message.
- `WeaponService` checks `WardenService.isStarted()` and `SuperWeaponService.isStarted()` before calling them, so it is safe when Main never started them.
- Not run in Studio: the MapBuilder and WeaponService changes are compiled and the pure rules are tested, but nothing was run in-game.

### Tests
`tests/VerticalSlice.spec.luau` (23 tests) runs with all other specs through `node output/luau_run.mjs`. The output is in `output/test-run.txt`.

### [HUMAN] Studio fun-test checklist (nothing here was run in Roblox Studio)
- [ ] Spawn: you appear in Downtown, it is day and there are no monsters. The HUD shows.
- [ ] Loot a gun: open containers and find a Pistol, Shotgun, SMG or Rifle. No Minigun or super weapon ever shows up.
- [ ] Survive the first night: only Downtown Shamblers appear, and you can survive with the gun you found or with a safehouse.
- [ ] Find the police keycard: it is somewhere in Downtown and the hunt feels fair.
- [ ] Open the gate: the Police Checkpoint prompt opens with the keycard and not without it.
- [ ] Ride the Bicycle and the Car into Suburbs. Both handle well, and only those two vehicle types spawn.
- [ ] Survive the Suburbs night: Suburbs Runners appear and are tougher than Shamblers. No other monster types appear.
- [ ] Hit the sealed Industrial gate: you are pushed back and see the "End of the playable slice" notice. You can't get through it by any route (vehicle, jumping).
- [ ] Rate 1-5 and write notes:
  - Was the first 10 minutes fun? Did you know what to do next?
  - Is the pace right between spawn, first gun, keycard and gate? Where did it drag?
  - Is the night tense but fair? Is ammo or healing too scarce or too plentiful?
  - Do the 4 guns feel different? Do the 2 monsters?
  - Do the bike and car make the Suburbs trip better than walking?
  - Would you keep playing past the sealed gate? What should the next zone add?

## Performance and anti-exploit

All numbers are in `src/ReplicatedStorage/Configs/PerformanceConfig.luau`. The logic is pure (no Roblox globals) in `Shared/PerfRules.luau` and `Shared/RemoteGuardRules.luau`; the services are thin.

### Performance
- **StreamingEnabled** is on in `default.project.json` (target radius 512, min radius 256). A script cannot set it at run time, so the project file is the source. The numbers repeat `PerformanceConfig.STREAMING`, and `output/test-run.txt` has a check that they match. `Wall`, `Gate` and the arena stay Persistent.
- **Monster caps** (`MonsterSpawnerService`): a global cap (60) and per-zone caps (Downtown 10, Suburbs 14, Industrial 16, Wastes 24, DeadZone 14, Gate 8). They apply to every spawn: natural, Howler calls, Hive Mother broods and Warden summons. They sit on top of the SpawnConfig per-player and server caps, so the lowest limit wins.
- **Pooling**: a monster that is despawned while alive (far away, night over, owner left) goes to `ServerStorage/MonsterPool` instead of being destroyed. The next spawn of the same id reuses it. Dead monsters are destroyed (a dead Humanoid cannot be revived). The pool has per-id and total limits.
- **Idle despawn**: a monster that has been Idle/Wander/Return for 20 s, is unhurt, and is more than 170 studs from every player is pooled. The old 260-stud rule still applies to any monster.
- **AI throttle** (`MonsterAiService`): update rate depends on the distance to the nearest living player: 10 Hz under 60 studs, 5 Hz under 120, 2 Hz under 220, dormant beyond. Updates are staggered over scheduler frames and capped per frame.
- **Low-detail far zones** (`MapBuilder`): Wastes and DeadZone are "low": a quarter of the street lamps, no lamp poles, no PointLights, no shadows, no touch events, 60% of the buildings. Industrial is "medium" (half the lamps, no shadows). Ground never casts shadows. Monster placeholder rigs are two parts.

### Anti-exploit
- `Systems/RemoteGuard.luau` is the only file that calls `OnServerEvent`. Every client-to-server remote goes through `RemoteGuard.connect(remote, validators, handler, options)`, which gives a per-player token-bucket rate limit, a validator per argument (extra arguments are refused) and, where the call names a world object, a reach check against the player's character. A player who keeps tripping the limit is muted for 15 s.
- Reach checks: `RequestFireWeapon` (target model, 650 studs), `ReviveRequest` (target player, 14), `SubmitGateCode` (the keypad, 20). Stash and trader calls check the player stands in an unlocked safehouse (`gate()`), and the handlers keep their own checks as a second layer.
- The server computes damage (WeaponDamage from the server config and its own ray casts), loot (LootService), prices and trades (safehouse config) and slot contents. The client sends ids, slot numbers and an aim point only. Scrap is the only currency; it changes only on the server (`ScrapService`) and `TraderBuy` re-reads the price from `ScrapConfig`.
- Check: `grep -rn OnServerEvent src` shows only `RemoteGuard.luau`.

### Tests
`tests/Performance.spec.luau` (caps, pool, idle despawn, AI tiers, LOD, rate limits, validators, reach). Run all specs with `node output/luau_run.mjs <dir with luau-web> . <specs>`; the output is in `output/test-run.txt`.

### [HUMAN] checklist (nothing here was run in Studio or on a device)
- [ ] Studio: Workspace shows StreamingEnabled = true after opening via Rojo. Walk Downtown to the Dead Zone; parts stream in and out, no falling through ground, the Gate and wall are always there.
- [ ] Studio: stress the caps. Use the Server view, spawn at night in the Wastes, and watch `Workspace.Monsters` stay at or below 60 (24 in the Wastes). `MonsterSpawnerService.getCounts()` and `getZoneCounts()` can be printed from the command bar.
- [ ] Studio: run far from monsters for 30 s; idle ones move to `ServerStorage.MonsterPool`, and come back (same model) on the next spawn.
- [ ] Studio: stand near a monster, then far away; far monsters react later and stop at 220 studs. Combat near you still feels responsive.
- [ ] Studio, 2 clients (Test > Clients and Servers): from the command bar fire each remote in a loop (`for i=1,200 do Remotes.EquipSlot:FireServer(1) end`) and with wrong types, huge numbers and NaN. Server stays smooth, nothing breaks, no errors in Output.
- [ ] Studio: fire `RequestFireWeapon` with a target 700+ studs away, `ReviveRequest` from across the map, `SubmitGateCode` from far away. All are refused.
- [ ] Low-end phone (for example a 3 GB RAM Android, and an older iPhone): join, set graphics quality to 1, and play Downtown -> Suburbs -> Wastes for 15 min. Record the average FPS (MicroProfiler or the Roblox performance stats), memory, and any crash or long streaming stall. Target 30 FPS or better and no memory kills. If it is too heavy, lower `STREAMING.TARGET_RADIUS` (and the project file), `GLOBAL_CAP`, and the `AI_TIERS` first.
- [ ] Phone: lamps are off in the far zones at night (by design); check the Wastes still feel dark and readable.

## Balance

All balance numbers live in `src/ReplicatedStorage/Configs`: monster hp/resistance/armour class in `Monsters/CombatBalanceConfig`, monster damage in `Monsters/MonsterAiConfig`, spawn intervals, batches, night multipliers and level scaling in `Monsters/SpawnConfig`, night buffs in `Monsters/MonsterRosterConfig`, boss values in `Monsters/WardenConfig`, weapon damage and fire rate in `Weapons/*Config`, loot rarity in `Loot/LootTablesConfig`. Systems and Shared code only read them. What the numbers are tuned to is in `Configs/Balance/BalanceTargetsConfig`; the model's assumptions (accuracy, hit uptime, best weapon tier per zone) are in `Configs/Balance/BalanceSimConfig`. Nothing in the game reads those two.

`Shared/BalanceSim.luau` is a pure numbers model (time to kill, spawn pressure, damage taken, seconds until a 100-hp player dies, loot odds, Warden fight length). `tests/Balance.spec.luau` checks every target against it. Before/after tables and the reason for each change: `output/balance-report.md`. Leftover non-tuning numbers (poll intervals, geometry): `output/task30-config-audit.md`.

**Nothing here has been played in Roblox Studio.** The targets are model results, not play-test results. To retune: change a value in Configs, run `node output/luau_run.mjs /tmp/lw "$PWD" Balance` (see `output/SUMMARY-task17.md` for the runner), then confirm in Studio.

### [HUMAN] Studio play-through checklist (not run; one item per zone plus the boss)
Use a fresh save, Test > Start, and note how long you last and what killed you. Model targets are in brackets.
- [ ] Downtown. Feels easy: no monsters by day; at night a Pistol drops a Shambler in about a second, and you last minutes [model 132 s of continuous pressure, but spawns are rare]. If too hard: raise `SpawnConfig` Downtown `interval` or lower the Shambler `attackDamage` in `MonsterAiConfig`. If dull: lower the interval or raise `nightCountMult`.
- [ ] Suburbs. Nothing by day; at night clearly tougher than Downtown but a Revolver/Rifle still wins fights [kill about 1 s, 38 s]. Too hard/easy: `SpawnConfig` Suburbs `interval`/`batch`, Runner/Crawler `hp` in `CombatBalanceConfig`.
- [ ] Industrial. A few roam at dusk, night is a real fight; you want armour and a Rare+ weapon [kill about 2 s, 18 s at night, 39 s at dusk]. Change Industrial `interval`, `nightCountMult`, Brute `hp` and `attackDamage`.
- [ ] Wastes. Monsters by day AND night, night is much worse (swarm plus buffs); vehicles should feel safer than walking [night 6.7 s vs day 17 s]. Change Wastes `interval`, `nightCountMult`, `nightBuff` in `MonsterRosterConfig`, Wastes monster `hp`/`attackDamage`.
- [ ] Dead Zone. Normal guns (Rifle, LMG, Legendary) do almost nothing to elites (at most 10%); a Super weapon works but each elite takes 8-30 s; two or three elites at once should hurt badly. Change the `resistance` and `hp` of Dead Zone monsters in `CombatBalanceConfig`, `SpawnConfig` `MAX_PER_PLAYER` and Dead Zone `interval`. Check that it is hard but not an instant death.
- [ ] Gate / Warden. With a Super weapon solo, the fight takes about 2 minutes [124 s; 102 s with 4 players], phase 2 summons are dangerous but survivable, and a Legendary weapon alone cannot break the phase 1 plates. Change `Gate_Warden` `hp` and `resistance` in `CombatBalanceConfig`, `WardenConfig` `SUMMON_MAX_LIVE`, Warden `attackDamage` in `MonsterAiConfig`. Also try it with 2-4 players.
- [ ] Loot. In each zone open 20 containers: Downtown gives Common/Uncommon only, each zone further out gives more Rare/Epic, the Dead Zone only Epic/Legendary, and no Super weapon ever drops (Supers come from bunkers, puzzles, crafting and the boss). Change `LootTablesConfig` `ZONES[zone].weaponTiers`.
- [ ] Feel check. Does each zone feel clearly harder than the last? Write down every zone where you died in under 10 s or never took damage, and send the notes back so the targets in `BalanceTargetsConfig` can be adjusted.

## Launch

Launch kit (task 31), all in `output/`. Every playtest, upload, questionnaire, publish and analytics step is **[HUMAN]**; nothing was sent to Roblox.
- `task31-launch-checklist.md`: runbook (private playtests, pre-publish gate, publish with MaxPlayers = 8 to match `CoopConfig.MAX_PLAYERS`, go Public, analytics).
- `task31-description.md`: title, tagline, store description (<= 1000 characters), tags.
- `task31-maturity-questionnaire.md`: draft answers; verify against current Roblox guidelines.
- `task31-icon-thumbnail-brief.md`: icon and thumbnail concepts.
- `task31-prelaunch-bugs.md`: pre-launch sweep; `SUMMARY-task31.md`: done / not done.

## Map materials and colours (Map look / materials)

Every ground, road, pavement, building wall, roof and the outer wall uses a built-in `Enum.Material` and a colour from `src/ReplicatedStorage/Configs/Zones/MapArtConfig.luau` (no textures, no asset ids). `MapBuilder` reads it; the pure helpers are in `Shared/MapArtRules.luau`.

### Changing the look
- Per zone (`Downtown`, `Suburbs`, `Industrial`, `Wastes`, `DeadZone`): edit `ground`, `road`, `pavement`, `roof` (`{ material = Enum.Material.X, color = { r, g, b } }`) and the `buildingWall.variants` list. Each building picks one variant and its brightness shifts by up to `colorJitter`. `outerWall` is the city wall.
- `seed` fixes the variation, so the map is identical every run. Building looks use their own random stream per zone, so changing a material never moves buildings.
- Roads are cut per zone, so an arterial changes from asphalt to mud to basalt as it leaves each ring.
- `SmoothPlastic` is rejected by the spec unless an entry sets `allowSmoothPlastic = true`.
- All zones are covered, not just the vertical slice; `applyLod`, StreamingEnabled and the slice switch work as before.
- Test: `tests/MapArt.spec.luau` (valid entry for every zone and surface, same seed gives the same buildings).

### [HUMAN] Studio checklist (nothing here was run in Studio)
- [ ] Play from Downtown to the wall: each zone is recognisable at a glance (concrete/brick, grass/wood, rusty metal, mud/rock, basalt/dark ground).
- [ ] No part shows the old flat plastic look (ground, roads, pavements, buildings, roofs, wall).
- [ ] Roofs are visible from the air; pavement strips sit flush with roads and do not trip cars or bikes.
- [ ] Road material changes at zone borders look acceptable; street lamps sit on the pavement.
- [ ] Frame rate on a phone-class device stays acceptable in Suburbs and Industrial (roof parts doubled the building part count).
- [ ] Turn the vertical slice on and off: slice shows only Downtown and Suburbs with the new look, full build shows all zones and the wall.
- [ ] Restart the server twice: building colours are the same both times.
- [ ] LOD and streaming still behave: distant buildings and roofs drop out via `applyLod`, and with StreamingEnabled parts stream in and out without missing roofs or pavement.
- [ ] Compare two separate runs (screenshots from the same spot): the map is identical, including building colours and materials.

## Map detail (buildings and streets made from parts)

Windows, doors, roof edges, awnings and signs (Downtown), pitched roofs and porches (Suburbs), pavements, kerbs, road markings, bins, benches, fences, trees and wrecked cars are built from basic parts. Industrial adds containers, pipes and tanks, the Wastes add dead trees and rocks, and the Dead Zone adds rubble. The rules are in `src/ReplicatedStorage/Shared/MapDetailRules.luau`. They are pure, seeded and use no Roblox globals. `MapBuilder.buildDetails` turns the result into parts under `Map.Details.<Zone>`.

### Part count per zone (default seed `MapArtConfig.seed`)

| Zone | LOD | Generated parts | Limit |
|---|---|---|---|
| Downtown | high | 1200 | 1200 |
| Suburbs | high | 1200 | 1200 |
| Industrial | medium | 700 | 700 |
| Wastes | low | 350 | 350 |
| Dead Zone | low | 300 | 300 |
| Gate | high | not generated (no buildings) | 1200 |

The counts come from `MapDetailRules.generate` with the default seed and limits, run on the real Luau VM. They use the spec's stand-in roads and grid buildings (not the real `buildBlockouts` layout, which needs Roblox's `Random`), so these are the caps reached with stand-ins. The real counts are at most the limit and are unknown until a Studio run. [HUMAN] Check it in Studio by counting the descendants of `Map.Details.<Zone>`.

### Changing the seed and limits
- Seed: `seed` in `Configs/Zones/MapArtConfig.luau`. The same seed always gives the same layout.
- Limits: `detailPartLimits` in `Configs/PerformanceConfig.luau`. Medium and low LOD zones must stay below the high limit (`Performance.spec` and `MapDetail.spec` check this). `PerfRules.detailLimit(zone)` reads it.
- Props are dropped whole if they touch a road, the spawn point, a safehouse, a checkpoint, a zone gate, a vehicle spawn or the wall opening. Only pavements, kerbs and flat markings may sit on or beside roads. Small props have no collision and no shadow.
- Loot containers are random at run time, so `MapBuilder.buildDetails` registers the footprint of every detail part (small ones too) with `MapDetailRules.setLootExclusions`. `LootService.randomSpot` re-rolls up to 12 times with `MapDetailRules.pickLootSpot` (3 studs of clearance), skips that spawn if all fail, and its ground ray ignores `Map.Details`, so a box never rests on a prop. The spec tests this against the generated layout.
- Test: `tests/MapDetail.spec.luau`.

### [HUMAN] Studio and low-end phone checklist (nothing here was run in Studio or on a device)
- [ ] Looks: each zone reads clearly (awnings and signs in Downtown, pitched roofs and porches in Suburbs, containers, pipes and tanks in Industrial, dead trees and rocks in the Wastes, rubble in the Dead Zone). Nothing floats, sinks or z-fights, and the pavements are not doubled.
- [ ] Wedge roofs slope the right way (the direction was guessed and is untested).
- [ ] At night, some windows glow (`NightLit` tag), not all of them, and the daytime look is unchanged.
- [ ] No blocked roads: drive a car and a bike along every arterial and ring road. No prop is on the road, and kerbs do not stop vehicles.
- [ ] The zone gates, safehouse and checkpoint entrances, the spawn point, vehicle spawns and the wall gate opening are all clear and reachable.
- [ ] Loot containers never spawn on or inside a prop. Walk through several runs. Industrial is the densest zone, so check there first.
- [ ] Wrecks (`Wreck_*`, tag `Wreck`) are clearly rusted or burnt. You cannot enter or drive them, and they have no seat or wheels.
- [ ] Small props do not block movement or bullets, and they do not cast shadows.
- [ ] Count the parts under `Map.Details.<Zone>`. Each is at or below the table's limit.
- [ ] Low-end phone: FPS stays acceptable in Downtown and Suburbs (the busiest zones), memory does not climb after a long walk, and the Wastes and Dead Zone are lighter than Downtown.
- [ ] Streaming: with StreamingEnabled, details stream in and out without gaps or errors, and `ModelStreamingMode` is unchanged.
- [ ] Vertical slice: with the switch on, only Downtown and Suburbs get details. With it off, every zone does, and the same seed gives the same layout in both.

## Roads without z-fighting (task 35)

- `MapArtRules.roadLayout(roads, bands)` is a pure function that returns the final `roads`, `pavements`, `kerbs` and `markings` as rectangles `{kind, road, zone, minX, maxX, minZ, maxZ, yTop, thickness}`. It is the only source: `MapBuilder.buildRoads` builds the road rectangles, and the detail pass (`MapDetailRules`, via `options.layout`) builds pavements, kerbs and markings from the same list. No part is raised by an offset to hide a fight.
- Ownership: ring roads are laid first (N and S whole, W and E between them), so a ring owns every crossing and every ring corner. The arterials then claim the centre in order (Gate, West, North, South) and stop flush at what is already taken. Roads stay level (top 0.4) and edge to edge, with no gaps.
- Pavements and kerbs run beside each road piece, stop at the edge of any crossing road, and are cut by each other (kerb wins). Markings (top 0.46, bottom 0.4) sit on one road piece and end 5 studs before its ends, so they never cross a junction.
- Tests: `tests/MapArt.spec.luau` builds the full map and the slice. It checks that there are no overlaps among road, pavement, kerb and marking pieces, at the same height and at any height. It also checks that the road surface has no gaps at 1-stud samples along and across every road, with the same top height, through the centre, crossings, corners and zone borders. `ZoneMap` now uses `require(script.Parent...)` so the specs can load it, and `luau_run.mjs` gives the MapArt spec a `Color3` stub.
- Known small cosmetic limit: at outer ring corners the pavement strip has a square notch, because the two sides' strips are not extended into the corner.

**[HUMAN] Studio check** (not run on this machine):
- [ ] Centre (0, 0): look close up and from far away (fly the camera out about 500 studs). The four arterials meet in one flat surface and nothing flickers. Drive a car and a bike across it.
- [ ] A ring crossing (for example x = 300, z = 0, where the +X arterial meets the Downtown ring): look close up and from far away. There is no flicker on the road or on the pavements and kerbs beside it, and the pavements stop at the road edge. Drive a car and a bike across it from both directions. There should be no bump.
- [ ] A ring corner (for example x = 300, z = -300): look close up and from far away. There is no flicker and no gap, and the kerbs meet cleanly. Drive a car and a bike around the corner.
- [ ] Warden arena (x = 1650, z = 0): the arena floor is cut around the +X Gate road. Look at where the road enters and leaves the floor, close up and from far away: no flicker, no bump; drive a car and a bike through the arena.
- [ ] Slice switch: repeat the three checks with the vertical slice off and on (`VerticalSliceConfig.ENABLED`). Roads stay connected in both.
- [ ] Street lamps still stand beside the roads and switch on at dusk.
- [ ] Zone gates still open and close, and the +X Gate road is level through the opening.
- [ ] StreamingEnabled: fly or drive outwards. Roads stream in and out with no gaps or flicker at the streaming edge, and the `Wall` and `Gate` stay loaded.

## Map size (halved, task 35)
The map is half the old width and depth: half-sizes 150 / 350 / 550 / 750 / 900, `ZoneMap.WALL_INNER` = 900 (taken from the Dead Zone config), wall 30 thick, roads 24 wide, Gate opening 40. Fixed positions are not typed: `Shared/MapLayout` works them out from the zone sizes (ring fraction), `Shared/FixedPositions` lists them all, and `Shared/BuildingLayout` keeps buildings off them. Resize by editing the zone configs only.

Re-tuned distances (see `output/SUMMARY-task35.md`): monster spawn 45-90, despawn 200, idle despawn 130, AI active radius 180, give-up max 180, streaming radius 512, vehicle abandon 100, lamp spacing 60, `ROAD_CLEARANCE` 20 (unchanged, player-sized). Spawns are refused near players and inside safehouse radii. The save record is unchanged (version 1): it holds no position, only safehouse and checkpoint names, so an old save respawns at the named safehouse of the new map (`SafehouseRules.respawnName` -> `Checkpoint_<Zone>`, else the spawn); `tests/MapDistances.spec` and `tests/MapLayout.spec` check those points are valid.

Positions (generated from the configs by `FixedPositions.list()`; Warden arena: centre x = 830, radius 60):

**Spawn and safehouses**

| Name | Zone | x | z |
|---|---|---|---|
| Spawn | Downtown | 37 | 37 |
| Safehouse_Downtown | Downtown | 75 | -60 |
| Safehouse_Suburbs | Suburbs | 250 | -60 |
| Safehouse_Industrial | Industrial | 450 | -60 |
| Safehouse_Wastes | Wastes | 650 | -60 |
| Safehouse_DeadZone | DeadZone | -825 | -60 |

**Vehicle slots**

| Name | Zone | x | z |
|---|---|---|---|
| VehicleSlot_Downtown_1 | Downtown | -49 | 60 |
| VehicleSlot_Downtown_2 | Downtown | 75 | -90 |
| VehicleSlot_Downtown_3 | Downtown | -100 | -75 |
| VehicleSlot_Downtown_4 | Downtown | 30 | 109 |
| VehicleSlot_Suburbs_1 | Suburbs | -176 | 200 |
| VehicleSlot_Suburbs_2 | Suburbs | 226 | -174 |
| VehicleSlot_Suburbs_3 | Suburbs | -250 | -226 |
| VehicleSlot_Suburbs_4 | Suburbs | 276 | 300 |
| VehicleSlot_Industrial_1 | Industrial | -400 | 426 |
| VehicleSlot_Industrial_2 | Industrial | 450 | -400 |
| VehicleSlot_Industrial_3 | Industrial | -476 | -438 |
| VehicleSlot_Industrial_4 | Industrial | 438 | 500 |
| VehicleSlot_Wastes_1 | Wastes | -626 | 610 |
| VehicleSlot_Wastes_2 | Wastes | 600 | -676 |
| VehicleSlot_Wastes_3 | Wastes | -650 | -600 |
| VehicleSlot_Wastes_4 | Wastes | 642 | 700 |
| VehicleSlot_DeadZone_1 | DeadZone | -799 | 825 |
| VehicleSlot_DeadZone_2 | DeadZone | 825 | -799 |
| VehicleSlot_DeadZone_3 | DeadZone | -825 | -768 |

**Keycards and keys**

| Name | Zone | x | z |
|---|---|---|---|
| KeySpot_FactoryGarageKey_1 | Industrial | -390 | 442 |
| KeySpot_FactoryGarageKey_2 | Industrial | 460 | -384 |
| KeySpot_FactoryGarageKey_3 | Industrial | -464 | -454 |
| KeySpot_DeadZoneBunkerKey_1 | DeadZone | -810 | 810 |
| KeySpot_DeadZoneBunkerKey_2 | DeadZone | 810 | -810 |
| KeySpot_DeadZoneBunkerKey_3 | DeadZone | -820 | -783 |
| KeySpot_WastesDepotKey_1 | Wastes | -616 | 666 |
| KeySpot_WastesDepotKey_2 | Wastes | 590 | -658 |
| KeySpot_WastesDepotKey_3 | Wastes | -680 | -616 |
| KeySpot_SuburbsHouseKey_1 | Suburbs | -174 | 184 |
| KeySpot_SuburbsHouseKey_2 | Suburbs | 236 | -320 |
| KeySpot_SuburbsHouseKey_3 | Suburbs | -260 | -210 |
| KeySpot_SuburbsHouseKey_4 | Suburbs | 288 | 284 |
| KeySpot_DowntownGarageKey_1 | Downtown | -45 | 90 |
| KeySpot_DowntownGarageKey_2 | Downtown | 64 | -120 |
| KeySpot_DowntownGarageKey_3 | Downtown | -90 | -105 |
| DowntownSuburbs.keyPickup | Downtown | 60 | -45 |
| IndustrialWastes.keyPickup | Industrial | 450 | 438 |
| WastesDeadZone.keyPickup | Wastes | -628 | -626 |
| SuperKey_FoundryKeycard | Industrial | -400 | -376 |
| SuperKey_WastesKeycard | Wastes | 600 | -576 |

Review fix: `tests/MapLayout.spec` now also checks that no two fixed positions overlap (footprint half sizes; the tutorial bike's own slot and a gate's own parts excepted). Downtown slot 2 moved off the Downtown safehouse (75, -60) and its stash/trader props, Wastes slot 1 off the Railgun bunker, and key spots and one fuel spot were nudged off vehicle slots and parts.

The Suburbs-Industrial gate uses a 4-digit code (notes in Suburbs), the Industrial-Wastes gate uses fuses and a lever, and Wastes-DeadZone a bridge; see `ZoneGatesConfig`.

### [HUMAN] Studio checklist (map size)
- [ ] Walk Downtown to Suburbs using the keycard route: find the keycard, open the reader at the gate barrier, and pass through without getting stuck.
- [ ] Toggle the vertical slice switch on and off; zones, gates and spawn are valid in both.
- [ ] Load an old save (made before this change): the player appears at a valid spot (not in a building, wall or outside the map) and gates opened earlier stay open.
- [ ] Gate barriers line up with the roads (24 wide) and the Gate opening (40 wide); no gaps beside a barrier.
- [ ] Monsters never appear next to you or inside a safehouse; the map feels full at night and streaming (512) shows no pop-in at the edges.
- [ ] Warden arena fits in the Dead Zone ring by the Gate; lamps (spacing 60) and buildings don't overlap roads or fixed items.

## Map 2: buildings in rows and planned loot spots

Buildings now stand in rows along the roads, facing the street (`Shared/BuildingLayout`, pure and seeded). Downtown and Suburbs also have side streets (`sideStreets` in their zone configs, read by `ZoneMap.getSideStreets`), so there are proper blocks. Downtown buildings are tall and close to the pavement. Suburbs houses are low, set back, and have a garden. Loot in Downtown and Suburbs comes from `Shared/LootSpots` (by doors, in alleys, by wrecks, in yards, with pavement as a fallback), about one spot every 40-50 studs. Industrial, Wastes and Dead Zone still use region loot. `LootService.randomSpot` no longer lands loot on roofs: it skips building and detail parts, rejects any hit higher than 2 studs above ground, and rejects roads and building footprints.

### Buildings, loot spots and parts per zone (default seed, `Performance.spec` and `LootSpots.spec` on the real Luau VM)

| Zone | Buildings | Loot spots | Building parts | Detail parts (limit) | Total parts |
|---|---|---|---|---|---|
| Downtown | 35 (30-40) | 51-53 | 105 | 1200 (1200) | 1305 |
| Suburbs | 55 (50-60) | 106-107 | 220 | 1200 (1200) | 1420 |
| Industrial | 38 | region loot | 114 | 700 (700) | 814 |
| Wastes | 14 | region loot | 42 | 350 (350) | 392 |
| Dead Zone | 11 | region loot | 33 | 300 (300) | 333 |

- Loot spot counts are for 3 seeds (the default, 11 and 2024). The worst distance from a street point to the nearest spot is 32.3-36.6 studs (target 50).
- Wastes and Dead Zone show fewer buildings than their configs (24 and 19) because `PerfRules.buildingCount` scales low-LOD zones down. Industrial is medium LOD and keeps its config count.
- Part counts use the spec's stand-in roads and detail props, so they are estimates. A real count needs Studio. Houses add a lawn, and every building adds a door. Both are inside the 4-parts-per-building budget the spec checks. `PerformanceConfig` limits are unchanged.
- Loot respawn on planned spots is slower (`PLANNED_RESPAWN_MULT`: Downtown x3, Suburbs x1.25), so refill income is at most 2x the old. Details are in `output/balance-report.md`. `weaponTiers` are unchanged.
- Tests: `tests/BuildingLayout.spec.luau`, `tests/LootSpots.spec.luau`, `tests/LootSupply.spec.luau`, `tests/Performance.spec.luau`.

### [HUMAN] Studio and low-end phone checklist (nothing here was run in Studio or on a device)
- [ ] FPS: Downtown and Suburbs hold an acceptable frame rate in Studio and on a low-end phone, with the most buildings in view (the Downtown centre and a long Suburbs street).
- [ ] Streaming pop-in: with StreamingEnabled, buildings, gardens and loot stream in and out without gaps, floating parts or errors while you run or drive along a street.
- [ ] Part counts: count the descendants of `Map.Details.<Zone>` and of the buildings folder. They match the table, and no zone goes over its `PerformanceConfig` limit.
- [ ] Layout: buildings face the road, Downtown looks tall and tight, Suburbs houses have a garden, and side streets make clear blocks. No building touches a road, gate, safehouse, spawn point or vehicle slot.
- [ ] Loot visibility: guns and containers can be seen from the street by doors, in alleys, by wrecks and in yards. A player walking any street finds something within about 50 studs.
- [ ] No loot on roofs: look at roofs from a high point and with a fly camera. Rejoin and reload a few times with the same seed. No gun or container sits on a roof, inside a building, in a road or on a prop.
- [ ] Respawn pace: clear a Downtown street and check that items come back slowly (about 6 minutes for pickups). Players should not gear up much faster than before.
- [ ] Vertical slice: with the switch on, only Downtown and Suburbs are built. With it off, every zone is, and the same seed gives the same layout.
- [ ] Clear space: gates, safehouses, the spawn point and vehicle slots are reachable from the streets.

## Enterable buildings (Map 3)
About a third of the buildings in Downtown (13 of 35) and Suburbs (18 of 55) can be walked into, on the ground floor only. The rest stay solid blocks. Types: shop, house, garage, clinic, and one police station (Downtown). Each has a doorway on the road side (6 wide, 9 tall, no door to open), windows, a ceiling, one or two rooms and simple furniture made from parts (shelves, counters, beds, tables, lockers).

| File | What it holds |
|---|---|
| `Configs/Zones/InteriorsConfig.luau` | Room layouts as plain data: templates per type (rooms, partitions, doorways, windows, furniture, loot), furniture parts, loot themes, the type mix per zone. |
| `Shared/InteriorBuilder.luau` | The one shared builder: template + building footprint -> part definitions, rooms, loot spots, key spot. Pure. |
| `Shared/InteriorPlan.luau` | Which buildings are enterable and of which type (seeded), themed loot roll, registry for the services. Pure. |
| `MapBuilder.buildInterior` | Makes the parts of every interior from the builder's output (`Map.Interiors.<Zone>.<building>`). |

- Loot: clinic = Medkit/Bandage, garage = RepairKit (tools) and the vehicle key, police station = ammo and armour, shop and house = small mixed stashes. Indoor loot sits on the floor or on furniture (`LootService.spawnIndoorContainer`).
- The Downtown **Police Keycard** lies on the locker in the police station (`ZoneGatesConfig` spot `PoliceStation`; the configured x/z is only the fallback). Each `VehicleSpawnConfig.KEYS` spot with place `Garage` or `House` in Downtown/Suburbs gets the nearest free building and that type, and the key lies on its furniture.
- Monsters: `SpawnRules.pickSpawnPoint` and the Howler/Hive summons skip every building footprint (2 studs margin), so nothing spawns indoors or on a roof. Monsters path in and out through the doorway (agent radius 2 fits; the spec flood-fills at that size).
- Night: each room has one dim lamp (brightness 0.55, range 13) tagged `StreetLight`, so `DayNightService` turns it on at dusk and night only; the windows are 55% see-through glass.
- Limits: interior parts per zone are capped by `PerformanceConfig.interiorPartLimits` (Downtown 560, Suburbs 680); `detailPartLimits`, LOD, StreamingEnabled and the vertical slice are unchanged (interiors only exist in the high-detail slice zones).
- Spec: `tests/Interiors.spec.luau`. Counts and part totals: `output/SUMMARY-map3.md`.

### [HUMAN] Studio checklist (not run on the Linux dev machine)
- [ ] Walk into one of each type: shop, house, garage, clinic, and the police station (Downtown). Doorway is easy to walk through, no invisible wall, you can reach every room, nothing floats or sticks through a wall.
- [ ] Check the loot: medical items in the clinic, RepairKit and the vehicle key in garages/houses, ammo and armour in the police station. Pick up the Police Keycard from the evidence locker and open the Downtown checkpoint with it.
- [ ] Fight a monster inside one building at night: it follows you in through the doorway, paths round furniture between rooms, and can leave again. Check no monster appears inside a building or on a roof.
- [ ] Look at night from outside and inside: you can see shapes through the windows, the room is dim but not bright, the lamps switch off in the morning.
- [ ] Check the camera indoors: no clipping through the ceiling or walls, zooming in a small room is comfortable, the camera does not jump when you walk through the doorway.
- [ ] Check frame rate and memory with several players near Downtown (StreamingEnabled on): interiors stream in and out without holes.
## Game Passes

Seven one-time passes, configured in `src/ReplicatedStorage/Configs/Monetization/GamePassConfig.luau` (ids are placeholders, `passId = 0`). Pure rules are in `Shared/GamePassRules.luau`, and the server side is in `GamePassService` and `PassPerksService`.

| Pass | Robux | Effect |
|---|---|---|
| Bigger backpack | 199-399 | 8 -> 12 inventory slots |
| 2x Scrap | 299-599 | Scrap multiplier 2 |
| Garage | 249-499 | Store one vehicle you have found at a safehouse and respawn it once per life |
| Fast travel | 149-299 | Travel between safehouses you have already unlocked |
| Bigger stash | 99-249 | Stash 16 -> 24 |
| VIP | 299-499 | Name tag, VIP safehouse room, +10% Scrap (2x + VIP = 2.2), cosmetic pack |
| Starter kit | 149-299 | Spawn with Bat + Revolver (Common/Uncommon) |

- Ownership is checked on the server only (`UserOwnsGamePassAsync` in pcall with retries) and cached per player. `PromptGamePassPurchaseFinished` re-checks ownership server-side. The client only asks to open the prompt.
- No pass gives damage, a higher-tier weapon or a zone skip. `GamePassRules.validate` rejects those, and the spec proves it.
- Fast travel never writes `SafehouseUnlocked` or gate attributes. The garage allows one respawn per life and only for vehicle kinds the player has found.
- If a pass lapses, held items are kept. New items just can't go into the extra slots.
- **Scrap multiplier:** `ScrapService.earn` applies it to kill, boss and container Scrap. Fractions carry over to the next award (per session). Refunds are not multiplied.
- **Robux cosmetics:** the prompt opens, and a receipt is accepted, only while the save session can write (loaded, not read-only).

### [HUMAN] checklist
- [ ] Create the 7 Game Passes in Creator Hub.
- [ ] Paste their ids into `GamePassConfig` (`passId`) and set prices within the ranges.
- [ ] Test purchases in Studio with test accounts, including a mid-session purchase.
- [ ] Check the garage prompts and the VIP door's collision group in Studio.
- [ ] Make the real VIP room and cosmetic pack art, then fill in the cosmetic ids.
- [ ] With a test account that owns 2x Scrap, check that a kill and a container pay double.

## Finding guns, vehicles and the way out (Map 4)

### Controls
| Action | PC | Phone | Gamepad |
|---|---|---|---|
| Take loot / open container | `E` (hint "Press E to take") | tap the prompt ("Tap to take") | `ButtonX` (glyph shown) |
| Open/close the map | `M` | "Map" button (top-right, at least 44px) | `R1` |

- **Compass (ZoneHud):** icons with distance for the nearest unlocked vehicle, the nearest discovered safehouse and the current goal ("Find the keycard", gone once you have it: players find the gate themselves). Ordinary loot is never marked. Distances come from server snapshots (`NavUpdate`, about 1 per second), so markers work for targets that are streamed out.
- **Map screen (`MapHud.client`):** zones, roads, the exit Gate, every discovered safehouse, party members and vehicles you have already seen. It asks the server for a fresh snapshot (`RequestNavMap`) when opened.
- **Pickup hint (`PickupHint.client`):** shown at most 4 times per input type, and not again after your first pickup with that input type. It reports to the server through `HintShown`.
- **Start kit (`StartKitService`):** a pistol near DowntownSpawn for each player with no gun, and one unlocked car within about 60 studs. It does not duplicate TutorialService's pistol or bike, or an existing start car.
- **Look:** safehouse pads are blue with a "Safehouse" sign (loot is green). Containers show a "Search: <label>" sign within 30 studs.
- **Secrets:** the server builds each snapshot from a fixed field list. Gate codes and notes are never sent, and the keycard spot is sent only once its zone is reached. New remotes `RequestNavMap` and `HintShown` have limits in `PerformanceConfig.REMOTES` (through `RemoteGuard`).
- **Tests:** `tests/NavRules.spec.luau`, `StartKitHints.spec.luau`, `NavSnapshot.spec.luau`, `NavView.spec.luau`.

### [HUMAN] Studio checklist (nothing here has been run in Studio)
**PC**
- [ ] Spawn in Downtown: a pistol lies close by and one unlocked car is a short walk away. Rejoin or respawn with a gun: no second pistol appears. Finish the tutorial: no duplicate bike or pistol.
- [ ] Compass shows vehicle, safehouse and goal icons with distances. Walk far away with StreamingEnabled on: icons and distances stay correct when the target is streamed out.
- [ ] Goal text: "Find the keycard" first, nothing once you pick up the keycard.
- [ ] `M` opens and closes the map: zones, roads, exit Gate, discovered safehouses only, party members, seen vehicles. A vehicle you have not seen is not drawn.
- [ ] Walk near loot: "Press E to take" shows. It stops after 4 showings and after your first pickup.
- [ ] Safehouse pads are blue with a "Safehouse" sign and look different from green loot. Containers show "Search: ..." within about 30 studs and hide when opened.
- [ ] Locked zones: no code notes appear anywhere in the UI or map.

**Phone**
- [ ] Compass rows, the "Map" button, the map and the hint do not overlap the existing HUD frames (health, ammo, hotbar, buttons) at small and large phone sizes, portrait and landscape.
- [ ] The "Map" button is easy to tap; the map fits the screen and closes again. The hint reads "Tap to take" and tapping the prompt takes the item.

**Gamepad**
- [ ] `R1` toggles the map, and `DPadUp` only uses a medkit. The hint shows the ButtonX glyph and `ButtonX` takes the item. Hints still follow the 4-showings and first-pickup rules for the gamepad.
- [ ] Switching between keyboard, touch and gamepad changes the hint text and counts per input type.
