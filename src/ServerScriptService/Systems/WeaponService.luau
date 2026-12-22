--!strict
-- Server-authoritative weapons. The client only reports a shot (weapon id, aim point, claimed target).
-- Flow: ownership/ammo/cooldown (WeaponState) -> HitValidator -> the server's own raycast/overlap
-- -> WeaponDamage.compute -> HealthService.damage (players) or Humanoid:TakeDamage (NPCs).
-- Guns and melee share this one path.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage.Remotes)
local HitValidator = require(ReplicatedStorage.Shared.HitValidator)
local WeaponDamage = require(ReplicatedStorage.Shared.WeaponDamage)
local WeaponConfigs = require(ReplicatedStorage.Shared.WeaponConfigs)
local MonsterDamage = require(ReplicatedStorage.Shared.MonsterDamage)
local EliteRules = require(ReplicatedStorage.Shared.EliteRules)
local CombatBalanceConfig = require(ReplicatedStorage.Configs.Monsters.CombatBalanceConfig)
local WeaponSplash = require(ReplicatedStorage.Shared.WeaponSplash)
local SuperWeaponMath = require(ReplicatedStorage.Shared.SuperWeaponMath)
local SuperWeaponService = require(script.Parent.SuperWeaponService)
local SaveService = require(script.Parent.SaveService)
local ScrapService = require(script.Parent.ScrapService)
local WardenConfig = require(ReplicatedStorage.Configs.Monsters.WardenConfig)
local WeaponState = require(ReplicatedStorage.Shared.WeaponState)
local AmmoTypes = require(ReplicatedStorage.Shared.AmmoTypes)
local InventoryService = require(script.Parent.InventoryService)
local HealthService = require(script.Parent.HealthService)
local MonsterAiService = require(script.Parent.MonsterAiService)
local MonsterAiConfig = require(ReplicatedStorage.Configs.Monsters.MonsterAiConfig)
local WardenService = require(script.Parent.WardenService)
local RemoteGuard = require(script.Parent.RemoteGuard)
local GuardRules = require(ReplicatedStorage.Shared.RemoteGuardRules)

-- Slice guard: in vertical-slice mode Main never starts WardenService / SuperWeaponService, so these are no-ops
-- (not a Warden, no hit, no boss damage record) instead of touching services that were never set up.
local function isWardenTarget(model: Instance): boolean
	return WardenService.isStarted() and WardenService.isWarden(model)
end

local function wardenHit(model: Model, amount: number, config: any): number
	if not WardenService.isStarted() then
		return 0
	end
	return WardenService.hit(model, amount, config)
end

local function recordBossDamage(model: Model, player: Player, amount: number)
	if model:GetAttribute("MonsterId") == WardenConfig.ID then
		ScrapService.noteBossDamage(model, player, amount) -- Warden Scrap is split by damage share on death
	end
	if SuperWeaponService.isStarted() then
		SuperWeaponService.recordDamage(model, player, amount)
	end
end
local CarMath = require(ReplicatedStorage.Shared.CarMath)

local RAY_SLACK = 3 -- studs added to the server ray
local TARGET_RADIUS = 3 -- studs, body size used by the cone check
local MAX_AIM_DISTANCE = 2000
local MAX_ORIGIN_OFFSET = 5 -- studs a client ray origin may differ from the head

local states: { [Player]: { [string]: WeaponState.State } } = {}
local started = false

local WeaponService = {}

local function getState(player: Player, config: any): WeaponState.State
	local perPlayer = states[player]
	if not perPlayer then
		perPlayer = {}
		states[player] = perPlayer
	end
	local st = perPlayer[config.id]
	if not st then
		-- A newly picked-up gun starts with one full magazine (so guns whose ammo is scarce, e.g. RailSlugs or
		-- EnergyCells, still work); the spare rounds are NOT created here, they come only from carried ammo (reload).
		-- The state is kept for the whole session (cleared on PlayerRemoving only), so dropping, re-equipping or
		-- respawning never refills the magazine.
		st = WeaponState.new(config, 0)
		perPlayer[config.id] = st
	end
	return st
end

local function toVec(v: Vector3): HitValidator.Vec
	return { x = v.X, y = v.Y, z = v.Z }
end

