--!nocheck
-- Spec for the vertical slice (VerticalSliceConfig + Shared/SliceRules). Run from the repo root on the real Luau VM (output/luau_run.mjs).
local Slice = require("../src/ReplicatedStorage/Configs/VerticalSliceConfig")
local Rules = require("../src/ReplicatedStorage/Shared/SliceRules")
local LootTables = require("../src/ReplicatedStorage/Shared/LootTables")
local Tiers = require("../src/ReplicatedStorage/Shared/WeaponTiers")
local Check = require("../src/ReplicatedStorage/Shared/WeaponConfigCheck")
local Types = require("../src/ReplicatedStorage/Shared/AmmoTypes")
local Balance = require("../src/ReplicatedStorage/Configs/Monsters/CombatBalanceConfig")
local MonsterAi = require("../src/ReplicatedStorage/Configs/Monsters/MonsterAiConfig")
local Spawn = require("../src/ReplicatedStorage/Configs/Monsters/SpawnConfig")
local BikeConfig = require("../src/ReplicatedStorage/Configs/Vehicles/BikeConfig")
local CarConfig = require("../src/ReplicatedStorage/Configs/Vehicles/CarConfig")
local VehicleSpawn = require("../src/ReplicatedStorage/Configs/Vehicles/VehicleSpawnConfig")
local Gates = require("../src/ReplicatedStorage/Configs/Zones/ZoneGatesConfig")
if rawget(_G, "Color3") == nil then
	pcall(function() _G.Color3 = { fromRGB = function() return {} end } end)
