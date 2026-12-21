# Task 32 summary: map materials

- Config: `Configs/Zones/MapArtConfig.luau` (5 zones + outerWall, built-in materials only, fixed seed); `MapBuilder` reads it.
- Helpers: `Shared/MapArtRules.luau`; spec `tests/MapArt.spec.luau` (16 tests, all pass; 124 src files compile; see `output/test-run.txt`).
- README: section "Map materials and colours (Map look / materials)" explains editing materials, colours, variants and seed, plus a [HUMAN] Studio checklist (zones differ, no SmoothPlastic, vertical slice, LOD/streaming, identical runs).
- Not done: nothing was run in Roblox Studio. Not pushed.
