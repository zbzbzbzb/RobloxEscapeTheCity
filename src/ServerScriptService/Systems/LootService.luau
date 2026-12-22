--!strict
-- Spawns tier-coloured weapon pickups in every zone and hands out Tools when a player uses the prompt.
-- Better tiers spawn further out (WeaponTiers.ZONE_WEIGHTS). The server rolls everything; the client only
-- sees the pickup Part. The prompt's Triggered handler re-validates range, state and ownership.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local HealthService = require(script.Parent.HealthService)
local InventoryService = require(script.Parent.InventoryService)
local ScrapService = require(script.Parent.ScrapService)
local ScrapRules = require(ReplicatedStorage.Shared.ScrapRules)
local HealthConfig = require(ReplicatedStorage.Configs.Health.HealthConfig)
local LootRules = require(ReplicatedStorage.Shared.LootRules)
local LootTables = require(ReplicatedStorage.Shared.LootTables)
local DetailRules = require(ReplicatedStorage.Shared.MapDetailRules)
local WeaponConfigs = require(ReplicatedStorage.Shared.WeaponConfigs)
local WeaponTiers = require(ReplicatedStorage.Shared.WeaponTiers)
local ZoneMap = require(ReplicatedStorage.Shared.ZoneMap)
local LootSpots = require(ReplicatedStorage.Shared.LootSpots)
local InteriorPlan = require(ReplicatedStorage.Shared.InteriorPlan)
local SliceConfig = require(ReplicatedStorage.Configs.VerticalSliceConfig)
local SliceRules = require(ReplicatedStorage.Shared.SliceRules)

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

local GROUND_EPSILON = 2 -- a ray hit higher than this above y = 0 is a roof, a prop or a wall, never the ground
local SPOT_TRIES = 12
local BUILDING_CLEAR = 1.5
local roadCache: { any }? = nil

local function roads(): { any }
	if not roadCache then
		roadCache = ZoneMap.getRoadSegments()
	end
	return roadCache :: { any }
end

-- Ground height at (x, z), or nil when there is no ground to stand on. The ray skips the detail props and the building
-- blocks, so it cannot stop on a roof; a hit still higher than GROUND_EPSILON (anything else solid) is rejected too.
local function groundY(x: number, z: number): number?
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local skip: { Instance } = {}
	local map = Workspace:FindFirstChild("Map")
	for _, name in { "Details", "Blockouts", "Interiors", "Wall", "Gate" } do
		local f = if map then map:FindFirstChild(name) else nil
		if f then
			table.insert(skip, f)
		end
	end
	params.FilterDescendantsInstances = skip
	local result = Workspace:Raycast(Vector3.new(x, 300, z), Vector3.new(0, -600, 0), params)
	if not result then
		return nil
	end
	if result.Position.Y > GROUND_EPSILON then
		return nil
	end
	return result.Position.Y
end

-- True when a loot spot at (x, z) would sit in a road or on/inside a building footprint (so possibly on a roof).
local function blockedByMap(x: number, z: number): boolean
	return LootSpots.inRoad(x, z, roads(), LootSpots.CLEAR) or LootSpots.inBuilding(x, z, LootSpots.buildings(), BUILDING_CLEAR)
end

-- A random point inside a region part's footprint, dropped onto the ground. Spots that touch a map detail prop, a road
-- or a building are re-rolled, and a spot whose ground ray lands on anything above the ground (a roof) is re-rolled too.
local function randomSpot(region: BasePart): Vector3?
	local size, cf = region.Size, region.CFrame
	for _ = 1, SPOT_TRIES do
		local local_ = Vector3.new((math.random() - 0.5) * size.X, 0, (math.random() - 0.5) * size.Z)
		local p = cf:PointToWorldSpace(local_)
		local x, z = p.X, p.Z
		if not DetailRules.lootSpotBlocked(x, z, DetailRules.lootExclusions()) and not blockedByMap(x, z) then
			local y = groundY(x, z)
			if y then
				return Vector3.new(x, y + 2, z)
			end
		end
	end
	return nil -- every try hit a prop, a building or a roof: skip this spawn, the next respawn rolls again
