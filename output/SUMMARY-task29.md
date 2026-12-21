# Task 29 - Performance and anti-exploit pass

## Done
- `Configs/PerformanceConfig.luau`: every number (streaming, monster caps, pool, idle despawn, AI tiers, LOD, remote limits).
- `Shared/PerfRules.luau` and `Shared/RemoteGuardRules.luau`: pure rules. `Systems/RemoteGuard.luau`: thin Roblox wrapper.
- All 20 client remote connections (Weapon, Health, Safehouse, Inventory, Tutorial, ZoneGate, Party, Car, Vehicle) now use `RemoteGuard.connect` with rate limit, argument validators, and reach checks for fire, revive and gate code. `grep -rn OnServerEvent src` shows only RemoteGuard.luau.
- Server-authoritative: damage, loot and trades were already computed on the server; the client sends only ids, slots and an aim. No currency exists yet.
- MonsterSpawnerService: global and per-zone caps on every spawn, model pooling (ServerStorage/MonsterPool), idle far despawn. MonsterAiService: distance-tier tick rates, dormant beyond 220 studs.
- MapBuilder: low-detail far zones (fewer lamps and buildings, no lights/poles/shadows).
- StreamingEnabled was already in `default.project.json`; numbers now match PerformanceConfig (checked in test-run.txt).
- `tests/Performance.spec.luau` (38 tests). README section and [HUMAN] checklist added.

## Run
- `node output/luau_run.mjs /tmp/lw . <all 28 tests/*.spec.luau names>` on the real Luau VM (luau-web, installed offline in /tmp/lw), re-run after the pool fix: all 28 specs (including Performance) report 0 failed, 492 PASS lines, all 119 src files compiled. Output in `output/test-run.txt`.

## NOT run
- Nothing was run in Roblox Studio: RemoteGuard, the spawner pool, AI throttle and MapBuilder LOD are compiled and their pure parts tested, but never run in-game. Behaviour such as pooled-model reuse (animations, attributes, humanoid state) is untested in a real engine.
- No real devices: low-end phone testing is a [HUMAN] task (README checklist). No FPS or memory numbers exist.
- No type check (Luau analyze/selene) was available; only compile + specs.
- No Docker, Supabase or live service used.

## Review pass (follow-up)
- Checked: `OnServerEvent`/`OnServerInvoke` appear only in `RemoteGuard.luau`. All 19 guarded remotes have a rate limit and validators. Fire, revive and the gate keypad also get a reach check through `RemoteGuard`. Loot pickup, vehicle enter and bike enter, container open, and revive prompts are server `ProximityPrompt`s that re-check range, state and claim on the server. The safehouse remotes check the player's position in `gate()`. No client sends damage, loot or item stats. Damage and loot are rolled on the server.
- Caps: natural, night-wave, Howler, Hive Mother and Warden-summon spawns all go through `spawnMonster`, which checks `capRoom`. The Warden boss is a single fixed model outside the caps.
- Fix: a pooled monster reused after being cloaked (Crawler) stayed see-through, and kept its old velocity. `takePooled` now resets part transparency and velocity. The cleared attribute list is now `PerfRules.POOL_CLEAR_ATTRIBUTES`, with a spec in `Performance.spec.luau`. Health, MaxHealth, state, WalkSpeed and attributes were already reset on reuse. No tags are added to monsters.
- Still true: nothing ran in Roblox Studio, so the Roblox-side services (`RemoteGuard`, spawner, AI) were compiled but not executed. No phone or FPS testing was done; that is a [HUMAN] task with a checklist in the README. No currency exists in the codebase, so none was added or guarded.
