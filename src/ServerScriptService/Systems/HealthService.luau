--!strict
-- Server-authoritative health, armour, healing, downed/revive, checkpoints and respawn.
-- Damage is intercepted at Humanoid.HealthChanged: any health drop is re-run through
-- HealthMath.applyDamage so armour absorbs first. Maths live in Shared/HealthMath.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Remotes = require(ReplicatedStorage.Remotes)
local Config = require(ReplicatedStorage.Configs.Health.HealthConfig)
local MovementConfig = require(ReplicatedStorage.Configs.Movement.MovementConfig)
local HealthMath = require(ReplicatedStorage.Shared.HealthMath)
local SafehouseRules = require(ReplicatedStorage.Shared.SafehouseRules)
-- No require cycle: neither InventoryService nor RemoteGuard requires HealthService.
local InventoryService = require(script.Parent.InventoryService)
local RemoteGuard = require(script.Parent.RemoteGuard)
local GuardRules = require(ReplicatedStorage.Shared.RemoteGuardRules)

local DOWNED = Config.DOWNED

type State = {
	humanoid: Humanoid,
	lastHealth: number,
	downed: boolean,
	healToken: number, -- bumped to cancel an in-progress heal
	healing: string?, -- item name while a heal is in progress
	nextHealAt: number, -- os.clock() before which no new heal may start
	downToken: number,
	adjusting: boolean, -- true while we write Humanoid.Health ourselves
	lastRequestAt: number, -- rate limit
	reviveToken: number,
}

local states: { [Player]: State } = {}
local started = false

local HealthService = {}

local function isAlive(player: Player): boolean
	local s = states[player]
	return s ~= nil and s.humanoid.Health > 0 and s.humanoid.Parent ~= nil
end

local function getArmour(player: Player): number
	local a = player:GetAttribute("Armour")
	return if type(a) == "number" then a else 0
end

local function setArmour(player: Player, value: number)
	player:SetAttribute("Armour", math.clamp(value, 0, Config.MAX_ARMOUR))
	local s = states[player]
	if s then
		Remotes.HealthChanged:FireClient(player, s.humanoid.Health, math.clamp(value, 0, Config.MAX_ARMOUR))
	end
end

local function cancelHeal(player: Player, state: State, reason: string)
	if state.healing == nil then
		return
	end
	state.healToken += 1
	state.healing = nil
	player:SetAttribute("Healing", nil)
	Remotes.HealingCancelled:FireClient(player, reason)
end

local function countHelpers(except: Player): number
	local n = 0
	for other, s in states do
		if other ~= except and not s.downed and s.humanoid.Health > 0 then
			n += 1
		end
	end
	return n
end

local function setDowned(player: Player, state: State, downed: boolean)
	state.downed = downed
	state.downToken += 1
	player:SetAttribute("Downed", downed)
	Remotes.PlayerDowned:FireAllClients(player.UserId, downed)
	local char = state.humanoid.Parent
	local root = if char then char:FindFirstChild("HumanoidRootPart") else nil
	if root then
		local prompt = root:FindFirstChild("RevivePrompt")
		if downed and not prompt then
			local p = Instance.new("ProximityPrompt")
			p.Name = "RevivePrompt"
			p.ActionText = "Revive"
			p.ObjectText = player.DisplayName
			p.HoldDuration = DOWNED.REVIVE_SECONDS
			p.MaxActivationDistance = DOWNED.REVIVE_RANGE
			p.RequiresLineOfSight = false
			p.Triggered:Connect(function(rescuer: Player)
				if rescuer ~= player then
					HealthService.revive(player, rescuer)
				end
			end)
			p.Parent = root
		elseif not downed and prompt then
			prompt:Destroy()
		end
	end
	state.humanoid.WalkSpeed = if downed then DOWNED.DOWNED_WALK_SPEED else MovementConfig.WALK_SPEED
end

local function goDowned(player: Player, state: State)
	cancelHeal(player, state, "downed")
	state.adjusting = true
	state.humanoid.Health = DOWNED.DOWNED_HEALTH
	state.adjusting = false
	state.lastHealth = DOWNED.DOWNED_HEALTH
	setDowned(player, state, true)
	local token = state.downToken
	task.delay(DOWNED.BLEEDOUT_SECONDS, function()
		if states[player] == state and state.downed and state.downToken == token then
			setDowned(player, state, false)
			state.humanoid.Health = 0 -- bled out
		end
	end)
end

