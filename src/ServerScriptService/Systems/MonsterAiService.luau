--!strict
-- Server monster AI runner. One Heartbeat loop; each registered monster is updated at a rate that falls with its distance
-- to the nearest living player (PerformanceConfig.AI_TIERS), staggered across frames; far monsters are dormant.
-- Decisions are made by Shared/MonsterBrain (pure); this file gathers facts and carries out actions.
local CollectionService = game:GetService("CollectionService")
local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local AiConfig = require(ReplicatedStorage.Configs.Monsters.MonsterAiConfig)
local CombatBalanceConfig = require(ReplicatedStorage.Configs.Monsters.CombatBalanceConfig)
local MonsterBrain = require(ReplicatedStorage.Shared.MonsterBrain)
local MonsterRoster = require(ReplicatedStorage.Shared.MonsterRoster)
local EliteRules = require(ReplicatedStorage.Shared.EliteRules)
local RosterConfig = require(ReplicatedStorage.Configs.Monsters.MonsterRosterConfig)
local HealthService = require(script.Parent.HealthService)
local SafehouseRules = require(ReplicatedStorage.Shared.SafehouseRules)
local PerfRules = require(ReplicatedStorage.Shared.PerfRules)
local PerfConfig = require(ReplicatedStorage.Configs.PerformanceConfig)

type Monster = {
	model: Model,
	id: string,
	humanoid: Humanoid,
	root: BasePart,
	stats: any,
	state: any,
	active: boolean,
	waypoints: { PathWaypoint }?,
	waypointIndex: number,
	lastPathAt: number,
	lastPathTarget: Vector3?,
	hidden: boolean?, -- Stalker cloak state
	revealedUntil: number?,
	lastTeleportAt: number?, -- Dead Zone Wraith blink
	conns: { RBXScriptConnection },
}

type Noise = { pos: Vector3, loudness: number, expires: number, source: Player? }

local MonsterAiService = {}

local monsters: { Monster } = {}
local byModel: { [Model]: Monster } = {}
local noises: { Noise } = {}
local started = false
local frame = 0
local accumulator = 0

local function v3(v: Vector3): any
	return { x = v.X, y = v.Y, z = v.Z }
end

local function fromTable(t: any): Vector3
	return Vector3.new(t.x, t.y, t.z)
end

-- WeaponService calls this for each shot. source (optional) ties the noise to the shooter.
function MonsterAiService.reportNoise(position: Vector3, loudness: number?, source: Player?)
	local l = loudness or AiConfig.GUNSHOT_LOUDNESS
	if typeof(position) ~= "Vector3" or type(l) ~= "number" or l ~= l or l <= 0 then
		return
	end
	table.insert(noises, { pos = position, loudness = l, expires = os.clock() + AiConfig.NOISE_DECAY, source = source })
	if #noises > 200 then
		table.remove(noises, 1)
	end
end

local function removeAt(index: number)
	local m = monsters[index]
	for _, c in m.conns do
		c:Disconnect()
	end
	byModel[m.model] = nil
	table.remove(monsters, index)
end

function MonsterAiService.unregister(model: Model)
	local m = byModel[model]
	if not m then
		return
	end
	local i = table.find(monsters, m)
	if i then
		removeAt(i)
	end
end

function MonsterAiService.register(model: Model, monsterId: string): boolean
	if byModel[model] then
		return true
	end
	local profile = (CombatBalanceConfig.MONSTERS :: any)[monsterId]
	local stats = (AiConfig.MONSTERS :: any)[monsterId]
	if profile == nil or stats == nil then
		warn(("[MonsterAi] unknown monster id %s"):format(tostring(monsterId)))
		return false
	end
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	local root = model.PrimaryPart or model:FindFirstChild("HumanoidRootPart")
	if not humanoid or not root or not root:IsA("BasePart") then
		warn(("[MonsterAi] %s needs a Humanoid and a HumanoidRootPart/PrimaryPart"):format(model.Name))
		return false
	end
	humanoid.MaxHealth = profile.hp
	humanoid.Health = profile.hp
	humanoid.WalkSpeed = stats.walkSpeed
	model:SetAttribute("MonsterId", monsterId)

	local m: Monster = {
		model = model,
		id = monsterId,
		humanoid = humanoid,
		root = root,
		stats = stats,
		state = MonsterBrain.newState(v3(root.Position), os.clock()),
		active = true,
		waypoints = nil,
		waypointIndex = 1,
		lastPathAt = -1e9,
		lastPathTarget = nil,
		hidden = nil,
		revealedUntil = nil,
		conns = {},
	}
	if monsterId == "Wastes_Stalker" then
		-- Being hurt reveals the Stalker for a moment.
		local lastHp = humanoid.Health
		table.insert(m.conns, humanoid.HealthChanged:Connect(function(hp: number)
			if hp < lastHp then
				m.revealedUntil = MonsterRoster.revealUntil(monsterId, os.clock())
			end
			lastHp = hp
		end))
	end
	table.insert(m.conns, humanoid.Died:Connect(function()
		MonsterAiService.unregister(model)
	end))
	table.insert(m.conns, model.Destroying:Connect(function()
		MonsterAiService.unregister(model)
	end))
	byModel[model] = m
	table.insert(monsters, m)
	return true