local function isFiniteVector(v: any): boolean
	return typeof(v) == "Vector3"
		and v.X == v.X
		and v.Y == v.Y
		and v.Z == v.Z
		and v.Magnitude < MAX_AIM_DISTANCE * 4
end

local function getHumanoid(model: Instance?): Humanoid?
	return if model then model:FindFirstChildOfClass("Humanoid") else nil
end

local function isAlive(character: Model?): boolean
	local hum = getHumanoid(character)
	return hum ~= nil and hum.Health > 0 and character ~= nil and character:FindFirstChild("HumanoidRootPart") ~= nil
end

-- The player must hold a Tool whose WeaponId attribute matches.
local function holdsWeapon(character: Model, weaponId: string): boolean
	local tool = character:FindFirstChildOfClass("Tool")
	return tool ~= nil and tool:GetAttribute("WeaponId") == weaponId
end

local function spreadDirection(dir: Vector3, maxDeg: number): Vector3
	local angle = math.rad(maxDeg) * math.sqrt(math.random())
	local roll = math.random() * math.pi * 2
	local cf = CFrame.lookAt(Vector3.zero, dir)
	return (cf * CFrame.Angles(0, 0, roll) * CFrame.Angles(angle, 0, 0)).LookVector
end

-- The carried ammo stacks are the only reserve. nil = this weapon uses no ammo (melee / "None").
local function ammoIdOf(config: any): string?
	local id = AmmoTypes.forClass(config.class)
	if id == nil or id == "None" or config.class == "Melee" then
		return nil
	end
	return id
end

local function carriedOf(player: Player, config: any): number
	local id = ammoIdOf(config)
	return if id then InventoryService.countOf(player, id) else 0
end

local function sendAmmo(player: Player, weaponId: string, st: WeaponState.State)
	st.reserve = carriedOf(player, st.config)
	Remotes.AmmoChanged:FireClient(player, weaponId, st.ammo, st.reserve, st.reloading)
end

-- One server ray at the target. Returns (hit, distance, headshot).
local function rayHits(origin: Vector3, dir: Vector3, reach: number, params: RaycastParams, target: Model)
	local result = workspace:Raycast(origin, dir.Unit * reach, params)
	if result and result.Instance:IsDescendantOf(target) then
		return true, (result.Position - origin).Magnitude, result.Instance.Name == "Head"
	end
	return false, 0, false
end

-- Melee: a short ray first, then a sphere overlap in front of the swing.
local function meleeHits(origin: Vector3, dir: Vector3, config: any, params: RaycastParams, target: Model)
	local hit, dist, head = rayHits(origin, dir, config.range + RAY_SLACK, params, target)
	if hit then
		return true, dist, head
	end
	local radius = config.range * 0.5 + 1
	local center = origin + dir.Unit * (config.range * 0.5)
	local overlap = OverlapParams.new()
	overlap.FilterType = params.FilterType
	overlap.FilterDescendantsInstances = params.FilterDescendantsInstances
	for _, part in workspace:GetPartBoundsInRadius(center, radius, overlap) do
		if part:IsDescendantOf(target) then
			return true, (part.Position - origin).Magnitude, false
		end
	end
	return false, 0, false
end

-- Monster profile from model attributes: MonsterId -> MONSTERS entry, else explicit ArmourClass /
-- DamageResistance attributes. nil means no reduction.
local function monsterProfile(model: Model): any?
	local id = model:GetAttribute("MonsterId")
	if type(id) == "string" then
		local entry = (CombatBalanceConfig.MONSTERS :: { [string]: any })[id]
		if entry then
			return {
				armourClass = entry.armourClass,
				resistance = entry.resistance,
				energyOnly = entry.energyOnly,
				backMultiplier = entry.backMultiplier,
				ramMultiplier = entry.ramMultiplier,
				plateHp = entry.plateHp,
			}
		end
	end
	local armour = model:GetAttribute("ArmourClass")
	local resist = model:GetAttribute("DamageResistance")
	if armour == nil and resist == nil then
		return nil
	end
	return { armourClass = if armour ~= nil then armour else 0, resistance = if type(resist) == "number" then resist else 0 }
end

