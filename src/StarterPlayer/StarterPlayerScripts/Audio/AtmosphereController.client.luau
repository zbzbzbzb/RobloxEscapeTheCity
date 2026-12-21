--!strict
-- Client atmosphere: zone music (crossfade), ambience bed, night howls, monster warning stingers,
-- vehicle engine pitch, and per-zone fog/colour. Reacts to the player's `Zone` attribute / Remotes.ZoneChanged
-- and the Workspace `DayPhase` attribute. It never touches the time of day (the server owns the clock).
-- All decisions are in Shared/AtmosphereRules; all sound ids in Configs/Atmosphere/AtmosphereConfig.
-- Placeholder ids (rbxassetid://0) are skipped, so with no real audio this only does the fog/colour.
local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage:WaitForChild("Configs"):WaitForChild("Atmosphere"):WaitForChild("AtmosphereConfig"))
local Rules = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("AtmosphereRules"))
local DayNightMath = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("DayNightMath"))
local Remotes = require(ReplicatedStorage:WaitForChild("Remotes"))
local Vehicles = ReplicatedStorage:WaitForChild("Configs"):WaitForChild("Vehicles")
local CarConfig = require(Vehicles:WaitForChild("CarConfig"))
local BikeConfig = require(Vehicles:WaitForChild("BikeConfig"))

local UserInputService = game:GetService("UserInputService")
local player = Players.LocalPlayer
local zone: string? = nil
local phase: string = "day"

local function isReal(id: any): boolean
	return type(id) == "string" and id ~= "" and id ~= Config.PLACEHOLDER
end

-- ===== Lighting look (client-local; blended smoothly) =====
-- Fog, ambient, Atmosphere, ColorCorrection, Bloom and SunRays for the current zone and phase. The target look is
-- computed by Rules.safeLook only when the zone or phase changes; the per-frame step just blends a flat number array.
-- The three effects are created once, here, never in the per-frame function. All numbers live in the Atmosphere configs.
local cc = Instance.new("ColorCorrectionEffect")
cc.Name = "ZoneColorCorrection"
cc.Parent = Lighting

local bloom = Instance.new("BloomEffect")
bloom.Name = "ZoneBloom"
bloom.Parent = Lighting

local sunRays = Instance.new("SunRaysEffect")
sunRays.Name = "ZoneSunRays"
sunRays.Parent = Lighting

-- The server creates the Atmosphere; wait briefly, and make one only if it never arrives.
local atmosphere: Atmosphere = Lighting:FindFirstChildOfClass("Atmosphere") or Lighting:WaitForChild("Atmosphere", 5) :: any
if not atmosphere then
	atmosphere = Instance.new("Atmosphere")
	atmosphere.Parent = Lighting
end

local I = Rules.LOOK_INDEX
local current: { number }? = nil
local target: { number } = {}
local settled = false -- true once the blend reached the target and it was written; no property writes until retarget

-- Progress (0..1) through the current phase, from the server's cycle start; 0 if unknown.
local function phaseProgress(): number
	local started = Workspace:GetAttribute("CycleStartedAt")
	if type(started) ~= "number" then
		return 0
	end
	local p, into, len = DayNightMath.locate(Workspace:GetServerTimeNow() - started)
	if p ~= phase or len <= 0 then
		return 0
	end
	return into / len
end

local function retarget()
	target = Rules.packLook(Rules.lookAt(zone, phase, phaseProgress()))
	settled = false
	if not current then
		current = table.clone(target)
	end
end

local function col(v: { number }, i: number): Color3
	return Color3.fromRGB(math.round(v[i]), math.round(v[i + 1]), math.round(v[i + 2]))
end

