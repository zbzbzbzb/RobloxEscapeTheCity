--!nocheck
-- Spec for tier colours, zone weights, loot rolls and loot rules. Run from the repo root.
local Tiers = require("../src/ReplicatedStorage/Shared/WeaponTiers")
local Rules = require("../src/ReplicatedStorage/Shared/LootRules")
local Check = require("../src/ReplicatedStorage/Shared/WeaponConfigCheck")
local Types = require("../src/ReplicatedStorage/Shared/AmmoTypes")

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

-- Deterministic generator (LCG) so the statistics are reproducible.
local function makeRng(seed)
	local state = seed
	return function()
		state = (state * 1103515245 + 12345) % 2147483648
		return state / 2147483648
	end
end

local function sample(zone, n)
	local rng = makeRng(42)
	local counts = {}
	for _ = 1, n do
		local t = Tiers.rollTier(zone, rng())
		counts[t] = (counts[t] or 0) + 1
	end
	return counts
end

test("colours: grey/green/blue/purple/gold for the five tiers, all distinct", function()
	local want = {
		Common = { 158, 158, 158 },
		Uncommon = { 76, 175, 80 },
		Rare = { 33, 150, 243 },
		Epic = { 156, 39, 176 },
		Legendary = { 255, 193, 7 },
	}
	local seen = {}
	for tier, rgb in pairs(want) do
		local c = Tiers.getColor(tier)
		eq(c.r, rgb[1])
		eq(c.g, rgb[2])
		eq(c.b, rgb[3])
		local key = c.r .. "," .. c.g .. "," .. c.b
		eq(seen[key], nil)
		seen[key] = true
	end
	-- dominant channel sanity: green is greenest, blue is bluest, gold is warm
	eq(Tiers.COLORS.Uncommon.g > Tiers.COLORS.Uncommon.r, true)
	eq(Tiers.COLORS.Rare.b > Tiers.COLORS.Rare.r, true)
	eq(Tiers.COLORS.Epic.r > Tiers.COLORS.Epic.g and Tiers.COLORS.Epic.b > Tiers.COLORS.Epic.g, true)
	eq(Tiers.COLORS.Legendary.r > Tiers.COLORS.Legendary.b, true)
	eq(Tiers.getColor("nonsense").r, 158) -- unknown falls back to Common grey
end)

