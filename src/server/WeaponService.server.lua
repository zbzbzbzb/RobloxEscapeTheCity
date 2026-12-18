-- Authoritative weapon service. Roblox-only glue; NOT run/tested outside Studio.
-- Flow: client Fire -> WeaponState -> HitValidator -> server raycast/overlap -> Damage.apply -> TakeDamage.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Weapons = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Weapons")
local WeaponConfig = require(Weapons:WaitForChild("WeaponConfig"))
local WeaponState = require(Weapons:WaitForChild("WeaponState"))
local HitValidator = require(Weapons:WaitForChild("HitValidator"))
local Damage = require(Weapons:WaitForChild("Damage"))

local STARTING_RESERVE_MAGS = 3
local MAX_RAYCAST_SLACK = 3

local function makeRemote(name)
	local r = ReplicatedStorage:FindFirstChild(name)
	if not r then
		r = Instance.new("RemoteEvent")
		r.Name = name
		r.Parent = ReplicatedStorage
	end
	return r
end
local FireRemote = makeRemote("Fire")          -- client -> server
local ReloadRemote = makeRemote("Reload")      -- client -> server request; server -> client ammo update
local HitConfirmRemote = makeRemote("HitConfirm") -- server -> client

-- states[player][weaponId] = WeaponState
local states = {}

local function getState(player, weaponId)
	local config = WeaponConfig.weapons[weaponId]
	if not config then return nil end
	states[player] = states[player] or {}
	local st = states[player][weaponId]
	if not st then
		st = WeaponState.new(config, config.magSize * STARTING_RESERVE_MAGS)
		states[player][weaponId] = st
	end
	return st
end

local function toVec(v) return { x = v.X, y = v.Y, z = v.Z } end

local function isFiniteVector(v)
	return typeof(v) == "Vector3" and v.X == v.X and v.Y == v.Y and v.Z == v.Z
		and math.abs(v.X) < 1e6 and math.abs(v.Y) < 1e6 and math.abs(v.Z) < 1e6
end

local function getHumanoid(model)
	return model and model:FindFirstChildOfClass("Humanoid")
end

local function isAlive(character)
	local hum = getHumanoid(character)
	return hum ~= nil and hum.Health > 0 and character:FindFirstChild("HumanoidRootPart") ~= nil
end

-- The player must actually be holding a Tool for this weapon (Tool attribute WeaponId).
local function holdsWeapon(character, weaponId)
	local tool = character and character:FindFirstChildOfClass("Tool")
	return tool ~= nil and tool:GetAttribute("WeaponId") == weaponId
end

local function rotateWithin(dir, maxDeg)
	-- random direction inside a cone of half-angle maxDeg around dir
	local ang = math.rad(maxDeg) * math.sqrt(math.random())
	local roll = math.random() * math.pi * 2
	local cf = CFrame.lookAt(Vector3.zero, dir)
	return (cf * CFrame.Angles(0, 0, roll) * CFrame.Angles(ang, 0, 0)).LookVector
end

local function rayParams(shooterCharacter)
	local p = RaycastParams.new()
	p.FilterType = Enum.RaycastFilterType.Exclude
	p.FilterDescendantsInstances = { shooterCharacter }
	return p
end

-- One server ray. Returns hit (bool), distance, headshot for the target character.
local function rayHitsTarget(origin, dir, reach, params, targetChar)
	local res = workspace:Raycast(origin, dir.Unit * reach, params)
	if res and res.Instance and res.Instance:IsDescendantOf(targetChar) then
		return true, (res.Position - origin).Magnitude, res.Instance.Name == "Head"
	end
	return false
end

-- Melee: short ray first, then a sphere overlap in front of the swing.
local function meleeHits(origin, dir, config, params, targetChar)
	local ok, dist, head = rayHitsTarget(origin, dir, config.range + MAX_RAYCAST_SLACK, params, targetChar)
	if ok then return true, dist, head end
	local center = origin + dir.Unit * (config.range * 0.5)
	local parts = workspace:GetPartBoundsInRadius(center, config.range * 0.5 + 1, params)
	for _, part in ipairs(parts) do
		if part:IsDescendantOf(targetChar) then
			return true, (part.Position - origin).Magnitude, false
		end
	end
	return false
