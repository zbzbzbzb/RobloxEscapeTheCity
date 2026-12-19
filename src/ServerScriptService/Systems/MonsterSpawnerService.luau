--!strict
-- Zone-based monster spawner. Decisions live in Shared/SpawnRules (pure); this file does the Roblox side:
-- candidate points, sight raycasts, template cloning, attributes, counts and despawning.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local SpawnConfig = require(ReplicatedStorage.Configs.Monsters.SpawnConfig)
local SpawnRules = require(ReplicatedStorage.Shared.SpawnRules)
local MonsterRoster = require(ReplicatedStorage.Shared.MonsterRoster)
local RosterConfig = require(ReplicatedStorage.Configs.Monsters.MonsterRosterConfig)
local CombatBalanceConfig = require(ReplicatedStorage.Configs.Monsters.CombatBalanceConfig)
local LootService = require(script.Parent.LootService)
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

-- Block rig from MonsterRosterConfig model data, used when ServerStorage/MonsterTemplates/<template> is missing.
local function buildPlaceholder(id: string): Model
	local data: any = (RosterConfig :: any)[id]
	local size = if data then data.model.size else { 2, 2, 1 }
	local c = if data then data.model.color else { 90, 40, 40 }
	local model = Instance.new("Model")
	model.Name = id
	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.Size = Vector3.new(size[1], size[2], size[3])
	root.Color = Color3.fromRGB(c[1], c[2], c[3])
	root.Parent = model
	local head = Instance.new("Part")
	head.Name = "Head"
	head.Size = Vector3.new(size[1] * 0.6, size[1] * 0.6, size[1] * 0.6)
	head.Color = Color3.fromRGB(math.min(255, c[1] + 25), math.min(255, c[2] + 25), math.min(255, c[3] + 25))
	head.CFrame = root.CFrame * CFrame.new(0, size[2] / 2 + size[1] * 0.3, 0)
	head.Parent = model
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = root
	weld.Part1 = head
	weld.Parent = root
	local hum = Instance.new("Humanoid")
	hum.RigType = Enum.HumanoidRigType.R15
	hum.HipHeight = size[2] / 2
	hum.Parent = model
	model.PrimaryPart = root
	return model
end

local function makeModel(id: string): Model
	local data: any = (RosterConfig :: any)[id]
	local templates = ServerStorage:FindFirstChild("MonsterTemplates")
	local template = templates and templates:FindFirstChild(if data then data.model.template else id)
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

local function isPlaceholderId(v: any): boolean
	return type(v) ~= "string" or v == "" or v == "rbxassetid://0"
end

-- Plays an animation track / sound only when the roster id is real (not rbxassetid://0).
local function playAnimation(hum: Humanoid, id: string, name: string, looped: boolean): AnimationTrack?
	local data: any = (RosterConfig :: any)[id]
	local aid = data and data.animations[name]
	if isPlaceholderId(aid) then
		return nil
	end
	local animator = hum:FindFirstChildOfClass("Animator") or Instance.new("Animator", hum)
	local anim = Instance.new("Animation")
	anim.AnimationId = aid
	local ok, track = pcall(function()
		return animator:LoadAnimation(anim)
	end)
	if not ok then
		return nil
	end
	track.Looped = looped
	track:Play()
	return track
end

local function playSound(model: Model, id: string, name: string)
	local data: any = (RosterConfig :: any)[id]
	local sid = data and data.sounds[name]
	local root = model.PrimaryPart
	if isPlaceholderId(sid) or not root then
		return
	end
	local sound = Instance.new("Sound")
	sound.SoundId = sid
	sound.RollOffMaxDistance = 80
	sound.Parent = root
	sound:Play()
	sound.Ended:Once(function()
		sound:Destroy()
	end)
end

-- Crawler: prefer a spawn spot next to a CarCover part within range of the candidate.
local function snapToCover(id: string, pos: Vector3): Vector3
	local data: any = (RosterConfig :: any)[id]
	local tag = data and data.special.hideTag
	if not tag then
		return pos
	end
	local covers: { any } = {}
	local parts: { [any]: BasePart } = {}
	for _, inst in CollectionService:GetTagged(tag) do
		if inst:IsA("BasePart") then
			local c = { x = inst.Position.X, y = inst.Position.Y, z = inst.Position.Z }
			table.insert(covers, c)
			parts[c] = inst
		end
	end
	local best = MonsterRoster.pickCover({ x = pos.X, y = pos.Y, z = pos.Z }, covers, data.special.ambushRadius * 3)
	if best then
		local part = parts[best]
		return part.Position + Vector3.new(0, 3, 0) + part.CFrame.RightVector * (part.Size.X / 2 + 2)
	end
	return pos
end

local function spawnMonster(player: Player, zone: string, id: string, level: number, pos: Vector3): boolean
	local stats = SpawnRules.levelStats(id, level)
	if not stats then
		return false
	end
	local model = makeModel(id)
	pos = snapToCover(id, pos)
	model:PivotTo(CFrame.new(pos))
	model.Parent = folder
	if not MonsterAiService.register(model, id) then
		model:Destroy()
		return false
	end
	local hum = model:FindFirstChildOfClass("Humanoid")
	if hum then
		-- Base hp from CombatBalanceConfig; levelStats scales it for the spawn level.
		local base = (CombatBalanceConfig.MONSTERS :: any)[id].hp
		local hp = math.max(base, stats.hp)
		hum.MaxHealth = hp
		hum.Health = hp
		playAnimation(hum, id, "idle", true)
		playSound(model, id, "idle")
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
			playSound(model, id, "death")
			local root = model.PrimaryPart
			if root then
				LootService.dropMonsterLoot(id, root.Position)
			end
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