end

-- A planned LootSpots position put on the ground; nil if it is no longer valid (the ground check fails).
local function fixedSpot(spot: any): Vector3?
	if blockedByMap(spot.x, spot.z) then
		return nil
	end
	local y = groundY(spot.x, spot.z)
	return if y then Vector3.new(spot.x, y + 2, spot.z) else nil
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

local spawnPickup: (region: BasePart?, zone: string, at: Vector3?) -> ()

local function onTriggered(pickup: Part, region: BasePart?, zone: string, player: Player)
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
	local home = pickup:GetAttribute("FixedSpot")
	pickup:SetAttribute("Claimed", true) -- first valid trigger wins; the rest are rejected above
	-- Inventory enforces the hotbar limit: a full hotbar swaps with the held weapon (old one drops as a pickup).
	local status = InventoryService.addWeapon(player, config.id, true)
	if status ~= "added" and status ~= "swapped" then
		pickup:SetAttribute("Claimed", nil) -- refused (duplicate/invalid): stays on the ground
		return
	end
	pickup:Destroy()
	if region or typeof(home) == "Vector3" then -- tutorial pickups have neither and do not respawn
		local respawnWait = LootRules.RESPAWN_SECONDS * (if typeof(home) == "Vector3" then LootTables.plannedRespawnMult(zone) else 1)
		task.delay(respawnWait, function()
			if started then
				spawnPickup(region, zone, if typeof(home) == "Vector3" then home else nil)
			end
		end)
	end
end

local function createPickup(config: any, spot: Vector3, region: BasePart?, zone: string): Part?
	if not folder then
		return nil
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
	prompt.ObjectText = ("%s %s"):format(config.tier, config.name) -- the BillboardGui label carries the tier colour
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.Parent = pickup
	prompt.Triggered:Connect(function(player: Player)
		onTriggered(pickup, region, zone, player)
	end)

	pickup.Parent = folder
	return pickup
end

function spawnPickup(region: BasePart?, zone: string, at: Vector3?)
	if not SliceRules.isZoneAllowed(SliceConfig, zone) then
		return
	end
	local config
	do
		local tier = WeaponTiers.rollTier(zone) or "Common"
		-- Vertical slice: only allowed weapons are rolled; pickWeapon falls back to the closest tier that has one.
		local pool = WeaponConfigs.all()
		if SliceRules.isEnabled(SliceConfig) then
			local allowed = {}
			for wid, cfg in pool do
				if SliceRules.isWeaponAllowed(SliceConfig, wid) then
					allowed[wid] = cfg
				end
			end
			pool = allowed
		end
		local id = WeaponTiers.pickWeapon(pool, tier)
		config = if id then WeaponConfigs.get(id) else nil
	end
	local spot = at or (if region and region.Parent then randomSpot(region) else nil)
	if not config or not spot then
		return
	end
	local made = createPickup(config, spot, region, zone)
	if made and at then
		made:SetAttribute("FixedSpot", at) -- a planned LootSpots spot: the replacement appears in the same place
	end
end

-- Tutorial: a guaranteed pickup of a fixed weapon at a fixed spot (same Part, prompt and rules as any pickup).
function LootService.spawnFixedPickup(weaponId: string, position: Vector3, zone: string): Part?
	local config = WeaponConfigs.get(weaponId)
	if not config then
		return nil
	end
	return createPickup(config, position, nil, zone)
end

-- ===== Containers (Crate / Locker / Car / Body) =====
-- Server-only. A container is rolled when a player opens it (LootTables.rollContainer), every roll is applied once,
-- then it closes and refills after its kind's respawn time.
local CONTAINER_LOOK = {
	Crate = { size = Vector3.new(3, 2.5, 3), color = Color3.fromRGB(139, 105, 60), label = "Crate" },
	Locker = { size = Vector3.new(2, 5, 2), color = Color3.fromRGB(96, 125, 139), label = "Locker" },
	Car = { size = Vector3.new(6, 3, 12), color = Color3.fromRGB(120, 60, 60), label = "Wrecked car" },
	Body = { size = Vector3.new(2, 0.8, 5), color = Color3.fromRGB(80, 90, 70), label = "Body" },
}

