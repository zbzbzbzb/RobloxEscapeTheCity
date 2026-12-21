--!strict
-- Server helper: attaches looping 3D Sounds to spawned monsters and vehicles. Ids come from AtmosphereConfig
-- (via AtmosphereRules). Placeholder ids (rbxassetid://0) attach nothing, so there is no silent-Sound spam.
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Configs.Atmosphere.AtmosphereConfig)
local Rules = require(ReplicatedStorage.Shared.AtmosphereRules)

local ENGINE_TAG = "VehicleEngine" -- the client AtmosphereController sets PlaybackSpeed on these
local LOOP_NAME = "AtmosphereLoop"

local AtmosphereSounds = {
	ENGINE_TAG = ENGINE_TAG,
	LOOP_NAME = LOOP_NAME,
}

local function isReal(id: any): boolean
	return type(id) == "string" and id ~= "" and id ~= Config.PLACEHOLDER
end

local function makeLoop(parent: BasePart, id: string, volume: number, maxDistance: number): Sound
	local s = Instance.new("Sound")
	s.Name = LOOP_NAME
	s.SoundId = id
	s.Looped = true
	s.Volume = volume
	s.RollOffMode = Enum.RollOffMode.InverseTapered
	s.RollOffMinDistance = 8
	s.RollOffMaxDistance = maxDistance
	s.Parent = parent
	s:Play()
	return s
end

-- Looping growl on a monster's PrimaryPart. Returns the Sound or nil (placeholder id / no root).
function AtmosphereSounds.attachMonsterLoop(model: Model, monsterId: string): Sound?
	local root = model.PrimaryPart
	local id = Rules.monsterSounds(monsterId).loop
	if not root or not isReal(id) then
		return nil
	end
	if root:FindFirstChild(LOOP_NAME) then
		return nil
	end
	return makeLoop(root, id, 0.7, Config.MONSTER_LOOP_MAX_DISTANCE)
end

-- Looping engine on a vehicle body part; tags the model so the client can pitch it by speed.
function AtmosphereSounds.attachVehicleLoop(model: Model, part: BasePart, kind: string): Sound?
	local v = Config.VEHICLES[kind]
	if not v or not isReal(v.engine) or part:FindFirstChild(LOOP_NAME) then
		return nil
	end
	model:SetAttribute("VehicleKind", kind)
	for _, name in { "Horn", "Crash" } do -- one-shots, played by the client
		local id = if name == "Horn" then v.horn else v.crash
		if isReal(id) and not part:FindFirstChild(name) then
			local o = Instance.new("Sound")
			o.Name, o.SoundId, o.Volume = name, id, 0.9
			o.RollOffMaxDistance = Config.VEHICLE_LOOP_MAX_DISTANCE
			o.Parent = part
		end
	end
	local s = makeLoop(part, v.engine, v.volume, Config.VEHICLE_LOOP_MAX_DISTANCE)
	s.PlaybackSpeed = v.minPitch
	CollectionService:AddTag(s, ENGINE_TAG)
	return s
end

return AtmosphereSounds
