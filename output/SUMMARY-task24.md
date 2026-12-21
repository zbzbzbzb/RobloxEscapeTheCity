# Task 24 · HUD

**Nothing ran in Roblox Studio; no live service was contacted.**

## What was built
- `Shared/HudRules.luau` (pure): `dangerLevel`, `zoneBanner`, `compassHeading`, `exitHint` (+ `cardinal`, `relativeAngle`, `zoneNames`).
- `UI/ZoneHud.client.luau`: zone banner, danger pill, compass with exit marker. Listens to `Remotes.ZoneChanged` and the `DayPhase` attribute.
- `DayNightHud`: clock moved top-centre to top-right (overlapped the boss bar) and now says `Day - night in` / `Dusk - night in`.
- Health/armour, ammo, night countdown and boss bar stay in `HealthHud`, `InventoryHud`, `DayNightHud`, `BossHud` (nothing duplicated).
- README "HUD" (element table + [HUMAN] checklist); `tests/Hud.spec.luau` (13 tests); `output/luau_run.mjs` gives the Hud spec the Color3 stub.

## Verified
- `output/test-run.txt`: all 23 specs pass, 0 failed; all 98 src files compile on the real Luau VM.

## Not verified
- `ZoneHud` and the `DayNightHud` edit only compiled: not type-checked, not run in Studio. Layout/overlap at real resolutions, the banner fade, compass direction and the hidden player list are on the [HUMAN] checklist.
- The ZoneChanged remote on the client and the default `Zone` attribute path were never exercised.
- No minimap (compass only). stylua/selene not run.
