--!strict
-- The Warden boss at the Gate (id Gate_Warden). Rules live in Shared/Warden (pure); this file does the Roblox side:
-- spawning, hp/plates sync, phase changes, summons, enrage, BossState / GameWon remotes and the gate opening.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local Remotes = require(ReplicatedStorage.Remotes)
local Cfg = require(ReplicatedStorage.Configs.Monsters.WardenConfig)
local ScrapService = require(script.Parent.ScrapService)
local Balance = require(ReplicatedStorage.Configs.Monsters.CombatBalanceConfig)
local Warden = require(ReplicatedStorage.Shared.Warden)
local ZoneMap = require(ReplicatedStorage.Shared.ZoneMap)
local MonsterAiService = require(script.Parent.MonsterAiService)
local SaveService = require(script.Parent.SaveService)
local MonsterSpawnerService = require(script.Parent.MonsterSpawnerService)

local BROADCAST_INTERVAL = 0.25
local RESET_AFTER = Cfg.RESET_AFTER

type Fight = {
	model: Model,
	hum: Humanoid,
	state: { hp: number, maxHp: number, plates: number },
	maxPlates: number,
	started: boolean,
	phase: number,
	lastSummonAt: number?,
	summons: { Model },
	emptySince: number?,
	won: boolean,
}

local fight: Fight? = nil
local started = false
local acc = 0

local WardenService = {}

local function arenaCenter(): Vector3
	return Vector3.new(Cfg.ARENA_CENTER_X, 5, 0)
end

local function rootPos(player: Player): Vector3?
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if hum and hum.Health > 0 and root and root:IsA("BasePart") then
		return root.Position
	end
	return nil
end

local function fighters(): { Player }
	local list: { Player } = {}
	local c = arenaCenter()
	for _, p in Players:GetPlayers() do
		local pos = rootPos(p)
		if pos and (Vector3.new(pos.X, 0, pos.Z) - Vector3.new(c.X, 0, c.Z)).Magnitude <= Cfg.TRIGGER_RADIUS then
			table.insert(list, p)
		end
	end
	return list
end

-- Block rig used when ServerStorage/MonsterTemplates/Warden is missing.
local function makeModel(): Model
	local templates = ServerStorage:FindFirstChild("MonsterTemplates")
	local template = templates and templates:FindFirstChild("Warden")
	if template and template:IsA("Model") then
		return template:Clone()
	end
	local model = Instance.new("Model")
	model.Name = Cfg.ID
	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.Size = Vector3.new(9, 16, 6)
	root.Color = Color3.fromRGB(110, 20, 20)
	root.Parent = model
	local head = Instance.new("Part")
	head.Name = "Head"
	head.Size = Vector3.new(5, 5, 5)
	head.Color = Color3.fromRGB(150, 30, 30)
	head.CFrame = root.CFrame * CFrame.new(0, 10.5, 0)
	head.Parent = model
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = root
	weld.Part1 = head
	weld.Parent = root
	local hum = Instance.new("Humanoid")
	hum.RigType = Enum.HumanoidRigType.R15
	hum.HipHeight = 8
	hum.Parent = model
	model.PrimaryPart = root
	return model
end

local function setGate(open: boolean)
	local map = Workspace:FindFirstChild("Map")
	local gate = map and map:FindFirstChild("Gate")
	local door = gate and gate:FindFirstChild("GateDoor")
	if door and door:IsA("BasePart") then
		door.CanCollide = not open
		door.Transparency = if open then 0.8 else 0
	end
end

local function setBarriers(closed: boolean)
	local map = Workspace:FindFirstChild("Map")
	local arena = map and map:FindFirstChild("GateArena")
	local folder = arena and arena:FindFirstChild("EntryBarriers")
	if folder then
		for _, b in folder:GetChildren() do
			if b:IsA("BasePart") then
				b.CanCollide = closed
				b.Transparency = if closed then 0.3 else 0.9
			end
		end
	end
end

local function broadcast(f: Fight, active: boolean)
	Remotes.BossState:FireAllClients({
		active = active,
		name = Cfg.DISPLAY_NAME,
		hp = f.state.hp,
		maxHp = f.state.maxHp,
		plates = f.state.plates,
		plateHp = f.state.plates,
		shown = active,
		maxPlates = f.maxPlates,
		phase = f.phase,
	})