local function updateFog(dt: number)
	local cur = current
	if not cur or settled then
		return
	end
	local worst = Rules.blendPacked(cur, target, math.clamp(dt / Config.ZONE_BLEND_SECONDS, 0, 1))
	if worst < Config.BLEND_SETTLED_EPSILON then
		for i = 1, #target do
			cur[i] = target[i]
		end
		settled = true
	end
	Lighting.ExposureCompensation = cur[I.exposure]
	-- Client-local, zone-tinted on top of the server's global phase look; this runs every frame so it wins locally.
	Lighting.Ambient = col(cur, I.ambient)
	Lighting.OutdoorAmbient = col(cur, I.outdoorAmbient)
	Lighting.Brightness = cur[I.brightness]
	Lighting.FogColor = col(cur, I.fogColor)
	Lighting.FogStart = cur[I.fogStart]
	Lighting.FogEnd = cur[I.fogEnd]
	cc.TintColor = col(cur, I.ccTint)
	cc.Saturation = cur[I.ccSaturation]
	cc.Brightness = cur[I.ccBrightness]
	cc.Contrast = cur[I.ccContrast]
	atmosphere.Density = cur[I.density]
	atmosphere.Offset = cur[I.offset]
	atmosphere.Color = col(cur, I.atmoColor)
	atmosphere.Decay = col(cur, I.decay)
	atmosphere.Glare = cur[I.glare]
	atmosphere.Haze = cur[I.haze]
	bloom.Intensity = cur[I.bloomIntensity]
	bloom.Size = cur[I.bloomSize]
	bloom.Threshold = cur[I.bloomThreshold]
	sunRays.Intensity = cur[I.sunRaysIntensity]
	sunRays.Spread = cur[I.sunRaysSpread]
end

-- ===== Music and ambience (two-slot crossfade) =====
type Slot = { sound: Sound, targetVolume: number, id: string }

local function newSlot(name: string): Slot
	local s = Instance.new("Sound")
	s.Name = name
	s.Looped = true
	s.Volume = 0
	s.Parent = SoundService
	return { sound = s, targetVolume = 0, id = "" }
end

-- One layer = a list of slots; the newest track goes in the slot not currently playing, old ones fade to 0.
local function newLayer(name: string)
	return { newSlot(name .. "A"), newSlot(name .. "B"), current = "" :: string }
end

local function setLayer(layer: any, id: string, volume: number)
	if layer.current == id then
		for _, slot in layer :: any do
			if type(slot) == "table" and slot.id == id then
				slot.targetVolume = volume
			end
		end
		return
	end
	layer.current = id
	for i = 1, 2 do
		local slot: Slot = layer[i]
		slot.targetVolume = 0
	end
	if not isReal(id) then
		return
	end
	local free: Slot = layer[1]
	if free.sound.Volume > layer[2].sound.Volume then
		free = layer[2]
	end
	free.id = id
	free.sound.SoundId = id
	free.targetVolume = volume
	if not free.sound.IsPlaying then
		free.sound:Play()
	end
end

local function stepLayer(layer: any, dt: number, seconds: number)
	for i = 1, 2 do
		local slot: Slot = layer[i]
		local v = Rules.fadeStep(slot.sound.Volume, slot.targetVolume, dt, seconds)
		slot.sound.Volume = v
		if v == 0 and slot.targetVolume == 0 and slot.sound.IsPlaying then
			slot.sound:Stop()
		end
	end
end

local music = newLayer("Music")
local ambience = newLayer("Ambience")

local function refreshSounds()
	local id, vol = Rules.music(zone, phase)
	setLayer(music, id, vol)
	local key = Rules.ambienceKey(zone, phase)
	local a = if key then Config.AMBIENCE[key] else nil
	if a then
		setLayer(ambience, a.id, a.volume)
	else
		setLayer(ambience, "", 0)
	end
end

-- ===== Howls =====
local rng = Random.new()
local nextHowlAt = 0

local function playHowl()
	local id = Rules.pickHowl(rng:NextNumber())
	if not isReal(id) then
		return
	end
	local cam = Workspace.CurrentCamera
	if not cam then
		return
	end
	-- A tiny invisible part placed out in a random direction so the howl is positional.
	local angle = rng:NextNumber() * math.pi * 2
	local p = Instance.new("Part")
	p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.Transparency = true, false, false, false, 1
	p.Size = Vector3.one
	p.Position = cam.CFrame.Position + Vector3.new(math.cos(angle), 0, math.sin(angle)) * Config.HOWL_DISTANCE
	p.Parent = Workspace
	local s = Instance.new("Sound")
	s.SoundId = id
	s.Volume = Config.HOWL_VOLUME
	s.RollOffMaxDistance = Config.HOWL_DISTANCE * 4
	s.Parent = p
	s:Play()
	s.Ended:Once(function()
		p:Destroy()
	end)
	task.delay(30, function()
		p:Destroy()
	end)
end

local function stepHowls(now: number)
	if not Rules.howlsActive(zone, phase) then
		nextHowlAt = 0
		return
	end
	if nextHowlAt == 0 then
		nextHowlAt = now + Rules.nextHowlDelay(zone, phase, rng:NextNumber())
	elseif now >= nextHowlAt then
		playHowl()
		nextHowlAt = now + Rules.nextHowlDelay(zone, phase, rng:NextNumber())
	end
end