-- Players go through HealthService unchanged; NPCs get MonsterDamage scaling.
-- Returns the amount actually dealt (shown in DamageDealt).
local function applyToTarget(shooter: Player, targetModel: Model, amount: number, config: any): number
	local targetPlayer = Players:GetPlayerFromCharacter(targetModel)
	if targetPlayer then
		HealthService.damage(targetPlayer, amount, config.name)
		return amount
	end
	local hum = getHumanoid(targetModel)
	if not hum then
		return amount
	end
	-- Daybreaker-style bonus first, then armour/resistance scaling.
	amount = SuperWeaponMath.scaleForNight(config, amount, targetModel:GetAttribute("NightMonster") == true)
	-- The Warden has its own phase / plate rules (Shared/Warden), owned by WardenService.
	if isWardenTarget(targetModel) then
		local wd = wardenHit(targetModel, amount, config)
		if wd > 0 then
			recordBossDamage(targetModel, shooter, wd)
		end
		return wd
	end
	local profile = monsterProfile(targetModel)
	-- Back hit: the shooter stands behind the monster (Juggernaut / Hive Mother take extra damage).
	local hit: any = nil
	local shooterRoot = shooter.Character and shooter.Character:FindFirstChild("HumanoidRootPart")
	local targetRoot = targetModel.PrimaryPart
	if profile and shooterRoot and shooterRoot:IsA("BasePart") and targetRoot then
		local look, mp, sp = targetRoot.CFrame.LookVector, targetRoot.Position, shooterRoot.Position
		hit = { back = MonsterDamage.isBackHit({ x = look.X, z = look.Z }, { x = mp.X, z = mp.Z }, { x = sp.X, z = sp.Z }) }
	end
	-- Plates (Juggernaut): the pool lives in the PlateHp attribute; back hits bypass it.
	local dealt = amount
	if profile then
		local state = { plates = targetModel:GetAttribute("PlateHp") }
		if state.plates == nil then
			state.plates = EliteRules.plateHpOf(profile)
		end
		dealt = EliteRules.damage(amount, config, profile, state, hit)
		if EliteRules.plateHpOf(profile) > 0 then
			targetModel:SetAttribute("PlateHp", state.plates)
		end
	end
	if dealt > 0 then
		local wasAlive = hum.Health > 0
		hum:TakeDamage(dealt)
		recordBossDamage(targetModel, shooter, dealt)
		if wasAlive and hum.Health <= 0 then
			SaveService.addStat(shooter, "kills", 1)
			ScrapService.awardKill(shooter, targetModel)
		end
	end
	return dealt
end

-- Explosive weapons: ray to the impact point, then damage every model in the blast sphere once (never the shooter).
-- The car/truck model the character is seated in (nil if not in a car). Cars carry a "CarKind" attribute.
local function vehicleOf(character: Model): (Model?, string?)
	local hum = getHumanoid(character)
	local seat = hum and hum.SeatPart
	if not seat then
		return nil, nil
	end
	local model = seat:FindFirstAncestorOfClass("Model")
	if model and model:GetAttribute("CarKind") ~= nil then
		return model, seat.Name
	end
	return nil, nil
end

-- Server raycasts and overlaps skip the shooter and their own vehicle.
local function ignoreFor(character: Model): { Instance }
	local list: { Instance } = { character }
	local car = vehicleOf(character)
	if car then
		table.insert(list, car)
	end
	return list
end

local function fireSplash(player: Player, character: Model, config: any, clientOrigin: Vector3, aimPoint: Vector3)
	local head = character:FindFirstChild("Head")
	local headPos = if head and head:IsA("BasePart") then head.Position else (character :: any).HumanoidRootPart.Position
	local origin = if (clientOrigin - headPos).Magnitude <= MAX_ORIGIN_OFFSET then clientOrigin else headPos
	local aim = aimPoint - origin
	if aim.Magnitude < 0.01 or aim.Magnitude > MAX_AIM_DISTANCE then
		return
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignoreFor(character)
	local reach = config.range
	local result = workspace:Raycast(origin, aim.Unit * reach, params)
	local impact = if result then result.Position else origin + aim.Unit * reach

	local overlap = OverlapParams.new()
	overlap.FilterType = Enum.RaycastFilterType.Exclude
	overlap.FilterDescendantsInstances = ignoreFor(character)
	local candidates: { WeaponSplash.Candidate } = {}
	for _, part in workspace:GetPartBoundsInRadius(impact, config.splashRadius, overlap) do
		local model = part:FindFirstAncestorOfClass("Model")
		if model and getHumanoid(model) then
			table.insert(candidates, { model = model, distance = (part.Position - impact).Magnitude })
		end
	end
	for _, target in WeaponSplash.plan(candidates, character, config.splashRadius) do
		local model = target.model :: Model
		local hum = getHumanoid(model)
		local amount = WeaponDamage.splash(config, target.distance)
		if hum and hum.Health > 0 and amount > 0 then
			local dealt = applyToTarget(player, model, amount, config)
			Remotes.DamageDealt:FireClient(player, config.id, dealt, false, hum.Health <= 0)
		end
	end
