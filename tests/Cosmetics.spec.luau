--!nocheck
-- Spec for the cosmetics catalogue: config validation, super weapons excluded, exact Scrap prices.
-- ScrapService.buyCosmetic needs Roblox services, so the Scrap rules are checked on the config it reads its price from.
local Config = require("../src/ReplicatedStorage/Configs/Economy/CosmeticsConfig")
local ScrapConfig = require("../src/ReplicatedStorage/Configs/Economy/ScrapConfig")
local Rules = require("../src/ReplicatedStorage/Shared/CosmeticRules")
local SuperSources = require("../src/ReplicatedStorage/Configs/Weapons/SuperWeaponSources")

local SUPERS = {}
for id in pairs(SuperSources.SOURCES) do table.insert(SUPERS, id) end
local VEH = { "Bicycle", "Motorbike", "Car", "ArmouredTruck" }
local passed, failed = 0, 0
local function test(name, fn)
	local ok, err = pcall(fn)
	if ok then passed += 1 print("PASS " .. name) else failed += 1 print("FAIL " .. name .. ": " .. tostring(err)) end
end
local function eq(a, b) if a ~= b then error(("expected %s, got %s"):format(tostring(b), tostring(a)), 2) end end

test("super weapon list has 5 entries", function() eq(#SUPERS, 5) end)
test("config validation passes", function()
	local errs = Rules.validate(Config, { superWeapons = SUPERS, vehicles = VEH })
	eq(#errs, 0)
end)
test("no super weapon has a skin", function()
	for _, it in ipairs(Config.ITEMS) do
		for _, s in ipairs(SUPERS) do
			if it.target == s or string.find(it.id, s, 1, true) then error(it.id .. " targets " .. s) end
		end
	end
	for _, s in ipairs(SUPERS) do eq(Config.BY_ID["Skin_" .. s .. "_Neon"], nil) end
end)
test("every productId is 0", function() for _, it in ipairs(Config.ITEMS) do eq(it.productId, 0) end end)
test("Scrap-buyable items are exactly neon skins, bike colours and the ranger outfit at fixed prices", function()
	local n = 0
	for _, it in ipairs(Config.ITEMS) do
		if it.scrapPrice ~= nil then
			n += 1
			if it.category == "BikeColour" then eq(it.scrapPrice, 250)
			elseif it.category == "WeaponSkin" then eq(string.sub(it.id, -5), "_Neon") eq(it.scrapPrice, 300)
			else eq(it.id, "Outfit_Ranger") eq(it.scrapPrice, 600) end
		end
	end
	assert(n > 0)
	local neon = 0
	for _, it in ipairs(Config.ITEMS) do if it.scrapPrice == 300 then neon += 1 end end
	eq(neon, 11) -- one neon skin per non-super weapon
end)
test("camo and gold skins and car kits are Robux only", function()
	for _, it in ipairs(Config.ITEMS) do
		if string.find(it.id, "_Camo", 1, true) or string.find(it.id, "_Gold", 1, true) or it.category == "VehicleKit" then eq(it.scrapPrice, nil) end
	end
end)
test("ScrapConfig cosmetics unchanged (5) and not overlapping the new ids", function()
	local n = 0
	for id in pairs(ScrapConfig.COSMETICS) do n += 1 eq(Config.BY_ID[id], nil) end
	eq(n, 5)
end)
test("nothing is for sale for Scrap itself and no random items", function()
	for _, it in ipairs(Config.ITEMS) do
		assert(not string.find(string.lower(it.id .. it.category), "crate", 1, true))
		assert(not string.find(string.lower(it.id .. it.category), "random", 1, true))
		assert(not string.find(string.lower(it.id .. it.category), "scrap_pack", 1, true))
	end
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then error("Cosmetics spec failed") end