local CONTAINER_LABEL_RANGE = 30 -- studs: the "Search" label shows from this far

-- Small label so players know a box can be searched; hidden beyond CONTAINER_LABEL_RANGE.
local function addContainerLabel(box: Part, text: string)
	local gui = Instance.new("BillboardGui")
	gui.Name = "SearchLabel"
	gui.Size = UDim2.fromOffset(110, 26)
	gui.StudsOffset = Vector3.new(0, box.Size.Y / 2 + 1.5, 0)
	gui.AlwaysOnTop = true
	gui.MaxDistance = CONTAINER_LABEL_RANGE
	gui.Parent = box
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = text
	label.TextColor3 = Color3.fromRGB(255, 235, 170)
	label.TextStrokeTransparency = 0.3
	label.Font = Enum.Font.GothamBold
	label.TextScaled = true
	label.Parent = gui
end

local spawnDropPickup: (drop: LootTables.Item, position: Vector3, index: number) -> ()

local function playerSpot(player: Player): Vector3
	local character = player.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	return if root and root:IsA("BasePart") then root.Position else Vector3.zero
end

-- Applies one rolled item to a player. Returns false if nothing could be applied.
-- Weapons, ammo, healing items and parts go through InventoryService (slot limits). `spill` = true (containers, which
-- close after one roll): whatever does not fit is dropped as a pickup at the player's feet. spill = false (a pickup
-- on the ground): the pickup keeps the leftover (item.qty is reduced) and stays.
local function applyItem(player: Player, item: LootTables.Item, spill: boolean): boolean
	local category = item.category
	if category == "weapon" then
		local status = InventoryService.addWeapon(player, item.item, not spill)
		if status == "added" or status == "swapped" then
			return true
		end
		if spill and status == "full" and WeaponConfigs.get(item.item) then
			spawnDropPickup(item, playerSpot(player), 1)
			return true
		end
		return false
	elseif category == "ammo" or category == "medkit" or category == "bandage" or category == "part" then
		if (category == "medkit" or category == "bandage") and HealthConfig.HEALING_ITEMS[item.item] == nil then
			return false
		end
		local added = InventoryService.addItem(player, item.item, item.qty)
		local left = item.qty - added
		if left > 0 then
			if spill then
				spawnDropPickup({ category = category, item = item.item, qty = left }, playerSpot(player), 2)
			else
				item.qty = left
			end
		end
		return added > 0 or spill
	elseif category == "armour" then
		HealthService.addArmour(player, item.qty)
	elseif category == "key" then
		player:SetAttribute("Key_" .. item.item, true)
	else
		return false
	end
	return true
end

local function setContainerOpen(box: Part, open: boolean)
	box:SetAttribute("Claimed", if open then true else nil)
	box.Transparency = if open then 0.6 else 0
	local prompt = box:FindFirstChildOfClass("ProximityPrompt")
	if prompt then
		prompt.Enabled = not open
	end
	local label = box:FindFirstChild("SearchLabel")
	if label and label:IsA("BillboardGui") then
		label.Enabled = not open
	end
end

local function onContainerTriggered(box: Part, kind: string, zone: string, player: Player)
	local mult = if box:GetAttribute("Planned") == true then LootTables.plannedRespawnMult(zone) else 1
	local character = player.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	local distance = if root and root:IsA("BasePart") then (root.Position - box.Position).Magnitude else math.huge
	local ok = LootRules.canPickUp(
		distance,
		isAlive(character) and player:GetAttribute("Downed") ~= true,
		box:GetAttribute("Claimed"),
		true
	)
	if not ok then
		return
	end
	setContainerOpen(box, true) -- first valid trigger wins
	local theme = box:GetAttribute("Theme") -- indoor containers roll their place's theme (clinic: medical, garage: tools...)
	local rolled = if type(theme) == "string" then InteriorPlan.rollTheme(theme, math.random) else LootTables.rollContainer(zone, kind, nil, SliceConfig)
	for _, item in rolled do
		applyItem(player, item :: any, true)
	end
	ScrapService.earn(player, ScrapRules.containerScrap(kind, zone, math.random())) -- server roll; amount range from ScrapConfig
	local openedAt = os.clock()
	box:SetAttribute("OpenedAt", openedAt)
	local seconds = (LootTables.respawnSeconds(kind) or 300) * mult
	task.delay(seconds, function()
		if started and box.Parent and LootTables.isRespawnReady(openedAt, os.clock(), kind, mult) then
			box:SetAttribute("OpenedAt", nil)
			setContainerOpen(box, false)
		end
	end)
