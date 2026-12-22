--!strict
-- Server-owned day/night clock. The only code that writes Lighting.ClockTime.
-- Publishes Workspace attributes DayPhase, NightStartsAt and DayStartsAt (server time) for client HUDs.
local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Remotes = require(ReplicatedStorage.Remotes)
local DayNightMath = require(ReplicatedStorage.Shared.DayNightMath)

local STREET_LIGHT_TAG = "StreetLight"
local UPDATE_INTERVAL = 0.25 -- seconds between lighting updates

type Listener = (newPhase: string, oldPhase: string?) -> ()

local listeners: { Listener } = {}
local PhaseChanged = {}
function PhaseChanged:Connect(fn: Listener)
	table.insert(listeners, fn)
	local connected = true
	return {
		Disconnect = function()
			if connected then
				connected = false
				local i = table.find(listeners, fn)
				if i then
					table.remove(listeners, i)
				end
			end
		end,
	}
end

local started = false
local startTime = 0 -- server time when the cycle began (t = 0, start of day)
local currentPhase: string = "day"
local lightsOn = false
local atmosphere: Atmosphere? = nil
local accumulator = 0

local DayNightService = {
	PhaseChanged = PhaseChanged,
}

local function toColor(c: { number }): Color3
	return Color3.fromRGB(math.round(c[1]), math.round(c[2]), math.round(c[3]))
end

local function cycleTime(): number
	return (Workspace:GetServerTimeNow() - startTime) % DayNightMath.cycleLength()
end

local function setStreetLight(inst: Instance, on: boolean)
	for _, d in inst:GetDescendants() do
		if d:IsA("Light") then
			d.Enabled = on
		end
	end
	if inst:IsA("Light") then
		inst.Enabled = on
	end
end

local function setAllStreetLights(on: boolean)
	lightsOn = on
	for _, lamp in CollectionService:GetTagged(STREET_LIGHT_TAG) do
		setStreetLight(lamp, on)
	end
end

local function applyLighting(t: number)
	local target = DayNightMath.targetAtTime(t)
	local v = target.lighting
	Lighting.ClockTime = DayNightMath.getClockTime(t)
	Lighting.Ambient = toColor(v.Ambient)
	Lighting.OutdoorAmbient = toColor(v.OutdoorAmbient)
	Lighting.Brightness = v.Brightness
	Lighting.ExposureCompensation = target.exposure
	Lighting.FogColor = toColor(v.FogColor)
	Lighting.FogStart = v.FogStart
	Lighting.FogEnd = v.FogEnd
	local atmo = atmosphere
	if atmo then
		local a = target.atmosphere
		atmo.Density = target.density
		atmo.Offset = a.Offset
		atmo.Glare = a.Glare
		atmo.Haze = a.Haze
		atmo.Color = toColor(a.Color)
		atmo.Decay = toColor(a.Decay)
	end
end

local function publishNightStart(t: number)
	Workspace:SetAttribute("NightStartsAt", Workspace:GetServerTimeNow() + DayNightMath.secondsUntilNight(t))
end

local function publishDayStart(t: number)
	Workspace:SetAttribute("DayStartsAt", Workspace:GetServerTimeNow() + DayNightMath.secondsUntilDay(t))
end

local function setPhase(newPhase: string, t: number)
	local oldPhase = currentPhase
	currentPhase = newPhase
	Workspace:SetAttribute("DayPhase", newPhase)
	publishNightStart(t)
	publishDayStart(t)
	setAllStreetLights(newPhase == "dusk" or newPhase == "night")
	Remotes.PhaseChanged:FireAllClients(newPhase)
	for _, fn in table.clone(listeners) do
		task.spawn(fn, newPhase, oldPhase)
	end
end

local function step()
	local t = cycleTime()
	applyLighting(t)
	local phase = DayNightMath.getPhase(t)
	if phase ~= currentPhase then
		setPhase(phase, t)
	else
		if phase ~= "night" then
			publishNightStart(t) -- keeps the target stable against drift
		end
		publishDayStart(t)
	end
end

function DayNightService.getPhase(): string
	return currentPhase
end

function DayNightService.isNight(): boolean
	return currentPhase == "night"
end

function DayNightService.isDangerFor(zone: string): boolean
	return DayNightMath.isNightDanger(zone, currentPhase)
end

-- Safe to call more than once.
function DayNightService.start()
	if started then
		return
	end
	started = true

	local existing = Lighting:FindFirstChildOfClass("Atmosphere")
	if not existing then
		existing = Instance.new("Atmosphere")
		existing.Parent = Lighting
	end
	atmosphere = existing

	startTime = Workspace:GetServerTimeNow()
	Workspace:SetAttribute("CycleStartedAt", startTime) -- lets clients work out progress through dusk/dawn
	local t = 0
	currentPhase = DayNightMath.getPhase(t)
	Workspace:SetAttribute("DayPhase", currentPhase)
	publishNightStart(t)
	publishDayStart(t)
	applyLighting(t)
	setAllStreetLights(currentPhase == "dusk" or currentPhase == "night")

	-- Lamps added later pick up the current state.
	CollectionService:GetInstanceAddedSignal(STREET_LIGHT_TAG):Connect(function(lamp)
		setStreetLight(lamp, lightsOn)
	end)

	RunService.Heartbeat:Connect(function(dt)
		accumulator += dt
		if accumulator >= UPDATE_INTERVAL then
			accumulator = 0
			step()
		end
	end)
end

return DayNightService
