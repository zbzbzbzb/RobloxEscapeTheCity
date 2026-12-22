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

-- Seconds until the next start of day (dawn end). 0 while it is day.
-- Dawn returns the remaining dawn; night adds the dawn; dusk adds the full night and dawn.
function DayNightMath.secondsUntilDay(t: number): number
	local phase, into = DayNightMath.locate(t)
	local L = lengths()
	if phase == "day" then
		return 0
	elseif phase == "dawn" then
		return L[4] - into
	elseif phase == "night" then
		return (L[3] - into) + L[4]
	end
	return (L[2] - into) + L[3] + L[4]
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

local function avg(c: { number }): number
	return (c[1] + c[2] + c[3]) / 3
end

-- Scale a colour up (never down) so its channel average reaches `floor`.
function DayNightMath.liftToAverage(c: { number }, floor: number): { number }
	local a = avg(c)
	if a >= floor then
		return c
	end
	if a <= 0 then
		return { floor, floor, floor }
	end
	local m = floor / a
	return { math.min(255, c[1] * m), math.min(255, c[2] * m), math.min(255, c[3] * m) }
end

-- Night floors from the config: brightness, ambient and fog distance never drop below them.
function DayNightMath.applyFloors(v: Config.LightingValues): Config.LightingValues
	v.Brightness = math.max(v.Brightness, Config.MIN_NIGHT_BRIGHTNESS)
	v.Ambient = DayNightMath.liftToAverage(v.Ambient, Config.MIN_NIGHT_AMBIENT)
	v.OutdoorAmbient = DayNightMath.liftToAverage(v.OutdoorAmbient, Config.MIN_NIGHT_AMBIENT)
	v.FogEnd = math.max(v.FogEnd, Config.MIN_FOG_END)
	return v
end

-- nightAmount: 0 = full day lighting, 1 = full night lighting (clamped).
-- Use dusk progress directly, 1 - dawn progress for dawn, 0 for day, 1 for night.
function DayNightMath.lerpLighting(nightAmount: number): Config.LightingValues
	local k = math.clamp(nightAmount, 0, 1)
	local D, N = Config.DAY_LIGHTING, Config.NIGHT_LIGHTING
	return DayNightMath.applyFloors({
		Ambient = lerpRGB(D.Ambient, N.Ambient, k),
		OutdoorAmbient = lerpRGB(D.OutdoorAmbient, N.OutdoorAmbient, k),
		Brightness = lerp(D.Brightness, N.Brightness, k),
		FogColor = lerpRGB(D.FogColor, N.FogColor, k),
		FogStart = lerp(D.FogStart, N.FogStart, k),
		FogEnd = lerp(D.FogEnd, N.FogEnd, k),
	})
end

-- Global Atmosphere look between the day and night phase looks (zone moods are added on the client).
function DayNightMath.lerpAtmosphere(nightAmount: number)
	local k = math.clamp(nightAmount, 0, 1)
	local D, N = Config.PHASE_FX.day.atmosphere, Config.PHASE_FX.night.atmosphere
	return {
		Density = lerp(Config.DAY_DENSITY, Config.NIGHT_DENSITY, k),
		Offset = lerp(D.offset, N.offset, k),
		Glare = lerp(D.glare, N.glare, k),
		Haze = lerp(D.haze, N.haze, k),
		Color = lerpRGB(D.color, N.color, k),
		Decay = lerpRGB(D.decay, N.decay, k),
	}
end

-- Phase anchors: the look each named phase has at its centre. Dusk/dawn lighting comes from DUSK_LIGHTING.
local function anchorLighting(name: string): Config.LightingValues
	if name == "day" then
		return Config.DAY_LIGHTING
	elseif name == "night" then
		return Config.NIGHT_LIGHTING
	end
	return Config.DUSK_LIGHTING
end

