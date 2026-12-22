--!nocheck
-- Pure Game Pass config + rules (Configs/Monetization/GamePassConfig, Shared/GamePassRules).
local R = require("../src/ReplicatedStorage/Shared/GamePassRules")
local Cfg = require("../src/ReplicatedStorage/Configs/Monetization/GamePassConfig")

local passed, failed = 0, 0
local function test(name, fn)
	local ok, err = pcall(fn)
	if ok then passed += 1 print("PASS " .. name) else failed += 1 print("FAIL " .. name .. ": " .. tostring(err)) end
end
local function check(c, msg) if not c then error(msg, 2) end end
local function eq(a, b) if a ~= b then error(("expected %s, got %s"):format(tostring(b), tostring(a)), 2) end end
local function deep(t) if type(t) ~= "table" then return t end local o = {} for k, v in t do o[k] = deep(v) end return o end
local function byKey(c, k) for _, p in c.PASSES do if p.key == k then return p end end end

test("config lists exactly 7 passes with placeholder ids and task prices", function()
	eq(#Cfg.PASSES, 7)
	local want = { BiggerBackpack = {199,399}, DoubleScrap = {299,599}, Garage = {249,499}, FastTravel = {149,299}, BiggerStash = {99,249}, VIP = {299,499}, StarterKit = {149,299} }
	for k, r in want do
		local p = byKey(Cfg, k)
		check(p, k)
		eq(p.passId, 0) eq(p.priceRange.min, r[1]) eq(p.priceRange.max, r[2])
	end
end)
test("validate accepts the real config", function() local ok, why = R.validate(Cfg) check(ok, why) end)
test("validate rejects a damage field", function()
	local c = deep(Cfg) c.PASSES[1].effects.damageBonus = 5
	check(not R.validate(c), "damage")
	c = deep(Cfg) c.PASSES[7].fireRate = 2
	check(not R.validate(c), "fireRate")
end)
test("validate rejects a Rare+ starter weapon", function()
	local c = deep(Cfg) table.insert(c.PASSES[7].effects.starterKit, { id = "Rifle", tier = "Rare" })
	check(not R.validate(c), "rare")
	c = deep(Cfg) c.PASSES[7].effects.starterKit[2].tier = "Legendary"
	check(not R.validate(c), "legendary")
end)
test("validate rejects a zone unlock", function()
	local c = deep(Cfg) c.PASSES[4].effects.unlockZone = "Gate"
	check(not R.validate(c), "zone")
	c = deep(Cfg) c.PASSES[3].effects.gateUnlock = true
	check(not R.validate(c), "gate")
end)
test("validate rejects wrong pass count", function() local c = deep(Cfg) table.remove(c.PASSES) check(not R.validate(c), "count") end)

test("slots", function()
	eq(R.backpackSlots({}), 8) eq(R.backpackSlots({ BiggerBackpack = true }), 12)
	eq(R.stashSlots(nil), 16) eq(R.stashSlots({ BiggerStash = true }), 24)
end)
test("scrapMultiplier 1 / 2 / 1.1 / 2.2", function()
	eq(R.scrapMultiplier({}), 1) eq(R.scrapMultiplier({ DoubleScrap = true }), 2)
	eq(R.scrapMultiplier({ VIP = true }), 1.1) eq(R.scrapMultiplier({ DoubleScrap = true, VIP = true }), 2.2)
end)
test("applyScrap integer, never negative, NaN safe", function()
	eq(R.applyScrap(10, {}), 10) eq(R.applyScrap(10, { DoubleScrap = true }), 20)
	eq(R.applyScrap(10, { VIP = true }), 11) eq(R.applyScrap(10, { DoubleScrap = true, VIP = true }), 22)
	eq(R.applyScrap(5, { VIP = true }), 5)
	eq(R.applyScrap(0/0, {}), 0) eq(R.applyScrap(-5, { DoubleScrap = true }), 0)
	eq(R.applyScrap(math.huge, {}), 0) eq(R.applyScrap("x", {}), 0) eq(R.applyScrap(nil, {}), 0)
end)
test("canFastTravel needs both unlocked and different, and does not mutate", function()
	local u = { "Downtown", "Suburbs" }
	check(R.canFastTravel("Downtown", "Suburbs", u), "ok")
	check(not R.canFastTravel("Downtown", "Downtown", u), "same")
	check(not R.canFastTravel("Downtown", "Industrial", u), "locked target")
	check(not R.canFastTravel("Industrial", "Downtown", u), "locked from")
	check(not R.canFastTravel("Downtown", "Suburbs", nil), "nil")
	eq(#u, 2)
end)
test("garage store only found kinds; respawn once per life", function()
	check(R.canGarageStore({ Car = true }, "Car"), "found")
	check(R.canGarageStore({ "Bike" }, "Bike"), "list")
	check(not R.canGarageStore({ Car = true }, "ArmouredTruck"), "not found")
	check(not R.canGarageStore(nil, "Car"), "nil")
	check(R.canGarageRespawn(false), "first") check(not R.canGarageRespawn(true), "second")
	check(R.canGarageRespawn(0), "0") check(not R.canGarageRespawn(1), "1")
end)
test("starterKit is only Bat + Revolver and only when owned", function()
	eq(#R.starterKit({}), 0)
	local k = R.starterKit({ StarterKit = true })
	eq(#k, 2) eq(k[1], "Bat") eq(k[2], "Revolver")
end)

test("backpack/stash: slots grow with the pass and never hide a held item", function()
	eq(R.backpackSlots({}), 8) eq(R.backpackSlots({ BiggerBackpack = true }), 12)
	eq(R.stashSlots({}), 16) eq(R.stashSlots({ BiggerStash = true }), 24)
	eq(R.visibleSlots(12, { [3] = true }), 12)
	eq(R.visibleSlots(8, { [11] = true, [2] = true }), 11) -- pass lost: slot 11 still shown, nothing deleted
	check(R.canDepositSlot(8, 8), "inside") check(not R.canDepositSlot(9, 8), "new deposit above the owned size refused")
	check(not R.canDepositSlot(0 / 0, 8), "nan")
end)
test("vip room and garage store need the pass", function()
	check(R.canEnterVipRoom({ VIP = true }), "vip") check(not R.canEnterVipRoom({ Garage = true }), "not vip") check(not R.canEnterVipRoom(nil), "nil")
	check(R.garageStoreOk({ Garage = true }, { Car = true }, "Car"), "found")
	check(not R.garageStoreOk({ Garage = true }, { Car = true }, "Truck"), "not found")
	check(not R.garageStoreOk({}, { Car = true }, "Car"), "no pass")
end)
test("fast travel: refusal never needs an unlock and the unlocked list is untouched", function()
	local list = { "Downtown", "Suburbs" }
	local ok = R.canFastTravel("Downtown", "Industrial", list)
	check(not ok, "locked target") eq(#list, 2)
end)

do
	local function run(owned, drops)
		local total, carry = 0, 0
		for _, d in drops do
			local n
			n, carry = R.earnScrap(d, owned, carry)
			total += n
		end
		return total
	end
	local ones = { 1, 1, 1, 1, 1, 1, 1, 1, 1, 1 }
	local ok = run({}, ones) == 10 and run({ DoubleScrap = true }, ones) == 20 and run({ VIP = true }, ones) == 11
		and run({ DoubleScrap = true, VIP = true }, ones) == 22
	if ok then passed += 1 print("PASS earnScrap carries the fraction across small drops") else failed += 1 print("FAIL earnScrap totals") end
	local n, carry = R.earnScrap(0 / 0, { VIP = true }, 7)
	if n == 0 and carry == 7 then passed += 1 print("PASS earnScrap ignores junk") else failed += 1 print("FAIL earnScrap junk") end
end

print(passed .. " passed, " .. failed .. " failed")
if failed > 0 then error("failures") end
