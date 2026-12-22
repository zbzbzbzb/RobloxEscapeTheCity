--!strict
-- The ONLY MarketplaceService.ProcessReceipt handler in the game. Other systems (cosmetics now, M4 later) plug in with
-- registerProduct(productId, grantFn); there must never be a second ProcessReceipt assignment.
-- Rules: idempotent on PurchaseId (ids live in profile.purchases and are saved together with the grant); anything that
-- cannot be completed safely (player gone, profile not loaded or read-only, no grant, save failed) returns NotProcessedYet so Roblox retries.
-- The logic is in PurchaseService.new(deps) so it is testable without Roblox; start() wires the real services.
-- Nothing here has run in Roblox Studio.
local PurchaseService = {}

export type Receipt = { PurchaseId: string, PlayerId: number, ProductId: number }
export type Deps = {
	getPlayer: (userId: number) -> any?, -- nil when the player left
	getProfile: (player: any) -> any?, -- the loaded profile (with .purchases), nil when not loaded
	markDirty: (player: any) -> (),
	save: (player: any) -> boolean,
	granted: any, -- the value returned for success (Enum.ProductPurchaseDecision.PurchaseGranted)
	notYet: any, -- Enum.ProductPurchaseDecision.NotProcessedYet
}
type Grant = (player: any, profile: any) -> boolean

function PurchaseService.new(deps: Deps)
	local grants: { [number]: Grant } = {}
	local self = {}

	-- grantFn(player, profile) -> true when the item is now granted (or already owned). Run once per PurchaseId.
	function self.registerProduct(productId: number, grantFn: Grant)
		assert(type(productId) == "number" and productId > 0, "productId must be a real id (> 0)")
		assert(grants[productId] == nil, "product already registered: " .. tostring(productId))
		grants[productId] = grantFn
	end

	function self.hasProduct(productId: number): boolean
		return grants[productId] ~= nil
	end

	function self.process(receipt: Receipt): any
		local player = deps.getPlayer(receipt.PlayerId)
		if not player then
			return deps.notYet
		end
		local profile = deps.getProfile(player)
		if not profile then
			return deps.notYet
		end
		local id = tostring(receipt.PurchaseId)
		if table.find(profile.purchases, id) then
			-- Already granted. Make sure it is on disk (an earlier save may have failed) before telling Roblox it is done.
			deps.markDirty(player)
			if deps.save(player) then
				return deps.granted
			end
			return deps.notYet
		end
		local grant = grants[receipt.ProductId]
		if not grant then
			return deps.notYet -- unknown product: never consume it
		end
		local ok, result = pcall(grant, player, profile)
		if not ok or result ~= true then
			return deps.notYet
		end
		table.insert(profile.purchases, id)
		while #profile.purchases > 500 do
			table.remove(profile.purchases, 1)
		end
		deps.markDirty(player)
		if deps.save(player) then
			return deps.granted
		end
		return deps.notYet -- grant and id stay in memory: the retry hits the branch above and saves again
	end

	return self
end

local started = false

function PurchaseService.start()
	if started then
		return
	end
	started = true
	local Players = game:GetService("Players")
	local MarketplaceService = game:GetService("MarketplaceService")
	local ServerScriptService = game:GetService("ServerScriptService")
	local SaveService = require(ServerScriptService.Systems.SaveService)
	local SaveRules = require(game:GetService("ReplicatedStorage").Shared.SaveRules)

	-- The profile is owned by SaveService's session; this hook keeps a live reference per player.
	local profiles: { [any]: any } = {}
	SaveService.registerHook("purchases", function(player, profile)
		profiles[player] = profile
	end, function() end, function(player)
		profiles[player] = nil
	end)

	local core = PurchaseService.new({
		getPlayer = function(userId)
			return Players:GetPlayerByUserId(userId)
		end,
		getProfile = function(player)
			return if SaveService.canPersist(player) then profiles[player] else nil
		end,
		markDirty = SaveService.markDirty,
		save = SaveService.save,
		granted = Enum.ProductPurchaseDecision.PurchaseGranted,
		notYet = Enum.ProductPurchaseDecision.NotProcessedYet,
	})
	local selfRef: any = PurchaseService
	selfRef.core = core
	assert(SaveRules.MAX_PURCHASES == 500)
	MarketplaceService.ProcessReceipt = function(receipt)
		return core.process(receipt)
	end
end

function PurchaseService.registerProduct(productId: number, grantFn: Grant)
	local selfRef: any = PurchaseService
	assert(selfRef.core, "PurchaseService.start() must run first")
	selfRef.core.registerProduct(productId, grantFn)
end

return PurchaseService
