--!strict
-- Owns every world vehicle. What spawns where comes from Configs/Vehicles/VehicleSpawnConfig (rules in Shared/VehicleSpawnRules).
--  * Bikes and cars together never exceed MAX_VEHICLES_PER_SERVER (counted live from both services).
--  * A vehicle empty for ABANDON_SECONDS with no player within ABANDON_MIN_PLAYER_DIST is despawned; a destroyed one frees its slot too.
--    Freed slots are refilled with a fresh roll after RESPAWN_DELAY, at a free slot.
--  * Locked vehicles carry the model attribute RequiredKey; VehicleAccess refuses entry without the player attribute Key_<id>.
--  * Keys are ProximityPrompt pickups in houses/garages that set Key_<id>; jerry cans refuel the car the player is in or next to.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Remotes = require(ReplicatedStorage.Remotes)
local Config = require(ReplicatedStorage.Configs.Vehicles.VehicleSpawnConfig)
local BikeConfig = require(ReplicatedStorage.Configs.Vehicles.BikeConfig)
local CarConfig = require(ReplicatedStorage.Configs.Vehicles.CarConfig)
local SliceConfig = require(ReplicatedStorage.Configs.VerticalSliceConfig)
local SliceRules = require(ReplicatedStorage.Shared.SliceRules)
local Rules = require(ReplicatedStorage.Shared.VehicleSpawnRules)
local InteriorPlan = require(ReplicatedStorage.Shared.InteriorPlan)
local SuperWeaponUnlock = require(ReplicatedStorage.Shared.SuperWeaponUnlock)
local VehicleService = require(script.Parent.VehicleService)
local CarService = require(script.Parent.CarService)

local INTERACT_RANGE = 14 -- studs, server check for key and jerry-can prompts
local CAR_NEAR_RANGE = 14 -- "standing next to" a car for refuelling

local VehicleSpawnerService = {}

type Slot = { zone: string, x: number, z: number, model: Model?, freeAt: number }

local started = false
local slots: { Slot } = {}
local rng = Random.new()
local root: Folder? = nil

local function notice(player: Player, text: string)
	Remotes.SuperWeaponNotice:FireClient(player, text)
end

local function totalCount(): number
	return VehicleService.count() + CarService.count()
end

local function isAlive(character: Model?): boolean
	if not character then
		return false
	end
	local hum = character:FindFirstChildOfClass("Humanoid")
	return hum ~= nil and hum.Health > 0 and character:FindFirstChild("HumanoidRootPart") ~= nil
end

local function distanceTo(player: Player, pos: Vector3): number
	local hrp = if player.Character then player.Character:FindFirstChild("HumanoidRootPart") else nil
	return if hrp and hrp:IsA("BasePart") then (hrp.Position - pos).Magnitude else math.huge
end

-- Same gate as SuperWeaponService: alive, not downed, in range.
local function canUse(player: Player, part: BasePart): boolean
	local ok = SuperWeaponUnlock.canClaim(distanceTo(player, part.Position), INTERACT_RANGE, isAlive(player.Character), player:GetAttribute("Downed"), false)
	return ok
end

local function nearestPlayerDist(pos: Vector3): number?
	local best: number? = nil
	for _, p in Players:GetPlayers() do
		local d = distanceTo(p, pos)
		if d < math.huge and (best == nil or d < best) then
			best = d
		end
	end
	return best
end

local function modelPosition(model: Model): Vector3
	return model:GetPivot().Position
end

-- ---------------------------------------------------------------- vehicles

local function freeSlotOf(model: Model)
	for _, s in slots do
		if s.model == model then
			s.model = nil
			s.freeAt = os.clock() + Config.RESPAWN_DELAY
		end
	end
end

