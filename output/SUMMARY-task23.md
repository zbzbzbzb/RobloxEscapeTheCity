# Task 23 · Saving progress (DataStore)

**Nothing ran in Roblox Studio and no live DataStore was used.** No request was sent to any live service. All checks ran on the real Luau VM (luau-web) against a fake in-test `UpdateAsync` store (a plain table).

## What was built
- README "Saving progress": persists/resets table (safehouses, zones/gates, stash, stats, super weapons, per-run state), data shape, lock and retry rules, [HUMAN] Studio checklist.
- `Configs/Save/SaveConfig.luau` and `Shared/SaveRules.luau`: no Roblox services. Default profile, sanitize/migrate, serialize, lock acquire/save/release transforms, `withRetry`.
- `Systems/SaveService.luau`: one `GetDataStore`, every read/write via `UpdateAsync` with session lock and retries; load on join (kick if locked), autosave, save+release on leave, `BindToClose` with a 25 s bound. Started from `Main.server.luau` before `ZoneService`. Safehouse, gate, super weapon, weapon, warden and zone services call its hooks.
- `tests/SaveData.spec.luau`: 20 tests, including lock-held refusal, stale-lock takeover, lost-lock save refusal, retry give-up.

## Verified
- `output/test-run.txt`: all 22 specs pass, 0 failed (339 PASS lines); all 96 src files compiled on the real Luau VM.

## Not verified
- `SaveService` itself only compiled. It was not type-checked or run, and it was not exercised against DataStoreService (real or mocked); only `SaveRules` is tested.
- Rejoin persistence, two-server lock/kick, shutdown save and throttling: [HUMAN] checklist in the README.
- Known gaps: a super weapon with no free hotbar slot stays owned but is not held (it is not moved to the stash); kills in splash/pierce/chain paths of `WeaponService` may not be counted.

## Git
One new commit on `ai/1amrm0y3zq6`. Not pushed.
