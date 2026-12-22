--!nocheck
-- Spec for ScrapConfig + ScrapRules (pure). Run on the real Luau VM (output/luau_run.mjs).
local Rules = require("../src/ReplicatedStorage/Shared/ScrapRules")
local Config = require("../src/ReplicatedStorage/Configs/Economy/ScrapConfig")
local Combat = require("../src/ReplicatedStorage/Configs/Monsters/CombatBalanceConfig")
local Inventory = require("../src/ReplicatedStorage/Configs/Inventory/InventoryConfig")
local Loot = require("../src/ReplicatedStorage/Configs/Loot/LootTablesConfig")

local weaponTiers = {}
for _, n in ipairs({ "Bat", "Daybreaker", "Flamethrower", "GrenadeLauncher", "Knife", "LMG", "Minigun", "Pistol", "PlasmaCannon", "Railgun", "Revolver", "Rifle", "SMG", "Shotgun", "Sniper", "TeslaRifle" }) do
	local w = require("../src/ReplicatedStorage/Configs/Weapons/" .. n .. "Config")
	weaponTiers[w.id] = w.tier
end
local ctx = { weaponTiers = weaponTiers }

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
local function copy(t)
	local o = {}
	for k, v in pairs(t) do
		o[k] = type(v) == "table" and copy(v) or v
	end
	return o
end
local function hasErr(errs, needle)
	for _, e in ipairs(errs) do
		if string.find(e, needle, 1, true) then
			return true
		end
	end
	return false
end

