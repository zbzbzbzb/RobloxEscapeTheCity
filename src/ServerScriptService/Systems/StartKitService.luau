--!strict
-- Guaranteed start kit near DowntownSpawn: one pistol PER player (max MAX_GRANTS_PER_PLAYER per session) for players with no gun, one unlocked car within a short walk.
-- Decisions are in Shared/StartKitRules (pure); this file reads the world, then spawns through the existing paths
-- (LootService.spawnFixedPickup, VehicleSpawnerService.spawnStartCar). TutorialService's pistol/bike are passed in so
-- nothing is duplicated.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local NavConfig = require(ReplicatedStorage.Configs.Nav.NavConfig)
local StartKitRules = require(ReplicatedStorage.Shared.StartKitRules)
local LootService = require(script.Parent.LootService)
local VehicleSpawnerService = require(script.Parent.VehicleSpawnerService)
local TutorialService = require(script.Parent.TutorialService)

local StartKitService = {}

local started = false
local startPistols: { [number]: Part } = {}
local grants: { [number]: number } = {}
local startCar: Model? = nil
local CHECK_SECONDS = 5

local function hasGun(player: Player): boolean
	local function has(c: Instance?): boolean
		if c then
			for _, child in c:GetChildren() do
				if child:IsA("Tool") and child:GetAttribute("WeaponId") ~= nil then
					return true
				end
			end
		end
		return false
	end
	return has(player:FindFirstChildOfClass("Backpack")) or has(player.Character)
end

local function groundY(x: number, z: number): number
	local hit = Workspace:Raycast(Vector3.new(x, 300, z), Vector3.new(0, -600, 0))
	return if hit then hit.Position.Y else 0
end

local function existingCars(): { any }
	local list = {}
	for _, m in CollectionService:GetTagged("Car") do
		if m:IsA("Model") then
			local p = m:GetPivot().Position
			table.insert(list, { x = p.X, z = p.Z, kind = "Car", unlocked = m:GetAttribute("RequiredKey") == nil })
		end
	end
	return list
end

function StartKitService.check()
	local players = {}
	for _, p in Players:GetPlayers() do
		table.insert(players, { id = p.UserId, hasGun = hasGun(p), tutorialStep = TutorialService.stepOf(p) })
	end
	local tPistol, tBike = TutorialService.pistolPosition(), TutorialService.bikePosition()
	local alive: { [number]: any } = {}
	for id, part in startPistols do
		if part.Parent then
			alive[id] = { x = part.Position.X, z = part.Position.Z }
		else
			startPistols[id] = nil
		end
	end
	local sPistol: any = nil
	for _, a in alive do
		sPistol = a
	end
	for _, plan in StartKitRules.pistolPlans(players, alive, grants, tPistol, tBike) do
		local part = LootService.spawnFixedPickup(NavConfig.START.PISTOL, Vector3.new(plan.pos.x, groundY(plan.pos.x, plan.pos.z) + 2, plan.pos.z), "Downtown")
		if part then
			startPistols[plan.id] = part
			grants[plan.id] = (grants[plan.id] or 0) + 1
			sPistol = plan.pos
		end
	end
	if startCar and startCar.Parent then
		return -- ours is still alive
	end
	local cp = StartKitRules.carPlan(existingCars(), tBike, tPistol, sPistol)
	if cp.needCar and cp.pos then
		startCar = VehicleSpawnerService.spawnStartCar(cp.pos.x, groundY(cp.pos.x, cp.pos.z), cp.pos.z)
	end
end

-- Call after every other service (it reads LootService, cars and the tutorial).
function StartKitService.start()
	if started then
		return
	end
	started = true
	task.spawn(function()
		while true do
			StartKitService.check()
			task.wait(CHECK_SECONDS)
		end
	end)
end

return StartKitService