end

-- Living, upright player characters.
local function collectPlayers(): { any }
	local list = {}
	for _, p in Players:GetPlayers() do
		local ch = p.Character
		local hum = ch and ch:FindFirstChildOfClass("Humanoid")
		local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
		if ch and hum and hrp and hrp:IsA("BasePart") then
			table.insert(list, {
				player = p,
				character = ch,
				id = p.UserId,
				pos = v3(hrp.Position),
				vec = hrp.Position,
				alive = hum.Health > 0,
				downed = p:GetAttribute("Downed") == true,
			})
		end
	end
	return list
end

local function noiseFor(entry: any, now: number): number?
	local best: number? = nil
	for _, n in noises do
		if n.expires >= now then
			local mine = if n.source ~= nil then n.source == entry.player else (n.pos - entry.vec).Magnitude <= 15
			if mine and (best == nil or n.loudness > best) then
				best = n.loudness
			end
		end
	end
	return best
end

local function hasLineOfSight(m: Monster, entry: any): boolean
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { m.model }
	local origin = m.root.Position + Vector3.new(0, 1.5, 0)
	local goal = entry.vec + Vector3.new(0, 1, 0)
	local result = Workspace:Raycast(origin, goal - origin, params)
	return result == nil or result.Instance:IsDescendantOf(entry.character)
end

local function stopMoving(m: Monster)
	m.waypoints = nil
	m.humanoid:MoveTo(m.root.Position)
end

-- Path to a point; pcall guards the engine call. Falls back to a straight MoveTo.
local pathsUsed = 0 -- ComputeAsync calls this frame (reset each tick)

local function moveToward(m: Monster, dest: Vector3, now: number)
	local needNew = m.waypoints == nil
		or m.lastPathTarget == nil
		or (dest - m.lastPathTarget).Magnitude > AiConfig.REPATH_MOVE_DISTANCE
	if
		needNew
		and now - m.lastPathAt >= AiConfig.REPATH_INTERVAL
		and PerfRules.pathBudgetLeft(pathsUsed, PerfConfig.AI_MAX_PATHS_PER_FRAME)
	then
		pathsUsed += 1
		m.lastPathAt = now
		m.lastPathTarget = dest
		local path = PathfindingService:CreatePath(AiConfig.PATH_AGENT)
		local ok = pcall(function()
			path:ComputeAsync(m.root.Position, dest)
		end)
		if ok and path.Status == Enum.PathStatus.Success then
			m.waypoints = path:GetWaypoints()
			m.waypointIndex = 2 -- 1 is the start position
		else
			m.waypoints = nil -- fallback below
		end
	end
	local wps = m.waypoints
	if wps then
		local wp = wps[m.waypointIndex]
		while wp and Vector3.new(wp.Position.X - m.root.Position.X, 0, wp.Position.Z - m.root.Position.Z).Magnitude <= AiConfig.WAYPOINT_REACHED do
			m.waypointIndex += 1
			wp = wps[m.waypointIndex]
		end
		if wp then
			if wp.Action == Enum.PathWaypointAction.Jump then
				m.humanoid.Jump = true
			end
			m.humanoid:MoveTo(wp.Position)
			return
		end
		m.waypoints = nil
	end
	m.humanoid:MoveTo(dest) -- straight line fallback / final approach
end

local function randomWanderPoint(m: Monster): Vector3
	local home = fromTable(m.state.home)
	local a = math.random() * math.pi * 2
	local r = math.sqrt(math.random()) * m.stats.wanderRadius
	return home + Vector3.new(math.cos(a) * r, 0, math.sin(a) * r)
end

local howlHandler: ((Model, string) -> ())? = nil

-- MonsterSpawnerService sets this; the AI calls it when a Howler starts chasing (the spawner applies the caps).
function MonsterAiService.setHowlHandler(fn: (Model, string) -> ())
	howlHandler = fn
end