end

local function sendAmmo(player, weaponId, st)
	ReloadRemote:FireClient(player, weaponId, st.ammo, st.reserve, st.reloading)
end

local function onFire(player, weaponId, direction, targetCharacter)
	if type(weaponId) ~= "string" or not isFiniteVector(direction) or direction.Magnitude < 0.01 then return end
	if targetCharacter ~= nil and typeof(targetCharacter) ~= "Instance" then return end

	local character = player.Character
	if not character or not isAlive(character) then return end
	if not holdsWeapon(character, weaponId) then return end

	local config = WeaponConfig.weapons[weaponId]
	local st = getState(player, weaponId)
	if not config or not st then return end

	local now = os.clock()
	local prevShot = st.lastFireTime
	local fired = st:fire(now) -- server-owned ammo, cooldown and reload gating
	if not fired then return end
	sendAmmo(player, weaponId, st)

	if targetCharacter == nil then return end -- shot at nothing: ammo spent, no damage
	local targetHum = getHumanoid(targetCharacter)
	local targetRoot = targetCharacter:FindFirstChild("HumanoidRootPart")
	if not targetHum or targetHum.Health <= 0 or not targetRoot then return end

	local root = character.HumanoidRootPart
	local head = character:FindFirstChild("Head")
	local origin = (head and head.Position) or root.Position

	-- Gate 1: HitValidator (rate, range, spread, self-hit, alive).
	local targetPlayer = Players:GetPlayerFromCharacter(targetCharacter)
	local ok = HitValidator.validate({
		weaponId = weaponId,
		now = now,
		lastShotTime = prevShot,
		shooter = { id = player.UserId, pos = toVec(origin), alive = true },
		target = { id = targetPlayer and targetPlayer.UserId or targetCharacter, pos = toVec(targetRoot.Position) },
		direction = toVec(direction),
	})
	if not ok then return end
	if targetCharacter == character then return end

	-- Gate 2: the server's own raycast/overlap from the real character position.
	local params = rayParams(character)
	local pellets = config.pellets or 1
	local hitCount, distance, headshot = 0, 0, false
	if config.class == "melee" then
		local hit, d, hs = meleeHits(origin, direction, config, params, targetCharacter)
		if hit then hitCount, distance, headshot = 1, d, hs end
	else
		local reach = config.range + MAX_RAYCAST_SLACK
		for i = 1, pellets do
			local dir = direction.Unit
			if pellets > 1 then dir = rotateWithin(dir, config.spread) end
			local hit, d, hs = rayHitsTarget(origin, dir, reach, params, targetCharacter)
			if hit then
				hitCount = hitCount + 1
				distance = math.max(distance, d)
				headshot = headshot or hs
			end
		end
	end
	if hitCount == 0 then return end

	-- The single damage pipeline (guns and melee).
	local amount = Damage.apply(config, { distance = distance, headshot = headshot, pellets = hitCount })
	if amount <= 0 then return end
	targetHum:TakeDamage(amount)
	HitConfirmRemote:FireClient(player, {
		weaponId = weaponId, damage = amount, headshot = headshot, killed = targetHum.Health <= 0,
	})
end

local function onReload(player, weaponId)
	if type(weaponId) ~= "string" then return end
	local character = player.Character
	if not character or not isAlive(character) or not holdsWeapon(character, weaponId) then return end
	local st = getState(player, weaponId)
	if not st then return end
	local ok = st:startReload(os.clock())
	if not ok then return end
	sendAmmo(player, weaponId, st)
	task.delay(st.config.reloadTime, function()
		if not player.Parent or not st.reloading then return end
		if st:finishReload(os.clock()) then
			sendAmmo(player, weaponId, st)
		end
	end)
end

FireRemote.OnServerEvent:Connect(onFire)
ReloadRemote.OnServerEvent:Connect(onReload)

Players.PlayerRemoving:Connect(function(player) states[player] = nil end)
Players.PlayerAdded:Connect(function(player)
	player.CharacterAdded:Connect(function() states[player] = nil end) -- respawn resets ammo
end)

assert(WeaponConfig.validateAll())
