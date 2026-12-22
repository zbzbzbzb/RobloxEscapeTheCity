--!nocheck
-- Spec for PurchaseService with a mocked MarketplaceService and mocked save layer.
local PS = require("../src/ServerScriptService/Systems/PurchaseService")
local Rules = require("../src/ReplicatedStorage/Shared/CosmeticRules")
local Config = require("../src/ReplicatedStorage/Configs/Economy/CosmeticsConfig")
local SaveRules = require("../src/ReplicatedStorage/Shared/SaveRules")

local passed, failed = 0, 0
local function test(name, fn)
	local ok, err = pcall(fn)
	if ok then passed += 1 print("PASS " .. name) else failed += 1 print("FAIL " .. name .. ": " .. tostring(err)) end
end
local function eq(a, b) if a ~= b then error(("expected %s, got %s"):format(tostring(b), tostring(a)), 2) end end

-- Mock MarketplaceService: records prompts only.
local function mockMarket()
	local m = { prompts = {} }
	function m.PromptProductPurchase(_, _, productId) table.insert(m.prompts, productId) end
	return m
end
-- What the server does for a buy request, with the mock as the prompt.
local function request(market, item, owned)
	return Rules.requestPrompt(item, owned, function(pid) market:PromptProductPurchase({}, pid) end)
end

local function rig()
	local r = { saves = 0, grants = 0, saveOk = true, profile = SaveRules.defaultProfile(), player = {}, loaded = true }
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

test("duplicate PurchaseId grants only once", function()
	local r = rig()
	eq(r.svc.process(receipt("a")), "GRANTED")
	eq(r.svc.process(receipt("a")), "GRANTED")
	eq(r.svc.process(receipt("a")), "GRANTED")
	eq(r.grants, 1)
	eq(#r.profile.purchases, 1)
end)
test("different PurchaseIds each grant", function()
	local r = rig()
	r.svc.process(receipt("a")) r.svc.process(receipt("b"))
	eq(r.grants, 2)
end)
test("failed save returns NotProcessedYet and nothing stays granted", function()
	local r = rig()
	r.saveOk = false
	eq(r.svc.process(receipt("a")), "NOTYET")
	assert(r.saves >= 1)
	-- retry after save recovers must not double grant
	r.saveOk = true
	eq(r.svc.process(receipt("a")), "GRANTED")
	eq(r.grants, 1)
end)
test("failing grant records no purchase", function()
	local r = rig()
	r.svc.registerProduct(11, function() return false end)
	eq(r.svc.process(receipt("z", 11)), "NOTYET")
	eq(#r.profile.purchases, 0)
end)
test("unknown product returns NotProcessedYet", function()
	local r = rig()
	eq(r.svc.process(receipt("a", 999)), "NOTYET")
	eq(r.grants, 0)
	eq(#r.profile.purchases, 0)
end)
test("player gone / profile not loaded returns NotProcessedYet", function()
	local r = rig()
	r.player = nil
	eq(r.svc.process(receipt("a")), "NOTYET")
	r.player = {} r.loaded = false
	eq(r.svc.process(receipt("a")), "NOTYET")
	eq(r.grants, 0)
end)
test("id 0 items never prompt", function()
	local m = mockMarket()
	for _, it in ipairs(Config.ITEMS) do eq((request(m, it, {})), false) end
	eq(#m.prompts, 0)
end)
test("owned items never prompt", function()
	local m = mockMarket()
	local it = { id = "Skin_X", productId = 42 }
	eq((request(m, it, { Skin_X = true })), false)
	eq(#m.prompts, 0)
end)
test("unowned item with real id prompts exactly once with that id", function()
	local m = mockMarket()
	eq((request(m, { id = "Skin_X", productId = 42 }, {})), true)
	eq(#m.prompts, 1) eq(m.prompts[1], 42)
end)
test("unknown item never prompts", function()
	local m = mockMarket()
	eq((request(m, nil, {})), false)
	eq(#m.prompts, 0)
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then error("Purchase spec failed") end
