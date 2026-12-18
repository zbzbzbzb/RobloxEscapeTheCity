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