-- Which two anchors a (phase, k) sits between, and how far (0..1). Order: day -> dusk -> night -> dawn -> day.
-- Dusk: first half day->dusk, second half dusk->night. Dawn: night->dawn, then dawn->day. Day and night are steady.
function DayNightMath.segment(phase: string, k: number): (string, string, number)
	local p = math.clamp(if k == k then k else 0, 0, 1)
	if phase == "dusk" then
		if p < 0.5 then
			return "day", "dusk", p * 2
		end
		return "dusk", "night", (p - 0.5) * 2
	elseif phase == "dawn" then
		if p < 0.5 then
			return "night", "dawn", p * 2
		end
		return "dawn", "day", (p - 0.5) * 2
	elseif phase == "night" then
		return "night", "night", 0
	end
	return "day", "day", 0
end

local function smooth(t: number): number
	return t * t * (3 - 2 * t)
end

export type Target = {
	lighting: Config.LightingValues,
	exposure: number,
	density: number,
	contrast: number,
	atmosphere: { Offset: number, Glare: number, Haze: number, Color: { number }, Decay: { number } },
	bloom: { Intensity: number, Size: number, Threshold: number },
	sunRays: { Intensity: number, Spread: number },
}

local function densityOf(name: string): number
	if name == "day" then
		return Config.DAY_DENSITY
	elseif name == "night" then
		return Config.NIGHT_DENSITY
	end
	return (Config.DAY_DENSITY + Config.NIGHT_DENSITY) / 2
end

-- Full global lighting target for (phase, k): Lighting, exposure, Atmosphere, Bloom, SunRays, contrast.
-- k = progress through the phase (0..1). Smoothly lerped, then clamped to the night floors. Pure.
function DayNightMath.phaseTarget(phase: string, k: number): Target
	local a, b, raw = DayNightMath.segment(phase, k)
	local t = smooth(raw)
	local A, B = anchorLighting(a), anchorLighting(b)
	local xa, xb = Config.PHASE_FX[a], Config.PHASE_FX[b]
	local fa, fb = xa.atmosphere, xb.atmosphere
	local lighting = DayNightMath.applyFloors({
		Ambient = lerpRGB(A.Ambient, B.Ambient, t),
		OutdoorAmbient = lerpRGB(A.OutdoorAmbient, B.OutdoorAmbient, t),
		Brightness = lerp(A.Brightness, B.Brightness, t),
		FogColor = lerpRGB(A.FogColor, B.FogColor, t),
		FogStart = lerp(A.FogStart, B.FogStart, t),
		FogEnd = lerp(A.FogEnd, B.FogEnd, t),
	})
	lighting.OutdoorAmbient = DayNightMath.liftToAverage(lighting.OutdoorAmbient, Config.MIN_NIGHT_OUTDOOR_AMBIENT)
	return {
		lighting = lighting,
		exposure = lerp(Config.EXPOSURE[a], Config.EXPOSURE[b], t),
		density = lerp(densityOf(a), densityOf(b), t),
		contrast = lerp(xa.contrast, xb.contrast, t),
		atmosphere = {
			Offset = lerp(fa.offset, fb.offset, t),
			Glare = lerp(fa.glare, fb.glare, t),
			Haze = lerp(fa.haze, fb.haze, t),
			Color = lerpRGB(fa.color, fb.color, t),
			Decay = lerpRGB(fa.decay, fb.decay, t),
		},
		bloom = {
			Intensity = lerp(xa.bloom.intensity, xb.bloom.intensity, t),
			Size = lerp(xa.bloom.size, xb.bloom.size, t),
			Threshold = lerp(xa.bloom.threshold, xb.bloom.threshold, t),
		},
		sunRays = {
			Intensity = lerp(xa.sunRays.intensity, xb.sunRays.intensity, t),
			Spread = lerp(xa.sunRays.spread, xb.sunRays.spread, t),
		},
	}
end

-- Same, for a time t in seconds into the cycle.
function DayNightMath.targetAtTime(t: number): Target
	local phase, into, len = DayNightMath.locate(t)
	return DayNightMath.phaseTarget(phase, if len > 0 then into / len else 0)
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
