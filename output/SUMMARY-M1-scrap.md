# M1 Scrap – step 1 (config + pure rules)
- `Configs/Economy/ScrapConfig.luau`: MAX_SCRAP, tier base drops (weak<normal<tough<elite<boss), zone multipliers (1/1.25/1.6/2/2.5), container ranges, catalogue for all 5 safehouses (ammo, medkit, armour, common/uncommon weapon, repair kit, cosmetic).
- `Shared/ScrapRules.luau` (pure): dropFor, containerScrap, canBuy, applyBuy, findEntry, clamp, validate(config, ctx?).
- Choice: the code has no repair/durability concept (grep), so `RepairKit` is a NEW inventory item (stack 5). `ArmourPlate` (armour is only a number today) is also new, in InventoryConfig. Cosmetic ids are new and live in ScrapConfig.COSMETICS.
- validate checks weapon ids against the weapon configs only when ctx.weaponTiers is given (WeaponConfigs is Roblox-only); the spec supplies it.
- Spec: tests/Scrap.spec.luau; output/test-run.txt: 0 failed on the Luau VM.

# M1 Scrap – step 2 (server wiring)
- Save: SCHEMA_VERSION 2; `scrap` (clamped 0..MAX_SCRAP, whole) and `cosmetics` (known ids, deduped) in SaveRules; v1 records migrate to scrap 0. Still all DataStore access via SaveService/UpdateAsync (ScrapService only uses a SaveService hook).
- `Systems/ScrapService.luau`: server-only add/spend/grantCosmetic, balance never < 0, mirrored to the `Scrap` attribute and `ScrapChanged`.
- Credit: WeaponService kill (and vehicle ram kill) pays the killer via `awardKill` (once per corpse; zone from the spawner's SpawnZone attribute). The Gate Warden pays by damage share (`ScrapRules.splitShares`, new) from WardenService._onDeath. Containers pay in LootService. MonsterSpawner/MonsterAi death handlers have no killer, so they are untouched.
- SafehouseService: barter removed (`TraderTrade`, `offers`, `offerOf`, `canTrade` deleted); all 5 houses have a trader (DeadZone "Last Light"); `TraderBuy(entryIndex)` via gate + rate limit + int 1..50, price/item from ScrapConfig, refund if delivery fails. Remotes `TraderBuy`, `ScrapChanged` registered in Remotes and PerformanceConfig.
- SafehouseHud shows Scrap, each item's name, qty and price before purchase, and the server's refusal text. No Robux/ProcessReceipt/random items/timers added.
- Tests: Scrap, SaveData, Safehouses, Performance updated; old v1 expectations in MapDistances/MapLayout/Tutorial bumped to v2. output/test-run.txt: all specs pass, 0 failed.
- Not run (needs Studio): Rojo sync, play-testing the trader prompt/HUD, a real DataStore save/load, kill and container payouts, Warden split in co-op.
- Known gaps: RepairKit has no use/repair mechanic (no repair concept exists); ArmourPlate is applied at purchase (not carried). Scrap changes on Warden ram damage are not tracked for the split (existing recordBossDamage behaviour).

# M1 Scrap – step 3 (tests and docs)
## Ran on the real Luau VM (`output/test-run.txt`, via `node output/luau_run.mjs /tmp/lw "$PWD"`)
All specs, 0 failed, and "All 131 src files compiled on the real Luau VM". `tests/Scrap.spec.luau` covers: drop scaling (tier and zone), container ranges and clamped roll, validate accepting the shipped config and rejecting epic/legendary/super weapons, bad prices/quantities, unknown ids, missing kinds; canBuy/applyBuy (too little Scrap, full backpack, exact balance, never below 0, owned cosmetic); all 5 safehouses incl. DeadZone offering every kind; splitShares. `SaveData.spec` covers v1 -> scrap 0 migration and clamping of negative, NaN, inf, huge, fractional and string scrap, and cosmetics filtering. `Safehouses.spec` checks every house has a trader with the catalogue.
## Compile-only (needs Studio, NOT run)
ScrapService, SafehouseService (`TraderBuy` gate/rate limit), SafehouseHud, WeaponService/WardenService/LootService payouts, Rojo sync, real DataStore round trip, co-op Warden split. README has a [HUMAN] Scrap play-test checklist.
No live service or DataStore was contacted.
