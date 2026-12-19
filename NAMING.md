# Naming conventions

## Casing
- **PascalCase**: services, folders, ModuleScripts, Scripts, instances, types (`ZoneService`, `MonsterTemplates`).
- **camelCase**: local variables, functions, parameters, table fields (`local currentZone`, `function spawnMonster()`).
- **UPPER_SNAKE_CASE**: constants (`MAX_MONSTERS_PER_ZONE`). Constants shared by server and client live in `Shared/Constants.luau`.

## File suffixes
| Suffix | Becomes | Where |
|---|---|---|
| `.server.luau` | Script (server) | ServerScriptService |
| `.client.luau` | LocalScript | StarterPlayerScripts / StarterCharacterScripts |
| `.luau` | ModuleScript | anywhere |

A folder containing `init.luau` (or `init.server.luau`) becomes that script. Use `init.meta.json` with `{"className":"Folder"}` for plain folders that must be kept.

## Remotes
- Named **VerbNoun** in PascalCase: `RequestFireWeapon`, `ZoneChanged`, `DamageDealt`.
- Client-to-server requests start with `Request`; server-to-client notifications use a past-tense or event noun (`ZoneChanged`).
- Use RemoteEvent by default; RemoteFunction only when a reply is essential, with the suffix `Func` (`GetInventoryFunc`).
- All remotes are created in `ReplicatedStorage/Remotes/init.luau`. The server validates every argument.

## Configs
- Modules in `ReplicatedStorage/Configs/<Weapons|Monsters|Zones>/`, named `<Thing>Config`: `PistolConfig`, `RunnerConfig`, `DowntownConfig`.
- A config returns a plain table of data with no behaviour.

## Templates (ServerStorage)
- Monsters in `MonsterTemplates`: `<Zone>_<Monster>`, e.g. `Downtown_Shambler`, `DeadZone_Juggernaut`. Zone names match `Constants.ZONES`.
- Loot in `LootTemplates`: `<Tier>_<Item>`, e.g. `Common_Pistol`, `Legendary_Rifle`, `Super_PlasmaCannon`.
- Tiers: Common, Uncommon, Rare, Epic, Legendary, Super.

## Git
- Branches: `<type>/<short-kebab-description>` (`feat/zone-spawner`, `fix/remote-validation`).
- Commits: imperative mood, subject under 72 chars, optional prefix (`feat:`, `fix:`, `docs:`, `chore:`).
- Do not commit `.rbxl`/`.rbxlx` build output.