local function spawnAt(slot: Slot): boolean
	if not Rules.canSpawn(totalCount(), Config.MAX_VEHICLES_PER_SERVER) then
		return false
	end
	if not SliceRules.isZoneAllowed(SliceConfig, slot.zone) then
		return false -- slice: no vehicles outside Downtown/Suburbs
	end
	local kind = Rules.rollKind(slot.zone, rng:NextNumber())
	if kind ~= nil and not SliceRules.isVehicleAllowed(SliceConfig, kind) then
		-- slice: re-roll among the allowed kinds only (Bicycle/Car), keeping the zone's weights
		local weights = SliceRules.filterVehicleWeights(SliceConfig, (Config.ZONES :: any)[slot.zone].weights)
		local kinds = {}
		local total = 0
		for k, w in weights do
			table.insert(kinds, k)
			total += w
		end
		table.sort(kinds)
		kind = nil
		local r, acc = rng:NextNumber() * total, 0
		for _, k in kinds do
			acc += weights[k]
			if r < acc then
				kind = k
				break
			end
		end
	end
	if kind == nil then
		return false
	end
	local zone = (Config.ZONES :: any)[slot.zone]
	local isBike = (BikeConfig :: any)[kind] ~= nil
	local cfg = if isBike then (BikeConfig :: any)[kind] else (CarConfig :: any)[kind]
	if cfg == nil then
		return false
	end
	local cf = CFrame.new(Vector3.new(slot.x, cfg.wheelRadius + 1, slot.z)) * CFrame.Angles(0, rng:NextNumber(0, math.pi * 2), 0)
	local model = if isBike then VehicleService.spawnBike(kind, cf) else CarService.spawnCar(kind, cf)
	if not isBike then
		CarService.setFuelFraction(model, rng:NextNumber(Config.FUEL_START_FRACTION.min, Config.FUEL_START_FRACTION.max))
	end
	if rng:NextNumber() < zone.lockedFraction and #zone.keyIds > 0 then
		model:SetAttribute("RequiredKey", zone.keyIds[rng:NextInteger(1, #zone.keyIds)])
	end
	model:SetAttribute("SpawnZone", slot.zone)
	slot.model = model
	return true
end

-- Fills free slots (past their delay) until the cap or no free slot is left.
local function fill()
	local now = os.clock()
	local free: { Slot } = {}
	for _, s in slots do
		if s.model == nil and now >= s.freeAt then
			table.insert(free, s)
		end
	end
	while #free > 0 and Rules.canSpawn(totalCount(), Config.MAX_VEHICLES_PER_SERVER) do
		local i = rng:NextInteger(1, #free)
		local s = table.remove(free, i) :: Slot
		spawnAt(s)
	end
end

local function sweepAbandoned()
	local now = os.clock()
	for _, s in slots do
		local m = s.model
		if m then
			local since = VehicleService.emptySince(m) or CarService.emptySince(m)
			if Rules.isAbandoned(since, now, nearestPlayerDist(modelPosition(m))) then
				if VehicleService.isTracked(m) then
					VehicleService.despawn(m)
				else
					CarService.despawn(m)
				end
				s.model = nil
				s.freeAt = now + Config.RESPAWN_DELAY
			end
		end
	end
	fill()
end

-- ---------------------------------------------------------------- pickups

local function makeMarker(name: string, color: Color3, size: Vector3, x: number, z: number, label: string): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.Anchored = true
	part.CanCollide = false
	part.Material = Enum.Material.Neon
	part.Color = color
	part.Position = Vector3.new(x, size.Y / 2 + 0.5, z)
	part.Parent = root
	local gui = Instance.new("BillboardGui")
	gui.Size = UDim2.fromOffset(120, 24)
	gui.StudsOffset = Vector3.new(0, 2, 0)
	gui.AlwaysOnTop = false
	gui.MaxDistance = 40
	gui.Parent = part
	local text = Instance.new("TextLabel")
	text.Size = UDim2.fromScale(1, 1)
	text.BackgroundTransparency = 1
	text.TextColor3 = Color3.new(1, 1, 1)
	text.TextScaled = true
	text.Text = label
	text.Parent = gui
	return part
end

local function addPrompt(part: BasePart, action: string, object: string, onTriggered: (Player) -> ())
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "Prompt"
	prompt.ActionText = action
	prompt.ObjectText = object
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.Parent = part
	prompt.Triggered:Connect(onTriggered)
end

-- Chooses `copies` random spots per key for this server, so the hunt differs between servers.
local function buildKeys()
	for id, def in Config.KEYS :: any do
		local spots = {}
		for n, s in def.spots do
			table.insert(spots, { n = n, spot = s })
		end
		for _ = 1, math.min(def.copies, #spots) do
			local picked = table.remove(spots, rng:NextInteger(1, #spots))
			local spot = picked.spot
			-- Downtown and Suburbs keys lie inside the garage / house MapBuilder gave that spot (Shared/InteriorPlan).
			local indoor = InteriorPlan.keySpot(id, picked.n)
			local part = makeMarker("Key_" .. id, Color3.fromRGB(255, 214, 0), Vector3.new(1, 0.4, 2), if indoor then indoor.x else spot.x, if indoor then indoor.z else spot.z, def.displayName)
			if indoor then
				part.Position = Vector3.new(indoor.x, indoor.y + 0.4, indoor.z) -- on the furniture top; the floor is not the ground
			end
			part:SetAttribute("Place", spot.place)
			addPrompt(part, "Take key", def.displayName, function(player)
				if not canUse(player, part) then
					return
				end
				if player:GetAttribute("Key_" .. id) == true then
					notice(player, "You already have the " .. def.displayName .. ".")
					return
				end
				player:SetAttribute("Key_" .. id, true) -- the part stays for other players, like SuperWeaponService keys
				notice(player, ("Picked up: %s"):format(def.displayName))
			end)
		end
	end
end

-- Refuels the car the player is in or next to. Returns a message for the player.
local function useJerryCan(player: Player, amount: number): (boolean, string)
	local hum = if player.Character then player.Character:FindFirstChildOfClass("Humanoid") else nil
	local hrp = if player.Character then player.Character:FindFirstChild("HumanoidRootPart") else nil
	if not hum or not hrp or not hrp:IsA("BasePart") then
		return false, ""
	end
	local car = CarService.findFor(hrp.Position, hum.SeatPart, CAR_NEAR_RANGE)
	if car == nil then
		return false, "Stand next to a car (or sit in it) to use the jerry can."
	end
	local fuel, maxFuel = car:GetAttribute("Fuel"), car:GetAttribute("MaxFuel")
	if type(fuel) ~= "number" or type(maxFuel) ~= "number" or maxFuel <= 0 then
		return false, "This vehicle does not use fuel."
	end
	if fuel >= maxFuel then
		return false, "The tank is already full."
	end
	local result = CarService.addFuel(car, amount)
	if result == nil then
		return false, "This vehicle does not use fuel."
	end
	return true, ("Refuelled +%d (%d/%d)."):format(math.floor(result - fuel + 0.5), math.floor(result + 0.5), math.floor(maxFuel))
end

local function buildJerryCans()
	local def = Config.FUEL_PICKUP
	for _, zoneName in SliceRules.filterZones(SliceConfig, Config.ZONE_ORDER) do
		local zone = (Config.ZONES :: any)[zoneName]
		for _, spot in zone.fuel.spots do
			local part = makeMarker("JerryCan", Color3.fromRGB(200, 40, 40), Vector3.new(1.4, 1.8, 0.8), spot.x, spot.z, def.displayName)
			local prompt: ProximityPrompt? = nil
			addPrompt(part, "Refuel", def.displayName, function(player)
				if not part:GetAttribute("Available") or not canUse(player, part) then
					return
				end
				local ok, msg = useJerryCan(player, zone.fuel.amount)
				if msg ~= "" then
					notice(player, msg)
				end
				if ok then
					part:SetAttribute("Available", false)
					part.Transparency = 1
					prompt = part:FindFirstChildOfClass("ProximityPrompt")
					if prompt then
						prompt.Enabled = false
					end
					task.delay(def.respawnSeconds, function()
						part:SetAttribute("Available", true)
						part.Transparency = 0
						if prompt then
							prompt.Enabled = true
						end
					end)
				end
			end)
			part:SetAttribute("Available", true)
		end
	end
end

-- ---------------------------------------------------------------- start

-- Safe to call more than once.
-- Tutorial: a bicycle at a fixed spot, through the same VehicleService.spawnBike path as the slot bikes.
-- Counts against MAX_VEHICLES_PER_SERVER; the caller keeps the model and removes it if it is no longer needed.
function VehicleSpawnerService.spawnTutorialBike(x: number, groundY: number, z: number): Model?
	if not Rules.canSpawn(totalCount(), Config.MAX_VEHICLES_PER_SERVER) then
		return nil
	end
	local cfg = (BikeConfig :: any).Bicycle
	if cfg == nil then
		return nil
	end
	local cf = CFrame.new(Vector3.new(x, groundY + cfg.wheelRadius + 1, z))
	local model = VehicleService.spawnBike("Bicycle", cf)
	model:SetAttribute("SpawnZone", "Downtown")
	model:SetAttribute("TutorialBike", true)
	return model
end

-- Start kit (StartKitService): one unlocked car near DowntownSpawn, same CarService.spawnCar path as the slot cars.
function VehicleSpawnerService.spawnStartCar(x: number, groundY: number, z: number): Model?
	if not Rules.canSpawn(totalCount(), Config.MAX_VEHICLES_PER_SERVER) then
		return nil
	end
	local cfg = (CarConfig :: any).Car
	if cfg == nil then
		return nil
	end
	local model = CarService.spawnCar("Car", CFrame.new(Vector3.new(x, groundY + cfg.wheelRadius + 1, z)))
	CarService.setFuelFraction(model, 0.8)
	model:SetAttribute("SpawnZone", "Downtown")
	model:SetAttribute("StartCar", true) -- never gets RequiredKey: always unlocked
	return model
end

function VehicleSpawnerService.start()
	if started then
		return
	end
	started = true
	local errs = Rules.validateAll()
	if #errs > 0 then
		warn("[VehicleSpawnerService] spawn config problems: " .. table.concat(errs, "; "))
		return
	end
	local folder = Instance.new("Folder")
	folder.Name = "VehicleSpawns"
	folder.Parent = Workspace
	root = folder

	for _, zoneName in SliceRules.filterZones(SliceConfig, Config.ZONE_ORDER) do
		for _, s in (Config.ZONES :: any)[zoneName].slots do
			table.insert(slots, { zone = zoneName, x = s.x, z = s.z, model = nil, freeAt = 0 })
		end
	end
	-- A destroyed vehicle frees its slot; the next sweep refills it after RESPAWN_DELAY.
	VehicleService.setDestroyedHandler(freeSlotOf)
	CarService.setDestroyedHandler(freeSlotOf)

	buildKeys()
	buildJerryCans()
	fill()
	task.spawn(function()
		while true do
			task.wait(Config.RESPAWN_CHECK_INTERVAL)
			sweepAbandoned()
		end
	end)
end

return VehicleSpawnerService
