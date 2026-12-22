# Movement spec step
- Added tests/Movement.spec.luau (16 tests): speedFor, nextMode, tickStamina, including downed override, no sprint on empty/low stamina, stamina clamped to [0, max], crouch cancels sprint.
- `node output/luau_run.mjs` ran on the real Luau VM (luau-web at /tmp/lw): rc=0, no FAIL lines, all 134 src files compiled. Full output appended to output/test-run.txt.
- Not run: Roblox Studio play-test (see README [HUMAN] checklist).