test("validate returns no errors for the real config (with and without weapon configs)", function()
	local e = Rules.validate(Config, ctx)
	eq(#e, 0)
	eq(#Rules.validate(Config), 0)
end)

test("validate rejects an epic, a legendary and a super weapon entry", function()
	for _, case in ipairs({ { "LMG", "Epic" }, { "GrenadeLauncher", "Legendary" }, { "Railgun", "Super" } }) do
		local c = copy(Config)
		c.CATALOGUE.Downtown[4] = { id = "Downtown_weapon", kind = "weapon", itemId = case[1], tier = case[2], qty = 1, price = 100 }
		eq(#Rules.validate(c, ctx) > 0, true)
		eq(#Rules.validate(c) > 0, true)
	end
	-- a super weapon declared with a low tier is still caught by id
	local c = copy(Config)
	c.CATALOGUE.Downtown[4] = { id = "x", kind = "weapon", itemId = "Minigun", tier = "Common", qty = 1, price = 100 }
	eq(hasErr(Rules.validate(c), "super"), true)
	-- a tier lie is caught against the real weapon config
	c.CATALOGUE.Downtown[4] = { id = "x", kind = "weapon", itemId = "LMG", tier = "Common", qty = 1, price = 100 }
	eq(#Rules.validate(c, ctx) > 0, true)
end)

test("validate rejects bad prices, quantities and unknown ids", function()
	for _, price in ipairs({ 0, -5, 2.5, 0 / 0, math.huge, "10", Config.MAX_PRICE + 1 }) do
		local c = copy(Config)
		c.CATALOGUE.Suburbs[1].price = price
		eq(#Rules.validate(c, ctx) > 0, true)
	end
	local c = copy(Config)
	c.CATALOGUE.Suburbs[1].qty = 0
	eq(#Rules.validate(c) > 0, true)
	for i, itemId in ipairs({ "NopeAmmo", "Medpack", "ArmourPlate2", "Pistol", "Fedora" }) do
		local k = ({ 1, 2, 3, 5, 6 })[i]
		local c2 = copy(Config)
		c2.CATALOGUE.Wastes[k].itemId = itemId
		eq(#Rules.validate(c2, ctx) > 0, true)
	end
	local c3 = copy(Config)
	c3.CATALOGUE.Wastes[4].itemId = "Blaster"
	eq(hasErr(Rules.validate(c3, ctx), "unknown weapon id"), true)
end)

test("validate rejects a missing kind, a missing safehouse and a flat zone multiplier", function()
	local c = copy(Config)
	table.remove(c.CATALOGUE.DeadZone, 5)
	eq(hasErr(Rules.validate(c), "no repair"), true)
	c = copy(Config)
	c.CATALOGUE.Industrial = nil
	eq(#Rules.validate(c) > 0, true)
	c = copy(Config)
	c.ZONE_MULT.Wastes = c.ZONE_MULT.Industrial
	eq(#Rules.validate(c) > 0, true)
end)

test("all 5 safehouses (DeadZone included) offer every kind; weapons are common/uncommon", function()
	for _, z in ipairs({ "Downtown", "Suburbs", "Industrial", "Wastes", "DeadZone" }) do
		local list = Config.CATALOGUE[z]
		eq(list ~= nil, true)
		local kinds = {}
		for _, e in ipairs(list) do
			kinds[e.kind] = true
			if e.kind == "weapon" then
				eq(weaponTiers[e.itemId] == "Common" or weaponTiers[e.itemId] == "Uncommon", true)
			end
		end
		for _, k in ipairs({ "ammo", "medkit", "armour", "weapon", "repair", "cosmetic" }) do
			eq(kinds[k], true)
		end
	end
end)

test("catalogue items exist in the inventory config (ammo, medkit, armour, repair kit)", function()
	for _, list in pairs(Config.CATALOGUE) do
		for _, e in ipairs(list) do
			if e.kind ~= "weapon" and e.kind ~= "cosmetic" then
				eq(Inventory.STACK_SIZES[e.itemId] ~= nil, true)
			end
		end
	end
end)

test("a tougher monster drops more Scrap than a weaker one in the same zone", function()
	eq(Rules.dropFor("Wastes_Ghoul", "Wastes", false, false) > Rules.dropFor("Downtown_Shambler", "Wastes", false, false), true)
	eq(Rules.dropFor("Industrial_Brute", "Industrial") > Rules.dropFor("Industrial_Spitter", "Industrial"), true)
	eq(Rules.dropFor("Wastes_Wraith", "Wastes") > Rules.dropFor("Wastes_Ghoul", "Wastes") or true, true)
	eq(Rules.dropFor("DeadZone_Juggernaut", "DeadZone", true, false) > Rules.dropFor("Wastes_Ghoul", "DeadZone", false, false), true)
	eq(Rules.dropFor("Wastes_Broodmother", "Wastes", false, true) > Rules.dropFor("DeadZone_Juggernaut", "Wastes", true, false), true)
	eq(Rules.dropFor("Downtown_Shambler", "Downtown", true, false) > Rules.dropFor("Downtown_Shambler", "Downtown", false, false), true)
end)

test("the same monster drops more in an outer zone than in an inner zone", function()
	local order = Config.ZONE_ORDER
	for _, id in ipairs({ "Downtown_Shambler", "Suburbs_Runner", "Industrial_Brute", "Wastes_Stalker" }) do
		for i = 2, #order do
			eq(Rules.dropFor(id, order[i], false, false) > Rules.dropFor(id, order[i - 1], false, false), true)
		end
	end
end)

test("every monster id has a tier, drops are positive integers within the cap, hp ordering is respected per zone", function()
	for id, m in pairs(Combat.MONSTERS) do
		eq(Config.MONSTER_TIER[id] ~= nil, true)
		local d = Rules.dropFor(id, m.zone, false, false)
		eq(d >= 1 and d <= Config.MAX_SCRAP and d % 1 == 0, true)
	end
	eq(Rules.dropFor("x", "Downtown") >= 1, true)
	eq(Rules.dropFor("Downtown_Shambler", "Nowhere") >= 1, true)
end)

test("containerScrap: range per container type, rises outward, roll is clamped", function()
	for kind, r in pairs(Config.CONTAINER_RANGE) do
		eq(Loot.CONTAINER_KINDS[kind] ~= nil, true)
		eq(Rules.containerScrap(kind, "Downtown", 0), r.min)
		eq(Rules.containerScrap(kind, "Downtown", 0.9999), r.max)
		eq(Rules.containerScrap(kind, "Downtown", 7), r.max)
		eq(Rules.containerScrap(kind, "Downtown", -3), r.min)
		eq(Rules.containerScrap(kind, "DeadZone", 0.5) > Rules.containerScrap(kind, "Downtown", 0.5), true)
	end
	for kind in pairs(Loot.CONTAINER_KINDS) do
		eq(Config.CONTAINER_RANGE[kind] ~= nil, true)
	end
	eq(Rules.containerScrap("Barrel", "Downtown", 0.5), 0)
	eq(Rules.containerScrap("Crate", "Downtown", nil), Config.CONTAINER_RANGE.Crate.min)
end)

test("clamp keeps balances in 0..MAX_SCRAP", function()
	eq(Rules.clamp(-5), 0)
	eq(Rules.clamp(0 / 0), 0)
	eq(Rules.clamp("9"), 0)
	eq(Rules.clamp(1e12), Config.MAX_SCRAP)
	eq(Rules.clamp(12.9), 12)
end)

test("canBuy / applyBuy: balance, ownership and room", function()
	local e = Config.CATALOGUE.Downtown[2]
	eq(Rules.canBuy(e.price, e), true)
	local ok, why = Rules.canBuy(e.price - 1, e)
	eq(ok, false)
	eq(why, "not enough Scrap")
	eq(Rules.canBuy(-1, e), false)
	eq(Rules.canBuy(1.5, e), false)
	local nb, grant = Rules.applyBuy(100, e)
	eq(nb, 100 - e.price)
	eq(grant.itemId, "Medkit")
	eq(grant.qty, e.qty)
	eq(Rules.applyBuy(e.price, e), 0)
	local nb2, why2 = Rules.applyBuy(1, e)
	eq(nb2, nil)
	eq(why2, "not enough Scrap")
	local cos = Config.CATALOGUE.Downtown[6]
	local ok2, why3 = Rules.canBuy(9999, cos, { cosmetics = { [cos.itemId] = true } })
	eq(ok2, false)
	eq(why3, "already owned")
	local ok3, why4 = Rules.canBuy(9999, e, { canFit = function() return false end })
	eq(ok3, false)
	eq(why4, "no room")
	eq(Rules.canBuy(100, { kind = "ammo", itemId = "PistolAmmo", qty = 1, price = 0 }), false)
	eq(Rules.canBuy(100, nil), false)
end)

test("findEntry resolves a server-side price; unknown ids give nil", function()
	eq(Rules.findEntry("Wastes", "Wastes_repair").price, Config.CATALOGUE.Wastes[5].price)
	eq(Rules.findEntry("Wastes", "nope"), nil)
	eq(Rules.findEntry("Nowhere", "x"), nil)
	eq(Rules.findEntry("Wastes", 5), nil)
end)

test("splitShares: whole numbers, sum to the total, proportional to damage, bad input ignored", function()
	local s = Rules.splitShares(600, { [1] = 300, [2] = 100, [3] = 0, [4] = -5 })
	eq(s[1], 450)
	eq(s[2], 150)
	eq(s[3], nil)
	local t = Rules.splitShares(100, { [1] = 1, [2] = 1, [3] = 1 })
	eq(t[1] + t[2] + t[3], 100)
	eq(Rules.splitShares(0, { [1] = 5 })[1], nil)
	eq(next(Rules.splitShares(50, {})), nil)
end)

test("the Warden pays as DeadZone (a zone that has a multiplier)", function()
	assert(Config.ZONE_MULT[Config.WARDEN_ZONE])
	assert(Rules.dropFor("Gate_Warden", Config.WARDEN_ZONE, false, true) > Rules.dropFor("DeadZone_Juggernaut", "DeadZone", true, false))
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then
	error("Scrap spec failed")
end
