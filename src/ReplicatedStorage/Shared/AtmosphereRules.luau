--!strict
-- Pure atmosphere rules (no Roblox services, no Instances). The client controller and the server sound
-- attachers call these; all data comes from Configs/Atmosphere/AtmosphereConfig and DayNightConfig.
local Config = require("../Configs/Atmosphere/AtmosphereConfig")
local DayNightConfig = require("../Configs/Atmosphere/DayNightConfig")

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

-- Fog for a zone at a given night amount: base day/night fog, pulled toward the zone colour and thickness.
function AtmosphereRules.fog(zone: string?, nightAmount: number): FogResult
	local k = clamp01(nightAmount)
	local day, night = DayNightConfig.DAY_LIGHTING, DayNightConfig.NIGHT_LIGHTING
	local baseColor = lerpRgb(day.FogColor, night.FogColor, k)
	local baseStart = lerp(day.FogStart, night.FogStart, k)
	local baseEnd = lerp(day.FogEnd, night.FogEnd, k)
	local p = AtmosphereRules.zoneProfile(zone)
	-- At night the zone colour is dimmed so a red Dead Zone is dark red, not bright red.
	local dim = lerp(1, 0.55, k)
	local zoneColor: RGB = { p.fogColor[1] * dim, p.fogColor[2] * dim, p.fogColor[3] * dim }
	return {
		color = lerpRgb(baseColor, zoneColor, clamp01(p.fogWeight)),
		start = baseStart * p.fogScale,
		finish = baseEnd * p.fogScale,
	}
end

-- ColorCorrection values for a zone and night amount.
function AtmosphereRules.colorCorrection(zone: string?, nightAmount: number)
	local p = AtmosphereRules.zoneProfile(zone)
	local k = clamp01(nightAmount)
	return {
		tint = p.tint,
		saturation = p.saturation,
		brightness = p.brightness - 0.03 * k,
	}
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
