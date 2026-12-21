# Task 35 step 2: map sizes and fixed positions
- Zones 150/350/550/750/900; ZoneMap.WALL_INNER = Dead Zone outer edge, WALL_OUTER = +30. Road 24, gate 40 unchanged.
- New `Shared/MapLayout`: positions are `L.coord(zone, sign, fraction)` (inner + fraction * ring width), `L.safehouse`, `L.spawn`, `L.exitZ`, `L.outer`. Resize = edit zone configs only.
- Converted: VehicleSpawnConfig, ZoneGatesConfig (barriers/controls/notes/fuses/lever/keys/halfSize), SafehouseConfig, SuperWeaponSources, TutorialConfig (bike marker = Downtown slot 1), HudRules.GATE_X, WardenConfig, MapBuilder (spawn, checkpoints, arena cover).
- Safehouses now at x = ring mid, z = -60 (was +60) so the Downtown one is not beside the spawn; Dead Zone safehouse is on the west side (x = -825) so it stays off the Warden arena.
- Warden arena radius 110 -> 60 (trigger 75), centre = WALL_INNER - radius - 10 = 830: the old arena did not fit the 150-wide Dead Zone ring.
- Building counts unchanged (BUILDINGS_PER_ZONE); fit not verified, task 2 handles density.
- Not done yet (later steps): distance tuning (spawn/despawn/idle/lamp/clearance/streaming/abandon), new position/tiling/old-save specs, README.
- Specs: updated size-bound numbers (Hud, MapArt, Safehouses, VerticalSlice, ZoneGates, Tutorial); runner stubs Color3 for five more specs. All specs pass, 126 src files compile.