end

local function syncHumanoid(f: Fight)
	f.hum.MaxHealth = f.state.maxHp
	f.hum.Health = f.state.hp
	f.model:SetAttribute("PlateHp", f.state.plates)
	f.model:SetAttribute("WardenPhase", f.phase)
end

local function clearSummons(f: Fight)
	for _, m in f.summons do
		if m.Parent then
			MonsterAiService.unregister(m)
			m:Destroy()
		end
	end
	f.summons = {}
end

local function spawnBoss(): Fight?
	local model = makeModel()
	model:PivotTo(CFrame.new(arenaCenter() + Vector3.new(Cfg.ARENA_RADIUS * 0.5, 8, 0)) * CFrame.Angles(0, math.rad(-90), 0))
	model.Parent = Workspace
	if not MonsterAiService.register(model, Cfg.ID) then
		model:Destroy()
		return nil
	end
	local hum = model:FindFirstChildOfClass("Humanoid") :: Humanoid
	local maxHp = Warden.scaledHp(1)
	local f: Fight = {
		model = model,
		hum = hum,
		state = { hp = maxHp, maxHp = maxHp, plates = Warden.platePool(1) },
		maxPlates = Warden.platePool(1),
		started = false,
		phase = 1,
		lastSummonAt = nil,
		summons = {},
		emptySince = nil,
		won = false,
	}
	model:SetAttribute("MonsterId", Cfg.ID)
	syncHumanoid(f)
	hum.Died:Connect(function()
		WardenService._onDeath(f)
	end)
	return f
end

-- Fight starts when the first player enters the arena; hp and plates are scaled by how many are there then.
local function beginFight(f: Fight, n: number)
	f.started = true
	setBarriers(true)
	f.state.maxHp = Warden.scaledHp(n)
	f.state.hp = f.state.maxHp
	f.maxPlates = Warden.platePool(n)
	f.state.plates = f.maxPlates
	syncHumanoid(f)
end

local function resetFight(f: Fight)
	clearSummons(f)
	f.started = false
	f.phase = 1
	f.lastSummonAt = nil
	f.emptySince = nil
	f.state.maxHp = Warden.scaledHp(1)
	f.state.hp = f.state.maxHp
	f.maxPlates = Warden.platePool(1)
	f.state.plates = f.maxPlates
	f.model:SetAttribute("EnrageSpeed", nil)
	f.model:SetAttribute("EnrageDamage", nil)
	syncHumanoid(f)
	f.model:PivotTo(CFrame.new(arenaCenter() + Vector3.new(Cfg.ARENA_RADIUS * 0.5, 8, 0)))
	setBarriers(false)
	Remotes.BossState:FireAllClients({ active = false, shown = false })
end

function WardenService._onDeath(f: Fight)
	if f.won then
		return
	end
	f.won = true
	f.state.hp = 0
	ScrapService.payBoss(f.model) -- split by damage share
	f.phase = 3
	clearSummons(f)
	broadcast(f, false)
	setBarriers(false)
	setGate(true)
	Workspace:SetAttribute("WardenDefeated", true)
	Remotes.GameWon:FireAllClients("WardenDefeated")
	task.delay(5, function()
		if f.model.Parent then
			f.model:Destroy()
		end
	end)
end

local function onPhaseChange(f: Fight, phase: number)
	f.phase = phase
	f.model:SetAttribute("WardenPhase", phase)
	if phase == 3 then
		local e = Warden.enrageStats(3, { damage = 1, speed = 1 })
		f.model:SetAttribute("EnrageDamage", e.damage)
		f.model:SetAttribute("EnrageSpeed", e.speed)
	end
end