-- ===== Monster warnings =====
local lastWarn: { [Instance]: number } = {}
local warnSound = Instance.new("Sound")
warnSound.Name = "MonsterWarning"
warnSound.Parent = SoundService

local function stepWarnings(now: number)
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return
	end
	for model, _ in lastWarn do
		if not model.Parent then
			lastWarn[model] = nil
		end
	end
	local candidates = Workspace:GetChildren()
	local folder = Workspace:FindFirstChild("Monsters")
	if folder then
		for _, c in folder:GetChildren() do
			table.insert(candidates, c)
		end
	end
	for _, inst in candidates do
		local mid = inst:GetAttribute("MonsterId")
		if type(mid) == "string" and inst:IsA("Model") and inst.PrimaryPart then
			local d = (inst.PrimaryPart.Position - root.Position).Magnitude
			if Rules.shouldWarn(d, mid, lastWarn[inst], now) then
				lastWarn[inst] = now
				local id = Rules.monsterSounds(mid).warn
				if isReal(id) then
					warnSound.SoundId = id
					warnSound.Volume = Config.WARN_VOLUME * Rules.warningLevel(d, Rules.monsterSounds(mid).warnRadius)
					warnSound:Play()
				end
			end
		end
	end
end

-- ===== Vehicle engine pitch =====
local lastSpeed: { [Instance]: number } = setmetatable({}, { __mode = "k" }) :: any
local function stepEngines()
	for _, inst in CollectionService:GetTagged("VehicleEngine") do
		if inst:IsA("Sound") then
			local part = inst.Parent
			local model = part and part:FindFirstAncestorOfClass("Model")
			local kind = model and model:GetAttribute("VehicleKind")
			if part and part:IsA("BasePart") and type(kind) == "string" then
				local vc: any = (CarConfig :: any)[kind] or (BikeConfig :: any)[kind]
				local maxSpeed: number = if vc and type(vc.maxSpeed) == "number" then vc.maxSpeed else 70
				local speed = part.AssemblyLinearVelocity.Magnitude
				inst.PlaybackSpeed = Rules.enginePitch(kind, speed, maxSpeed)
				-- Crash: big one-tick speed loss plays the one-shot Crash sound.
				local prev = lastSpeed[inst]
				lastSpeed[inst] = speed
				local crash = part:FindFirstChild("Crash")
				if prev and crash and crash:IsA("Sound") and prev - speed > 0.4 * maxSpeed and prev > 0.5 * maxSpeed then
					crash:Play()
				end
			end
		end
	end
end

-- ===== Wiring =====
local function readState()
	local z = player:GetAttribute("Zone")
	zone = if type(z) == "string" then z else zone
	local p = Workspace:GetAttribute("DayPhase")
	phase = if type(p) == "string" then p else phase
end

local function onChange()
	readState()
	retarget()
	refreshSounds()
end

player:GetAttributeChangedSignal("Zone"):Connect(onChange)
Workspace:GetAttributeChangedSignal("DayPhase"):Connect(onChange)
Remotes.ZoneChanged.OnClientEvent:Connect(function(newZone: any)
	if type(newZone) == "string" then
		zone = newZone
		retarget()
		refreshSounds()
	end
end)
Remotes.PhaseChanged.OnClientEvent:Connect(function(newPhase: any)
	if type(newPhase) == "string" then
		phase = newPhase
		retarget()
		refreshSounds()
	end
end)
onChange()

local sinceSlow = 0
RunService.Heartbeat:Connect(function(dt)
	updateFog(dt)
	stepLayer(music, dt, Config.MUSIC_FADE_SECONDS)
	stepLayer(ambience, dt, Config.AMBIENCE_FADE_SECONDS)
	sinceSlow += dt
	if sinceSlow >= 0.5 then
		sinceSlow = 0
		local now = os.clock()
		if phase == "dusk" or phase == "dawn" then
			retarget() -- follow the server's smooth ramp; the per-frame blend eases between these steps
		end
		stepHowls(now)
		stepWarnings(now)
		stepEngines()
	end
end)

-- Horn: H while seated in a vehicle that has a Horn sound.
UserInputService.InputBegan:Connect(function(input, processed)
	if processed or input.KeyCode ~= Enum.KeyCode.H then
		return
	end
	local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	local seat = hum and hum.SeatPart
	local model = seat and seat:FindFirstAncestorOfClass("Model")
	local horn = model and model:FindFirstChild("Horn", true)
	if horn and horn:IsA("Sound") then
		horn:Play()
	end
end)
