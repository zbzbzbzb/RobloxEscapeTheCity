--!strict
-- Spec for loot containers, zone tables, respawn timing and monster-drop scaling. Run from the repo root.
local LootTables = require("../src/ReplicatedStorage/Shared/LootTables")
local Config = require("../src/ReplicatedStorage/Configs/Loot/LootTablesConfig")
local MonsterRoster = require("../src/ReplicatedStorage/Shared/MonsterRoster")
local WeaponTiers = require("../src/ReplicatedStorage/Shared/WeaponTiers")
local AmmoTypes = require("../src/ReplicatedStorage/Shared/AmmoTypes")
local HealthConfig = require("../src/ReplicatedStorage/Configs/Health/HealthConfig")
local Sources = require("../src/ReplicatedStorage/Configs/Weapons/SuperWeaponSources")
local ZoneGatesConfig = require("../src/ReplicatedStorage/Configs/Zones/ZoneGatesConfig")
local VehicleSpawn = require("../src/ReplicatedStorage/Configs/Vehicles/VehicleSpawnConfig")

local passed, failed = 0, 0
local function test(name: string, fn: () -> ())
	local ok, err = pcall(fn)
	if ok then
		passed += 1
		print("PASS " .. name)
	else
		failed += 1
		print("FAIL " .. name .. ": " .. tostring(err))
	end
end
local function eq(a: any, b: any)
	if a ~= b then
		error(("expected %s, got %s"):format(tostring(b), tostring(a)), 2)
	end
end
local function check(cond: boolean, msg: string)
	if not cond then
		error(msg, 2)
	end
end

-- Deterministic LCG so every run sees the same numbers.
local function makeRng(seed: number): () -> number
	local state = seed
	return function()
		state = (state * 1103515245 + 12345) % 2147483648
		return state / 2147483648
	end
end

local ZONES = LootTables.ZONE_ORDER
local KINDS = LootTables.KINDS
local TRIALS = 600

local function tierOf(weaponId: string): string
	local cfg: any = MonsterRoster.weaponConfig(weaponId)
	return cfg.tier
end

-- Every item from TRIALS openings of each kind in a zone.
local function rollMany(zone: string, seed: number): { LootTables.Item }
	local rng = makeRng(seed)
	local all = {}
	for _, kind in KINDS do
		for _ = 1, TRIALS do
			for _, it in LootTables.rollContainer(zone, kind, rng) do
				table.insert(all, it)
			end
		end
	end
	return all
end

