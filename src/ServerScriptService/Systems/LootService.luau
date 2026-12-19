--!strict
-- Spawns tier-coloured weapon pickups in every zone and hands out Tools when a player uses the prompt.
-- Better tiers spawn further out (WeaponTiers.ZONE_WEIGHTS). The server rolls everything; the client only
-- sees the pickup Part. The prompt's Triggered handler re-validates range, state and ownership.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local LootRules = require(ReplicatedStorage.Shared.LootRules)
local WeaponConfigs = require(ReplicatedStorage.Shared.WeaponConfigs)
local WeaponTiers = require(ReplicatedStorage.Shared.WeaponTiers)
local MonsterRoster = require(ReplicatedStorage.Shared.MonsterRoster)
local ZoneMap = require(ReplicatedStorage.Shared.ZoneMap)

local started = false
local folder: Folder? = nil

local LootService = {}

local function tierColor(tier: string): Color3
	return WeaponTiers.colorOf(tier) :: Color3
end

-- "DowntownRegion_3" -> "Downtown"
local function zoneOfRegion(part: Instance): string?
	return string.match(part.Name, "^(%a+)Region_%d+$")
end

-- A random point inside a region part's footprint, dropped onto the ground.
local function randomSpot(region: BasePart): Vector3
	local size, cf = region.Size, region.CFrame
	local local_ = Vector3.new((math.random() - 0.5) * size.X, 0, (math.random() - 0.5) * size.Z)
	local p = cf:PointToWorldSpace(local_)
	local result = Workspace:Raycast(Vector3.new(p.X, 300, p.Z), Vector3.new(0, -600, 0))
	local y = if result then result.Position.Y else 0
	return Vector3.new(p.X, y + 2, p.Z)
end

-- Builds the Tool given to a player. A template in ServerStorage.LootTemplates named <Tier>_<Id> wins.
local function makeTool(config: any): Tool
	local templates = ServerStorage:FindFirstChild("LootTemplates")
	local template = if templates then templates:FindFirstChild(config.tier .. "_" .. config.id) else nil
	local tool: Tool
	if template and template:IsA("Tool") then
		tool = template:Clone()
	else
		tool = Instance.new("Tool")
		local handle = Instance.new("Part")
		handle.Name = "Handle"
		handle.Size = Vector3.new(0.5, 1, 3)
		handle.Color = tierColor(config.tier)
		handle.Material = Enum.Material.SmoothPlastic
		handle.Parent = tool
		local muzzle = Instance.new("Attachment")
		muzzle.Name = "Muzzle"
		muzzle.Position = Vector3.new(0, 0, -1.5)
		muzzle.Parent = handle
	end
	tool.Name = config.name
	tool.RequiresHandle = true
	tool:SetAttribute("WeaponId", config.id)
	tool:SetAttribute("Tier", config.tier)
	return tool
end

local function isAlive(character: Model?): boolean
	if not character then
		return false
	end
	local hum = character:FindFirstChildOfClass("Humanoid")
	return hum ~= nil and hum.Health > 0 and character:FindFirstChild("HumanoidRootPart") ~= nil
end

local spawnPickup: (region: BasePart, zone: string) -> ()

local function onTriggered(pickup: Part, region: BasePart, zone: string, player: Player)
	local config = WeaponConfigs.get(pickup:GetAttribute("WeaponId"))
	local character = player.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	local distance = if root and root:IsA("BasePart") then (root.Position - pickup.Position).Magnitude else math.huge
	local ok = LootRules.canPickUp(
		distance,
		isAlive(character) and player:GetAttribute("Downed") ~= true,
		pickup:GetAttribute("Claimed"),
		config ~= nil
	)
	if not ok or not config then
		return
	end
	pickup:SetAttribute("Claimed", true) -- first valid trigger wins; the rest are rejected above
	local backpack = player:FindFirstChildOfClass("Backpack")
	if not backpack then
		pickup:SetAttribute("Claimed", nil)
		return
	end
	makeTool(config).Parent = backpack
	pickup:Destroy()
	task.delay(LootRules.RESPAWN_SECONDS, function()
		if started then
			spawnPickup(region, zone)
		end
	end)
end

