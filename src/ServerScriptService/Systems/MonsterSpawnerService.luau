--!strict
-- Zone-based monster spawner. Decisions live in Shared/SpawnRules (pure); this file does the Roblox side:
-- candidate points, sight raycasts, template cloning, attributes, counts and despawning.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local SpawnConfig = require(ReplicatedStorage.Configs.Monsters.SpawnConfig)
local SpawnRules = require(ReplicatedStorage.Shared.SpawnRules)
local ZoneService = require(script.Parent.ZoneService)
local DayNightService = require(script.Parent.DayNightService)
local MonsterAiService = require(script.Parent.MonsterAiService)

local TICK = 1 -- seconds between spawner steps
local DESPAWN_CHECK = 5 -- seconds between distance checks
local EYE_OFFSET = Vector3.new(0, 3, 0)

type Tracked = { model: Model, owner: Player, id: string, nightOnly: boolean }

local tracked: { [Model]: Tracked } = {}
local perPlayer: { [Player]: number } = {}
local serverCount = 0
local nextSpawnAt: { [Player]: number } = {}
local started = false
local folder: Folder? = nil
local acc, despawnAcc = 0, 0

local MonsterSpawnerService = {}

local function toPos(v: Vector3): any
	return { x = v.X, y = v.Y, z = v.Z }
end

local function headOf(player: Player): BasePart?
	local char = player.Character
	local head = char and char:FindFirstChild("Head")
	if head and head:IsA("BasePart") then
		return head
	end
	return nil
end

local function rootOf(player: Player): Vector3?
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if hum and hum.Health > 0 and root and root:IsA("BasePart") then
		return root.Position
	end
	return nil
end

local function release(model: Model)
	local t = tracked[model]
	if not t then
		return
	end
	tracked[model] = nil
	serverCount = math.max(0, serverCount - 1)
	perPlayer[t.owner] = math.max(0, (perPlayer[t.owner] or 1) - 1)
end

local function despawn(model: Model)
	release(model)
	MonsterAiService.unregister(model)
	if model.Parent then
		model:Destroy()
	end
end

-- Simple block rig used when ServerStorage/MonsterTemplates/<Id> is missing.
local function buildPlaceholder(id: string): Model
	local model = Instance.new("Model")
	model.Name = id
	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.Size = Vector3.new(2, 2, 1)
	root.Color = Color3.fromRGB(90, 40, 40)
	root.Parent = model
	local head = Instance.new("Part")
	head.Name = "Head"
	head.Size = Vector3.new(1.2, 1.2, 1.2)
	head.Color = Color3.fromRGB(120, 60, 60)
	head.CFrame = root.CFrame * CFrame.new(0, 1.7, 0)
	head.Parent = model
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = root
	weld.Part1 = head
	weld.Parent = root
	local hum = Instance.new("Humanoid")
	hum.RigType = Enum.HumanoidRigType.R15
	hum.HipHeight = 2
	hum.Parent = model
	model.PrimaryPart = root
	return model
end

local function makeModel(id: string): Model
	local templates = ServerStorage:FindFirstChild("MonsterTemplates")
	local template = templates and templates:FindFirstChild(id)
	if template and template:IsA("Model") then
		return template:Clone()
	end
	return buildPlaceholder(id)
end

-- Candidate points on the ring around the player (not across the whole zone), snapped to the
-- ground and kept only when they lie inside the player's zone.
local function candidatePoints(zone: string, center: Vector3, count: number): { Vector3 }
	local points: { Vector3 } = {}
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { folder :: Instance }
	for _, c in SpawnRules.ringCandidates(toPos(center), count, math.random) do
		local hit = Workspace:Raycast(Vector3.new(c.x, c.y + 60, c.z), Vector3.new(0, -200, 0), params)
		if hit and hit.Instance.CanCollide then
			local p = hit.Position + Vector3.new(0, 3, 0)
			if ZoneService.getZoneAt(p) == zone then
				table.insert(points, p)
			end
		end
	end
	return points
end

-- True when the player has an unobstructed line from their Head to the point.
local function isVisibleTo(point: Vector3, player: Player): boolean
	local head = headOf(player)
	if not head then
		return false
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { player.Character :: Instance, folder :: Instance }
	local target = point + EYE_OFFSET
	local hit = Workspace:Raycast(head.Position, target - head.Position, params)
	return hit == nil
end

