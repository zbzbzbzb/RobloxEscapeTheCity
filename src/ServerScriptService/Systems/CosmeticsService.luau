--!strict
-- M2 cosmetics on the server: Robux purchase (Developer Products via PurchaseService), Scrap purchase (ScrapService),
-- equip / unequip (one slot per weapon class, vehicle type and outfit) and visuals. Nothing here changes gameplay.
-- Rules: every price and id is read from CosmeticsConfig on the server; the client only names an item id.
-- A Robux prompt never opens for an item with productId 0 or one the player already owns (CosmeticRules.canPrompt).
-- Replication: Player attributes "Equip_<slot>" (item id), Tool attribute "SkinId", vehicle model attribute "KitId",
-- an "OutfitPlaceholder" Part (tag "Cosmetic") on the character. Equipped ids are saved in profile.equipped.
-- Needs Studio to verify visually; the rules are in Shared/CosmeticRules + CosmeticVisuals (tested).
local CollectionService = game:GetService("CollectionService")
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage.Remotes)
local CosmeticsConfig = require(ReplicatedStorage.Configs.Economy.CosmeticsConfig)
local CosmeticRules = require(ReplicatedStorage.Shared.CosmeticRules)
local CosmeticVisuals = require(ReplicatedStorage.Shared.CosmeticVisuals)
local GuardRules = require(ReplicatedStorage.Shared.RemoteGuardRules)
local PurchaseService = require(script.Parent.PurchaseService)
local RemoteGuard = require(script.Parent.RemoteGuard)
local SaveService = require(script.Parent.SaveService)
local ScrapService = require(script.Parent.ScrapService)

local CosmeticsService = {}

local equipped: { [Player]: { [string]: string } } = {} -- player -> slot -> item id
local originals: { [Instance]: { [BasePart]: { Color: Color3, Material: Enum.Material } } } = setmetatable({}, { __mode = "k" }) :: any
local started = false

local function notice(player: Player, text: string)
	Remotes.CosmeticNotice:FireClient(player, text)
end

local function slots(player: Player): { [string]: string }
	local s = equipped[player]
	if not s then
		s = {}
		equipped[player] = s
	end
	return s
end

local function paint(root: Instance, look: CosmeticVisuals.Look?)
	local saved = originals[root]
	if not saved then
		saved = {}
		originals[root] = saved
	end
	for _, d in root:GetDescendants() do
		if d:IsA("BasePart") and d.Name ~= "OutfitPlaceholder" then
			if not saved[d] then
				saved[d] = { Color = d.Color, Material = d.Material }
			end
			if look then
				d.Color = Color3.fromRGB(look.r, look.g, look.b)
				d.Material = (Enum.Material :: any)[look.material]
			else
				d.Color = saved[d].Color
				d.Material = saved[d].Material
			end
		end
	end
end

local function lookOf(id: string?): CosmeticVisuals.Look?
	local item = if id then CosmeticsConfig.BY_ID[id] else nil
	return if item then CosmeticVisuals.lookFor(item) else nil
end

local function applyTool(player: Player, tool: Instance)
	local weaponId = tool:GetAttribute("WeaponId")
	if not tool:IsA("Tool") or type(weaponId) ~= "string" then
		return
	end
	local id = slots(player)["Weapon:" .. weaponId]
	tool:SetAttribute("SkinId", id)
	paint(tool, lookOf(id))
end

local function applyAllTools(player: Player, weaponId: string?)
	local containers = { player:FindFirstChildOfClass("Backpack"), player.Character }
	for _, c in containers do
		if c then
			for _, t in c:GetChildren() do
				if weaponId == nil or t:GetAttribute("WeaponId") == weaponId then
					applyTool(player, t)
				end
			end
		end
	end
end

local function applyOutfit(player: Player)
	local character = player.Character
	if not character then
		return
	end
	local old = character:FindFirstChild("OutfitPlaceholder")
	if old then
		old:Destroy()
	end
	local id = slots(player)["Outfit"]
	local look = lookOf(id)
	local torso = character:FindFirstChild("UpperTorso") or character:FindFirstChild("Torso") or character:FindFirstChild("HumanoidRootPart")
	if not id or not look or not torso or not torso:IsA("BasePart") then
		return
	end
	-- Placeholder "accessory": a thin tagged plate on the torso. Real outfit meshes replace it later.
	local plate = Instance.new("Part")
	plate.Name = "OutfitPlaceholder"
	plate.Size = Vector3.new(torso.Size.X + 0.1, torso.Size.Y * 0.6, torso.Size.Z + 0.1)
	plate.Color = Color3.fromRGB(look.r, look.g, look.b)
	plate.Material = (Enum.Material :: any)[look.material]
	plate.CanCollide = false
	plate.CanQuery = false
	plate.CanTouch = false
	plate.Massless = true
	plate:SetAttribute("CosmeticId", id)
	CollectionService:AddTag(plate, "Cosmetic")
	plate.CFrame = torso.CFrame
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = torso
	weld.Part1 = plate
	weld.Parent = plate
	plate.Parent = character
end

local function vehicleModelOf(part: Instance?): Model?
	local m = if part then part:FindFirstAncestorOfClass("Model") else nil
	if m and (m:GetAttribute("BikeKind") ~= nil or m:GetAttribute("CarKind") ~= nil) then
		return m
	end
	return nil
end

local function vehicleIdOf(model: Model): string
	return (model:GetAttribute("BikeKind") or model:GetAttribute("CarKind")) :: string
end

-- A vehicle shows the kit of the player driving it; it returns to stock when they leave.
local function applyVehicle(player: Player, model: Model)
	local id = vehicleIdOf(model)
	local s = slots(player)
	local kit = s["Vehicle:" .. id]
	model:SetAttribute("KitId", kit)
	local look = lookOf(kit)
	if look then
		paint(model, look)
	else
		paint(model, nil)
	end