end

-- Railgun: the slug keeps going through further monsters (walls and players stop/skip it).
local function firePierce(player: Player, character: Model, config: any, origin: Vector3, dir: Vector3, primary: Model, baseAmount: number)
	local ignore: { Instance } = ignoreFor(character)
	table.insert(ignore, primary)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	for index = 1, SuperWeaponMath.pierceLimit(config) - 1 do
		params.FilterDescendantsInstances = ignore
		local result = workspace:Raycast(origin, dir.Unit * (config.range + RAY_SLACK), params)
		if not result then
			return
		end
		local model = result.Instance:FindFirstAncestorOfClass("Model")
		local hum = getHumanoid(model)
		if not model or not hum then
			return -- a wall stops the slug
		end
		table.insert(ignore, model)
		if hum.Health > 0 and Players:GetPlayerFromCharacter(model) == nil then
			local raw = SuperWeaponMath.pierceDamage(config, baseAmount, index)
			if raw > 0 then
				local dealt = applyToTarget(player, model, raw, config)
				Remotes.DamageDealt:FireClient(player, config.id, dealt, false, hum.Health <= 0)
			end
		end
	end
end

-- Tesla Rifle: arcs from the target to the nearest monsters (never players, never the shooter).
local function fireChain(player: Player, character: Model, config: any, primary: Model, baseAmount: number)
	local root = primary:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return
	end
	local overlap = OverlapParams.new()
	overlap.FilterType = Enum.RaycastFilterType.Exclude
	overlap.FilterDescendantsInstances = ignoreFor(character)
	local seen: { [Model]: boolean } = {}
	local candidates: { SuperWeaponMath.ChainCandidate } = {}
	local reach = config.chain.range * config.chain.maxJumps
	for _, part in workspace:GetPartBoundsInRadius(root.Position, reach, overlap) do
		local model = part:FindFirstAncestorOfClass("Model")
		local hrp = if model then model:FindFirstChild("HumanoidRootPart") else nil
		local hum = getHumanoid(model)
		if model and not seen[model] and hrp and hrp:IsA("BasePart") and hum and hum.Health > 0 then
			seen[model] = true
			if Players:GetPlayerFromCharacter(model) == nil then
				table.insert(candidates, { model = model, x = hrp.Position.X, y = hrp.Position.Y, z = hrp.Position.Z })
			end
		end
	end
	local start = { x = root.Position.X, y = root.Position.Y, z = root.Position.Z }
	for _, hit in SuperWeaponMath.chainPlan(config, baseAmount, start, candidates, primary, character) do
		local model = hit.model :: Model
		local hum = getHumanoid(model)
		if hum and hum.Health > 0 then
			local dealt = applyToTarget(player, model, hit.damage, config)
			Remotes.DamageDealt:FireClient(player, config.id, dealt, false, hum.Health <= 0)
		end
	end
end

