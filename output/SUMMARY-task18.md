# Task 18 - Vehicle spawns, keys and fuel (step 2: server wiring)

Added `Systems/VehicleSpawnerService.luau` (slots, cap, abandon sweep, respawn, key and jerry-can pickups) and `Systems/VehicleAccess.luau` (RequiredKey / Key_<id> gate). `VehicleService`/`CarService`: removed `spawnAll`, old per-service respawn (now a destroyed-handler), bike/car teleport-home on abandon; added `count`, `isTracked`, `emptySince`, `despawn`, `setDestroyedHandler`, and for cars `setFuelFraction`, `findFor`, `addFuel`; key check in `tryEnter` and in the seat-occupant handler. `Main.server.luau` starts the spawner. README section and [HUMAN] checklist added.

## Verified
Real Luau VM, `output/test-run.txt`: all 17 specs, 234 PASS (VehicleSpawn: 13 tests, incl. kind/zone existence), 0 failed. The runner also compiles every file under `src/`, so the new/changed services are syntax-checked (it caught and I fixed one invalid `(a, b)?` type).

## NOT verified
- Nothing ran in Roblox: spawning, cap at runtime, despawn/respawn, key refusal, seat-touch eject, prompts and jerry-can refuel are untested (only the pure rules in the spec are).
- Key/jerry-can/slot x/z are not checked against MapBuilder blockouts. `--!strict` is not type-checked (no selene/stylua here).
- Keys are per-player one-time pickups that stay in the world; keys are lost on rejoin (no saving yet).
