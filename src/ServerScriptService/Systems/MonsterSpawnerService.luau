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
local InteriorPlan = require(ReplicatedStorage.Shared.InteriorPlan)
local CoopScaling = require(ReplicatedStorage.Shared.CoopScaling)
local MonsterRoster = require(ReplicatedStorage.Shared.MonsterRoster)
local SafehouseRules = require(ReplicatedStorage.Shared.SafehouseRules)
local EliteRules = require(ReplicatedStorage.Shared.EliteRules)
local RosterConfig = require(ReplicatedStorage.Configs.Monsters.MonsterRosterConfig)
local CombatBalanceConfig = require(ReplicatedStorage.Configs.Monsters.CombatBalanceConfig)
local LootService = require(script.Parent.LootService)
local ZoneService = require(script.Parent.ZoneService)
local SliceConfig = require(ReplicatedStorage.Configs.VerticalSliceConfig)
local SliceRules = require(ReplicatedStorage.Shared.SliceRules)
local DayNightService = require(script.Parent.DayNightService)
local MonsterAiService = require(script.Parent.MonsterAiService)
local AtmosphereSounds = require(script.Parent.AtmosphereSounds)
local PerfRules = require(ReplicatedStorage.Shared.PerfRules)
local PerfConfig = require(ReplicatedStorage.Configs.PerformanceConfig)

local TICK = SpawnConfig.TICK
local DESPAWN_CHECK = SpawnConfig.DESPAWN_CHECK
local EYE_OFFSET = Vector3.new(0, 3, 0)

type Tracked = {
	model: Model,
	owner: Player,
	id: string,
	nightOnly: boolean,
	lastHowlAt: number?,
	called: { Model }?, -- monsters this Howler called that are still alive
	lastHiveAt: number?,
	brood: { Model }?, -- hivelings this Hive Mother spawned that are still alive
	zone: string,
	level: number,
	idleSince: number?, -- when the AI last entered an idle state (nil while it is busy)
}

local tracked: { [Model]: Tracked } = {}
local perPlayer: { [Player]: number } = {}
local serverCount = 0
local zoneCounts: { [string]: number } = {}
local pool = PerfRules.newPool() -- alive monsters taken out of the world, waiting to be reused (see PerformanceConfig)
local pooledId: { [Model]: string } = {}
local wired: { [Model]: boolean } = {} -- models whose Died/Destroying connections exist (kept across reuse)
local poolFolder: Folder? = nil
local nextSpawnAt: { [Player]: number } = {}
local started = false
local folder: Folder? = nil
local acc, despawnAcc, hiveAcc = 0, 0, 0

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
	zoneCounts[t.zone] = math.max(0, (zoneCounts[t.zone] or 1) - 1)
	perPlayer[t.owner] = math.max(0, (perPlayer[t.owner] or 1) - 1)
end

local CLEAR_ATTRIBUTES = PerfRules.POOL_CLEAR_ATTRIBUTES

-- Takes a living monster out of the world. It goes back to the pool when there is room (and it has a humanoid that is
-- still alive); otherwise it is destroyed. Dead models are never pooled: a dead Humanoid cannot be revived.
local function despawn(model: Model)
	local t = tracked[model]
	local id = if t then t.id else nil
	local hum = model:FindFirstChildOfClass("Humanoid")
	release(model)
	MonsterAiService.unregister(model)
	if id and hum and hum.Health > 0 and model.Parent and poolFolder and PerfRules.poolPut(pool, id, model) then
		pooledId[model] = id
		model.Parent = poolFolder
		return
	end
	if model.Parent then
		model:Destroy()
	end
end

-- A pooled model of this id, cleaned for reuse, or nil.
local function takePooled(id: string): Model?
	local model = PerfRules.poolTake(pool, id) :: Model?
	if not model then
		return nil
	end
	pooledId[model] = nil
	-- A cloaked Crawler was left see-through; the AI starts uncloaked and would not undo it. Also stop any old motion.
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			if d.Name ~= "HumanoidRootPart" then
				d.Transparency = 0
			end
			d.AssemblyLinearVelocity = Vector3.zero
			d.AssemblyAngularVelocity = Vector3.zero
		end
	end
	for _, name in CLEAR_ATTRIBUTES do
		model:SetAttribute(name, nil)
	end
	return model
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
	local pooled = takePooled(id)
	if pooled then
		return pooled
	end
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
	-- Never spawn inside a safehouse (SafehouseRules owns the radius).
	return SafehouseRules.filterSpawnPoints(points, function(v: Vector3)
		return v.X, v.Z
	end)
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