local function summonStep(f: Fight, group: { Player }, now: number)
	local live: { Model } = {}
	for _, m in f.summons do
		local h = m.Parent and m:FindFirstChildOfClass("Humanoid")
		if h and h.Health > 0 then
			table.insert(live, m)
		end
	end
	f.summons = live
	local owner = group[1]
	if not owner then
		return
	end
	local serverCount, perPlayer = MonsterSpawnerService.getCounts()
	local plan = Warden.summonPlan(
		f.phase,
		{ lastAt = f.lastSummonAt, live = #live },
		{ perPlayer = perPlayer[owner] or 0, server = serverCount },
		now,
		function(n: number)
			return math.random(n)
		end
	)
	if #plan == 0 then
		return
	end
	f.lastSummonAt = now
	local root = f.model.PrimaryPart
	if not root then
		return
	end
	for _, id in plan do
		local angle = math.random() * math.pi * 2
		local spot = root.Position + Vector3.new(math.cos(angle) * Cfg.SUMMON_RADIUS, 0, math.sin(angle) * Cfg.SUMMON_RADIUS)
		local hit = Workspace:Raycast(spot + Vector3.new(0, 60, 0), Vector3.new(0, -200, 0))
		if hit then
			local m = MonsterSpawnerService.spawnAt(owner, "DeadZone", id, 12, hit.Position + Vector3.new(0, 3, 0))
			if m then
				m:SetAttribute("SummonedBy", Cfg.ID)
				table.insert(f.summons, m)
			end
		end
	end
end

-- False in vertical-slice mode, where Main never starts the Warden. WeaponService checks this before every call.
function WardenService.isStarted(): boolean
	return started
end

function WardenService.isWarden(model: Instance): boolean
	return fight ~= nil and fight.model == model
end

-- Applies a hit (already night-scaled raw amount) through Shared/Warden. Returns hp damage dealt.
function WardenService.hit(model: Model, rawDamage: number, weaponConfig: any): number
	local f = fight
	if not f or f.model ~= model or f.won then
		return 0
	end
	if not f.started then
		return 0 -- dormant until a player enters the arena; stops sniping it from outside
	end
	local dealt = Warden.applyHit(rawDamage, weaponConfig, f.state)
	f.hum.Health = f.state.hp
	model:SetAttribute("PlateHp", f.state.plates)
	local phase = Warden.phaseFor(f.state.hp, f.state.maxHp)
	if phase ~= f.phase and f.state.hp > 0 then
		onPhaseChange(f, phase)
	end
	if Warden.isVictory(f.state.hp) then
		f.hum.Health = 0
	end
	return dealt
end

function WardenService.getPhase(): number?
	return if fight then fight.phase else nil
end

local function step(dt: number)
	local f = fight
	if not f or f.won then
		return
	end
	acc += dt
	if acc < BROADCAST_INTERVAL then
		return
	end
	acc = 0
	local now = os.clock()
	local group = fighters()
	if not f.started then
		if #group > 0 then
			beginFight(f, #group)
		else
			return
		end
	end
	if #group == 0 then
		f.emptySince = f.emptySince or now
		if now - f.emptySince >= RESET_AFTER then
			resetFight(f)
		end
		return
	end
	f.emptySince = nil
	summonStep(f, group, now)
	broadcast(f, true)
end

-- Players who touch the open gate after the Warden falls escape the city.
local function hookGate()
	local map = Workspace:FindFirstChild("Map")
	local gate = map and map:FindFirstChild("Gate")
	local trigger = gate and gate:FindFirstChild("GateTrigger")
	if not trigger or not trigger:IsA("BasePart") then
		return
	end
	local escaped: { [Player]: boolean } = {}
	trigger.Touched:Connect(function(other: BasePart)
		local p = Players:GetPlayerFromCharacter(other.Parent)
		if p and Workspace:GetAttribute("WardenDefeated") == true and not escaped[p] then
			escaped[p] = true
			p:SetAttribute("Escaped", true)
			SaveService.addStat(p, "escapes", 1)
			Remotes.GameWon:FireClient(p, "Escaped")
		end
	end)
end

function WardenService.start()
	if started then
		return
	end
	started = true
	assert((Balance.MONSTERS :: any)[Cfg.ID] ~= nil, "Gate_Warden missing from CombatBalanceConfig")
	fight = spawnBoss()
	hookGate()
	RunService.Heartbeat:Connect(step)
	if ZoneMap.GATE_WIDTH > 0 then
		setGate(false)
	end
end

return WardenService
