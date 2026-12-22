--!nocheck
-- Spec for CosmeticRules (pure) and PurchaseService.new (injected deps). Real Luau VM via output/luau_run.mjs.
local Rules = require("../src/ReplicatedStorage/Shared/CosmeticRules")
local Config = require("../src/ReplicatedStorage/Configs/Economy/CosmeticsConfig")
local SaveRules = require("../src/ReplicatedStorage/Shared/SaveRules")
local PS = require("../src/ServerScriptService/Systems/PurchaseService")

local SUPERS = { "Daybreaker", "Minigun", "PlasmaCannon", "Railgun", "TeslaRifle" }
local VEH = { "Bicycle", "Motorbike", "Car", "ArmouredTruck" }
local passed, failed = 0, 0
local function test(name, fn)
	local ok, err = pcall(fn)
	if ok then passed += 1 print("PASS " .. name) else failed += 1 print("FAIL " .. name .. ": " .. tostring(err)) end
end
local function eq(a, b) if a ~= b then error(("expected %s, got %s"):format(tostring(b), tostring(a)), 2) end end
local function clone(t) local o = {} for k, v in pairs(t) do o[k] = type(v) == "table" and clone(v) or v end return o end
local function cfgWith(extra) local c = { ITEMS = clone(Config.ITEMS) } for _, it in ipairs(extra or {}) do table.insert(c.ITEMS, it) end return c end
local ctx = { superWeapons = SUPERS, vehicles = VEH }