local function setCloak(m: Monster, hidden: boolean)
	if m.hidden == hidden then
		return
	end
	m.hidden = hidden
	local sp = (RosterConfig :: any)[m.id].special
	local t = if hidden then sp.hiddenTransparency else 0
	for _, d in m.model:GetDescendants() do
		if d:IsA("BasePart") and d.Name ~= "HumanoidRootPart" then
			d.Transparency = t
		end
	end
	m.model:SetAttribute("Hidden", hidden)
end

-- Vehicle hook (set by CarService): (character, monsterDamage, sourceName) -> damage still passed to the player,
-- or nil when the character is not in a car/truck. Kept as a hook so this module does not require the vehicle code.
local vehicleHitHandler: ((Model, number, string) -> number?)? = nil
function MonsterAiService.setVehicleHitHandler(fn: ((Model, number, string) -> number?)?)
	vehicleHitHandler = fn
end

local function isSeated(entry: any): boolean
	local hum = entry.character and entry.character:FindFirstChildOfClass("Humanoid")
	return hum ~= nil and hum.SeatPart ~= nil
end

local function updateMonster(m: Monster, players: { any }, now: number)
	local pos = m.root.Position
	-- Monsters cannot enter a safehouse: put one that got inside back on the edge.
	local outX, outZ = SafehouseRules.pushOut(pos.X, pos.Z)
	if outX and outZ then
		m.model:PivotTo(CFrame.new(outX, pos.Y, outZ))
		m.waypoints = nil
		pos = m.root.Position
	end
	local look = m.root.CFrame.LookVector
	local monsterInfo = { pos = v3(pos), look = v3(look), stats = m.stats }

	-- Build per-player facts (sight raycast only for players inside sight range).
	local facts = {}
	for _, e in players do
		local close = (e.vec - pos).Magnitude <= m.stats.sightRange
		table.insert(facts, {
			id = e.id,
			pos = e.pos,
			-- A player inside a safehouse is not a valid target (not seen, not heard, never attacked).
			alive = e.alive and not SafehouseRules.protects(e.vec.X, e.vec.Z),
			downed = e.downed,
			hasLineOfSight = close and e.alive and hasLineOfSight(m, e) and not SafehouseRules.protects(e.vec.X, e.vec.Z),
			noise = noiseFor(e, now),
			entry = e,
		})
	end
	local picked = MonsterBrain.pickTarget(monsterInfo, facts)

	-- Mutant Hound: a player in a vehicle seat is preferred over a nearer one on foot.
	if m.id == "Wastes_MutantHound" then
		local cands, byId = {}, {}
		for _, f in facts do
			if f.alive and f.hasLineOfSight then
				table.insert(cands, { id = f.id, distance = (f.entry.vec - pos).Magnitude, seated = isSeated(f.entry) })
				byId[f.id] = f
			end
		end
		local choice = MonsterRoster.houndPickTarget(m.id, cands)
		if choice then
			picked = byId[choice.id]
		end
	end

	-- Stalker: hidden unless a player is close or it was just revealed.
	local wasHidden = false
	if m.id == "Wastes_Stalker" then
		local nearest = math.huge
		for _, e in players do
			if e.alive then
				nearest = math.min(nearest, (e.vec - pos).Magnitude)
			end
		end
		wasHidden = m.hidden == true
		setCloak(m, MonsterRoster.stalkerHidden(m.id, nearest, now, m.revealedUntil))
	end

	-- Keep tracking the current target even if not detected this tick.
	local tracked: any = picked
	local detected = picked ~= nil
	if tracked == nil and m.state.targetId ~= nil then
		for _, f in facts do
			if f.id == m.state.targetId then
				tracked = f
				break
			end
		end
	end

	local ctx = {
		pos = monsterInfo.pos,
		stats = m.stats,
		target = tracked,
		detected = detected,
		wanderPoint = v3(randomWanderPoint(m)),
		idleTime = AiConfig.IDLE_MIN + math.random() * (AiConfig.IDLE_MAX - AiConfig.IDLE_MIN),
		wanderTimeout = AiConfig.WANDER_TIMEOUT,
		reached = AiConfig.HOME_REACHED,
		hysteresis = AiConfig.ATTACK_HYSTERESIS,
	}
	local newState, action = MonsterBrain.step(m.state, ctx, now)
	local prevMode = m.state.mode
	m.state = newState

	-- Night buff (set by the spawner as attribute NightBuffed) scales speed and damage in Wastes.
	local phase = if m.model:GetAttribute("NightBuffed") == true then "night" else "day"
	local ps: any = MonsterRoster.phaseStats(m.id, phase)
	-- Warden phase 3 enrage (set by WardenService as model attributes).
	local enrageSpeed, enrageDamage = m.model:GetAttribute("EnrageSpeed"), m.model:GetAttribute("EnrageDamage")
	if type(enrageSpeed) == "number" and type(enrageDamage) == "number" then
		ps.chaseSpeed *= enrageSpeed
		ps.walkSpeed *= enrageSpeed
		ps.damage *= enrageDamage
	end
	if newState.mode == "Chase" or newState.mode == "Attack" then
		local speed = ps.chaseSpeed
		if m.id == "Wastes_MutantHound" and tracked and tracked.entry and isSeated(tracked.entry) then
			speed = MonsterRoster.houndChaseSpeed(m.id, true, phase) :: number
		end
		m.humanoid.WalkSpeed = speed
	else
		m.humanoid.WalkSpeed = ps.walkSpeed
	end
	if m.id == "Wastes_Howler" and prevMode ~= "Chase" and newState.mode == "Chase" and howlHandler then
		howlHandler(m.model, m.id)
	end
	-- Dead Zone Wraith: blink behind the target when it is far enough and the cooldown is over.
	if m.id == "DeadZone_Wraith" and newState.mode == "Chase" and tracked and tracked.entry then
		local spot = EliteRules.blink(m.id, { lastTeleportAt = m.lastTeleportAt }, v3(pos), v3(tracked.entry.vec), now)
		if spot then
			m.lastTeleportAt = now
			m.model:PivotTo(CFrame.new(fromTable(spot) + Vector3.new(0, 3, 0)))
			m.waypoints = nil
		end
	end
	if prevMode ~= newState.mode then
		m.model:SetAttribute("AiState", newState.mode)
		m.waypoints = nil
	end

	if action.kind == "MoveTo" then
		moveToward(m, fromTable(action.pos), now)
	elseif action.kind == "Stop" then
		stopMoving(m)
	elseif action.kind == "Attack" then
		stopMoving(m)
		if tracked and tracked.entry then
			local p: Player = tracked.entry.player
			if SafehouseRules.protects(tracked.entry.vec.X, tracked.entry.vec.Z) then
				return -- last guard: nothing attacks a player inside a safehouse
			end
			-- Re-check range server-side right at the hit.
			local flat = Vector3.new(tracked.entry.vec.X - pos.X, 0, tracked.entry.vec.Z - pos.Z).Magnitude
			if flat <= m.stats.attackRange * AiConfig.ATTACK_HYSTERESIS then
				if MonsterRoster.attackKind(m.id) == "ranged" then
					-- Needs a clear line; the spit uses roster projectile data (range/speed/acid).
					local plan = MonsterRoster.projectilePlan(m.id, v3(pos), tracked.entry.pos)
					if plan and hasLineOfSight(m, tracked.entry) then
						spitAt(m, tracked.entry, plan)
					end
				else
					local dmg = action.damage * (ps.damage / m.stats.attackDamage) * MonsterRoster.ambushMultiplier(m.id, wasHidden)
					local toPlayer: number? = nil
					if vehicleHitHandler and tracked.entry.character then
						toPlayer = vehicleHitHandler(tracked.entry.character, dmg, m.model.Name)
					end
					HealthService.damage(p, if toPlayer ~= nil then toPlayer else dmg, m.model.Name)
					if m.id == "Wastes_Stalker" then
						m.revealedUntil = MonsterRoster.revealUntil(m.id, now)
					end
					local kb = MonsterRoster.knockbackVelocity(m.id, v3(pos), tracked.entry.pos)
					local hrp = tracked.entry.character:FindFirstChild("HumanoidRootPart")
					if kb and hrp and hrp:IsA("BasePart") then
						-- Impulse scaled by mass so the push is the same for every rig.
						hrp:ApplyImpulse(fromTable(kb) * hrp.AssemblyMass)
					end
				end
			end
		end
	end