-- Applies the Wastes night buff (hp keeps its ratio; speed/damage are read by MonsterAiService via NightBuffed).
local function applyPhase(model: Model, id: string, phase: string)
	local night = phase == "night"
	local st = MonsterRoster.phaseStats(id, phase)
	local hum = model:FindFirstChildOfClass("Humanoid")
	local wasNight = model:GetAttribute("NightBuffed") == true
	model:SetAttribute("NightBuffed", night and st ~= nil and st.buffed)
	if st and hum and wasNight ~= model:GetAttribute("NightBuffed") then
		local dayHp = (MonsterRoster.phaseStats(id, "day") :: any).hp
		local nightHp = (MonsterRoster.phaseStats(id, "night") :: any).hp
		local factor = if night then nightHp / dayHp else dayHp / nightHp
		local ratio = hum.Health / math.max(1, hum.MaxHealth)
		hum.MaxHealth *= factor
		hum.Health = hum.MaxHealth * ratio
	end
end

local spawnMonster

-- Players fighting together: everyone currently in the zone (clamped by CoopScaling).
local function groupSize(zone: string): number
	return CoopScaling.clampPlayers(#ZoneService.getPlayersInZone(zone))
end

-- Howler: call reinforcements around it, clamped by cooldown, its own cap and the spawner caps.
local function onHowl(howlerModel: Model, id: string)
	local t = tracked[howlerModel]
	if not t then
		return
	end
	local now = os.clock()
	local alive: { Model } = {}
	for _, m in t.called or {} do
		if tracked[m] then
			table.insert(alive, m)
		end
	end
	t.called = alive
	local n = MonsterRoster.howlerCall(
		id,
		{ lastCallAt = t.lastHowlAt, called = #alive },
		{ perPlayer = perPlayer[t.owner] or 0, server = serverCount },
		now
	)
	if n <= 0 then
		return
	end
	t.lastHowlAt = now
	local sp = (RosterConfig :: any)[id].special
	local root = howlerModel.PrimaryPart
	if not root then
		return
	end
	local zone = howlerModel:GetAttribute("SpawnZone") :: string
	local level = howlerModel:GetAttribute("MonsterLevel") :: number
	for _ = 1, n do
		local angle = math.random() * math.pi * 2
		local r = SpawnConfig.HOWLER_MIN_RADIUS + math.random() * (sp.callRadius - SpawnConfig.HOWLER_MIN_RADIUS)
		local spot = root.Position + Vector3.new(math.cos(angle) * r, 0, math.sin(angle) * r)
		local hit = Workspace:Raycast(spot + Vector3.new(0, 60, 0), Vector3.new(0, -200, 0))
		if hit and not InteriorPlan.insideFootprint(hit.Position.X, hit.Position.Z, SpawnRules.BUILDING_MARGIN) then -- summons never appear inside a building
			local callId = sp.callIds[math.random(#sp.callIds)]
			local newModel = spawnMonster(t.owner, zone, callId, level, hit.Position + Vector3.new(0, 3, 0))
			if newModel then
				newModel:SetAttribute("CalledBy", howlerModel.Name)
				table.insert(t.called :: { Model }, newModel)
			end
		end
	end
end

-- Hive Mother: spawn hivelings while it is hunting. Clamped by cooldown, its own live cap and the spawner caps.
local function hiveStep(model: Model, t: Tracked, now: number)
	local sp = (RosterConfig :: any)[t.id].special
	local state = model:GetAttribute("AiState")
	if state ~= "Chase" and state ~= "Attack" then
		return
	end
	local alive: { Model } = {}
	for _, m in t.brood or {} do
		if tracked[m] then
			table.insert(alive, m)
		end
	end
	t.brood = alive
	local n = EliteRules.hiveSpawn(
		t.id,
		{ lastSpawnAt = t.lastHiveAt, live = #alive },
		{ perPlayer = perPlayer[t.owner] or 0, server = serverCount },
		now
	)
	local root = model.PrimaryPart
	if n <= 0 or not root then
		return
	end
	t.lastHiveAt = now
	local zone = model:GetAttribute("SpawnZone") :: string
	local level = model:GetAttribute("MonsterLevel") :: number
	for _ = 1, n do
		local angle = math.random() * math.pi * 2
		local spot = root.Position + Vector3.new(math.cos(angle) * sp.spawnRadius, 0, math.sin(angle) * sp.spawnRadius)
		local hit = Workspace:Raycast(spot + Vector3.new(0, 60, 0), Vector3.new(0, -200, 0))
		if hit and not InteriorPlan.insideFootprint(hit.Position.X, hit.Position.Z, SpawnRules.BUILDING_MARGIN) then -- summons never appear inside a building
			local child = spawnMonster(t.owner, zone, sp.minionId, level, hit.Position + Vector3.new(0, 3, 0))
			if child then
				child:SetAttribute("SpawnedBy", model.Name)
				table.insert(t.brood :: { Model }, child)
			end
		end
	end
end

function spawnMonster(player: Player, zone: string, id: string, level: number, pos: Vector3): Model?
	-- Vertical slice: only the allowed monster ids, only in the allowed zones.
	if not SliceRules.isMonsterAllowed(SliceConfig, id) or not SliceRules.isZoneAllowed(SliceConfig, zone) then
		return nil
	end
	local stats = SpawnRules.levelStats(id, level)
	if not stats then
		return nil
	end
	-- Global and per-zone caps (PerformanceConfig.MONSTERS) apply to every spawn: natural, Howler, Hive Mother, Warden.
	if PerfRules.capRoom(zone, { server = serverCount, zone = zoneCounts[zone] or 0 }) <= 0 then
		return nil
	end
	if SafehouseRules.blocksSpawn(pos.X, pos.Z) then
		return nil -- also covers spawnAt() and hive spawns
	end
	local model = makeModel(id)
	pos = snapToCover(id, pos)
	if SafehouseRules.blocksSpawn(pos.X, pos.Z) then
		model:Destroy()
		return nil
	end
	model:PivotTo(CFrame.new(pos))
	model.Parent = folder
	if not MonsterAiService.register(model, id) then
		model:Destroy()
		return nil
	end
	local hum = model:FindFirstChildOfClass("Humanoid")
	if hum then
		-- Base hp from CombatBalanceConfig; levelStats scales it for the spawn level.
		local base = (CombatBalanceConfig.MONSTERS :: any)[id].hp
		local hp = CoopScaling.hp(math.max(base, stats.hp), groupSize(zone)) -- co-op: more players, tougher monsters
		hum.MaxHealth = hp
		hum.Health = hp
		playAnimation(hum, id, "idle", true)
		playSound(model, id, "idle")
		AtmosphereSounds.attachMonsterLoop(model, id)
	end
	local nightOnly = SpawnRules.isNightOnly(zone, id)
	if model:GetAttribute("MonsterId") == nil then
		model:SetAttribute("MonsterId", id) -- read by WeaponService and the client warning sounds
	end
	model:SetAttribute("NightMonster", nightOnly)
	model:SetAttribute("MonsterLevel", stats.level)
	model:SetAttribute("SpawnZone", zone)
	model:SetAttribute("OwnerUserId", player.UserId)
	tracked[model] = {
		model = model, owner = player, id = id, nightOnly = nightOnly, lastHowlAt = nil, called = nil, lastHiveAt = nil, brood = nil,
		zone = zone, level = stats.level, idleSince = nil,
	}
	serverCount += 1
	zoneCounts[zone] = (zoneCounts[zone] or 0) + 1
	perPlayer[player] = (perPlayer[player] or 0) + 1
	applyPhase(model, id, DayNightService.getPhase())
	if not wired[model] then
		wired[model] = true -- connect once; a reused model keeps these and they read the current `tracked` entry
		if hum then
			hum.Died:Connect(function()
				local t = tracked[model]
				if not t then
					return
				end
				playSound(model, t.id, "death")
				local root = model.PrimaryPart
				if root then
					LootService.dropMonsterLoot(t.id, root.Position, t.level) -- the server rolls the loot; nothing comes from a client
				end
				release(model)
				task.delay(SpawnConfig.CORPSE_SECONDS, function()
					if model.Parent then
						model:Destroy()
					end
				end)
			end)
		end
		model.Destroying:Connect(function()
			release(model)
			local pid = pooledId[model]
			if pid then
				PerfRules.poolRemove(pool, pid, model)
				pooledId[model] = nil
			end
			wired[model] = nil
		end)
	end
	return model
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
	if SliceRules.isEnabled(SliceConfig) and (phase ~= "night" or not SliceRules.isZoneAllowed(SliceConfig, zone)) then
		return -- slice: monsters only at night in Downtown/Suburbs
	end
	local plan = SpawnRules.spawnPlan(
		zone,
		phase,
		{ perPlayer = perPlayer[player] or 0, server = serverCount, players = groupSize(zone) },
		math.random
	)
	plan = SliceRules.filterMonsters(SliceConfig, plan)
	plan = PerfRules.limitPlan(plan, zone, { server = serverCount, zone = zoneCounts[zone] or 0 })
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
	local now = os.clock()
	for model, t in tracked do
		local root = model.PrimaryPart or model:FindFirstChild("HumanoidRootPart")
		if not root or not root:IsA("BasePart") then
			table.insert(doomed, model)
			continue
		end
		-- Idle bookkeeping: when did the AI last settle into Idle/Wander/Return? (a monster that never changed state is idle)
		local state = model:GetAttribute("AiState")
		local idle = (PerfConfig.MONSTERS.IDLE_STATES :: any)[if type(state) == "string" then state else "Idle"] == true
		if not idle then
			t.idleSince = nil
		elseif t.idleSince == nil then
			t.idleSince = now
		end
		local hum = model:FindFirstChildOfClass("Humanoid")
		local pos = toPos(root.Position)
		if
			SpawnRules.shouldDespawn({ id = t.id, nightOnly = t.nightOnly, pos = pos }, phase, positions)
			or PerfRules.shouldIdleDespawn({
				pos = pos,
				state = if type(state) == "string" then state else "Idle",
				idleSince = t.idleSince,
				hurt = hum ~= nil and hum.Health < hum.MaxHealth,
			}, now, positions)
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

-- Used by WardenService to summon elites. Goes through the same caps bookkeeping as natural spawns.
function MonsterSpawnerService.spawnAt(player: Player, zone: string, id: string, level: number, pos: Vector3): Model?
	return spawnMonster(player, zone, id, level, pos)
end

-- Test/debug hooks.
function MonsterSpawnerService.getCounts(): (number, { [Player]: number })
	return serverCount, perPlayer
end

function MonsterSpawnerService.getZoneCounts(): { [string]: number }
	return zoneCounts
end

function MonsterSpawnerService.getPooledCount(): number
	return pool.total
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
	local pf = Instance.new("Folder")
	pf.Name = "MonsterPool" -- ServerStorage: pooled models are not in the world, so they cost no physics or replication
	pf.Parent = ServerStorage
	poolFolder = pf

	DayNightService.PhaseChanged:Connect(function(newPhase: string)
		if newPhase == "dawn" or newPhase == "day" then
			despawnNightOnly()
		end
		for model, t in tracked do
			applyPhase(model, t.id, newPhase)
		end
	end)
	Players.PlayerRemoving:Connect(onPlayerRemoving)
	MonsterAiService.setHowlHandler(onHowl)

	RunService.Heartbeat:Connect(function(dt: number)
		acc += dt
		despawnAcc += dt
		hiveAcc += dt
		if hiveAcc >= TICK then
			hiveAcc = 0
			local now = os.clock()
			for model, t in tracked do
				if t.id == "DeadZone_HiveMother" then
					hiveStep(model, t, now)
				end
			end
		end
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