local function onFire(player: Player, weaponId: any, clientOrigin: any, aimPoint: any, targetModel: any)
	if type(weaponId) ~= "string" then
		return
	end
	local config = WeaponConfigs.get(weaponId)
	if not config or not isFiniteVector(clientOrigin) or not isFiniteVector(aimPoint) then
		return
	end
	if targetModel ~= nil and (typeof(targetModel) ~= "Instance" or not targetModel:IsA("Model")) then
		return
	end
	local character = player.Character
	if not character or not isAlive(character) or not holdsWeapon(character, config.id) then
		return
	end
	if player:GetAttribute("Downed") == true then
		return
	end
	-- Seated in a car: only passengers may shoot (from the windows); the driver is refused.
	local car, seatPartName = vehicleOf(character)
	if car and seatPartName and not CarMath.canShootFromPart(seatPartName) then
		return
	end

	local st = getState(player, config)
	local now = os.clock()
	local prevShot = st.lastFireTime
	local fired = WeaponState.fire(st, now) -- server owns ammo, cooldown and the reload lock
	if not fired then
		return
	end
	sendAmmo(player, config.id, st)
	MonsterAiService.reportNoise(character:GetPivot().Position, MonsterAiConfig.GUNSHOT_LOUDNESS, player)
	for _, other in Players:GetPlayers() do
		if other ~= player then
			Remotes.WeaponFired:FireClient(other, player, config.id)
		end
	end

	if config.splashRadius ~= nil then
		fireSplash(player, character, config, clientOrigin :: Vector3, aimPoint :: Vector3)
		return
	end
	if targetModel == nil or targetModel == character then
		return -- shot at nothing (or yourself): ammo spent, no damage
	end
	local targetHum = getHumanoid(targetModel)
	local targetRoot = targetModel:FindFirstChild("HumanoidRootPart")
	if not targetHum or targetHum.Health <= 0 or not targetRoot or not targetRoot:IsA("BasePart") then
		return
	end

	local head = character:FindFirstChild("Head")
	local headPos = if head and head:IsA("BasePart") then head.Position else (character :: any).HumanoidRootPart.Position
	-- Use the client's ray origin (camera) only if it is within a few studs of the head.
	local origin = if (clientOrigin :: Vector3 - headPos).Magnitude <= MAX_ORIGIN_OFFSET then clientOrigin :: Vector3 else headPos
	local aim = aimPoint - origin
	if aim.Magnitude < 0.01 or aim.Magnitude > MAX_AIM_DISTANCE then
		return
	end
	local targetPlayer = Players:GetPlayerFromCharacter(targetModel)

	local ok = HitValidator.validate({
		config = config,
		now = now,
		lastShotTime = prevShot,
		shooterId = player.UserId,
		shooterAlive = true,
		targetId = if targetPlayer then targetPlayer.UserId else math.huge,
		shooterPos = toVec(origin),
		targetPos = toVec(targetRoot.Position),
		targetRadius = TARGET_RADIUS,
		direction = toVec(aim),
	})
	if not ok then
		return
	end

	-- Server-side hit check from the real character position.
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignoreFor(character)
	local hits, distance, headshot = 0, 0, false
	if config.class == "Melee" then
		local hit, d, hs = meleeHits(origin, aim, config, params, targetModel)
		if hit then
			hits, distance, headshot = 1, d, hs
		end
	else
		local reach = config.range + RAY_SLACK
		for _ = 1, config.pellets do
			-- Single shots follow the client's aim (the cone check bounds it);
			-- only multi-pellet weapons get server-chosen pellet spread.
			local dir = if config.pellets > 1 then spreadDirection(aim.Unit, config.spread) else aim.Unit
			local hit, d, hs = rayHits(origin, dir, reach, params, targetModel)
			if hit then
				hits += 1
				distance = math.max(distance, d)
				headshot = headshot or hs
			end
		end
	end
	if hits == 0 then
		return
	end

	local amount = WeaponDamage.compute(config, { distance = distance, headshot = headshot, pellets = hits })
	if amount <= 0 then
		return
	end
	local dealt = applyToTarget(player, targetModel, amount, config)
	Remotes.DamageDealt:FireClient(player, config.id, dealt, headshot, targetHum.Health <= 0)
	if config.pierce ~= nil then
		local base = WeaponDamage.compute(config, { distance = distance, headshot = false, pellets = 1 })
		firePierce(player, character, config, origin, aim, targetModel, base)
	elseif config.chain ~= nil then
		local base = WeaponDamage.compute(config, { distance = distance, headshot = false, pellets = 1 })
		fireChain(player, character, config, targetModel, base)
	end
end

local function onReload(player: Player, weaponId: any)
	local config = WeaponConfigs.get(weaponId)
	local character = player.Character
	if not config or not character or not isAlive(character) or not holdsWeapon(character, config.id) then
		return
	end
	local st = getState(player, config)
	if not WeaponState.startReload(st, os.clock(), carriedOf(player, config)) then
		sendAmmo(player, config.id, st) -- refused (e.g. no_reserve): resync the HUD
		return
	end
	sendAmmo(player, config.id, st)
	task.delay(config.reloadTime, function()
		if states[player] == nil or not st.reloading then
			return
		end
		local ok, _, moved = WeaponState.finishReload(st, os.clock(), carriedOf(player, config))
		if ok then
			local id = ammoIdOf(config)
			if id and moved > 0 then
				InventoryService.consume(player, id, moved) -- exactly the rounds moved into the magazine
			end
			sendAmmo(player, config.id, st)
		end
	end)
