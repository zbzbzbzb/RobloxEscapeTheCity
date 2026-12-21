--!strict
-- Pure atmosphere rules (no Roblox services, no Instances). The client controller and the server sound
-- attachers call these; all data comes from Configs/Atmosphere/AtmosphereConfig and DayNightConfig.
local Config = require("../Configs/Atmosphere/AtmosphereConfig")
local DayNightConfig = require("../Configs/Atmosphere/DayNightConfig")
local DayNightMath = require("./DayNightMath")

local AtmosphereRules = {}

export type RGB = { number }
export type FogResult = { color: RGB, start: number, finish: number }

local function clamp01(x: number): number
	if x ~= x then
		return 0
	end
	return math.clamp(x, 0, 1)
end

local function lerp(a: number, b: number, k: number): number
	return a + (b - a) * k
end

local function lerpRgb(a: RGB, b: RGB, k: number): RGB
	return { lerp(a[1], b[1], k), lerp(a[2], b[2], k), lerp(a[3], b[3], k) }
end

-- How "night" a phase is for lighting purposes (0 day .. 1 night). Dusk/dawn are halfway.
function AtmosphereRules.nightAmountForPhase(phase: string): number
	if phase == "night" then
		return 1
	elseif phase == "dusk" or phase == "dawn" then
		return 0.5
	end
	return 0
end

function AtmosphereRules.isNightPhase(phase: string): boolean
	return phase == "night" or phase == "dusk"
end

-- Zone profile; an unknown zone falls back to Downtown (so a nil/odd zone never errors).
function AtmosphereRules.zoneProfile(zone: string?)
	local z = if zone then Config.ZONES[zone] else nil
	return z or Config.ZONES.Downtown
end