test("weights: every zone has 5 non-negative weights with a positive total", function()
	for zone, w in pairs(Tiers.ZONE_WEIGHTS) do
		eq(#w, 5)
		local total = 0
		for _, v in ipairs(w) do
			eq(v >= 0, true)
			total = total + v
		end
		eq(total > 0, true, zone)
	end
	eq(Tiers.getWeights("Nowhere"), nil)
	eq(Tiers.getWeights("Downtown").Epic, 0)
end)

test("Downtown never rolls Epic or Legendary (20000 rolls)", function()
	local c = sample("Downtown", 20000)
	eq(c.Epic, nil)
	eq(c.Legendary, nil)
	eq(c.Common ~= nil and c.Uncommon ~= nil, true) -- LootTablesConfig: Downtown is Common/Uncommon only
end)

test("DeadZone never rolls Common (20000 rolls)", function()
	local c = sample("DeadZone", 20000)
	eq(c.Common, nil)
	eq(c.Legendary ~= nil and c.Epic ~= nil, true)
end)

test("Super is never rolled in any zone, with extreme rng values too", function()
	for zone in pairs(Tiers.ZONE_WEIGHTS) do
		local c = sample(zone, 5000)
		eq(c.Super, nil)
		for _, r in ipairs({ 0, 0.5, 0.999999, 1 }) do
			local t = Tiers.rollTier(zone, r)
			eq(t ~= "Super" and Tiers.getWeights(zone)[t] > 0, true)
		end
	end
end)

test("average tier rises outward: Downtown < Suburbs < Industrial < Wastes < DeadZone", function()
	local order = { "Downtown", "Suburbs", "Industrial", "Wastes", "DeadZone" }
	for i = 2, #order do
		eq(Tiers.averageTier(order[i]) > Tiers.averageTier(order[i - 1]), true, order[i])
	end
	-- and the sampled mean agrees with the weights
	local idx = { Common = 1, Uncommon = 2, Rare = 3, Epic = 4, Legendary = 5 }
	local prev = 0
	for _, zone in ipairs(order) do
		local c, n, sum = sample(zone, 20000), 0, 0
		for t, k in pairs(c) do
			n = n + k
			sum = sum + idx[t] * k
		end
		local mean = sum / n
		eq(mean > prev, true, zone)
		eq(math.abs(mean - Tiers.averageTier(zone)) < 0.05, true, zone)
		prev = mean
	end
end)

test("rollTier: nil for unknown zone and Gate; deterministic; Super flagged not rollable", function()
	eq(Tiers.rollTier("Moon", 0.5), nil)
	eq(Tiers.rollTier(nil, 0.5), nil)
	eq(Tiers.rollTier("Gate", 0.5), nil)
	eq(Tiers.rollTier("Downtown", 0.0), "Common")
	eq(Tiers.rollTier("DeadZone", 0.0), "Epic") -- LootTablesConfig: Dead Zone is Epic/Legendary only
	eq(Tiers.rollTier("DeadZone", 0.999), "Legendary")
	eq(Tiers.rollTier("Wastes", 0.5), Tiers.rollTier("Wastes", 0.5))
	eq(Tiers.TIERS[6], "Super")
	eq(Tiers.isRollable("Super"), false)
	eq(Tiers.isRollable("Epic"), true)
	eq(Tiers.colorOf("Epic").r, 156) -- no Color3 outside Roblox: RGB table
end)

test("weaponsForTier lists ids of that tier, sorted", function()
	local cfgs = { b = { tier = "Rare" }, a = { tier = "Rare" }, c = { tier = "Epic" } }
	eq(table.concat(Tiers.weaponsForTier("Rare", cfgs), ","), "a,b")
	eq(#Tiers.weaponsForTier("Legendary", cfgs), 0)
end)

test("pickWeapon: picks within the tier, falls back to a lower tier, nil for no configs", function()
	local cfgs = { A = { tier = "Common" }, B = { tier = "Common" }, C = { tier = "Rare" } }
	eq(Tiers.pickWeapon(cfgs, "Rare"), "C")
	local lo = Tiers.pickWeapon(cfgs, "Common", 0)
	local hi = Tiers.pickWeapon(cfgs, "Common", 0.99)
	eq(lo, "A")
	eq(hi, "B")
	eq(Tiers.pickWeapon(cfgs, "Legendary"), "C") -- nothing legendary: nearest lower tier
	eq(Tiers.pickWeapon({}, "Common"), nil)
end)

test("pickWeapon on the real roster returns a weapon of the rolled tier for every rollable tier", function()
	local names = { "Bat", "Knife", "Pistol", "Revolver", "Shotgun", "SMG", "Rifle", "Sniper", "LMG", "GrenadeLauncher", "Flamethrower" }
	local cfgs = {}
	for _, n in ipairs(names) do
		local cfg = require("../src/ReplicatedStorage/Configs/Weapons/" .. n .. "Config")
		eq((Check.validate(cfg, Types)), true)
		cfgs[cfg.id] = cfg
	end
	for _, t in ipairs(Tiers.ROLLABLE) do
		local id = Tiers.pickWeapon(cfgs, t, 0.3)
		eq(cfgs[id].tier, t)
	end
end)

test("LootRules.canPickUp: range, alive, already taken, unknown weapon, bad input", function()
	eq((Rules.canPickUp(5, true, nil, true)), true)
	eq((Rules.canPickUp(Rules.PICKUP_RANGE, true, nil, true)), true)
	eq((Rules.canPickUp(Rules.PICKUP_RANGE + 1, true, nil, true)), false)
	eq((Rules.canPickUp(5, false, nil, true)), false)
	eq((Rules.canPickUp(5, true, true, true)), false)
	eq((Rules.canPickUp(5, true, nil, false)), false)
	eq((Rules.canPickUp(0 / 0, true, nil, true)), false)
	eq((Rules.canPickUp("5", true, nil, true)), false)
	eq((Rules.canPickUp(math.huge, true, nil, true)), false)
	eq(Rules.PICKUPS_PER_ZONE.Gate, nil)
end)

test("roster: every config validates and its tier is in the TIERS list and rollable", function()
	local names = { "Bat", "Knife", "Pistol", "Revolver", "Shotgun", "SMG", "Rifle", "Sniper", "LMG", "GrenadeLauncher", "Flamethrower" }
	for _, n in ipairs(names) do
		local cfg = require("../src/ReplicatedStorage/Configs/Weapons/" .. n .. "Config")
		eq((Check.validate(cfg, Types)), true)
		local found = false
		for _, t in ipairs(Tiers.TIERS) do
			if t == cfg.tier then
				found = true
			end
		end
		eq(found, true, n)
		eq(Tiers.isRollable(cfg.tier), true)
	end
end)

test("all 5 rollable tiers have a colour, and the colours are pairwise distinct", function()
	eq(#Tiers.ROLLABLE, 5)
	local seen = {}
	for _, t in ipairs(Tiers.ROLLABLE) do
		local c = Tiers.COLORS[t]
		eq(c ~= nil, true, t)
		local key = c.r .. "," .. c.g .. "," .. c.b
		eq(seen[key], nil, t)
		seen[key] = true
	end
end)

test("fixed sweep of rand01 (0..0.999, step 0.001): never Super; average tier index non-decreasing outward", function()
	local idx = { Common = 1, Uncommon = 2, Rare = 3, Epic = 4, Legendary = 5 }
	local order = { "Downtown", "Suburbs", "Industrial", "Wastes", "DeadZone" }
	local prev = 0
	for _, zone in ipairs(order) do
		local sum = 0
		for i = 0, 999 do
			local t = Tiers.rollTier(zone, i / 1000)
			eq(t ~= nil and t ~= "Super", true, zone)
			if zone == "Downtown" then
				eq(t ~= "Epic" and t ~= "Legendary", true)
			elseif zone == "DeadZone" then
				eq(t ~= "Common", true)
			end
			sum = sum + idx[t]
		end
		local avg = sum / 1000
		eq(avg >= prev, true, zone)
		prev = avg
	end
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then
	error("tests failed")
end
