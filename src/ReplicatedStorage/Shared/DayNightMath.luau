--!strict
-- Pure day/night maths. No Roblox services. t = seconds into the cycle, wraps by modulo.
local Config = require(script.Parent.Parent.Configs.Atmosphere.DayNightConfig)

local DayNightMath = {}

export type Phase = "day" | "dusk" | "night" | "dawn"

-- Order of phases within one cycle: day, dusk, night, dawn.
local function lengths(): { number }
	return { Config.DAY_SECONDS, Config.DUSK_SECONDS, Config.NIGHT_SECONDS, Config.DAWN_SECONDS }
end
local NAMES: { Phase } = { "day", "dusk", "night", "dawn" }

function DayNightMath.cycleLength(): number
	local L = lengths()
	return L[1] + L[2] + L[3] + L[4]
end

local function wrap(t: number): number
	return t % DayNightMath.cycleLength()
end

-- Returns phase, seconds into the phase, phase length.
function DayNightMath.locate(t: number): (Phase, number, number)
	local c = wrap(t)
	local L = lengths()
	for i = 1, 4 do
		if c < L[i] then
			return NAMES[i], c, L[i]
		end
		c -= L[i]
	end
	return "dawn", L[4], L[4] -- unreachable barring float edge cases
end

function DayNightMath.getPhase(t: number): Phase
	local p = DayNightMath.locate(t)
	return p
end

-- 0..1 progress through the current phase.
function DayNightMath.getPhaseProgress(t: number): number
	local _, into, len = DayNightMath.locate(t)
	if len <= 0 then
		return 0
	end
	return into / len
end

function DayNightMath.getClockTime(t: number): number
	local phase, into, len = DayNightMath.locate(t)
	local r = Config.CLOCK[phase]
	local a = if len > 0 then into / len else 0
	return (r.from + (r.to - r.from) * a) % 24
end

-- Seconds until the next dusk-end (night start). 0 while it is night.
-- Dusk counts as "before night", so it returns the remaining dusk time.
function DayNightMath.secondsUntilNight(t: number): number
	local phase, into = DayNightMath.locate(t)
	local L = lengths()
	if phase == "night" then
		return 0
	elseif phase == "day" then
		return (L[1] - into) + L[2]
	elseif phase == "dusk" then
		return L[2] - into
	end
	-- dawn: remaining dawn + full day + dusk
	return (L[4] - into) + L[1] + L[2]
end

function DayNightMath.isNightDanger(zone: string, phase: string): boolean
	return phase == "night" and Config.DANGER_ZONES_AT_NIGHT[zone] == true
end

local function lerp(a: number, b: number, k: number): number
	return a + (b - a) * k
end

local function lerpRGB(a: { number }, b: { number }, k: number): { number }
	return { lerp(a[1], b[1], k), lerp(a[2], b[2], k), lerp(a[3], b[3], k) }
end

-- nightAmount: 0 = full day lighting, 1 = full night lighting (clamped).
-- Use dusk progress directly, 1 - dawn progress for dawn, 0 for day, 1 for night.
function DayNightMath.lerpLighting(nightAmount: number): Config.LightingValues
	local k = math.clamp(nightAmount, 0, 1)
	local D, N = Config.DAY_LIGHTING, Config.NIGHT_LIGHTING
	return {
		Ambient = lerpRGB(D.Ambient, N.Ambient, k),
		OutdoorAmbient = lerpRGB(D.OutdoorAmbient, N.OutdoorAmbient, k),
		Brightness = lerp(D.Brightness, N.Brightness, k),
		FogColor = lerpRGB(D.FogColor, N.FogColor, k),
		FogStart = lerp(D.FogStart, N.FogStart, k),
		FogEnd = lerp(D.FogEnd, N.FogEnd, k),
	}
end

-- Convenience: night amount for time t.
function DayNightMath.nightAmount(t: number): number
	local phase = DayNightMath.getPhase(t)
	local p = DayNightMath.getPhaseProgress(t)
	if phase == "day" then
		return 0
	elseif phase == "dusk" then
		return p
	elseif phase == "night" then
		return 1
	end
	return 1 - p
end

return DayNightMath