function spawnPickup(region: BasePart, zone: string)
	local config
	do
		local tier = WeaponTiers.rollTier(zone) or "Common"
		local id = WeaponTiers.pickWeapon(WeaponConfigs.all(), tier)
		config = if id then WeaponConfigs.get(id) else nil
	end
	local spot = if region.Parent then randomSpot(region) else nil
	if not config or not spot or not folder then
		return
	end
	local color = tierColor(config.tier)

	local pickup = Instance.new("Part")
	pickup.Name = ("Pickup_%s_%s"):format(config.tier, config.id)
	pickup.Size = Vector3.new(2, 2, 2)
	pickup.Position = spot
	pickup.Anchored = true
	pickup.CanCollide = false
	pickup.Color = color
	pickup.Material = Enum.Material.Neon
	pickup:SetAttribute("WeaponId", config.id)
	pickup:SetAttribute("Tier", config.tier)
	pickup:SetAttribute("Zone", zone)

	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = 12
	light.Parent = pickup

	local gui = Instance.new("BillboardGui")
	gui.Name = "Label"
	gui.Size = UDim2.fromOffset(160, 36)
	gui.StudsOffset = Vector3.new(0, 3, 0)
	gui.AlwaysOnTop = true
	gui.MaxDistance = 80
	gui.Parent = pickup
	local text = Instance.new("TextLabel")
	text.Size = UDim2.fromScale(1, 1)
	text.BackgroundTransparency = 1
	text.Text = ("%s %s"):format(config.tier, config.name)
	text.TextColor3 = color
	text.TextStrokeTransparency = 0.3
	text.Font = Enum.Font.GothamBold
	text.TextScaled = true
	text.Parent = gui

	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Take"
	prompt.ObjectText = config.name
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.Parent = pickup
	prompt.Triggered:Connect(function(player: Player)
		onTriggered(pickup, region, zone, player)
	end)

	pickup.Parent = folder
end

-- Safe to call more than once. Call after MapBuilder.build() so the ground exists for the raycasts.
function LootService.start()
	if started then
		return
	end
	started = true
	local f = Instance.new("Folder")
	f.Name = "Loot"
	f.Parent = Workspace
	folder = f
	local map = Workspace:FindFirstChild("Map")
	local regions = if map then map:FindFirstChild("Regions") else nil
	if not regions then
		warn("[LootService] workspace.Map.Regions missing; no loot spawned")
		return
	end
	for _, region in regions:GetChildren() do
		local zone = zoneOfRegion(region)
		if zone and region:IsA("BasePart") and WeaponTiers.getWeights(zone) then
			for _ = 1, LootRules.PICKUPS_PER_REGION do
				spawnPickup(region, zone)
			end
		end
	end
end

-- Monster death drops: rolls the roster loot table and spawns one pickup per entry near `position`.
-- Weapons become a Tool (WeaponId attr); ammo adds to the player attribute "Ammo_<AmmoId>" (no ammo inventory exists yet).
function LootService.dropMonsterLoot(monsterId: string, position: Vector3)
	if not folder then
		return
	end
	for i, drop in MonsterRoster.rollLoot(monsterId) do
		local config = if drop.kind == "weapon" then WeaponConfigs.get(drop.item) else nil
		if drop.kind == "weapon" and not config then
			continue
		end
		local color = if config then tierColor(config.tier) else Color3.fromRGB(230, 200, 80)
		local pickup = Instance.new("Part")
		pickup.Name = ("Drop_%s"):format(drop.item)
		pickup.Size = Vector3.new(1.5, 1.5, 1.5)
		local angle = i * 2.4
		pickup.Position = position + Vector3.new(math.cos(angle) * 2.5, 1.5, math.sin(angle) * 2.5)
		pickup.Anchored = true
		pickup.CanCollide = false
		pickup.Color = color
		pickup.Material = Enum.Material.Neon
		pickup.Parent = folder
		local prompt = Instance.new("ProximityPrompt")
		prompt.ActionText = "Take"
		prompt.ObjectText = if config then config.name else ("%s x%d"):format(drop.item, drop.qty)
		prompt.MaxActivationDistance = 10
		prompt.RequiresLineOfSight = false
		prompt.Parent = pickup
		prompt.Triggered:Connect(function(player: Player)
			local character = player.Character
			local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
			local distance = if root and root:IsA("BasePart") then (root.Position - pickup.Position).Magnitude else math.huge
			local ok = LootRules.canPickUp(
				distance,
				isAlive(character) and player:GetAttribute("Downed") ~= true,
				pickup:GetAttribute("Claimed"),
				true
			)
			if not ok then
				return
			end
			pickup:SetAttribute("Claimed", true)
			if config then
				local backpack = player:FindFirstChildOfClass("Backpack")
				if not backpack then
					pickup:SetAttribute("Claimed", nil)
					return
				end
				makeTool(config).Parent = backpack
			else
				local key = "Ammo_" .. drop.item
				player:SetAttribute(key, (player:GetAttribute(key) or 0) + drop.qty)
			end
			pickup:Destroy()
		end)
		task.delay(120, function()
			if pickup.Parent then
				pickup:Destroy()
			end
		end)
	end
end

-- Test/debug hook: the Tool a player would receive for a weapon id.
function LootService.makeTool(weaponId: string): Tool?
	local config = WeaponConfigs.get(weaponId)
	return if config then makeTool(config) else nil
end

return LootService