test("validate: shipped config has no errors", function()
	local errs = LootTables.validate()
	eq(#errs, 0)
end)

test("Downtown never rolls Rare/Epic/Legendary/Super weapons", function()
	local seen = 0
	for seed = 1, 3 do
		for _, it in rollMany("Downtown", seed) do
			if it.category == "weapon" then
				seen += 1
				check(it.tier == "Common" or it.tier == "Uncommon", "Downtown rolled " .. tostring(it.tier))
			end
		end
	end
	check(seen > 50, "too few Downtown weapons rolled to prove anything: " .. seen)
end)

test("DeadZone weapons are only Epic or Legendary (both appear)", function()
	local tiers: { [string]: number } = {}
	for seed = 1, 3 do
		for _, it in rollMany("DeadZone", seed) do
			if it.category == "weapon" then
				local t = it.tier :: string
				tiers[t] = (tiers[t] or 0) + 1
				check(t == "Epic" or t == "Legendary", "DeadZone rolled " .. t)
				eq(tierOf(it.item), t)
			end
		end
	end
	check((tiers.Epic or 0) > 20 and (tiers.Legendary or 0) > 20, "both tiers should appear")
end)

test("Super weapons never roll in any zone, container or monster drop", function()
	for _, zone in ZONES do
		for seed = 1, 3 do
			for _, it in rollMany(zone, seed * 7) do
				if it.category == "weapon" then
					check(tierOf(it.item) ~= "Super", zone .. " rolled a Super weapon")
				end
			end
		end
	end
	for _, id in { "Industrial_Brute", "DeadZone_Juggernaut", "DeadZone_HiveMother" } do
		local rng = makeRng(99)
		for _ = 1, 300 do
			for _, it in LootTables.rollMonsterDrop(id, 10, rng) do
				if it.category == "weapon" then
					check(tierOf(it.item) ~= "Super", id .. " dropped a Super weapon")
				end
			end
		end
	end
end)

test("Gate and unknown zones roll nothing", function()
	for _, zone: any in { "Gate", "Nowhere", "", 5, false } do
		for _, kind in KINDS do
			eq(#LootTables.rollContainer(zone, kind, makeRng(3)), 0)
		end
		eq(next(LootTables.containersPerRegion(zone)), nil)
	end
	eq(#LootTables.rollContainer(nil, "Crate", makeRng(3)), 0)
	eq(#LootTables.rollContainer("Downtown", "Barrel", makeRng(3)), 0)
	eq(#LootTables.rollContainer("Downtown", nil, makeRng(3)), 0)
	eq(Config.ZONES["Gate"], nil)
	-- Gate_Warden has no zone table: no extra items even at max level
	eq(#LootTables.rollMonsterDrop("Gate_Warden", 10, makeRng(5)), 0)
	eq(#LootTables.rollMonsterDrop("Nobody", 10, makeRng(5)), 0)
end)

test("every rolled item id exists (ammo, healing, armour, key, part, weapon)", function()
	local ammo: { [string]: boolean } = {}
	for _, id in AmmoTypes.AMMO_BY_CLASS do
		ammo[id] = true
	end
	local keys: { [string]: boolean } = {}
	for id in VehicleSpawn.KEYS do
		keys[id] = true
	end
	for id in Sources.KEYS do
		keys[id] = true
	end
	keys[ZoneGatesConfig.GATES[1].key] = true
	local counts: { [string]: number } = {}
	for _, zone in ZONES do
		local items = rollMany(zone, 11)
		for _, it in LootTables.rollMonsterDrop(zone .. "_none", 10, makeRng(1)) do
			table.insert(items, it)
		end
		for _, it in items do
			counts[it.category] = (counts[it.category] or 0) + 1
			check(it.qty >= 1, "qty")
			if it.category == "weapon" then
				check(MonsterRoster.weaponConfig(it.item) ~= nil, "weapon " .. it.item)
			elseif it.category == "ammo" then
				check(ammo[it.item] == true and it.item ~= "None", "ammo " .. it.item)
			elseif it.category == "medkit" or it.category == "bandage" then
				check((HealthConfig.HEALING_ITEMS :: any)[it.item] ~= nil, "healing " .. it.item)
				eq(it.item, if it.category == "medkit" then "Medkit" else "Bandage")
			elseif it.category == "armour" then
				check(it.qty <= HealthConfig.MAX_ARMOUR, "armour qty")
			elseif it.category == "key" then
				check(keys[it.item] == true, "key " .. it.item)
			elseif it.category == "part" then
				check((Sources.PARTS :: any)[it.item] ~= nil, "part " .. it.item)
			else
				error("unknown category " .. it.category)
			end
		end
	end
	for _, c in Config.CATEGORIES do
		check((counts[c] or 0) > 0, "category never rolled: " .. c)
	end
	-- the static list agrees
	for category, ids in LootTables.allItemIds() do
		check(next(ids) ~= nil, "no ids for " .. category)
	end
end)

test("zones: items match their zone (keys and parts come from that zone's list)", function()
	for _, zone in ZONES do
		local z = Config.ZONES[zone]
		for _, it in rollMany(zone, 21) do
			if it.category == "key" then
				check(table.find(z.keys, it.item) ~= nil, zone .. " key " .. it.item)
			elseif it.category == "part" then
				check(table.find(z.parts, it.item) ~= nil, zone .. " part " .. it.item)
			end
		end
	end
	-- Downtown has no crafting parts
	for _, it in rollMany("Downtown", 4) do
		check(it.category ~= "part", "Downtown rolled a part")
	end
end)

test("all 4 container kinds exist with positive respawn times and item counts in range", function()
	eq(#KINDS, 4)
	for _, kind in { "Crate", "Locker", "Car", "Body" } do
		local s = LootTables.respawnSeconds(kind)
		check(s ~= nil and s > 0, kind .. " respawn")
		local k = Config.CONTAINER_KINDS[kind]
		for _, zone in ZONES do
			local rng = makeRng(8)
			for _ = 1, 50 do
				local n = #LootTables.rollContainer(zone, kind, rng)
				check(n >= 1 and n <= k.items.max, kind .. " item count " .. n)
			end
			check(LootTables.containersPerRegion(zone)[kind] ~= nil, zone .. " " .. kind .. " count")
		end
	end
	eq(LootTables.respawnSeconds("Barrel"), nil)
	eq(LootTables.respawnSeconds(nil), nil)
end)

test("rollContainer is deterministic for a seed", function()
	local a = LootTables.rollContainer("Wastes", "Car", makeRng(77))
	local b = LootTables.rollContainer("Wastes", "Car", makeRng(77))
	eq(#a, #b)
	for i, it in a do
		eq(it.item, b[i].item)
		eq(it.qty, b[i].qty)
	end
end)

test("isRespawnReady: boundary at exactly the respawn time", function()
	for _, kind in KINDS do
		local s = LootTables.respawnSeconds(kind) :: number
		eq(LootTables.isRespawnReady(100, 100, kind), false)
		eq(LootTables.isRespawnReady(100, 100 + s - 0.001, kind), false)
		eq(LootTables.isRespawnReady(100, 100 + s, kind), true)
		eq(LootTables.isRespawnReady(100, 100 + s + 1, kind), true)
		eq(LootTables.isRespawnReady(nil, 0, kind), true) -- never opened
		eq(LootTables.isRespawnReady(100, 50, kind), false) -- clock went backwards
	end
	eq(LootTables.isRespawnReady(0, 1e9, "Barrel"), false)
	eq(LootTables.isRespawnReady(0, nil, "Crate"), false)
	eq(LootTables.isRespawnReady("x", 1e9, "Crate"), false)
	eq(LootTables.isRespawnReady(0 / 0, 1e9, "Crate"), false)
	eq(LootTables.isRespawnReady(0, 0 / 0, "Crate"), false)
end)

-- Items per kill over N trials with the same seed.
local function avgItems(monsterId: string, level: number, n: number): number
	local rng = makeRng(2024)
	local items = 0
	for _ = 1, n do
		items += #LootTables.rollMonsterDrop(monsterId, level, rng)
	end
	return items / n
end

-- Average weapon tier index of the zone-table extras a kill at `level` adds (the roster's own fixed weapons are
-- not part of this, so a legendary-only roster drop cannot hide the scaling).
local function avgExtraTier(zone: string, level: number, n: number): number
	local rng = makeRng(404)
	local sum, count = 0, 0
	for _ = 1, n do
		local it = LootTables.rollZoneItem(zone, level, rng)
		if it and it.category == "weapon" then
			sum += table.find(WeaponTiers.TIERS, it.tier :: string) :: number
			count += 1
		end
	end
	return if count > 0 then sum / count else 0
end

test("higher monster level gives at least as many items per kill", function()
	for _, id in { "Downtown_Shambler", "Suburbs_Runner", "Industrial_Brute", "Wastes_Stalker", "DeadZone_Juggernaut" } do
		local prev = 0
		for _, level in { 1, 3, 5, 7, 10 } do
			local v = avgItems(id, level, 1500)
			check(v >= prev, ("%s level %d items %.2f < %.2f"):format(id, level, v, prev))
			prev = v
		end
		check(avgItems(id, 10, 1500) > avgItems(id, 1, 1500) + 1, id .. ": level 10 should give clearly more items")
	end
end)

test("higher monster level gives a non-lower average weapon tier (expected and sampled)", function()
	for _, zone in ZONES do
		local prevExpected, prevSampled = 0, 0
		for _, level in { 1, 3, 5, 7, 10 } do
			local e = LootTables.averageWeaponTier(zone, level)
			check(e >= prevExpected, ("%s level %d expected tier %.3f < %.3f"):format(zone, level, e, prevExpected))
			prevExpected = e
			local s = avgExtraTier(zone, level, 6000)
			check(s >= prevSampled - 0.05, ("%s level %d sampled tier %.3f < %.3f"):format(zone, level, s, prevSampled))
			prevSampled = s
		end
		check(LootTables.averageWeaponTier(zone, 10) > LootTables.averageWeaponTier(zone, 1), zone .. ": no tier gain")
	end
	eq(LootTables.averageWeaponTier("Gate", 10), 0)
end)

test("level scaling keeps zone rules: Downtown monsters at level 10 still drop only Common/Uncommon extras", function()
	local rng = makeRng(5)
	local extras = 0
	for _ = 1, 500 do
		for _, it in LootTables.rollMonsterDrop("Downtown_Shambler", 10, rng) do
			if it.category == "weapon" and it.item ~= "Bat" then
				extras += 1
				check(it.tier == "Common" or it.tier == "Uncommon", "Downtown monster dropped " .. tostring(it.tier))
			end
		end
	end
	check(extras > 0, "expected some extra weapons")
	local rng2 = makeRng(6)
	for _ = 1, 500 do
		for _, it in LootTables.rollMonsterDrop("DeadZone_Hiveling", 10, rng2) do
			if it.category == "weapon" and it.item ~= "Bat" then
				check(it.tier == "Epic" or it.tier == "Legendary", "DeadZone monster dropped " .. tostring(it.tier))
			end
		end
	end
end)

test("monster drop at level 1 equals the roster loot; level and bad input are clamped", function()
	local a = LootTables.rollMonsterDrop("Suburbs_Runner", 1, makeRng(31))
	local b = MonsterRoster.rollLoot("Suburbs_Runner", makeRng(31))
	eq(#a, #b)
	for i, d in b do
		eq(a[i].item, d.item)
		eq(a[i].qty, d.qty)
	end
	eq(#LootTables.rollMonsterDrop("Suburbs_Runner", 0, makeRng(31)), #a)
	eq(#LootTables.rollMonsterDrop("Suburbs_Runner", -5, makeRng(31)), #a)
	eq(#LootTables.rollMonsterDrop("Suburbs_Runner", 0 / 0, makeRng(31)), #a)
	eq(#LootTables.rollMonsterDrop("Suburbs_Runner", 999, makeRng(31)), #LootTables.rollMonsterDrop("Suburbs_Runner", 10, makeRng(31)))
end)

test("levelForHp rises with hp and stays in 1..MAX_LEVEL", function()
	local prev = 0
	for _, hp in { 0, 45, 60, 150, 220, 450, 2500, 5000, 9000, 1e9 } do
		local l = LootTables.levelForHp(hp)
		check(l >= prev and l >= 1 and l <= Config.MONSTER_DROP.MAX_LEVEL, "level " .. l)
		prev = l
	end
	eq(LootTables.levelForHp(nil), 1)
	check(LootTables.levelOfMonster("DeadZone_Juggernaut") > LootTables.levelOfMonster("Downtown_Shambler"), "juggernaut > shambler")
	eq(LootTables.levelOfMonster("Nobody"), 1)
end)

test("validate catches a broken config", function()
	local z = Config.ZONES.Downtown
	local savedTiers, savedRespawn = z.weaponTiers, Config.CONTAINER_KINDS.Crate.respawnSeconds
	z.weaponTiers = { Common = 50, Epic = 10 }
	Config.CONTAINER_KINDS.Crate.respawnSeconds = 0
	local errs = LootTables.validate()
	z.weaponTiers, Config.CONTAINER_KINDS.Crate.respawnSeconds = savedTiers, savedRespawn
	check(#errs >= 2, "expected errors, got " .. #errs)
	z.weaponTiers = { Common = 50, Super = 5 }
	local errs2 = LootTables.validate()
	z.weaponTiers = savedTiers
	check(#errs2 >= 1, "Super should be rejected")
	eq(#LootTables.validate(), 0)
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then
	error("tests failed")
end
