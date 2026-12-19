# Task 16 - Vehicle system: bikes

Added `Configs/Vehicles/BikeConfig`, `Shared/BikeMath`, `Systems/VehicleService` (started in `Main.server.luau`), `Input/BikeController.client`, remotes `VehicleState` / `RequestExitVehicle`, `tests/Bikes.spec.luau` (16 tests). `WeaponService.ramMonster` is unchanged except the stale TODO comment; the service calls it with a per-monster cooldown.

## Ran on the real Luau VM (`output/test-run.txt`)
`node output/luau_run.mjs /tmp/lw "$PWD" DayNightMath HealthMath MonsterAi MonsterDamage MonsterRoster MonsterRosterWiring WastesRoster DeadZoneRoster DeadZoneElites MonsterSpawner SuperWeapons WeaponTiers Weapons Warden Bikes`: 15 specs, 197 tests passed, 0 failures (re-run again in the final step). The runner compiles every file in src/, so VehicleService and BikeController are syntax-checked.

## NOT run
- Everything Roblox-side: chassis physics (does it balance, steer, drive the right way), prompts, seating, exit, crash ejection, flip/respawn, ramming, network ownership, HUD, touch/gamepad input. No Studio here.
- No strict type-check, selene, stylua or Rojo build.
- `AlignOrientation` PrimaryAxisParallel in OneAttachment mode and `FORWARD_SIGN` are best guesses; may need changes in Studio.
- No car system exists, so `DEFAULT_CAR` in BikeConfig is a stand-in reference (speed 70, hp 400).
- A toolbox/community kit was not used (cannot be downloaded here); the chassis is built in code.
- All numbers untuned; bikes are block placeholders without sounds. Bikes are not saved with player progress.