end

local function spawnContainer(region: BasePart?, zone: string, kind: string, at: Vector3?)
	local look = CONTAINER_LOOK[kind]
	local spot = at or (if region and region.Parent then randomSpot(region) else nil)
	if not look or not spot or not folder then
		return
	end
	local box = Instance.new("Part")
	box.Name = ("Container_%s_%s"):format(zone, kind)
	box.Size = look.size
	box.Position = spot + Vector3.new(0, look.size.Y / 2 - 1.5, 0)
	box.Anchored = true
	box.Color = look.color
	box.Material = Enum.Material.Metal
	box:SetAttribute("Kind", kind)
	box:SetAttribute("Zone", zone)
	box:SetAttribute("Planned", at ~= nil) -- planned LootSpots container: respawn time x PLANNED_RESPAWN_MULT
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Search"
	prompt.ObjectText = look.label
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.Parent = box
	addContainerLabel(box, "Search: " .. look.label)
	prompt.Triggered:Connect(function(player: Player)
		onContainerTriggered(box, kind, zone, player)
	end)
	box.Parent = folder
end

-- Indoor loot (Shared/InteriorPlan): a small box resting on the floor or a piece of furniture, rolled from its theme.
local function spawnIndoorContainer(zone: string, spot: any)
	if not folder then
		return
	end
	local size = Vector3.new(1.6, 1.2, 1.6)
	local box = Instance.new("Part")
	box.Name = ("Container_%s_%s"):format(zone, spot.theme)
	box.Size = size
	box.Position = Vector3.new(spot.x, spot.y + size.Y / 2, spot.z) -- spot.y is the floor or furniture top
	box.Anchored = true
	box.Color = Color3.fromRGB(190, 160, 90)
	box.Material = Enum.Material.Metal
	box:SetAttribute("Kind", "Crate")
	box:SetAttribute("Zone", zone)
	box:SetAttribute("Theme", spot.theme)
	box:SetAttribute("Planned", true)
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Search"
	prompt.ObjectText = spot.label or spot.theme
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.Parent = box
	addContainerLabel(box, "Search: " .. (spot.label or spot.theme))
	prompt.Triggered:Connect(function(player: Player)
		onContainerTriggered(box, "Crate", zone, player)
	end)
	box.Parent = folder
end

local PROMPT_REFRESH_SECONDS = 0.5
local refreshPromptText: () -> () -- forward declaration; assigned below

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
	task.spawn(function()
		while started do
			refreshPromptText()
			task.wait(PROMPT_REFRESH_SECONDS)
		end
	end)
	local map = Workspace:FindFirstChild("Map")
	local regions = if map then map:FindFirstChild("Regions") else nil
	if not regions then
		warn("[LootService] workspace.Map.Regions missing; no loot spawned")
		return
	end
	-- Zones with planned spots (Shared/LootSpots: by doors, alleys, wrecks, yards) use them instead of random region points.
	local planned: { [string]: boolean } = {}
	for _, spot in LootSpots.get() do
		local zone = spot.zone
		if SliceRules.isZoneAllowed(SliceConfig, zone) and WeaponTiers.getWeights(zone) then
			local at = fixedSpot(spot)
			if at then
				planned[zone] = true
				if spot.kind == "gun" then
					spawnPickup(nil, zone, at)
				else
					spawnContainer(nil, zone, spot.kind, at)
				end
			end
		end
	end
	local interiors = InteriorPlan.get()
	if interiors then
		for zone, entries in interiors.zones do
			if SliceRules.isZoneAllowed(SliceConfig, zone) then
				for _, entry in entries do
					for _, spot in entry.built.loot do
						spawnIndoorContainer(zone, spot)
					end
				end
			end
		end
	end
	for _, region in regions:GetChildren() do
		local zone = zoneOfRegion(region)
		if zone and not planned[zone] and SliceRules.isZoneAllowed(SliceConfig, zone) and region:IsA("BasePart") and WeaponTiers.getWeights(zone) then
			for _ = 1, LootRules.PICKUPS_PER_REGION do
				spawnPickup(region, zone)
			end
			for kind, count in LootTables.containersPerRegion(zone) do
				for _ = 1, count do
					spawnContainer(region, zone, kind)
				end
			end
		end
	end