end

local function publish(player: Player)
	local s = slots(player)
	for _, item in CosmeticsConfig.ITEMS do
		local slot = CosmeticVisuals.slotOf(item)
		if slot then
			local attr = CosmeticVisuals.attributeFor(slot)
			player:SetAttribute(attr, s[slot]) -- nil clears it
		end
	end
end

local function ownedSet(player: Player): { [string]: boolean }
	return ScrapService.ownedSet(player)
end

-- Server-side equip. Returns (ok, reason).
function CosmeticsService.equip(player: Player, itemId: string): (boolean, string)
	local item = CosmeticsConfig.BY_ID[itemId]
	if not item then
		return false, "unknown item"
	end
	local ok, slot = CosmeticRules.canEquip(item, ownedSet(player), { weaponId = item.target, vehicleId = item.target })
	if not ok then
		return false, slot
	end
	slots(player)[slot] = itemId
	SaveService.markDirty(player)
	publish(player)
	if item.category == "WeaponSkin" then
		applyAllTools(player, item.target)
	elseif item.category == "Outfit" then
		applyOutfit(player)
	end
	return true, slot
end

function CosmeticsService.unequip(player: Player, slot: string): boolean
	local s = slots(player)
	if s[slot] == nil then
		return false
	end
	s[slot] = nil
	SaveService.markDirty(player)
	publish(player)
	if string.sub(slot, 1, 7) == "Weapon:" then
		applyAllTools(player, string.sub(slot, 8))
	elseif slot == "Outfit" then
		applyOutfit(player)
	end
	return true
end

function CosmeticsService.equippedOf(player: Player): { [string]: string }
	return slots(player)
end

-- Robux purchase request. All checks run BEFORE the prompt opens (CosmeticRules.requestPrompt).
function CosmeticsService.requestRobux(player: Player, itemId: string): (boolean, string)
	-- Before the load finishes the owned set is empty (an owned item would be sold again), and a read-only or failed
	-- session cannot save the grant.
	if not SaveService.canPersist(player) then
		return false, "your progress is still loading or cannot be saved right now"
	end
	return CosmeticRules.requestPrompt(CosmeticsConfig.BY_ID[itemId], ownedSet(player), function(productId)
		MarketplaceService:PromptProductPurchase(player, productId)
	end)
end

function CosmeticsService.start()
	if started then
		return
	end
	started = true

	-- Every item that has a real product id is a one-time Developer Product (id 0 items are simply not registered).
	for _, item in CosmeticsConfig.ITEMS do
		if item.productId ~= 0 then
			local id = item.id
			PurchaseService.registerProduct(item.productId, function(player, _profile)
				if ScrapService.owns(player, id) then
					return true -- already owned: consume the receipt without a second grant
				end
				return ScrapService.grantCosmetic(player, id)
			end)
		end
	end

	SaveService.registerHook("cosmetics_equipped", function(player, profile)
		local s = slots(player)
		local owned = ownedSet(player)
		for _, id in profile.equipped do
			local item = CosmeticsConfig.BY_ID[id]
			if item and owned[id] then
				local ok, slot = CosmeticRules.canEquip(item, owned, { weaponId = item.target, vehicleId = item.target })
				if ok then
					s[slot] = id
				end
			end
		end
		publish(player)
		applyAllTools(player, nil)
		applyOutfit(player)
	end, function(player, profile)
		local list: { string } = {}
		for _, id in slots(player) do
			table.insert(list, id)
		end
		table.sort(list)
		profile.equipped = list
	end, function(player)
		equipped[player] = nil
	end)

	local function watchPlayer(player: Player)
		player.CharacterAdded:Connect(function(character)
			task.defer(applyOutfit, player)
			character.ChildAdded:Connect(function(c)
				applyTool(player, c)
			end)
			local humanoid = character:WaitForChild("Humanoid", 10)
			if humanoid and humanoid:IsA("Humanoid") then
				local current: Model? = nil
				humanoid.Seated:Connect(function(active, seat)
					if active then
						current = vehicleModelOf(seat)
						if current then
							applyVehicle(player, current)
						end
					elseif current then
						paint(current, nil) -- back to stock paint
						current:SetAttribute("KitId", nil)
						current = nil
					end
				end)
			end
		end)
		player.ChildAdded:Connect(function(c)
			if c:IsA("Backpack") then
				c.ChildAdded:Connect(function(t)
					applyTool(player, t)
				end)
			end
		end)
	end
	Players.PlayerAdded:Connect(watchPlayer)
	for _, p in Players:GetPlayers() do
		watchPlayer(p)
	end

	local isId = GuardRules.isString(64)
	RemoteGuard.connect(Remotes.CosmeticBuyRobux, { isId }, function(player, itemId)
		local ok, why = CosmeticsService.requestRobux(player, itemId)
		if not ok then
			notice(player, "Not available: " .. why)
		end
	end)
	RemoteGuard.connect(Remotes.CosmeticBuyScrap, { isId }, function(player, itemId)
		local ok, why = ScrapService.buyCosmetic(player, itemId)
		notice(player, if ok then "Bought with Scrap." else "Refused: " .. why)
	end)
	RemoteGuard.connect(Remotes.CosmeticEquip, { isId }, function(player, itemId)
		local ok, why = CosmeticsService.equip(player, itemId)
		if not ok then
			notice(player, "Cannot equip: " .. why)
		end
	end)
	RemoteGuard.connect(Remotes.CosmeticUnequip, { GuardRules.isString(64) }, function(player, slot)
		CosmeticsService.unequip(player, slot)
	end)
end

return CosmeticsService
