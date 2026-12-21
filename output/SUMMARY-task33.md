# Task 33 summary: building and street detail

- `Shared/MapDetailRules.luau` is a pure module with a seeded RNG. It makes windows (some lit at night), doors, roof edges, awnings and signs, pitched roofs and porches, pavements, kerbs, markings, bins, benches, fences, trees and `Wreck_*` cars. It also makes the zone extras. It drops any prop that overlaps a road or a protected area and caps the parts.
- `PerformanceConfig.detailPartLimits`: Downtown 1200, Suburbs 1200, Gate 1200 (high), Industrial 700 (medium), Wastes 350 and Dead Zone 300 (low). `PerfRules.detailLimit` reads it.
- `MapBuilder.buildDetails` builds the details per zone, only for zones the vertical slice allows, and applies LOD. StreamingEnabled and ModelStreamingMode are untouched.
- `tests/MapDetail.spec.luau` (21 tests) covers limits, LOD order, determinism, road and protected-area overlap, small props, wrecks, zone extras and the slice filter. All specs pass and all 125 src files compile (`output/test-run.txt`).
- README has a "Map detail" section with the part-count table, seed and limit instructions and a [HUMAN] checklist.
- Generated counts at the default seed equal the limits (stand-in roads and buildings). The real counts in Studio are unknown.
- Not verified: none of the `MapBuilder` code has run in Studio. The wedge slope direction was guessed. Loot containers are random at run time, so one could land on a prop.