end
local ZONE_CONFIGS = {}
for _, n in ipairs({ "Downtown", "Suburbs", "Industrial", "Wastes", "DeadZone" }) do
	ZONE_CONFIGS[#ZONE_CONFIGS + 1] = require("../src/ReplicatedStorage/Configs/Zones/" .. n .. "Config")
end
local ZoneMap = {}
function ZoneMap.zoneAt(x, z) -- same ring maths as Shared/ZoneMap (which needs `script`, so it cannot be bundled)
	local m = math.max(math.abs(x), math.abs(z))
	for _, cfg in ipairs(ZONE_CONFIGS) do
		if m >= cfg.innerHalfSize and m < cfg.outerHalfSize then
			return cfg.name
		end
	end
	return nil
end
local LootCfg = require("../src/ReplicatedStorage/Configs/Loot/LootTablesConfig")

local WEAPON_FILES = { "Bat", "Knife", "Pistol", "Revolver", "SMG", "Shotgun", "Rifle", "Sniper", "LMG", "GrenadeLauncher", "Flamethrower", "Minigun" }
local pool = {} -- every weapon config the loot service could see: { [id] = config }
for _, n in ipairs(WEAPON_FILES) do
	local c = require("../src/ReplicatedStorage/Configs/Weapons/" .. n .. "Config")
	pool[c.id] = c
end

local passed, failed = 0, 0
local function test(name, fn)
	local ok, err = pcall(fn)
	if ok then
		passed += 1
		print("PASS " .. name)
	else
		failed += 1
		print("FAIL " .. name .. ": " .. tostring(err))
	end
end
local function eq(a, b)
	if a ~= b then
		error(("expected %s, got %s"):format(tostring(b), tostring(a)), 2)
	end
end
local function has(list, v)
	return table.find(list, v) ~= nil
end
local function count(t)
	local n = 0
	for _ in pairs(t) do
		n += 1
	end
	return n
end
local OFF = { ENABLED = false, ZONES = { "Downtown" }, GUNS = { "Pistol" }, MELEE = {}, MONSTERS = {}, VEHICLES = {}, OPEN_GATES = {} }
local function gate(id)
	for _, g in ipairs(Gates.GATES) do
		if g.id == id then
			return g
		end
	end
end

test("slice is enabled and has exactly 2 zones: Downtown and Suburbs", function()
	eq(Rules.isEnabled(Slice), true)
	eq(#Slice.ZONES, 2)
	eq(Slice.ZONES[1], "Downtown")
	eq(Slice.ZONES[2], "Suburbs")
	eq(Rules.isZoneAllowed(Slice, "Downtown"), true)
	eq(Rules.isZoneAllowed(Slice, "Suburbs"), true)
	for _, z in ipairs({ "Industrial", "Wastes", "DeadZone", "Gate" }) do
		eq(Rules.isZoneAllowed(Slice, z), false)
	end
	eq(#Rules.filterZones(Slice, VehicleSpawn.ZONE_ORDER), 2)
end)

test("3-4 allowlisted guns, each a valid existing weapon config that is not Melee", function()
	assert(#Slice.GUNS >= 3 and #Slice.GUNS <= 4, "gun count " .. #Slice.GUNS)
	for _, id in ipairs(Slice.GUNS) do
		local cfg = pool[id]
		assert(cfg, id .. " has no weapon config")
		local ok, why = Check.validate(cfg, Types)
		assert(ok, id .. ": " .. tostring(why))
		assert(cfg.class ~= "Melee", id .. " is melee")
		assert(cfg.tier ~= "Super", id .. " is a super weapon")
		eq(Rules.isWeaponAllowed(Slice, id), true)
	end
end)

test("melee allowlist is only Bat, and Bat is a real Melee config", function()
	eq(#Slice.MELEE, 1)
	eq(pool.Bat.class, "Melee")
	eq(Rules.isWeaponAllowed(Slice, "Bat"), true)
end)

test("weapons outside the allowlist are rejected", function()
	for id in pairs(pool) do
		if not has(Slice.GUNS, id) and not has(Slice.MELEE, id) then
			eq(Rules.isWeaponAllowed(Slice, id), false)
		end
	end
	eq(Rules.isWeaponAllowed(Slice, "Minigun"), false)
end)

test("exactly 2 night monster ids, present in Balance, MonsterAi and Spawn configs", function()
	eq(#Slice.MONSTERS, 2)
	for _, id in ipairs(Slice.MONSTERS) do
		assert(Balance.MONSTERS[id], id .. " missing from CombatBalanceConfig")
		assert(MonsterAi.MONSTERS[id], id .. " missing from MonsterAiConfig")
		eq(Rules.isMonsterAllowed(Slice, id), true)
	end
	eq(Rules.isMonsterAllowed(Slice, "Suburbs_Crawler"), false)
	eq(Rules.isMonsterAllowed(Slice, "Industrial_Brute"), false)
end)

test("each slice monster is spawned only at night in its own allowed zone", function()
	for _, id in ipairs(Slice.MONSTERS) do
		local zone = Balance.MONSTERS[id].zone
		assert(Rules.isZoneAllowed(Slice, zone), id .. " zone not in slice")
		local entry
		for _, m in ipairs(Spawn.ZONES[zone].monsters) do
			if m.id == id then
				entry = m
			end
		end
		assert(entry, id .. " missing from SpawnConfig." .. zone)
		eq(entry.phases.night, true)
		eq(count(entry.phases), 1) -- night and nothing else
	end
end)

test("filterMonsters keeps only the slice ids from the real spawn tables", function()
	local seen = 0
	for _, zone in ipairs(Slice.ZONES) do
		for _, m in ipairs(Rules.filterMonsters(Slice, Spawn.ZONES[zone].monsters)) do
			assert(has(Slice.MONSTERS, m.id), m.id)
			seen += 1
		end
	end
	eq(seen, 2)
end)

test("one bike kind and one car kind, both in BikeConfig/CarConfig", function()
	eq(#Slice.VEHICLES, 2)
	assert(has(Slice.VEHICLES, "Bicycle") and has(Slice.VEHICLES, "Car"))
	eq(type(BikeConfig.Bicycle), "table")
	eq(BikeConfig.Bicycle.id, "Bicycle")
	eq(type(CarConfig.Car), "table")
	eq(CarConfig.Car.id, "Car")
	eq(Rules.isVehicleAllowed(Slice, "Motorbike"), false)
	eq(Rules.isVehicleAllowed(Slice, "ArmouredTruck"), false)
end)

test("filtered vehicle weights for Downtown and Suburbs are non-empty and only Bicycle/Car", function()
	for _, zone in ipairs(Slice.ZONES) do
		local w = Rules.filterVehicleWeights(Slice, VehicleSpawn.ZONES[zone].weights)
		assert(count(w) > 0, zone .. " has no vehicle weights")
		for kind, weight in pairs(w) do
			assert(kind == "Bicycle" or kind == "Car", zone .. " has " .. kind)
			assert(weight > 0)
		end
	end
	assert(VehicleSpawn.ZONES.Suburbs.weights.Motorbike ~= nil, "test premise: raw Suburbs weights include Motorbike")
	eq(Rules.filterVehicleWeights(Slice, VehicleSpawn.ZONES.Suburbs.weights).Motorbike, nil)
end)

test("exactly 1 openable gate: DowntownSuburbs; every other real gate stays sealed", function()
	eq(#Slice.OPEN_GATES, 1)
	eq(Rules.isGateOpenable(Slice, "DowntownSuburbs"), true)
	eq(Rules.isGateOpenable(Slice, "SuburbsIndustrial"), false)
	local open = 0
	for _, g in ipairs(Gates.GATES) do
		if Rules.isGateOpenable(Slice, g.id) then
			open += 1
		end
	end
	eq(open, 1)
	eq(Rules.isGateOpenable(Slice, nil), false)
	eq(Rules.isGateOpenable(Slice, "Nope"), false)
end)

test("DowntownSuburbs is a keycard puzzle whose keycard pickup lies inside Downtown", function()
	local g = gate("DowntownSuburbs")
	eq(g.kind, "Keycard")
	eq(g.from, "Downtown")
	assert(g.keyPickup, "no keyPickup")
	eq(ZoneMap.zoneAt(g.keyPickup.x, g.keyPickup.z), "Downtown")
	eq(ZoneMap.zoneAt(g.control.x, g.control.z), "Downtown")
	assert(has(LootCfg.ZONES.Downtown.keys, g.key), "keycard also lootable in Downtown")
end)

test("SuburbsIndustrial is sealed and the end-of-slice message is set", function()
	local g = gate("SuburbsIndustrial")
	eq(g.from, "Suburbs")
	eq(Rules.isGateOpenable(Slice, g.id), false)
	local m = Rules.endOfSliceMessage(Slice)
	eq(type(m), "string")
	assert(#m > 0)
end)

test("Downtown/Suburbs loot never yields a weapon outside the allowlist (many rand01 values)", function()
	local allowed = {}
	for id, cfg in pairs(pool) do
		if Rules.isWeaponAllowed(Slice, id) then
			allowed[id] = cfg
		end
	end
	eq(count(allowed), 5) -- 4 guns + Bat
	local seen = {}
	for _, zone in ipairs(Slice.ZONES) do
		for i = 0, 199 do
			local r1 = i / 200
			local tier = Tiers.rollTier(zone, r1) or "Common"
			for j = 0, 9 do
				local id = Tiers.pickWeapon(allowed, tier, j / 10 + 0.01)
				assert(id ~= nil, "no weapon for tier " .. tier)
				assert(Rules.isWeaponAllowed(Slice, id), "leaked " .. tostring(id))
				seen[id] = true
			end
		end
	end
	assert(seen.Pistol and seen.Shotgun, "common and uncommon guns should appear")
	-- Without the filter the same rolls can leak (proves the test would catch it).
	local leaked = false
	for i = 0, 199 do
		local id = Tiers.pickWeapon(pool, Tiers.rollTier("Suburbs", i / 200) or "Common", 0.5)
		if id and not Rules.isWeaponAllowed(Slice, id) then
			leaked = true
		end
	end
	assert(leaked, "premise: unfiltered pool leaks")
end)

test("a tier with no allowed weapon falls back to the closest allowed one", function()
	local allowed = { Pistol = pool.Pistol, Rifle = pool.Rifle }
	local id = Tiers.pickWeapon(allowed, "Epic", 0.3)
	assert(id == "Rifle" or id == "Pistol", tostring(id))
	eq(Rules.isWeaponAllowed(Slice, id), true)
end)

test("filterWeapons works on ids and on entries with an id", function()
	local out = Rules.filterWeapons(Slice, { "Pistol", "Minigun", "Bat", "Sniper" })
	eq(#out, 2)
	local out2 = Rules.filterWeapons(Slice, { { id = "Rifle" }, { id = "LMG" } })
	eq(#out2, 1)
	eq(out2[1].id, "Rifle")
end)

test("ENABLED=false passes everything through unchanged", function()
	local zones = { "Downtown", "Wastes" }
	local weapons = { "Minigun", "Pistol" }
	local monsters = { { id = "Wastes_Ghoul" } }
	local weights = { Motorbike = 1, Car = 2 }
	assert(Rules.filterZones(OFF, zones) == zones)
	assert(Rules.filterWeapons(OFF, weapons) == weapons)
	assert(Rules.filterMonsters(OFF, monsters) == monsters)
	assert(Rules.filterVehicleWeights(OFF, weights) == weights)
	eq(Rules.isEnabled(OFF), false)
	eq(Rules.isZoneAllowed(OFF, "DeadZone"), true)
	eq(Rules.isWeaponAllowed(OFF, "Minigun"), true)
	eq(Rules.isMonsterAllowed(OFF, "Wastes_Ghoul"), true)
	eq(Rules.isVehicleAllowed(OFF, "ArmouredTruck"), true)
	eq(Rules.isGateOpenable(OFF, "SuburbsIndustrial"), true)
	eq(Rules.endOfSliceMessage(OFF), nil)
end)

test("a nil or non-table config behaves as disabled", function()
	eq(Rules.isZoneAllowed(nil, "Wastes"), true)
	eq(Rules.isGateOpenable(nil, "X"), true)
	eq(Rules.endOfSliceMessage(nil), nil)
end)

test("rollContainer with the slice on only returns Pistol/Shotgun/SMG/Rifle/Bat weapons (all zones, kinds, many seeds)", function()
	local zones = { "Downtown", "Suburbs", "Industrial", "Wastes", "DeadZone" }
	local weaponsSeen = 0
	for _, zone in ipairs(zones) do
		for _, kind in ipairs(LootTables.KINDS) do
			for seed = 1, 150 do
				local state = seed * 7919
				local function rng()
					state = (state * 1103515245 + 12345) % 2147483648
					return state / 2147483648
				end
				for _, item in ipairs(LootTables.rollContainer(zone, kind, rng, Slice)) do
					if item.category == "weapon" then
						weaponsSeen += 1
						assert(Rules.isWeaponAllowed(Slice, item.item), zone .. " rolled " .. item.item)
					end
				end
			end
		end
	end
	assert(weaponsSeen > 50, "too few weapon rolls to mean anything: " .. weaponsSeen)
end)

test("rollMonsterDrop with the slice on only returns slice weapons, for every monster and level", function()
	local seen = 0
	for id in pairs(Balance.MONSTERS) do
		for level = 1, 8 do
			for seed = 1, 40 do
				local state = seed * 104729 + level
				local function rng()
					state = (state * 1103515245 + 12345) % 2147483648
					return state / 2147483648
				end
				for _, item in ipairs(LootTables.rollMonsterDrop(id, level, rng, Slice)) do
					if item.category == "weapon" then
						seen += 1
						assert(Rules.isWeaponAllowed(Slice, item.item), id .. " dropped " .. item.item)
					end
				end
			end
		end
	end
	assert(seen > 0)
end)

test("loot rolls are unchanged when the slice is off or no config is passed (same seed, same result)", function()
	local function run(cfg)
		local state = 4242
		local function rng()
			state = (state * 1103515245 + 12345) % 2147483648
			return state / 2147483648
		end
		local ids = {}
		for _ = 1, 60 do
			for _, it in ipairs(LootTables.rollContainer("DeadZone", "Crate", rng, cfg)) do
				ids[#ids + 1] = it.category .. ":" .. it.item .. ":" .. it.qty
			end
		end
		return table.concat(ids, ",")
	end
	eq(run(OFF), run(nil))
end)

test("map zones: slice on keeps only Downtown and Suburbs; off keeps all five", function()
	local kept = Rules.filterZoneConfigs(Slice, ZONE_CONFIGS)
	eq(#kept, 2)
	eq(kept[1].name, "Downtown")
	eq(kept[2].name, "Suburbs")
	assert(Rules.filterZoneConfigs(OFF, ZONE_CONFIGS) == ZONE_CONFIGS)
	eq(Rules.extent(Slice, ZONE_CONFIGS), 700)
	eq(Rules.extent(OFF, ZONE_CONFIGS), nil)
end)

test("map roads are clipped to the Suburbs edge; none reach Industrial; off passes through", function()
	local roads = {
		{ name = "Arterial_West", cx = -900, cz = 0, sx = 1800, sz = 24 },
		{ name = "Ring_Industrial_N", cx = 0, cz = -1100, sx = 2224, sz = 24 },
		{ name = "Ring_Suburbs_N", cx = 0, cz = -700, sx = 1424, sz = 24 },
	}
	local out = Rules.clipRoads(Slice, roads, ZONE_CONFIGS, 12)
	eq(#out, 2)
	for _, r in ipairs(out) do
		assert(r.cx - r.sx / 2 >= -712 and r.cx + r.sx / 2 <= 712, r.name)
		assert(r.cz - r.sz / 2 >= -712 and r.cz + r.sz / 2 <= 712, r.name)
	end
	eq(roads[1].sx, 1800) -- input untouched
	assert(Rules.clipRoads(OFF, roads, ZONE_CONFIGS, 12) == roads)
end)

test("outer wall, Gate and Warden arena are built only when the slice is off", function()
	eq(Rules.buildsOuterWorld(Slice), false)
	eq(Rules.buildsOuterWorld(OFF), true)
	eq(Rules.buildsOuterWorld(nil), true)
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then
	error("VerticalSlice spec failed")
end
