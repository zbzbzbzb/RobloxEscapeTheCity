--!nocheck
-- Loot supply with the Map 2 planned spots versus the old region system (Shared/BalanceSim.lootSupply).
-- Numbers model only; the targets are LOOT_MAX_SUPPLY_GROWTH in BalanceTargetsConfig.
local Sim = require("../src/ReplicatedStorage/Shared/BalanceSim")
local T = require("../src/ReplicatedStorage/Configs/Balance/BalanceTargetsConfig")
local ZoneMap = require("../src/ReplicatedStorage/Shared/ZoneMap")
local Fixed = require("../src/ReplicatedStorage/Shared/FixedPositions")
local Buildings = require("../src/ReplicatedStorage/Shared/BuildingLayout")
local Spots = require("../src/ReplicatedStorage/Shared/LootSpots")
local LootCfg = require("../src/ReplicatedStorage/Configs/Loot/LootTablesConfig")
local LootTables = require("../src/ReplicatedStorage/Shared/LootTables")
local Art = require("../src/ReplicatedStorage/Configs/Zones/MapArtConfig")

local passed, failed = 0, 0
local function test(name, fn)
	local ok, err = pcall(fn)
	if ok then passed += 1 print("PASS " .. name) else failed += 1 print("FAIL " .. name .. ": " .. tostring(err)) end
end
local function makeRng(seed)
	local state = seed % 2147483647
	if state <= 0 then state = 1 end
	local function nxt() state = (state * 48271) % 2147483647 return state / 2147483647 end
	return { int = function(a, b) return math.min(b, a + math.floor(nxt() * (b - a + 1))) end, num = function(a, b) return a + (b - a) * nxt() end }
end

local ZC, roads = ZoneMap.ZONE_CONFIGS, ZoneMap.getRoadSegments()
local counts = {}
for _, c in ZC do counts[c.name] = c.buildings.count end
for _, seed in { Art.seed, 11, 2024 } do
	local buildings = Buildings.place(ZC, roads, counts, makeRng(seed), Fixed.avoidRects())
	-- no detail props/wrecks here: a lower bound on spots is fine, the cap below is what matters
	local out = Spots.generate({ seed = seed, zones = ZC, roads = roads, buildings = buildings, protected = {}, props = {}, wrecks = {} })
	for _, zone in { "Downtown", "Suburbs" } do
		local kinds = {}
		for _, s in out.spots do
			if s.zone == zone then kinds[s.kind] = (kinds[s.kind] or 0) + 1 end
		end
		local regions = #ZoneMap.getRingBoxes(zone)
		local old = Sim.lootSupply(zone, Sim.legacyKinds(zone, regions))
		local mult = LootTables.plannedRespawnMult(zone)
		local raw = Sim.lootSupply(zone, kinds)
		local new = Sim.lootSupply(zone, kinds, mult)
		print(("SUPPLY seed=%d %s respawn x%s untuned items/h %.1f (x%.2f)"):format(seed, zone, tostring(mult), raw.itemsPerHour, raw.itemsPerHour / old.itemsPerHour))
		print(("SUPPLY seed=%d %s regions=%d old: stock %.1f items/h %.1f gear/h %.1f | new: stock %.1f items/h %.1f gear/h %.1f | growth stock x%.2f items/h x%.2f gear/h x%.2f"):format(
			seed, zone, regions, old.stock, old.itemsPerHour, old.gearPerHour, new.stock, new.itemsPerHour, new.gearPerHour,
			new.stock / old.stock, new.itemsPerHour / old.itemsPerHour, new.gearPerHour / old.gearPerHour))
		test(("seed %d %s: gear per hour grows at most x%.2f over the old region loot"):format(seed, zone, T.LOOT_MAX_SUPPLY_GROWTH), function()
			assert(new.gearPerHour <= old.gearPerHour * T.LOOT_MAX_SUPPLY_GROWTH, "gear/h x" .. new.gearPerHour / old.gearPerHour)
		end)
		test(("seed %d %s: items per hour grows at most x%.2f"):format(seed, zone, T.LOOT_MAX_SUPPLY_GROWTH), function()
			assert(new.itemsPerHour <= old.itemsPerHour * T.LOOT_MAX_SUPPLY_GROWTH, "items/h x" .. new.itemsPerHour / old.itemsPerHour)
		end)
	end
end
test("tuning is documented in config: only Downtown/Suburbs planned spots are slowed, multipliers >= 1", function()
	for z, m in LootCfg.PLANNED_RESPAWN_MULT do assert(m >= 1 and (z == "Downtown" or z == "Suburbs")) end
	assert(LootTables.plannedRespawnMult("Wastes") == 1 and LootTables.isRespawnReady(0, 299, "Crate", 3) == false and LootTables.isRespawnReady(0, 900, "Crate", 3))
end)
print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then error("LootSupply.spec failed") end