end

-- Spitter: acid glob flies to where the target stood, damages on arrival if still near, leaves a DoT puddle.
local function spitAt(m: Monster, entry: any, plan: any)
	local origin = m.root.Position + Vector3.new(0, 2, 0)
	local landing: Vector3 = entry.vec
	local ball = Instance.new("Part")
	ball.Name = "AcidGlob"
	ball.Shape = Enum.PartType.Ball
	ball.Size = Vector3.new(1, 1, 1)
	ball.Color = Color3.fromRGB(110, 220, 60)
	ball.Material = Enum.Material.Neon
	ball.Anchored = true
	ball.CanCollide = false
	ball.Position = origin
	ball.Parent = Workspace
	local sp = (RosterConfig :: any)[m.id].special
	local flight = math.max(plan.flightTime, 0.05)
	TweenService:Create(ball, TweenInfo.new(flight, Enum.EasingStyle.Linear), { Position = landing }):Play()
	task.delay(flight, function()
		ball:Destroy()
		local p: Player = entry.player
		local ch = p.Character
		local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
		if
			hrp
			and hrp:IsA("BasePart")
			and SafehouseRules.areaDamageAllowed(hrp.Position.X, hrp.Position.Z, landing.X, landing.Z, sp.puddleRadius)
		then
			HealthService.damage(p, plan.damage, m.model.Name)
		end
		local puddle = Instance.new("Part")
		puddle.Name = "AcidPuddle"
		puddle.Shape = Enum.PartType.Cylinder
		puddle.Size = Vector3.new(0.2, sp.puddleRadius * 2, sp.puddleRadius * 2)
		puddle.CFrame = CFrame.new(landing) * CFrame.Angles(0, 0, math.pi / 2)
		puddle.Color = Color3.fromRGB(110, 220, 60)
		puddle.Transparency = 0.4
		puddle.Anchored = true
		puddle.CanCollide = false
		puddle.Parent = Workspace
		task.spawn(function()
			local t = 0
			while t < sp.puddleDuration and puddle.Parent do
				task.wait(1)
				t += 1
				for _, pl in Players:GetPlayers() do
					local c = pl.Character
					local r = c and c:FindFirstChild("HumanoidRootPart")
					local h = c and c:FindFirstChildOfClass("Humanoid")
					if
						r
						and r:IsA("BasePart")
						and h
						and h.Health > 0
						and SafehouseRules.areaDamageAllowed(r.Position.X, r.Position.Z, landing.X, landing.Z, sp.puddleRadius)
					then
						HealthService.damage(pl, sp.puddleDps, m.model.Name)
					end
				end
			end
			puddle:Destroy()
		end)
	end)