test("real config is valid", function() eq(#Rules.validate(Config, ctx), 0) end)
test("every productId is 0", function() for _, it in ipairs(Config.ITEMS) do eq(it.productId, 0) end end)
test("no item targets a super weapon", function()
	for _, it in ipairs(Config.ITEMS) do for _, s in ipairs(SUPERS) do
		if it.target == s or string.find(it.id, s, 1, true) then error(it.id) end
	end end
end)
test("scrap prices exact", function()
	for _, it in ipairs(Config.ITEMS) do
		local want = nil
		if it.category == "BikeColour" then want = 250 elseif string.sub(it.id, -5) == "_Neon" then want = 300 elseif it.id == "Outfit_Ranger" then want = 600 end
		eq(it.scrapPrice, want)
	end
end)
test("validate catches super skin", function()
	local c = cfgWith({ { id = "Skin_Railgun_Neon", category = "WeaponSkin", label = "x", robuxPrice = 99, scrapPrice = 300, productId = 0, target = "Railgun" } })
	assert(#Rules.validate(c, ctx) > 0)
end)
test("validate catches duplicate, price range, productId, scrap", function()
	local c = cfgWith()
	table.insert(c.ITEMS, clone(c.ITEMS[1]))
	c.ITEMS[2].robuxPrice = 5000
	c.ITEMS[3].productId = "x"
	c.ITEMS[5].scrapPrice = 10
	local e = table.concat(Rules.validate(c, ctx), "|")
	for _, w in ipairs({ "duplicate", "robuxPrice", "productId", "scrapPrice" }) do assert(string.find(e, w, 1, true), w) end
end)
test("canPrompt", function()
	local it = { id = "a", productId = 0 }
	eq((Rules.canPrompt(it, {})), false)
	it.productId = 5
	eq((Rules.canPrompt(it, {})), true)
	eq((Rules.canPrompt(it, { a = true })), false)
end)
test("canEquip", function()
	local sk = Config.BY_ID["Skin_Pistol_Neon"]
	eq((Rules.canEquip(sk, {}, { weaponId = "Pistol" })), false)
	eq((Rules.canEquip(sk, { [sk.id] = true }, { weaponId = "Rifle" })), false)
	local ok, slot = Rules.canEquip(sk, { [sk.id] = true }, { weaponId = "Pistol" })
	eq(ok, true) eq(slot, "Weapon:Pistol")
	local car = Config.BY_ID["Kit_Car_MatteBlack"]
	eq((Rules.canEquip(car, { [car.id] = true }, { vehicleId = "Bicycle" })), false)
	eq((Rules.canEquip(car, { [car.id] = true }, { vehicleId = "Car" })), true)
	eq((Rules.canEquip(Config.BY_ID["Outfit_Riot"], { Outfit_Riot = true })), true)
end)

-- PurchaseService
local function rig(opts)
	opts = opts or {}
	local profile = SaveRules.defaultProfile()
	local r = { saves = 0, grants = 0, saveOk = true, profile = profile, player = {}, loaded = true }
	r.svc = PS.new({
		getPlayer = function() return r.player end,
		getProfile = function() return r.loaded and r.profile or nil end,
		markDirty = function() end,
		save = function() r.saves += 1 return r.saveOk end,
		granted = "GRANTED", notYet = "NOTYET",
	})
	r.svc.registerProduct(10, function() r.grants += 1 return true end)
	return r
end
local function receipt(id, pid) return { PurchaseId = id, PlayerId = 1, ProductId = pid or 10 } end

test("grant then idempotent on PurchaseId", function()
	local r = rig()
	eq(r.svc.process(receipt("p1")), "GRANTED")
	eq(r.svc.process(receipt("p1")), "GRANTED")
	eq(r.grants, 1)
	eq(r.profile.purchases[1], "p1")
	eq(r.svc.process(receipt("p2")), "GRANTED")
	eq(r.grants, 2)
end)
test("save failure -> NotProcessedYet, retry saves without a second grant", function()
	local r = rig()
	r.saveOk = false
	eq(r.svc.process(receipt("p1")), "NOTYET")
	r.saveOk = true
	eq(r.svc.process(receipt("p1")), "GRANTED")
	eq(r.grants, 1)
end)
test("missing player / unloaded profile / unknown product / failing grant -> NotProcessedYet", function()
	local r = rig()
	r.player = nil
	eq(r.svc.process(receipt("a")), "NOTYET")
	r.player = {} r.loaded = false
	eq(r.svc.process(receipt("a")), "NOTYET")
	r.loaded = true
	eq(r.svc.process(receipt("a", 99)), "NOTYET")
	r.svc.registerProduct(11, function() error("boom") end)
	eq(r.svc.process(receipt("b", 11)), "NOTYET")
	eq(#r.profile.purchases, 0)
end)
test("registerProduct refuses 0 and duplicates", function()
	local r = rig()
	assert(not pcall(r.svc.registerProduct, 0, function() return true end))
	assert(not pcall(r.svc.registerProduct, 10, function() return true end))
end)
test("purchases survive serialize round trip and sanitize junk", function()
	local p = SaveRules.defaultProfile()
	p.purchases = { "a", "a", "b", 5, string.rep("x", 100) }
	local back = SaveRules.deserialize(SaveRules.serialize(p))
	eq(#back.purchases, 2)
	eq(#SaveRules.deserialize({ version = 2 }).purchases, 0)
end)

local CosmeticsConfig = require("../src/ReplicatedStorage/Configs/Economy/CosmeticsConfig")
local CosmeticRules = require("../src/ReplicatedStorage/Shared/CosmeticRules")
local CosmeticVisuals = require("../src/ReplicatedStorage/Shared/CosmeticVisuals")

test("requestPrompt: id 0 items never call the prompt", function()
	local calls = 0
	for _, item in CosmeticsConfig.ITEMS do
		local opened = CosmeticRules.requestPrompt(item, {}, function() calls += 1 end)
		eq(opened, false)
	end
	eq(calls, 0)
end)
test("requestPrompt: owned items never call the prompt; unowned real ids do", function()
	local calls, got = 0, 0
	local item = { id = "X", productId = 77 }
	eq((CosmeticRules.requestPrompt(item, { X = true }, function() calls += 1 end)), false)
	eq((CosmeticRules.requestPrompt(nil, {}, function() calls += 1 end)), false)
	eq(calls, 0)
	eq((CosmeticRules.requestPrompt(item, {}, function(id) got = id end)), true)
	eq(got, 77)
end)
test("every item has a look and a slot; slots match canEquip", function()
	for _, item in CosmeticsConfig.ITEMS do
		assert(CosmeticVisuals.lookFor(item), item.id)
		local ok, slot = CosmeticRules.canEquip(item, { [item.id] = true }, { weaponId = item.target, vehicleId = item.target })
		eq(ok, true)
		eq(CosmeticVisuals.slotOf(item), slot)
	end
end)
test("canEquip refuses unowned items", function()
	local item = CosmeticsConfig.BY_ID["Skin_Pistol_Neon"]
	eq((CosmeticRules.canEquip(item, {}, { weaponId = "Pistol" })), false)
end)
test("slot attribute names are valid and one per slot", function()
	eq(CosmeticVisuals.attributeFor("Weapon:Pistol"), "Equip_Weapon_Pistol")
	eq(CosmeticVisuals.attributeFor("Outfit"), "Equip_Outfit")
end)
test("equipped ids survive a save round trip; junk dropped", function()
	local p = SaveRules.defaultProfile()
	p.equipped = { "Skin_Pistol_Neon", "NotAnItem", "Outfit_Ranger" }
	local back = SaveRules.deserialize(SaveRules.serialize(p))
	eq(#back.equipped, 2)
	eq(#SaveRules.deserialize({ version = 2 }).equipped, 0)
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then error("Purchases spec failed") end