-- Revives a downed player. Returns true if it happened.
function HealthService.revive(target: Player, rescuer: Player?): boolean
	local state = states[target]
	if not state or not state.downed or state.humanoid.Health <= 0 then
		return false
	end
	if rescuer then
		local rs = states[rescuer]
		if not rs or rs.downed or rs.humanoid.Health <= 0 then
			return false
		end
		local a = rs.humanoid.RootPart
		local b = state.humanoid.RootPart
		if not a or not b or (a.Position - b.Position).Magnitude > DOWNED.REVIVE_RANGE + 4 then
			return false
		end
	end
	setDowned(target, state, false)
	state.adjusting = true
	state.humanoid.Health = math.min(DOWNED.REVIVE_HEALTH, Config.MAX_HEALTH)
	state.adjusting = false
	state.lastHealth = state.humanoid.Health
	return true
end

-- Server API for weapons/monsters: damage a player through armour.
-- `source` is a label for the damage origin (e.g. "Zombie"), stored in LastDamageSource.
function HealthService.damage(player: Player, amount: number, source: string?)
	local state = states[player]
	if state and isAlive(player) and amount == amount and amount > 0 then
		player:SetAttribute("LastDamageSource", source or "Unknown")
		state.humanoid:TakeDamage(amount)
	end
end

function HealthService.addArmour(player: Player, amount: number)
	setArmour(player, HealthMath.addArmour(getArmour(player), Config.MAX_ARMOUR, amount))
end

-- Loot hands out healing items as a count attribute "Item_<Name>" (whitelisted by HealthConfig.HEALING_ITEMS).
-- useHealingItem checks it (InventoryService.countOf) and consumes one on completion; this is the single place that writes it.
function HealthService.addHealingItem(player: Player, itemName: string, qty: number): boolean
	if Config.HEALING_ITEMS[itemName] == nil or qty <= 0 then
		return false
	end
	local key = "Item_" .. itemName
	local current = player:GetAttribute(key)
	player:SetAttribute(key, (if type(current) == "number" then current else 0) + qty)
	return true
end

local function onHealthChanged(player: Player, state: State, newHealth: number)
	if state.adjusting then
		return
	end
	local old = state.lastHealth
	if newHealth < old then
		-- Damage: re-route through armour.
		local dmg = old - newHealth
		local h, a = HealthMath.applyDamage(old, getArmour(player), dmg)
		setArmour(player, a)
		cancelHeal(player, state, "damaged")
		if h ~= newHealth then
			state.adjusting = true
			state.humanoid.Health = h
			state.adjusting = false
		end
		newHealth = h
		if
			DOWNED.ENABLED
			and HealthMath.shouldGoDowned(h, countHelpers(player), state.downed)
		then
			goDowned(player, state)
			return
		end
	end
	state.lastHealth = newHealth
	Remotes.HealthChanged:FireClient(player, newHealth, getArmour(player))
end

local function cpName(part: Instance): string
	local n = part:GetAttribute("CheckpointName")
	return if type(n) == "string" then n else part.Name
end

local function lookupRespawnPoints(): { [string]: Vector3 }
	local points: { [string]: Vector3 } = {}
	for _, inst in CollectionService:GetTagged(Config.CHECKPOINT_TAG) do
		if inst:IsA("BasePart") then
			points[cpName(inst)] = inst.Position
		end
	end
	local map = Workspace:FindFirstChild("Map")
	local spawn = if map then map:FindFirstChild(Config.FALLBACK_SPAWN) else nil
	if spawn and spawn:IsA("BasePart") then
		points.DowntownSpawn = spawn.Position
	end
	return points
end

local function placeAtRespawn(player: Player, character: Model)
	-- Last unlocked safehouse (SafehouseRules), else DowntownSpawn. SafehouseService sets the two attributes.
	local unlocked = SafehouseRules.parse(player:GetAttribute("SafehouseUnlocked"))
	local name = SafehouseRules.respawnName(unlocked, player:GetAttribute("LastCheckpoint"))
	local point = HealthMath.pickRespawnPoint(lookupRespawnPoints(), name)
	if point then
		character:PivotTo(CFrame.new(point + Vector3.new(0, 4, 0)))
	end
end