end

local function frameUpdate()
	frame += 1
	local now = os.clock()
	for i = #noises, 1, -1 do
		if noises[i].expires < now then
			table.remove(noises, i)
		end
	end
	local count = #monsters
	if count == 0 then
		return
	end
	-- Throttle by distance (PerformanceConfig.AI_TIERS): near monsters update often, far ones rarely, and monsters
	-- beyond the last tier are dormant. A per-frame budget keeps a crowd from spiking one frame.
	local positions = {}
	for _, p in Players:GetPlayers() do
		local ch = p.Character
		local hum = ch and ch:FindFirstChildOfClass("Humanoid")
		local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
		if hum and hum.Health > 0 and hrp and hrp:IsA("BasePart") then
			table.insert(positions, hrp.Position)
		end
	end
	local batch: { Monster } = {}
	local dormant: { Monster } = {}
	for i = 1, count do
		local m = monsters[i]
		local nearest = math.huge
		for _, pp in positions do
			nearest = math.min(nearest, (m.root.Position - pp).Magnitude)
		end
		if PerfRules.aiPeriod(nearest) == nil then
			if m.active then
				table.insert(dormant, m)
			end
		elseif PerfRules.aiDue(nearest, i, frame) and #batch < PerfConfig.AI_MAX_UPDATES_PER_FRAME then
			table.insert(batch, m)
		end
	end
	for _, m in dormant do
		m.active = false -- dormant: stop moving, no AI cost
		stopMoving(m)
	end
	if #batch == 0 then
		return
	end
	pathsUsed = 0
	local players = collectPlayers()
	-- `batch` is a snapshot: updating may unregister (shifts indices).
	for _, m in batch do
		if byModel[m.model] == nil then
			continue
		end
		if m.humanoid.Health <= 0 or m.root.Parent == nil then
			MonsterAiService.unregister(m.model)
			continue
		end
		m.active = true
		updateMonster(m, players, now)
	end
end

function MonsterAiService.start()
	if started then
		return
	end
	started = true
	local step = 1 / PerfConfig.AI_SCHEDULER_HZ
	RunService.Heartbeat:Connect(function(dt)
		accumulator += dt
		if accumulator < step then
			return
		end
		accumulator = math.min(accumulator - step, step) -- no catch-up bursts
		frameUpdate()
	end)
	-- Monsters tagged "Monster" with a MonsterId attribute register themselves.
	local function onTagged(inst: Instance)
		local id = inst:GetAttribute("MonsterId")
		if inst:IsA("Model") and type(id) == "string" then
			MonsterAiService.register(inst, id)
		end
	end
	CollectionService:GetInstanceAddedSignal("Monster"):Connect(onTagged)
	for _, inst in CollectionService:GetTagged("Monster") do
		onTagged(inst)
	end
end

return MonsterAiService