end

-- One ground pickup for a drop (monster loot, a swapped-out weapon, a dropped stack). Server-only.
function spawnDropPickup(drop: LootTables.Item, position: Vector3, i: number)
	if not folder then
		return
	end
	local config = if drop.category == "weapon" then WeaponConfigs.get(drop.item) else nil
	if drop.category == "weapon" and not config then
		return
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
	if config then
		pickup:SetAttribute("WeaponId", config.id)
		pickup:SetAttribute("Tier", config.tier)
	end
	pickup.Parent = folder
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Take"
	prompt.ObjectText = if config then ("%s %s"):format(config.tier, config.name) else ("%s x%d"):format(drop.item, drop.qty)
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
		if not applyItem(player, drop, false) then
			pickup:SetAttribute("Claimed", nil)
			return
		end
		pickup:Destroy()
	end)
	task.delay(LootRules.DROP_LIFETIME_SECONDS, function()
		if pickup.Parent then
			pickup:Destroy()
		end
	end)
end

-- Monster death drops: LootTables.rollMonsterDrop(monsterId, level) (roster loot + extras that grow with level),
-- one pickup per entry near `position`. level defaults to the monster's hp-based level.
-- Taking one goes through InventoryService (weapon -> hotbar/swap, ammo and healing -> backpack stacks).
function LootService.dropMonsterLoot(monsterId: string, position: Vector3, level: number?)
	if not folder then
		return
	end
	local drops = LootTables.rollMonsterDrop(monsterId, level or LootTables.levelOfMonster(monsterId), nil, SliceConfig)
	for i, drop in drops do
		spawnDropPickup(drop, position, i)
	end
end

-- ActionText of a weapon prompt is shared by everyone, so it follows the nearest player: "Swap" while that player's
-- hotbar is full, otherwise "Take".
refreshPromptText = function()
	if not folder then
		return
	end
	local roots: { { root: Vector3, full: boolean } } = {}
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
		if root and root:IsA("BasePart") then
			table.insert(roots, { root = root.Position, full = InventoryService.hotbarFull(player) })
		end
	end
	for _, part in folder:GetChildren() do
		local prompt = if part:IsA("BasePart") and part:GetAttribute("WeaponId") ~= nil then part:FindFirstChildOfClass("ProximityPrompt") else nil
		if prompt then
			local best, bestFull = math.huge, false
			for _, r in roots do
				local d = (r.root - part.Position).Magnitude
				if d < best then
					best, bestFull = d, r.full
				end
			end
			local text = if best <= 40 and bestFull then "Swap" else "Take"
			if prompt.ActionText ~= text then
				prompt.ActionText = text
			end
		end
	end
end

InventoryService.configure({
	makeTool = function(weaponId: string): Tool?
		local config = WeaponConfigs.get(weaponId)
		return if config then makeTool(config) else nil
	end,
	spawnDrop = function(drop, position)
		spawnDropPickup(drop :: any, position, 1)
	end,
})

-- Test/debug hook: the Tool a player would receive for a weapon id.
function LootService.makeTool(weaponId: string): Tool?
	local config = WeaponConfigs.get(weaponId)
	return if config then makeTool(config) else nil
end

return LootService
