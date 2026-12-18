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