local function spawnMonster(player: Player, zone: string, id: string, level: number, pos: Vector3): boolean
	local stats = SpawnRules.levelStats(id, level)
	if not stats then
		return false
	end
	local model = makeModel(id)
	model:PivotTo(CFrame.new(pos))
	model.Parent = folder
	if not MonsterAiService.register(model, id) then
		model:Destroy()
		return false
	end
	local hum = model:FindFirstChildOfClass("Humanoid")
	if hum then
		hum.MaxHealth = stats.hp
		hum.Health = stats.hp
	end
	local nightOnly = SpawnRules.isNightOnly(zone, id)
	model:SetAttribute("NightMonster", nightOnly)
	model:SetAttribute("MonsterLevel", stats.level)
	model:SetAttribute("SpawnZone", zone)
	model:SetAttribute("OwnerUserId", player.UserId)
	tracked[model] = { model = model, owner = player, id = id, nightOnly = nightOnly }
	serverCount += 1
	perPlayer[player] = (perPlayer[player] or 0) + 1
	if hum then
		hum.Died:Connect(function()
			release(model)
			task.delay(5, function()
				if model.Parent then
					model:Destroy()
				end
			end)
		end)
	end
	model.Destroying:Connect(function()
		release(model)
	end)
	return true
end

local function trySpawnFor(player: Player, now: number)
	if (nextSpawnAt[player] or 0) > now then
		return
	end
	local zone = ZoneService.getPlayerZone(player)
	local cfg = zone and SpawnConfig.ZONES[zone]
	if not zone or not cfg then
		return
	end
	nextSpawnAt[player] = now + cfg.interval
	local pos = rootOf(player)
	if not pos then
		return
	end
	local phase = DayNightService.getPhase()
	local plan = SpawnRules.spawnPlan(
		zone,
		phase,
		{ perPlayer = perPlayer[player] or 0, server = serverCount },
		math.random
	)
	if #plan == 0 then
		return
	end
	-- All living players count for min-distance and sight checks.
	local infos: { any } = {}
	local targetIndex = 0
	for _, p in Players:GetPlayers() do
		local rp = rootOf(p)
		if rp then
			table.insert(infos, { player = p, pos = toPos(rp) })
			if p == player then
				targetIndex = #infos
			end
		end
	end
	for _, item in plan do
		local candidates: { any } = {}
		for _, v in candidatePoints(zone, pos, SpawnConfig.SPAWN_ATTEMPTS) do
			table.insert(candidates, toPos(v))
		end
		local point, idx = SpawnRules.pickSpawnPoint(candidates, infos, function(c: any, info: any)
			return isVisibleTo(Vector3.new(c.x, c.y, c.z), info.player)
		end, math.random, targetIndex)
		if point and idx == targetIndex then
			spawnMonster(player, zone, item.id, item.level, Vector3.new(point.x, point.y, point.z))
		end
	end
end

local function distanceCheck()
	local phase = DayNightService.getPhase()
	local positions: { any } = {}
	for _, p in Players:GetPlayers() do
		local rp = rootOf(p)
		if rp then
			table.insert(positions, toPos(rp))
		end
	end
	local doomed: { Model } = {}
	for model, t in tracked do
		local root = model.PrimaryPart or model:FindFirstChild("HumanoidRootPart")
		if not root or not root:IsA("BasePart") then
			table.insert(doomed, model)
		elseif
			SpawnRules.shouldDespawn(
				{ id = t.id, nightOnly = t.nightOnly, pos = toPos(root.Position) },
				phase,
				positions
			)
		then
			table.insert(doomed, model)
		end
	end
	for _, m in doomed do
		despawn(m)
	end
end

local function despawnNightOnly()
	local doomed: { Model } = {}
	for model, t in tracked do
		if t.nightOnly then
			table.insert(doomed, model)
		end
	end
	for _, m in doomed do
		despawn(m)
	end
end

local function onPlayerRemoving(player: Player)
	nextSpawnAt[player] = nil
	local doomed: { Model } = {}
	for model, t in tracked do
		if t.owner == player then
			table.insert(doomed, model)
		end
	end
	for _, m in doomed do
		despawn(m)
	end
	perPlayer[player] = nil
end

-- Test/debug hooks.
function MonsterSpawnerService.getCounts(): (number, { [Player]: number })
	return serverCount, perPlayer
end

function MonsterSpawnerService.start()
	if started then
		return
	end
	started = true
	local f = Instance.new("Folder")
	f.Name = "Monsters"
	f.Parent = Workspace
	folder = f

	DayNightService.PhaseChanged:Connect(function(newPhase: string)
		if newPhase == "dawn" or newPhase == "day" then
			despawnNightOnly()
		end
	end)
	Players.PlayerRemoving:Connect(onPlayerRemoving)

	RunService.Heartbeat:Connect(function(dt: number)
		acc += dt
		despawnAcc += dt
		if despawnAcc >= DESPAWN_CHECK then
			despawnAcc = 0
			distanceCheck()
		end
		if acc < TICK then
			return
		end
		acc = 0
		local now = os.clock()
		for _, player in Players:GetPlayers() do
			trySpawnFor(player, now)
		end
	end)
end

return MonsterSpawnerService
