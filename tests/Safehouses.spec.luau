--!nocheck
-- Spec for SafehouseConfig + SafehouseRules (pure). Run from the repo root on the real Luau VM (output/luau_run.mjs).
local Rules = require("../src/ReplicatedStorage/Shared/SafehouseRules")
local Config = require("../src/ReplicatedStorage/Configs/Zones/SafehouseConfig")
local Inv = require("../src/ReplicatedStorage/Shared/InventoryRules")
local ZONES = {}
for _, n in ipairs({ "Downtown", "Suburbs", "Industrial", "Wastes", "DeadZone" }) do
	ZONES[#ZONES + 1] = require("../src/ReplicatedStorage/Configs/Zones/" .. n .. "Config")
end
local NAMES = { "Downtown", "Suburbs", "Industrial", "Wastes", "DeadZone" }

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

test("config has exactly 5 safehouses in zone order", function()
	eq(#Config.HOUSES, 5)
	for i, n in ipairs(NAMES) do
		eq(Config.HOUSES[i].name, n)
		eq(Config.HOUSES[i].checkpoint, "Checkpoint_" .. n)
	end
end)

test("validate returns no errors for the real config, with the real zone bounds", function()
	eq(#Rules.validate(Config), 0)
	local errs = Rules.validate(Config, ZONES)
	eq(#errs, 0, table.concat(errs, ";"))
end)

test("validate catches a missing, extra, misnamed or overlapping safehouse", function()
	local c = copy(Config)
	table.remove(c.HOUSES)
	assert(#Rules.validate(c) > 0)
	c = copy(Config)
	c.HOUSES[2].name = "Nope"
	assert(#Rules.validate(c) > 0)
	c = copy(Config)
	c.HOUSES[2].x, c.HOUSES[2].z = c.HOUSES[1].x, c.HOUSES[1].z
	assert(#Rules.validate(c) > 0)
end)

test("validate catches a bad radius, bad trader offer and a house outside its zone", function()
	local c = copy(Config)
	c.HOUSES[1].radius = -1
	assert(#Rules.validate(c) > 0)
	c = copy(Config)
	c.HOUSES[2].trader.offers[1].give.qty = 0
	assert(#Rules.validate(c) > 0)
	c = copy(Config)
	c.HOUSES[2].trader.offers[1].cost.id = c.HOUSES[2].trader.offers[1].give.id
	assert(#Rules.validate(c) > 0)
	c = copy(Config)
	c.HOUSES[2].x = 100
	assert(#Rules.validate(c, ZONES) > 0)
end)

test("houses sit on the MapBuilder checkpoint markers (mid-ring, z = MapLayout.SAFEHOUSE_Z)", function()
	for i, z in ipairs(ZONES) do
		eq(math.abs(Config.HOUSES[i].x), (z.innerHalfSize + z.outerHalfSize) / 2)
		eq(Config.HOUSES[i].z, -60)
	end
end)

test("spawner filter: candidates inside a safehouse are dropped, others kept", function()
	local h = Config.HOUSES[1]
	local pts = { { x = h.x, z = h.z }, { x = h.x + 5, z = h.z - 5 }, { x = 0, z = -250 }, { x = h.x + 100, z = h.z } }
	local kept = Rules.filterSpawnPoints(pts, function(p) return p.x, p.z end)
	eq(#kept, 2)
	eq(kept[1].z, -250)
end)

test("blocksSpawn refuses points inside radius + margin and allows points outside", function()
	local h = Config.HOUSES[2]
	eq(Rules.blocksSpawn(h.x, h.z), true)
	eq(Rules.blocksSpawn(h.x + h.radius, h.z), true)
	eq(Rules.blocksSpawn(h.x + h.radius + Config.SPAWN_MARGIN - 0.5, h.z), true)
	eq(Rules.blocksSpawn(h.x + h.radius + Config.SPAWN_MARGIN + 1, h.z), false)
	eq(Rules.blocksSpawn(0, -1000), false)
end)

test("blocksSpawn works for every safehouse and rejects bad input safely", function()
	for _, h in ipairs(Config.HOUSES) do
		eq(Rules.blocksSpawn(h.x, h.z + h.radius - 1), true)
	end
	eq(Rules.blocksSpawn(nil, 5), false)
	eq(Rules.blocksSpawn(0 / 0, 5), false)
	eq(Rules.blocksSpawn("a", 5), false)
end)

test("protects: a player inside the radius cannot be attacked, outside can", function()
	local h = Config.HOUSES[4]
	eq(Rules.protects(h.x + h.radius - 1, h.z), true)
	eq(Rules.protects(h.x + h.radius + 1, h.z), false)
	eq(Rules.protects(h.x, h.z + h.radius - 1), true)
end)

test("pushOut: a monster inside is moved just outside on the same ray; outside is untouched", function()
	local h = Config.HOUSES[3]
	local x, z = Rules.pushOut(h.x + 10, h.z)
	assert(x and z)
	eq(Rules.protects(x, z), false)
	eq(math.floor(x - h.x + 0.5), h.radius + 1)
	eq(z, h.z)
	local ox = Rules.pushOut(h.x + h.radius + 20, h.z)
	eq(ox, nil)
	local cx = Rules.pushOut(h.x, h.z) -- dead centre
	assert(cx ~= nil)
end)

test("reached: only within UNLOCK_RADIUS of the marker", function()
	local h = Config.HOUSES[1]
	eq(Rules.reached(h.x + Config.UNLOCK_RADIUS - 1, h.z).name, "Downtown")
	eq(Rules.reached(h.x + Config.UNLOCK_RADIUS + 1, h.z), nil)
	eq(Rules.reached(nil, 1), nil)
end)

test("unlock: adds once, keeps order, ignores unknown names, does not mutate input", function()
	local a = {}
	local b, new1 = Rules.unlock(a, "Suburbs")
	eq(#a, 0)
	eq(new1, true)
	local c, new2 = Rules.unlock(b, "Suburbs")
	eq(new2, false)
	eq(#c, 1)
	local d = Rules.unlock(c, "Wastes")
	eq(table.concat(d, ","), "Suburbs,Wastes")
	local e, new3 = Rules.unlock(d, "Atlantis")
	eq(new3, false)
	eq(#e, 2)
end)

test("parse/serialize roundtrip drops junk and duplicates", function()
	eq(#Rules.parse(nil), 0)
	eq(#Rules.parse(42), 0)
	eq(table.concat(Rules.parse("Downtown,Bogus,Downtown,Wastes"), ","), "Downtown,Wastes")
	eq(Rules.serialize({ "Downtown", "Suburbs" }), "Downtown,Suburbs")
end)

test("respawn: nothing unlocked falls back to DowntownSpawn", function()
	eq(Rules.respawnName({}, nil), "DowntownSpawn")
	eq(Rules.respawnName({}, "Checkpoint_Wastes"), "DowntownSpawn") -- never unlocked: ignored
end)

test("respawn: uses the last unlocked safehouse", function()
	eq(Rules.respawnName({ "Downtown", "Suburbs", "Industrial" }, nil), "Checkpoint_Industrial")
	eq(Rules.respawnName({ "Downtown", "Suburbs" }, "Checkpoint_Suburbs"), "Checkpoint_Suburbs")
	eq(Rules.respawnName({ "Downtown", "Suburbs" }, "Checkpoint_Downtown"), "Checkpoint_Downtown")
	eq(Rules.respawnName({ "Downtown", "Suburbs" }, "Checkpoint_Bogus"), "Checkpoint_Suburbs")
end)

test("canUse: must be near the house and have it unlocked", function()
	local h = Config.HOUSES[2]
	local house, why = Rules.canUse({ "Suburbs" }, h.x, h.z)
	eq(house.name, "Suburbs")
	house, why = Rules.canUse({ "Downtown" }, h.x, h.z)
	eq(why, "locked")
	house, why = Rules.canUse({ "Suburbs" }, h.x + h.radius + Config.INTERACT_RANGE + 5, h.z)
	eq(why, "not in a safehouse")
	house, why = Rules.canUse({ "Suburbs" }, nil, h.z)
	eq(why, "bad position")
end)

test("rateOk: first request passes, a quick second is refused, later passes", function()
	eq(Rules.rateOk(nil, 10), true)
	eq(Rules.rateOk(10, 10.1), false)
	eq(Rules.rateOk(10, 10 + Config.RATE_SECONDS), true)
end)

test("request args: only whole numbers in range are accepted", function()
	eq(Rules.isCount(1), true)
	for _, bad in ipairs({ 0, -1, 1.5, 1001, "3" }) do
		eq(Rules.isCount(bad), false)
	end
	eq(Rules.isCount(0 / 0), false)
	eq(Rules.isCount(math.huge), false)
	eq(Rules.isSlot(16, 16), true)
	eq(Rules.isSlot(17, 16), false)
	eq(Rules.isSlot(0, 16), false)
	eq(Rules.isSlot(nil, 16), false)
end)

test("stash: add stacks to the max, spills to new slots, reports what fitted", function()
	local s = Rules.newStash()
	eq(Rules.stashAdd(s, "Bandage", 3), 3)
	eq(Rules.stashAdd(s, "Bandage", 4), 4) -- max 5: 2 fill, 2 spill
	eq(s[1].qty, 5)
	eq(s[2].qty, 2)
	eq(Rules.stashAdd(s, "Bandage", "x"), 0)
	eq(Rules.stashAdd(s, 5, 1), 0)
	eq(Rules.stashAdd(s, "Bandage", -2), 0)
end)

test("stash: a full stash accepts nothing more and stashRoom agrees", function()
	local s = Rules.newStash()
	for i = 1, Config.STASH_SLOTS do
		eq(Rules.stashAdd(s, "Medkit", 3), 3)
	end
	eq(Rules.stashAdd(s, "Medkit", 1), 0)
	eq(Rules.stashAdd(s, "Bandage", 1), 0)
	eq(Rules.stashRoom(s, "Medkit", 5), 0)
end)

test("stash: take removes up to the stack, empties the slot, rejects bad slots", function()
	local s = Rules.newStash()
	Rules.stashAdd(s, "Shells", 30)
	local id, n = Rules.stashTake(s, 1, 10)
	eq(id, "Shells")
	eq(n, 10)
	eq(s[1].qty, 20)
	id, n = Rules.stashTake(s, 1, 500)
	eq(n, 20)
	eq(s[1], nil)
	id, n = Rules.stashTake(s, 1, 1)
	eq(n, 0)
	id, n = Rules.stashTake(s, 99, 1)
	eq(n, 0)
	id, n = Rules.stashTake(s, 1.5, 1)
	eq(n, 0)
end)

test("stash never creates or loses items on deposit then withdraw", function()
	local s = Rules.newStash()
	local added = Rules.stashAdd(s, "PistolAmmo", 250)
	local total = 0
	for i = 1, Config.STASH_SLOTS do
		local _, n = Rules.stashTake(s, i, 1000)
		total += n
	end
	eq(total, added)
end)

test("trader: offers exist for 4 houses, DeadZone is stash only; offer items are known inventory ids", function()
	local withTrader = 0
	for _, h in ipairs(Config.HOUSES) do
		if h.trader then
			withTrader += 1
			for _, o in ipairs(h.trader.offers) do
				assert(Inv.stackMax(o.give.id) >= 1)
				assert(o.give.qty <= Inv.stackMax(o.give.id), o.give.id .. " exceeds a stack")
			end
		end
	end
	eq(withTrader, 4)
	eq(Config.HOUSES[5].trader, nil)
end)

test("trader: offerOf and canTrade refuse bad index, missing cost and a full backpack", function()
	local h = Config.HOUSES[2]
	local o = Rules.offerOf(h, 1)
	assert(o)
	eq(Rules.offerOf(h, 0), nil)
	eq(Rules.offerOf(h, 99), nil)
	eq(Rules.offerOf(h, "1"), nil)
	eq(Rules.offerOf(Config.HOUSES[5], 1), nil)
	local ok, why = Rules.canTrade(o, o.cost.qty - 1, true)
	eq(ok, false)
	ok, why = Rules.canTrade(o, o.cost.qty, false)
	eq(why, "backpack full")
	ok = Rules.canTrade(o, o.cost.qty, true)
	eq(ok, true)
	eq((Rules.canTrade(nil, 5, true)), false)
end)

test("every safehouse sits inside its own zone for houseAt, and houseByName accepts both names", function()
	for i, z in ipairs(ZONES) do
		local h = Config.HOUSES[i]
		eq(Rules.houseAt(h.x, h.z).name, z.name)
		eq(Rules.houseByName(h.checkpoint).name, z.name)
		eq(Rules.houseByName(z.name).name, z.name)
	end
	eq(Rules.houseByName("x"), nil)
end)

test("areaDamageAllowed: spit/puddle never hurt a player inside a safehouse, even if targeted at its edge", function()
	local h = Config.HOUSES[3]
	assert(h.name == "Industrial")
	-- glob lands just outside the edge; player has stepped inside (within puddle radius 5)
	local lx, lz = h.x + h.radius + 2, h.z
	local px, pz = h.x + h.radius - 1, h.z
	assert(Rules.protects(px, pz))
	eq(Rules.areaDamageAllowed(px, pz, lx, lz, 5), false)
end)

test("areaDamageAllowed: outside a safehouse and within radius is hurt; beyond radius is not", function()
	local h = Config.HOUSES[3]
	local lx, lz = h.x + h.radius + 20, h.z
	eq(Rules.areaDamageAllowed(lx + 3, lz, lx, lz, 5), true)
	eq(Rules.areaDamageAllowed(lx + 6, lz, lx, lz, 5), false)
end)

test("areaDamageAllowed: bad input is refused", function()
	eq(Rules.areaDamageAllowed(nil, 0, 0, 0, 5), false)
	eq(Rules.areaDamageAllowed(0 / 0, 0, 0, 0, 5), false)
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then
	error("Safehouses spec failed")
end
