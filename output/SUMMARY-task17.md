# Task 17 - Vehicle system: cars and trucks

Added `Configs/Vehicles/CarConfig` (Car, ArmouredTruck), `Shared/CarMath` (pure), `Systems/CarService` (started in `Main.server.luau`), `MonsterAiService.setVehicleHitHandler`, window-shooting rule and own-vehicle raycast exclusion in `WeaponService`, fuel bar in `BikeController`, `tests/Cars.spec.luau` (24 tests), and a README section with a [HUMAN] checklist.

## Ran on the real Luau VM (`output/test-run.txt`)
16 specs (including Bikes and Cars), 221 tests passed, 0 failed, run through `output/luau_run.mjs`. Covered: config relations (truck slower, more hp, ram multiplier > 1, 4 seats), `CarMath.validateAll` returns no errors, fuel (empty tank gives zero target speed, fuel disabled never stops the vehicle), seat allocation, window-shoot rule, monster/occupant damage, ram damage, explosion falloff. The runner defines every `src/` file, so a syntax error would fail the run, but `test-run.txt` has no separate "all files compiled" line.
Bug found by the spec and fixed: `CarMath.fuelEnabled(nil)` crashed.

## NOT run (everything Roblox-side)
- `CarService` and the edited `WeaponService`/`MonsterAiService`/`BikeController`: compile-checked only. No Studio here.
- Chassis physics (constraints, motors, servo steering, balance, flipping, driving direction and feel).
- Network ownership: `SetNetworkOwner(driver)` / `SetNetworkOwner(nil)` is visible in the code (`CarService.luau`) but its effect was not observed or tested with 2 players.
- Prompts, seating, exit, HUD (hp/fuel bars), touch/gamepad input.
- Real `Explosion` and splash damage in the engine, respawn timing, monsters hitting vehicles, truck ramming through `Touched`.
- Window shooting: seat rule is spec-tested as pure maths only; whether shots reach targets and ignore the own vehicle is unverified.
- No strict type-check, selene, stylua or Rojo build. All numbers untuned; vehicles are block placeholders; fuel is not saved.
