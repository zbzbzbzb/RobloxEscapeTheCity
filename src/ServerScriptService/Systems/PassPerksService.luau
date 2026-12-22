--!strict
-- Server effects of the Game Passes that need the world (the pure decisions are in Shared/GamePassRules):
--   Starter kit : Bat + Revolver through InventoryService.addWeapon (LootService.makeTool) on every spawn, never a higher tier.
--   Fast travel : FastTravel(zone) remote. Pass, alive, not downed, not seated, standing in an UNLOCKED safehouse, target unlocked,
--                 rate limit (RemoteGuard + PerformanceConfig). Only moves the character; it never writes SafehouseUnlocked,
--                 LastCheckpoint or any gate attribute, so it cannot open a new zone.
--   Garage      : vehicles a player has sat in this server count as "found". A prompt at each safehouse stores the nearest found
--                 vehicle (one kind kept, saved as the kind only) and a second prompt respawns it, once per life.
--   VIP         : a greybox VIP room at each safehouse. A collision group lets VIP owners through the door; a server loop pushes
--                 anyone else back out. Cosmetic ids are placeholders (0).
-- Ownership comes from the Pass_<key> attributes that only GamePassService sets (server, after UserOwnsGamePassAsync).
local CollectionService = game:GetService("CollectionService")
local PhysicsService = game:GetService("PhysicsService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Remotes = require(ReplicatedStorage.Remotes)
local SafehouseConfig = require(ReplicatedStorage.Configs.Zones.SafehouseConfig)
local SpawnConfig = require(ReplicatedStorage.Configs.Vehicles.VehicleSpawnConfig)
local SliceConfig = require(ReplicatedStorage.Configs.VerticalSliceConfig)
local CarConfig = require(ReplicatedStorage.Configs.Vehicles.CarConfig)
local BikeConfig = require(ReplicatedStorage.Configs.Vehicles.BikeConfig)
local GamePassRules = require(ReplicatedStorage.Shared.GamePassRules)
local SafehouseRules = require(ReplicatedStorage.Shared.SafehouseRules)
local SliceRules = require(ReplicatedStorage.Shared.SliceRules)
local SpawnRules = require(ReplicatedStorage.Shared.VehicleSpawnRules)
local WeaponConfigs = require(ReplicatedStorage.Shared.WeaponConfigs)
local GuardRules = require(ReplicatedStorage.Shared.RemoteGuardRules)
local RemoteGuard = require(script.Parent.RemoteGuard)
local SaveService = require(script.Parent.SaveService)
local InventoryService = require(script.Parent.InventoryService)
local CarService = require(script.Parent.CarService)
local VehicleService = require(script.Parent.VehicleService)

local PassPerksService = {}

local STORE_RANGE = 30 -- studs from the garage prompt to the vehicle being stored
local GARAGE_SPAWN_OFFSET = Vector3.new(0, 0, 14)
local VIP_ROOM_SIZE = 16
local GROUP_OWNER, GROUP_DOOR = "VipOwner", "VipDoor"

local started = false
local found: { [Player]: { [string]: boolean } } = {} -- vehicle kinds sat in this server
local garageKind: { [Player]: string } = {} -- stored kind ("" = empty); the only garage data that is saved
local respawnedThisLife: { [Player]: boolean } = {}
local vipRooms: { { name: string, min: Vector3, max: Vector3, out: Vector3 } } = {}

local function owns(player: Player, key: string): boolean
	return player:GetAttribute("Pass_" .. key) == true
end

local function ownedSet(player: Player): { [string]: boolean }
	local set = {}
	for _, key in { "Garage", "FastTravel", "VIP", "StarterKit" } do
		if owns(player, key) then
			set[key] = true
		end
	end
	return set
end

local function notice(player: Player, text: string)
	Remotes.SafehouseNotice:FireClient(player, text)
end

local function aliveRoot(player: Player): (Humanoid?, BasePart?)
	local ch = player.Character
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
	if hum and hum.Health > 0 and hrp and hrp:IsA("BasePart") then
		return hum, hrp
	end
	return nil, nil
end

-- ===== starter kit =====
local function giveStarterKit(player: Player)
	for _, id in GamePassRules.starterKit(ownedSet(player)) do
		-- Defence in depth: the real weapon config must also be Common/Uncommon (GamePassRules.validate checks the pass config).
		local weapon = WeaponConfigs.get(id)
		if weapon and (weapon.tier == "Common" or weapon.tier == "Uncommon") then
			InventoryService.addWeapon(player, id, false) -- never swaps out something the player already carries
		end
	end
end

-- ===== found vehicles =====
local function kindOf(model: Instance?): string?
	if not model then
		return nil
	end
	local k = model:GetAttribute("CarKind") or model:GetAttribute("BikeKind")
	return if type(k) == "string" then k else nil
end

local function vehicleModelOf(seat: Instance?): Model?
	local m = seat and seat:FindFirstAncestorOfClass("Model")
	if m and (CarService.isTracked(m) or VehicleService.isTracked(m)) then
		return m
	end
	return nil
end

local function watchSeating(player: Player, character: Model)
	local hum = character:WaitForChild("Humanoid", 10) :: Humanoid?
	if not hum then
		return
	end
	hum.Seated:Connect(function(active, seat)
		if not active then
			return
		end
		local kind = kindOf(vehicleModelOf(seat))
		if kind and found[player] then
			found[player][kind] = true
		end
	end)
end

local function isKnownKind(kind: string): boolean
	return (CarConfig :: any)[kind] ~= nil or (BikeConfig :: any)[kind] ~= nil
end

-- ===== garage =====
local function totalVehicles(): number
	return CarService.count() + VehicleService.count()
end

local function nearestVehicle(position: Vector3): Model?
	local best, bestD: Model?, number = nil, STORE_RANGE
	for _, tag in { "Car", "Bike" } do
		for _, m in CollectionService:GetTagged(tag) do
			if m:IsA("Model") and (CarService.isTracked(m) or VehicleService.isTracked(m)) then
				local d = (m:GetPivot().Position - position).Magnitude
				if d <= bestD then
					best, bestD = m, d
				end
			end
		end
	end
	return best
end

local function houseOfPlayer(player: Player): any?
	local _, hrp = aliveRoot(player)
	if not hrp or player:GetAttribute("Downed") == true then
		return nil
	end
	local unlocked = SafehouseRules.parse(player:GetAttribute("SafehouseUnlocked"))
	return (SafehouseRules.canUse(unlocked, hrp.Position.X, hrp.Position.Z))
end

local function onGarageStore(player: Player)
	if not owns(player, "Garage") then
		return notice(player, "The garage is a Game Pass.")
	end
	local house = houseOfPlayer(player)
	local _, hrp = aliveRoot(player)
	if not house or not hrp then
		return
	end
	local model = nearestVehicle(hrp.Position)
	local kind = kindOf(model)
	if not model or not kind or not GamePassRules.garageStoreOk(ownedSet(player), found[player], kind) then
		return notice(player, "Drive a vehicle you have found next to the garage to store it.")
	end
	for _, seat in model:GetDescendants() do
		if (seat:IsA("Seat") or seat:IsA("VehicleSeat")) and seat.Occupant then
			return notice(player, "Empty the vehicle first.")
		end
	end
	if CarService.isTracked(model) then
		CarService.despawn(model)
	else
		VehicleService.despawn(model)
	end
	garageKind[player] = kind
	SaveService.markDirty(player)
	notice(player, kind .. " stored in your garage.")
end

local function onGarageRespawn(player: Player, house: any)
	if not owns(player, "Garage") then
		return notice(player, "The garage is a Game Pass.")
	end
	local here = houseOfPlayer(player)
	local _, hrp = aliveRoot(player)
	local kind = garageKind[player]
	if not here or here.name ~= house.name or not hrp or not kind or kind == "" then
		return notice(player, "Your garage is empty.")
	end
	if not GamePassRules.canGarageRespawn(respawnedThisLife[player]) then
		return notice(player, "You already used your garage respawn this life.")
	end
	-- Only kinds the player found (or stored before) and only what the vertical slice and the vehicle cap allow.
	local stored = { [kind] = true }
	if not GamePassRules.canGarageStore(stored, kind) or not isKnownKind(kind) then
		return
	end
	if not SliceRules.isVehicleAllowed(SliceConfig, kind) or not SpawnRules.canSpawn(totalVehicles(), SpawnConfig.MAX_VEHICLES_PER_SERVER) then
		return notice(player, "No room for another vehicle right now.")
	end
	local cf = CFrame.new(Vector3.new(house.x, 0, house.z) + GARAGE_SPAWN_OFFSET + Vector3.new(0, 4, 0))
	local isBike = (BikeConfig :: any)[kind] ~= nil
	local model = if isBike then VehicleService.spawnBike(kind, cf) else CarService.spawnCar(kind, cf)
	if not isBike then
		CarService.setFuelFraction(model, 0.5)
	end
	model:SetAttribute("SpawnZone", house.zone)
	respawnedThisLife[player] = true
	if found[player] then
		found[player][kind] = true
	end
	notice(player, kind .. " brought out of the garage.")
end

-- ===== fast travel =====
local function markerPosition(house: any): Vector3?
	local map = Workspace:FindFirstChild("Map")
	local folder = map and map:FindFirstChild("Checkpoints")
	local marker = folder and folder:FindFirstChild(house.checkpoint)
	if marker and marker:IsA("BasePart") then
		return marker.Position + Vector3.new(0, 4, 0)
	end
	return Vector3.new(house.x, 6, house.z)
end

local function onFastTravel(player: Player, zone: any)
	if not owns(player, "FastTravel") then
		return
	end
	local hum, hrp = aliveRoot(player)
	if not hum or not hrp or player:GetAttribute("Downed") == true or hum.SeatPart ~= nil then
		return
	end
	local unlocked = SafehouseRules.parse(player:GetAttribute("SafehouseUnlocked"))
	local from = SafehouseRules.canUse(unlocked, hrp.Position.X, hrp.Position.Z) -- must stand inside an unlocked safehouse
	if not from then
		return notice(player, "Fast travel starts from an unlocked safehouse.")
	end
	local ok = GamePassRules.canFastTravel(from.name, zone, unlocked) -- read-only: both ends already unlocked
	local target = if ok then SafehouseRules.houseByName(zone) else nil
	if not target then
		return notice(player, "You can only travel to safehouses you have unlocked.")
	end
	local pos = markerPosition(target)
	if pos and player.Character then
		player.Character:PivotTo(CFrame.new(pos))
	end
end

-- ===== VIP rooms =====
local function setOwnerGroup(player: Player, character: Model)
	local isVip = owns(player, "VIP")
	for _, d in character:GetDescendants() do
		if d:IsA("BasePart") then
			pcall(function()
				d.CollisionGroup = if isVip then GROUP_OWNER else "Default"
			end)
		end
	end
end

local function buildVipRoom(folder: Instance, house: any)
	local cx, cz = house.x - 24, house.z + 8
	local half = VIP_ROOM_SIZE / 2
	local function wall(name: string, size: Vector3, pos: Vector3, door: boolean?)
		local p = Instance.new("Part")
		p.Name = name .. "_" .. house.name
		p.Anchored = true
		p.Size = size
		p.Position = pos
		p.Color = Color3.fromRGB(150, 110, 200) -- greybox
		p.Transparency = if door then 0.4 else 0
		if door then
			pcall(function()
				p.CollisionGroup = GROUP_DOOR
			end)
		end
		p.Parent = folder
	end
	wall("VipFloor", Vector3.new(VIP_ROOM_SIZE, 1, VIP_ROOM_SIZE), Vector3.new(cx, 0.5, cz))
	wall("VipWallN", Vector3.new(VIP_ROOM_SIZE, 10, 1), Vector3.new(cx, 5, cz - half))
	wall("VipWallW", Vector3.new(1, 10, VIP_ROOM_SIZE), Vector3.new(cx - half, 5, cz))
	wall("VipWallE", Vector3.new(1, 10, VIP_ROOM_SIZE), Vector3.new(cx + half, 5, cz))
	wall("VipWallS1", Vector3.new(5, 10, 1), Vector3.new(cx - 5.5, 5, cz + half))
	wall("VipWallS2", Vector3.new(5, 10, 1), Vector3.new(cx + 5.5, 5, cz + half))
	wall("VipDoor", Vector3.new(6, 10, 1), Vector3.new(cx, 5, cz + half), true)
	-- Cosmetic pack: ids are placeholders (0 = nothing to grant yet); the room only shows where they will go.
	local shelf = Instance.new("Part")
	shelf.Name = "VipCosmeticShelf_" .. house.name
	shelf.Anchored = true
	shelf.Size = Vector3.new(6, 3, 2)
	shelf.Position = Vector3.new(cx, 2, cz - half + 2)
	shelf:SetAttribute("CosmeticIds", "0,0,0") -- placeholder asset ids
	shelf.Parent = folder
	table.insert(vipRooms, {
		name = house.name,
		min = Vector3.new(cx - half, 0, cz - half),
		max = Vector3.new(cx + half, 12, cz + half),
		out = Vector3.new(cx, 4, cz + half + 6),
	})
end

local function vipLoop()
	while true do
		task.wait(0.5)
		for _, player in Players:GetPlayers() do
			if not owns(player, "VIP") then
				local _, hrp = aliveRoot(player)
				if hrp then
					local p = hrp.Position
					for _, r in vipRooms do
						if p.X > r.min.X and p.X < r.max.X and p.Z > r.min.Z and p.Z < r.max.Z and p.Y < r.max.Y then
							hrp.CFrame = CFrame.new(r.out)
							notice(player, "The VIP room is for VIP owners.")
						end
					end
				end
			end
		end
	end
end

-- ===== build =====
local function addPrompt(parent: BasePart, action: string, key: Enum.KeyCode, fn: (Player) -> ())
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = action
	prompt.ObjectText = "Garage"
	prompt.KeyboardKeyCode = key
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.Parent = parent
	prompt.Triggered:Connect(fn)
end

local function build()
	local map = Workspace:FindFirstChild("Map")
	if not map or map:FindFirstChild("PassPerks") then
		return
	end
	local folder = Instance.new("Folder")
	folder.Name = "PassPerks"
	folder.Parent = map
	for _, house in SafehouseConfig.HOUSES do
		local g = Instance.new("Part")
		g.Name = "Garage_" .. house.name
		g.Anchored = true
		g.Size = Vector3.new(6, 4, 4)
		g.Position = Vector3.new(house.x + 18, 2.5, house.z + 8)
		g.Color = Color3.fromRGB(90, 90, 100)
		g.Parent = folder
		addPrompt(g, "Store found vehicle", Enum.KeyCode.E, onGarageStore)
		addPrompt(g, "Bring out vehicle (once per life)", Enum.KeyCode.F, function(p)
			onGarageRespawn(p, house)
		end)
		buildVipRoom(folder, house)
	end
end

local function registerGroups()
	pcall(function()
		PhysicsService:RegisterCollisionGroup(GROUP_OWNER)
		PhysicsService:RegisterCollisionGroup(GROUP_DOOR)
		PhysicsService:CollisionGroupSetCollidable(GROUP_OWNER, GROUP_DOOR, false)
	end)
end

-- ===== players =====
local function onPlayer(player: Player)
	if found[player] then
		return
	end
	found[player] = {}
	garageKind[player] = garageKind[player] or ""
	local function onCharacter(character: Model)
		respawnedThisLife[player] = nil -- a new life: the garage respawn is available again
		task.spawn(watchSeating, player, character)
		task.spawn(function()
			character:WaitForChild("HumanoidRootPart", 10)
			setOwnerGroup(player, character)
			-- InventoryService fills the Backpack on CharacterAdded; wait for it before giving the kit.
			player:WaitForChild("Backpack", 10)
			task.wait(0.5)
			if player.Character == character then
				giveStarterKit(player)
			end
		end)
	end
	player.CharacterAdded:Connect(onCharacter)
	if player.Character then
		task.spawn(onCharacter, player.Character)
	end
	player:GetAttributeChangedSignal("Pass_VIP"):Connect(function()
		if player.Character then
			setOwnerGroup(player, player.Character)
		end
	end)
end

function PassPerksService.start()
	if started then
		return
	end
	started = true
	registerGroups()
	build()
	SaveService.registerHook("garage", function(player, profile)
		local kind = profile.garageKind
		garageKind[player] = if kind ~= "" and isKnownKind(kind) then kind else ""
	end, function(player, profile)
		profile.garageKind = garageKind[player] or ""
	end, function(player)
		garageKind[player] = nil
	end)
	Players.PlayerAdded:Connect(onPlayer)
	for _, p in Players:GetPlayers() do
		onPlayer(p)
	end
	Players.PlayerRemoving:Connect(function(p)
		found[p] = nil
		respawnedThisLife[p] = nil
	end)
	RemoteGuard.connect(Remotes.FastTravel, { GuardRules.isString(16) }, onFastTravel)
	task.spawn(vipLoop)
end

return PassPerksService
