# Task 35 step 4: layout specs
- New tests/MapLayout.spec.luau (13 tests): sizes; (a) every fixed position in its zone; (b) off roads; (c) not in walls/barriers/buildings; (d) tiling for full map + slice; (e) old v1 saves migrate to valid points.
- New pure Shared/FixedPositions (one list of all fixed positions) and Shared/BuildingLayout (building placement moved out of MapBuilder, rng injectable, now avoids fixed positions, arena, barriers). MapBuilder uses both; building counts unchanged (all fit, spec-checked over 20 seeds).
- SaveRules.respawnPoint takes optional isBlocked(x,z); a saved position inside a building falls back to checkpoint/spawn.
- Gate barriers/readers sit on roads on purpose (exempt from the road check); barrier on a ring edge may be in the `from` or `to` zone.
- MapDetail and Hud specs now derive sizes from ZoneMap.