-- Zone mood for (zone, phase): the zone profile with its phase override merged on top (dawn uses dusk's).
-- Returns a new table; unknown zone -> Downtown, unknown phase -> day.
function AtmosphereRules.zoneMood(zone: string?, phase: string)
	local p: any = AtmosphereRules.zoneProfile(zone)
	local key = if phase == "dawn" then "dusk" else phase
	local over = if p.phases then p.phases[key] else nil
	local out: any = {}
	for f, v in p do
		if f ~= "phases" then
			out[f] = v
		end
	end
	if over then
		for f, v in over do
			out[f] = v
		end
	end
	return out
end

-- Fog for a zone at a given night amount: base day/night fog, pulled toward the zone colour and thickness.
function AtmosphereRules.fog(zone: string?, nightAmount: number, mood: any?): FogResult
	local k = clamp01(nightAmount)
	local day, night = DayNightConfig.DAY_LIGHTING, DayNightConfig.NIGHT_LIGHTING
	local baseColor = lerpRgb(day.FogColor, night.FogColor, k)
	local baseStart = lerp(day.FogStart, night.FogStart, k)
	local baseEnd = lerp(day.FogEnd, night.FogEnd, k)
	local p = mood or AtmosphereRules.zoneProfile(zone)
	-- At night the zone colour is dimmed so a red Dead Zone is dark red, not bright red.
	local dim = lerp(1, Config.NIGHT_ZONE_COLOR_DIM, k)
	local zoneColor: RGB = { p.fogColor[1] * dim, p.fogColor[2] * dim, p.fogColor[3] * dim }
	return {
		color = lerpRgb(baseColor, zoneColor, clamp01(p.fogWeight)),
		start = baseStart * p.fogScale,
		finish = baseEnd * p.fogScale,
	}
end

-- ColorCorrection values for a zone and night amount.
function AtmosphereRules.colorCorrection(zone: string?, nightAmount: number, mood: any?)
	local p = mood or AtmosphereRules.zoneProfile(zone)
	local k = clamp01(nightAmount)
	return {
		tint = p.tint,
		saturation = p.saturation,
		brightness = p.brightness - 0.03 * k,
		contrast = p.contrast,
	}
end

local function mulTint(c: RGB, tint: RGB): RGB
	return { c[1] * tint[1] / 255, c[2] * tint[2] / 255, c[3] * tint[3] / 255 }
end

export type Look = {
	ambient: RGB, outdoorAmbient: RGB, brightness: number,
	fogColor: RGB, fogStart: number, fogEnd: number,
	ccTint: RGB, ccSaturation: number, ccBrightness: number, ccContrast: number,
	density: number, offset: number, atmoColor: RGB, decay: RGB, glare: number, haze: number,
	bloomIntensity: number, bloomSize: number, bloomThreshold: number,
	sunRaysIntensity: number, sunRaysSpread: number,
	exposure: number,
}

-- The full lighting look for a zone and phase (day/dusk/night/dawn): Lighting, Atmosphere, ColorCorrection, Bloom, SunRays.
-- Pure and computed only when the zone or phase changes. Unknown zone -> Downtown, unknown phase -> day.
function AtmosphereRules.look(zone: string?, phase: string): Look
	local k = AtmosphereRules.nightAmountForPhase(phase)
	local name = if DayNightConfig.PHASE_FX[phase] then phase else "day"
	local t = DayNightMath.phaseTarget(name, if name == "dusk" or name == "dawn" then 0.5 else 0)
	local base = t.lighting
	local fx = DayNightConfig.PHASE_FX[name]
	local p = AtmosphereRules.zoneMood(zone, name)
	local fog = AtmosphereRules.fog(zone, k, p)
	local cc = AtmosphereRules.colorCorrection(zone, k, p)
	local dim = lerp(1, Config.NIGHT_ZONE_COLOR_DIM, k)
	local zoneAtmo: RGB = { p.atmoColor[1] * dim, p.atmoColor[2] * dim, p.atmoColor[3] * dim }
	return {
		ambient = mulTint(base.Ambient, p.ambientTint),
		outdoorAmbient = mulTint(base.OutdoorAmbient, p.ambientTint),
		brightness = base.Brightness,
		fogColor = fog.color, fogStart = fog.start, fogEnd = fog.finish,
		ccTint = cc.tint, ccSaturation = cc.saturation, ccBrightness = cc.brightness,
		ccContrast = fx.contrast + cc.contrast,
		density = t.density + p.densityAdd,
		offset = fx.atmosphere.offset,
		atmoColor = lerpRgb(fx.atmosphere.color, zoneAtmo, clamp01(p.atmoWeight)),
		decay = fx.atmosphere.decay,
		glare = fx.atmosphere.glare,
		haze = fx.atmosphere.haze + p.hazeAdd,
		bloomIntensity = fx.bloom.intensity * p.bloomScale,
		bloomSize = fx.bloom.size,
		bloomThreshold = fx.bloom.threshold,
		sunRaysIntensity = fx.sunRays.intensity * p.sunRaysScale,
		sunRaysSpread = fx.sunRays.spread,
		exposure = t.exposure,
	}
end

-- Zone look for (phase, k): lerps between the anchor looks (day -> dusk -> night -> dawn -> day), floors applied.
-- k = progress through the phase. Returns a fresh clamped Look. Pure; call when zone/phase changes, not per frame.
function AtmosphereRules.lookAt(zone: string?, phase: string, k: number): Look
	local a, b, raw = DayNightMath.segment(phase, k)
	local la = AtmosphereRules.safeLook(zone, a)
	if a == b or raw <= 0 then
		return la
	end
	local lb = AtmosphereRules.safeLook(zone, b)
	local t = raw * raw * (3 - 2 * raw)
	local out: any = {}
	local sa: any, sb: any = la, lb
	for f, x in sa do
		local y = sb[f]
		out[f] = if type(x) == "table" then lerpRgb(x, y, t) else lerp(x, y, t)
	end
	return AtmosphereRules.clampLook(out :: Look)
end

local function clampRange(v: number, name: string): number
	local r = DayNightConfig.RANGES[name]
	return math.clamp(v, r[1], r[2])
end

local function clampRgb(c: RGB): RGB
	local r = DayNightConfig.RANGES.Channel
	return { math.clamp(c[1], r[1], r[2]), math.clamp(c[2], r[1], r[2]), math.clamp(c[3], r[1], r[2]) }
end

-- look() forced into RANGES and above the night floors. The controller applies this, so a bad tweak
-- in the config can never produce an invisible night or an invalid property value.
function AtmosphereRules.safeLook(zone: string?, phase: string): Look
	return AtmosphereRules.clampLook(AtmosphereRules.look(zone, phase))
end

-- Clamp a Look in place into RANGES and above the night floors.
function AtmosphereRules.clampLook(l: Look): Look
	local C = DayNightConfig
	l.brightness = clampRange(math.max(l.brightness, C.MIN_NIGHT_BRIGHTNESS), "Brightness")
	l.ambient = clampRgb(DayNightMath.liftToAverage(l.ambient, C.MIN_NIGHT_AMBIENT))
	l.outdoorAmbient = clampRgb(DayNightMath.liftToAverage(l.outdoorAmbient, math.max(C.MIN_NIGHT_AMBIENT, C.MIN_NIGHT_OUTDOOR_AMBIENT)))
	l.fogColor = clampRgb(l.fogColor)
	l.fogEnd = clampRange(math.max(l.fogEnd, C.MIN_FOG_END), "FogEnd")
	l.fogStart = math.min(clampRange(l.fogStart, "FogStart"), l.fogEnd - 1)
	l.ccTint = clampRgb(l.ccTint)
	l.ccSaturation = clampRange(l.ccSaturation, "Saturation")
	l.ccBrightness = clampRange(math.max(l.ccBrightness, C.MIN_CC_BRIGHTNESS), "CcBrightness")
	l.ccContrast = clampRange(l.ccContrast, "Contrast")
	l.density = clampRange(l.density, "Density")
	l.offset = clampRange(l.offset, "Offset")
	l.atmoColor = clampRgb(l.atmoColor)
	l.decay = clampRgb(l.decay)
	l.glare = clampRange(l.glare, "Glare")
	l.haze = clampRange(l.haze, "Haze")
	l.bloomIntensity = clampRange(l.bloomIntensity, "BloomIntensity")
	l.bloomSize = clampRange(l.bloomSize, "BloomSize")
	l.bloomThreshold = clampRange(l.bloomThreshold, "BloomThreshold")
	l.sunRaysIntensity = clampRange(l.sunRaysIntensity, "SunRaysIntensity")
	l.sunRaysSpread = clampRange(l.sunRaysSpread, "SunRaysSpread")
	l.exposure = clampRange(l.exposure, "Exposure")
	return l
end

-- A Look as a flat number array (fixed order, see LOOK_FIELDS) so the controller can blend it with one loop and no allocation.
local LOOK_FIELDS: { string } = {
	"ambient", "outdoorAmbient", "brightness", "fogColor", "fogStart", "fogEnd", "ccTint", "ccSaturation", "ccBrightness",
	"ccContrast", "density", "offset", "atmoColor", "decay", "glare", "haze", "bloomIntensity", "bloomSize",
	"bloomThreshold", "sunRaysIntensity", "sunRaysSpread", "exposure",
}
AtmosphereRules.LOOK_FIELDS = LOOK_FIELDS

local VEC3: { [string]: boolean } = { ambient = true, outdoorAmbient = true, fogColor = true, ccTint = true, atmoColor = true, decay = true }

-- Start index of each field inside the flat array.
local INDEX: { [string]: number } = {}
do
	local n = 1
	for _, f in LOOK_FIELDS do
		INDEX[f] = n
		n += if VEC3[f] then 3 else 1
	end
end
AtmosphereRules.LOOK_INDEX = INDEX

function AtmosphereRules.packLook(l: Look): { number }
	local out: { number } = {}
	local src: any = l
	for _, f in LOOK_FIELDS do
		local v = src[f]
		if type(v) == "table" then
			table.insert(out, v[1])
			table.insert(out, v[2])
			table.insert(out, v[3])
		else
			table.insert(out, v)
		end
	end
	return out
end

-- Move `cur` toward `target` by fraction k (0..1), in place. Returns the largest remaining difference.
function AtmosphereRules.blendPacked(cur: { number }, target: { number }, k: number): number
	local worst = 0
	for i = 1, #target do
		local d = target[i] - cur[i]
		cur[i] += d * k
		worst = math.max(worst, math.abs(d))
	end
	return worst
end

-- True when r clearly beats g and b (used for the Dead Zone).
function AtmosphereRules.isRedDominant(c: RGB): boolean
	return c[1] > c[2] * 1.5 and c[1] > c[3] * 1.5
end

-- Music: which track and volume for a zone/phase. Placeholder ids still return (the controller skips them).
function AtmosphereRules.music(zone: string?, phase: string): (string, number)
	local m = (if zone then Config.MUSIC[zone] else nil) or Config.MUSIC.Downtown
	local id = if AtmosphereRules.isNightPhase(phase) then m.night else m.day
	return id, m.volume
end

-- Ambience bed key (a key of Config.AMBIENCE), or nil for none.
function AtmosphereRules.ambienceKey(zone: string?, phase: string): string?
	local night = AtmosphereRules.isNightPhase(phase)
	if zone == "DeadZone" or zone == "Gate" then
		return "deadHum"
	elseif zone == "Wastes" then
		return "windWastes"
	elseif night then
		return "nightBed"
	end
	return "cityDay"
end

-- Do howls play here and now?
function AtmosphereRules.howlsActive(zone: string?, phase: string): boolean
	if zone ~= nil and Config.ALWAYS_HOWL[zone] then
		return true
	end
	return phase == "night"
end

-- Seconds until the next howl. `r` in 0..1 is a random number (injected so tests are deterministic).
-- Dead Zone / Wastes at night howl more often (x0.6).
function AtmosphereRules.nextHowlDelay(zone: string?, phase: string, r: number): number
	local d = lerp(Config.HOWL_MIN_SECONDS, Config.HOWL_MAX_SECONDS, clamp01(r))
	if phase == "night" and zone ~= nil and Config.ALWAYS_HOWL[zone] then
		d *= 0.6
	end
	return d
end

-- Which howl id for r in 0..1.
function AtmosphereRules.pickHowl(r: number): string
	local ids = Config.HOWL_IDS
	local i = math.clamp(math.floor(clamp01(r) * #ids) + 1, 1, #ids)
	return ids[i]
end

-- Monster warning: 0 (far) .. 1 (touching) for a distance and warn radius.
function AtmosphereRules.warningLevel(distance: number, radius: number): number
	if distance ~= distance or radius <= 0 or distance >= radius then
		return 0
	end
	return clamp01(1 - math.max(distance, 0) / radius)
end

function AtmosphereRules.monsterSounds(monsterId: string?)
	return (if monsterId then Config.MONSTERS[monsterId] else nil) or Config.MONSTER_FALLBACK
end

-- Should a warning stinger play for this monster now? lastWarnAt is nil if never.
function AtmosphereRules.shouldWarn(distance: number, monsterId: string?, lastWarnAt: number?, now: number): boolean
	local s = AtmosphereRules.monsterSounds(monsterId)
	if AtmosphereRules.warningLevel(distance, s.warnRadius) <= 0 then
		return false
	end
	return lastWarnAt == nil or now - lastWarnAt >= Config.WARN_COOLDOWN
end

-- Engine pitch from speed: idle at 0, top at maxSpeed.
function AtmosphereRules.enginePitch(kind: string, speed: number, maxSpeed: number): number
	local v = Config.VEHICLES[kind]
	if not v then
		return 1
	end
	local k = if maxSpeed > 0 then clamp01(math.abs(speed) / maxSpeed) else 0
	return lerp(v.minPitch, v.maxPitch, k)
end

-- Move `current` toward `target` over `seconds` at most dt*(1/seconds) per step.
function AtmosphereRules.fadeStep(current: number, target: number, dt: number, seconds: number): number
	if seconds <= 0 then
		return target
	end
	local step = math.max(dt, 0) / seconds
	if current < target then
		return math.min(target, current + step)
	end
	return math.max(target, current - step)
end

local function badId(v: any): boolean
	return type(v) ~= "string" or string.match(v, "^rbxassetid://%d+$") == nil
end

-- Every sound id in the config must be a string "rbxassetid://<digits>". Returns a list of problems.
function AtmosphereRules.validate(): { string }
	local bad: { string } = {}
	for zone, m in Config.MUSIC do
		if badId(m.day) then table.insert(bad, "MUSIC." .. zone .. ".day") end
		if badId(m.night) then table.insert(bad, "MUSIC." .. zone .. ".night") end
	end
	for key, a in Config.AMBIENCE do
		if badId(a.id) then table.insert(bad, "AMBIENCE." .. key) end
	end
	for i, id in Config.HOWL_IDS do
		if badId(id) then table.insert(bad, "HOWL_IDS." .. i) end
	end
	local function walk(group: string, t: { [string]: any }, fields: { string })
		for name, entry in t do
			for _, f in fields do
				if badId(entry[f]) then table.insert(bad, group .. "." .. name .. "." .. f) end
			end
		end
	end
	walk("MONSTERS", Config.MONSTERS, { "idle", "aggro", "attack", "hurt", "death", "loop", "warn" })
	walk("VEHICLES", Config.VEHICLES, { "engine" })
	walk("WEAPONS", Config.WEAPONS, { "fire", "reload", "hit" })
	return bad
end

return AtmosphereRules
