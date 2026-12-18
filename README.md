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
| Downtown | 0-300 |
| Suburbs | 300-700 |
| Industrial | 700-1100 |
| Wastes | 1100-1500 |
| DeadZone | 1500-1800 |
| Wall | 1800-1830 (Gate: 40-stud opening in the +X wall, centred on z=0) |

Four 24-stud arterial roads run from the centre to the wall (the +X one passes through the Gate), and a ring road lies on each zone boundary. `Map.Regions` holds invisible `<Zone>Region_<n>` parts with a `ZoneName` attribute for spawning and UI. `default.project.json` enables StreamingEnabled (target radius 1024, min radius 256); `Wall`, `Gate` use Persistent streaming.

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

- **Config** (`Shared/DayNightConfig.luau`): `DAY_SECONDS`, `NIGHT_SECONDS`, `DUSK_SECONDS`, `DAWN_SECONDS`, `CLOCK` ranges, `DAY_LIGHTING`/`NIGHT_LIGHTING` (Ambient, OutdoorAmbient, Brightness, fog), `DAY_DENSITY`/`NIGHT_DENSITY`, `DANGER_ZONES_AT_NIGHT`.
- **Pure maths** (`Shared/DayNightMath.luau`): `getPhase(t)`, `getClockTime(t)`, `secondsUntilNight(t)`, `isNightDanger(zone, phase)`, `lerpLighting(nightAmount)`, `nightAmount(t)`. `t` wraps by modulo.
- **Service** (`Systems/DayNightService.luau`, started from `Main.server.luau`): `start()` (idempotent), `getPhase()`, `isNight()`, `isDangerFor(zone)`, signal `PhaseChanged:Connect(function(new, old) end)`. Only the server writes `Lighting.ClockTime`; clients never do.
- **Events:** `Remotes.PhaseChanged` (FireAllClients with `'day'|'dusk'|'night'|'dawn'`) and the server signal above.
- **Attributes on Workspace:** `DayPhase` (string) and `NightStartsAt` (server time, compare with `workspace:GetServerTimeNow()`).
- **Danger:** `isNightDanger` is true for Downtown, Suburbs and Industrial at night only.
- **Street lights:** `MapBuilder` places lamps tagged `StreetLight` with a disabled `PointLight`. The service enables them at dusk/night and disables them at dawn/day, including lamps added later.
- **HUD:** `UI/DayNightHud.client.luau` shows the countdown and a phase banner.
- **Tests:** `tests/DayNightMath.spec.luau` (needs Lune or Luau; output in `output/test-run.txt`).

**[HUMAN] Studio play-test:** run `rojo serve`, press Play and wait through a full cycle (or lower `DAY_SECONDS`/`NIGHT_SECONDS`). Check that the sky, ambient and fog darken at dusk, street lights switch on and off at the right phases, the HUD countdown matches, and the banner appears. Lighting, fog and lights cannot be checked on this machine.

## Health, armour, death and respawn
- **Config** (`Shared/HealthConfig.luau`): `MAX_HEALTH` 100, `MAX_ARMOUR` 100, `HEALING_ITEMS` (Bandage heal 25 / 2s, Medkit heal 75 / 5s), `HEAL_COOLDOWN`, `RESPAWN_DELAY`, `LOOT_ON_DEATH = "keep"`, and `DOWNED` (`ENABLED`, `BLEEDOUT_SECONDS`, `REVIVE_SECONDS`, `REVIVE_RANGE`, ...).
- **Pure maths** (`Shared/HealthMath.luau`): `applyDamage(health, armour, dmg) -> (health, armour, absorbed)` (armour first, floor 0, negative/NaN damage ignored), `heal`, `addArmour` (clamped), `shouldGoDowned`, `pickRespawnPoint` (falls back to `DowntownSpawn`).
- **Service** (`Systems/HealthService.luau`, `HealthService.start()` from `Main.server.luau`, idempotent). Any drop in `Humanoid.Health` is re-run through armour. Server API: `damage(player, amount)`, `addArmour(player, amount)`, `revive(target, rescuer?)`.
- **HUD:** `UI/HealthHud.client.luau` (bars, heal progress, downed text; keys 4 = Bandage, 5 = Medkit; Downed banner with bleed-out countdown).
- **Checkpoints:** `MapBuilder` makes one `Checkpoint_<Zone>` safehouse marker per zone (Downtown to DeadZone) in `Map.Checkpoints`, tagged `Checkpoint`. Touching one while alive sets the player attribute `LastCheckpoint`. On respawn the character is moved to that marker, or to `DowntownSpawn` if there is none (or it is missing).

**Loot is kept on death (`LOOT_ON_DEATH = "keep"`).** Why: there is no inventory system yet, so dropping has nothing to drop; the map is huge and the core loop is pushing outwards, so losing a legendary gun to a far-away corpse would punish players harshly; and a respawn at the last safehouse already costs time and distance. Armour is worn gear and resets to 0 on respawn. Revisit when inventory exists (`"drop"` is not implemented). Healing items are not consumed yet for the same reason: the server validates and applies them, but there is no stock to decrement.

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

Server API: `HealthService.damage(player, amount, source?)`, `useHealingItem(player, itemName)`, `addArmour(player, amount)`, `revive(target, rescuer?)`. Requests are rate-limited to one per `REQUEST_MIN_INTERVAL`. Checkpoint parts carry a `CheckpointName` attribute.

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

## Manual steps (HUMAN)
These need the Roblox Studio GUI and a Roblox account. They cannot be done on the Linux dev machine or by automation.
1. Install Roblox Studio (Windows/macOS) and sign in.
2. Create a new Baseplate place, or open `EscapeTheCity.rbxl` from `rojo build`.
3. Install the Rojo plugin (Rojo 7.4.x, matching `aftman.toml`).
4. Run `rojo serve`, then click Connect in the plugin.
5. Save the place, then **File > Publish to Roblox** to create or update the experience.
6. Set up place settings (Studio API access for DataStores, max players) as needed.