local function onCharacter(player: Player, character: Model)
	local humanoid = character:WaitForChild("Humanoid", 10) :: Humanoid?
	if not humanoid then
		return
	end
	local state: State = {
		humanoid = humanoid,
		lastHealth = Config.MAX_HEALTH,
		downed = false,
		healToken = 0,
		healing = nil,
		nextHealAt = 0,
		downToken = 0,
		adjusting = false,
		lastRequestAt = 0,
		reviveToken = 0,
	}
	states[player] = state
	humanoid.MaxHealth = Config.MAX_HEALTH
	humanoid.Health = Config.MAX_HEALTH
	state.lastHealth = Config.MAX_HEALTH
	setArmour(player, 0) -- armour is worn gear, lost on death; loot is kept (see README)
	player:SetAttribute("Downed", false)
	player:SetAttribute("Healing", nil)

	humanoid.HealthChanged:Connect(function(h)
		onHealthChanged(player, state, h)
	end)
	humanoid.Died:Connect(function()
		cancelHeal(player, state, "died")
		state.downToken += 1
		player:SetAttribute("Downed", false)
	end)

	if character:WaitForChild("HumanoidRootPart", 10) then
		placeAtRespawn(player, character)
	end
end

-- Starts a timed heal. Returns true if it started. Validates everything.
function HealthService.useHealingItem(player: Player, itemName: any): boolean
	if type(itemName) ~= "string" then
		return false
	end
	local item = Config.HEALING_ITEMS[itemName] -- whitelist
	local state = states[player]
	if not item or not state or not isAlive(player) or state.downed then
		return false
	end
	if state.healing ~= nil or os.clock() < state.nextHealAt then
		return false -- busy or on cooldown
	end
	if state.humanoid.Health >= Config.MAX_HEALTH then
		return false
	end
	if InventoryService.countOf(player, itemName) < 1 then
		return false -- none in the backpack
	end
	state.healToken += 1
	local token = state.healToken
	state.healing = itemName
	player:SetAttribute("Healing", itemName)
	Remotes.HealingStarted:FireClient(player, itemName, item.useTime)
	task.delay(item.useTime, function()
		if states[player] ~= state or state.healToken ~= token or state.healing ~= itemName then
			return -- cancelled by damage, death or respawn
		end
		state.healing = nil
		state.nextHealAt = os.clock() + Config.HEAL_COOLDOWN
		player:SetAttribute("Healing", nil)
		if state.humanoid.Health <= 0 or state.downed then
			return
		end
		if InventoryService.consume(player, itemName, 1) < 1 then
			return -- item was dropped or traded during the heal: no effect
		end
		local newHealth = HealthMath.heal(state.humanoid.Health, Config.MAX_HEALTH, item.heal)
		state.adjusting = true
		state.humanoid.Health = newHealth
		state.adjusting = false
		state.lastHealth = newHealth
		Remotes.HealingFinished:FireClient(player, itemName)
		Remotes.HealthChanged:FireClient(player, newHealth, getArmour(player))
	end)
	return true
end

local function rateLimited(player: Player): boolean
	local state = states[player]
	if not state then
		return true
	end
	local now = os.clock()
	if now - state.lastRequestAt < Config.REQUEST_MIN_INTERVAL then
		return true
	end
	state.lastRequestAt = now
	return false
end

-- Client asks to revive `target`; the server runs the hold timer and re-checks range.
local function onReviveRequest(player: Player, target: any)
	if typeof(target) ~= "Instance" or not target:IsA("Player") or target == player then
		return
	end
	if rateLimited(player) then
		return
	end
	local ts, rs = states[target], states[player]
	if not ts or not rs or not ts.downed or rs.downed or not isAlive(player) then
		return
	end
	rs.reviveToken += 1
	local token = rs.reviveToken
	task.delay(DOWNED.REVIVE_SECONDS, function()
		if states[player] == rs and rs.reviveToken == token and states[target] == ts then
			HealthService.revive(target, player)
		end
	end)
end

-- Safe to call more than once.
function HealthService.start()
	if started then
		return
	end
	started = true

	Players.RespawnTime = Config.RESPAWN_DELAY

	local function onPlayer(player: Player)
		player.CharacterAdded:Connect(function(char)
			onCharacter(player, char)
		end)
		if player.Character then
			task.spawn(onCharacter, player, player.Character)
		end
	end
	Players.PlayerAdded:Connect(onPlayer)
	for _, p in Players:GetPlayers() do
		onPlayer(p)
	end
	Players.PlayerRemoving:Connect(function(player)
		states[player] = nil
	end)

	RemoteGuard.connect(Remotes.UseHealingItem, { GuardRules.isString(32) }, function(player: Player, itemName: any)
		if not rateLimited(player) then
			HealthService.useHealingItem(player, itemName)
		end
	end)
	RemoteGuard.connect(Remotes.ReviveRequest, { RemoteGuard.isPlayer }, onReviveRequest, {
		target = function(_: Player, args: { any }): Vector3?
			local target = args[1] :: Player
			return RemoteGuard.modelPosition(target.Character)
		end,
	})
end

return HealthService