end

-- Safe to call more than once.
-- Vehicle ram (Dead Zone): a vehicle at `speed` studs/s hits a monster. Call from the vehicle's server Touched handler
-- with the driver. Extra damage, ignores the armour penalty; energy-only monsters (Wraith) ignore it. Returns damage dealt.
-- Called by VehicleService (bikes) from the frame Touched handler, which applies the per-monster cooldown (BikeMath.ramReady).
function WeaponService.ramMonster(driver: Player, targetModel: Model, speed: number): number
	local hum = getHumanoid(targetModel)
	local id = targetModel:GetAttribute("MonsterId")
	local profile = if type(id) == "string" then (CombatBalanceConfig.MONSTERS :: { [string]: any })[id] else nil
	if not hum or hum.Health <= 0 or not profile then
		return 0
	end
	if isWardenTarget(targetModel) then
		return wardenHit(targetModel, MonsterDamage.ramRaw(speed), { tier = "Super" })
	end
	local state = { plates = targetModel:GetAttribute("PlateHp") }
	if state.plates == nil then
		state.plates = EliteRules.plateHpOf(profile)
	end
	local dealt = EliteRules.damage(MonsterDamage.ramRaw(speed), { tier = "Super" }, profile, state, { ram = true })
	if EliteRules.plateHpOf(profile) > 0 then
		targetModel:SetAttribute("PlateHp", state.plates)
	end
	if dealt > 0 then
		local wasAlive = hum.Health > 0
		hum:TakeDamage(dealt)
		recordBossDamage(targetModel, driver, dealt)
		if wasAlive and hum.Health <= 0 then
			ScrapService.awardKill(driver, targetModel)
		end
	end
	return dealt
end

function WeaponService.start()
	if started then
		return
	end
	started = true
	-- Damage is computed in onFire from the server's own config and ray casts; the client sends only an aim.
	RemoteGuard.connect(Remotes.RequestFireWeapon, {
		GuardRules.isString(32),
		RemoteGuard.isVector3,
		RemoteGuard.isVector3,
		GuardRules.optional(RemoteGuard.isModel),
	}, onFire, {
		target = function(_: Player, args: { any }): Vector3?
			return RemoteGuard.modelPosition(args[4])
		end,
	})
	RemoteGuard.connect(Remotes.RequestReloadWeapon, { GuardRules.isString(32) }, onReload)
	Players.PlayerRemoving:Connect(function(player)
		states[player] = nil
	end)
	local function hookPlayer(player: Player)
		-- Respawn rule: weapon state is NOT reset. The magazine keeps its rounds and the carried stacks are kept
		-- (loot is kept on death), so dying never refills ammo: loaded + carried can only stay equal or fall.
		-- Reserve is read from InventoryService on demand; keep the HUD in step when the inventory changes.
		-- Equip sync: tell the client the real magazine/reserve of the gun it just took in hand.
		local function watchCharacter(character: Model)
			character.ChildAdded:Connect(function(child)
				if not child:IsA("Tool") then
					return
				end
				local config = WeaponConfigs.get(child:GetAttribute("WeaponId"))
				if config then
					sendAmmo(player, config.id, getState(player, config))
				end
			end)
		end
		player.CharacterAdded:Connect(watchCharacter) -- only wires the equip sync; it never touches weapon state
		if player.Character then
			watchCharacter(player.Character)
		end
		local seen: { [string]: boolean } = {}
		for _, ammo in AmmoTypes.AMMO_BY_CLASS do
			if ammo ~= "None" and not seen[ammo] then
				seen[ammo] = true
				player:GetAttributeChangedSignal("Ammo_" .. ammo):Connect(function()
					local perPlayer = states[player]
					for _, st in perPlayer or {} do
						if ammoIdOf(st.config) == ammo then
							sendAmmo(player, st.config.id, st)
						end
					end
				end)
			end
		end
	end
	Players.PlayerAdded:Connect(hookPlayer)
	for _, player in Players:GetPlayers() do
		hookPlayer(player)
	end
end

return WeaponService
