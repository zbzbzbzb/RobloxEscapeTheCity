--!nocheck
-- Spec for AtmosphereConfig / AtmosphereRules (pure). Run on the real Luau VM with output/luau_run.mjs.
local Rules = require("../src/ReplicatedStorage/Shared/AtmosphereRules")
local Config = require("../src/ReplicatedStorage/Configs/Atmosphere/AtmosphereConfig")
local Roster = require("../src/ReplicatedStorage/Configs/Monsters/MonsterRosterConfig")
local CarConfig = require("../src/ReplicatedStorage/Configs/Vehicles/CarConfig")
local BikeConfig = require("../src/ReplicatedStorage/Configs/Vehicles/BikeConfig")

local passed, failed = 0, 0
local function test(name, fn)
	local ok, err = pcall(fn)
	if ok then
		passed += 1
		print("PASS " .. name)
	else
		failed += 1
		print("FAIL " .. name .. ": " .. tostring(err))
	end
end
local function eq(a, b)
	if a ~= b then
		error(("expected %s, got %s"):format(tostring(b), tostring(a)), 2)
	end
end
local function near(a, b, e)
	if math.abs(a - b) > (e or 1e-6) then
		error(("expected ~%s, got %s"):format(tostring(b), tostring(a)), 2)
	end
end

local ZONES = { "Downtown", "Suburbs", "Industrial", "Wastes", "DeadZone", "Gate" }
local WEAPONS = { "Bat", "Daybreaker", "Flamethrower", "GrenadeLauncher", "Knife", "LMG", "Minigun", "Pistol",
	"PlasmaCannon", "Railgun", "Revolver", "Rifle", "SMG", "Shotgun", "Sniper", "TeslaRifle" }

test("every sound id in AtmosphereConfig is a well-formed rbxassetid", function()
	local bad = Rules.validate()
	eq(#bad, 0)
end)

test("validate catches a bad id", function()
	local old = Config.HOWL_IDS[1]
	Config.HOWL_IDS[1] = "http://nope"
	local bad = Rules.validate()
	Config.HOWL_IDS[1] = old
	eq(#bad, 1)
	eq(bad[1], "HOWL_IDS.1")
end)

test("every zone has music, fog and colour settings", function()
	for _, z in ZONES do
		assert(Config.MUSIC[z], z .. " music")
		assert(Config.ZONES[z], z .. " zone profile")
	end
end)

test("every weapon config has fire/reload/hit sounds that come from AtmosphereConfig", function()
	for _, name in WEAPONS do
		local c = require("../src/ReplicatedStorage/Configs/Weapons/" .. name .. "Config")
		assert(type(c.sounds) == "table", name .. " sounds")
		for _, k in { "fire", "reload", "hit" } do
			assert(type(c.sounds[k]) == "string", name .. "." .. k)
		end
		assert(c.sounds == Config.WEAPONS[c.id], name .. " is not the AtmosphereConfig entry")
	end
end)

test("every monster in the roster has all sound slots, and a warn radius and loop in AtmosphereConfig", function()
	local n = 0
	for id, e in Roster do
		n += 1
		for _, k in { "idle", "aggro", "attack", "hurt", "death" } do
			assert(type(e.sounds[k]) == "string", id .. "." .. k)
		end
		local m = Config.MONSTERS[id]
		assert(m, id .. " missing in AtmosphereConfig.MONSTERS")
		assert(type(m.loop) == "string" and type(m.warn) == "string" and m.warnRadius > 0, id)
	end
	eq(n, 14)
end)

test("every vehicle kind has an engine entry", function()
	for _, kind in { "Car", "ArmouredTruck" } do
		assert(CarConfig[kind] and Config.VEHICLES[kind], kind)
	end
	for _, kind in { "Bicycle", "Motorbike" } do
		assert(BikeConfig[kind] and Config.VEHICLES[kind], kind)
	end
end)

test("DeadZone fog is red-dominant by day and by night", function()
	for _, night in { 0, 0.5, 1 } do
		local f = Rules.fog("DeadZone", night)
		assert(Rules.isRedDominant(f.color), "not red at night amount " .. night .. ": " .. table.concat(f.color, ","))
	end
end)

test("DeadZone night fog is red-dominant, dark and thicker than every other zone", function()
	local dz = Rules.fog("DeadZone", 1)
	for _, z in { "Downtown", "Suburbs", "Industrial", "Wastes" } do
		local f = Rules.fog(z, 1)
		assert(not Rules.isRedDominant(f.color), z .. " should not be red")
		assert(dz.finish < f.finish, z .. " fog should be thinner than DeadZone's")
	end
	local sum = dz.color[1] + dz.color[2] + dz.color[3]
	assert(sum < 255, "dead zone night fog should be dark: " .. sum)
end)

test("fog gets thicker (smaller end) with each ring by day", function()
	local last = math.huge
	for _, z in { "Downtown", "Suburbs", "Industrial", "Wastes", "DeadZone" } do
		local f = Rules.fog(z, 0)
		assert(f.finish < last, z)
		last = f.finish
	end
end)

test("fog with an unknown or nil zone falls back to Downtown and never errors", function()
	eq(Rules.fog(nil, 0).finish, Rules.fog("Downtown", 0).finish)
	eq(Rules.fog("Nowhere", 1).finish, Rules.fog("Downtown", 1).finish)
	eq(Rules.fog("Wastes", 5).finish, Rules.fog("Wastes", 1).finish) -- clamped
	eq(Rules.fog("Wastes", 0 / 0).finish, Rules.fog("Wastes", 0).finish) -- NaN treated as day
end)

test("nightAmountForPhase", function()
	eq(Rules.nightAmountForPhase("day"), 0)
	eq(Rules.nightAmountForPhase("dusk"), 0.5)
	eq(Rules.nightAmountForPhase("night"), 1)
	eq(Rules.nightAmountForPhase("dawn"), 0.5)
	eq(Rules.nightAmountForPhase("bogus"), 0)
end)

test("music follows the zone and switches day/night track", function()
	Config.MUSIC.Suburbs.day = "rbxassetid://111"
	Config.MUSIC.Suburbs.night = "rbxassetid://222"
	eq((Rules.music("Suburbs", "day")), "rbxassetid://111")
	eq((Rules.music("Suburbs", "night")), "rbxassetid://222")
	eq((Rules.music("Suburbs", "dusk")), "rbxassetid://222")
	eq((Rules.music("Suburbs", "dawn")), "rbxassetid://111")
	local _, vol = Rules.music("Suburbs", "day")
	eq(vol, Config.MUSIC.Suburbs.volume)
	Config.MUSIC.Suburbs.day = "rbxassetid://0"
	Config.MUSIC.Suburbs.night = "rbxassetid://0"
	local id = Rules.music(nil, "day")
	eq(id, Config.MUSIC.Downtown.day)
end)

test("ambience: city by day, night bed at night, wind in the Wastes, hum in the Dead Zone", function()
	eq(Rules.ambienceKey("Downtown", "day"), "cityDay")
	eq(Rules.ambienceKey("Suburbs", "night"), "nightBed")
	eq(Rules.ambienceKey("Wastes", "day"), "windWastes")
	eq(Rules.ambienceKey("Wastes", "night"), "windWastes")
	eq(Rules.ambienceKey("DeadZone", "day"), "deadHum")
	for _, k in { "cityDay", "nightBed", "windWastes", "deadHum" } do
		assert(Config.AMBIENCE[k], k)
	end
end)

test("howls: night anywhere, always in Wastes/DeadZone, never by day in the safe zones", function()
	eq(Rules.howlsActive("Downtown", "night"), true)
	eq(Rules.howlsActive("Downtown", "day"), false)
	eq(Rules.howlsActive("Suburbs", "dawn"), false)
	eq(Rules.howlsActive("Wastes", "day"), true)
	eq(Rules.howlsActive("DeadZone", "day"), true)
	eq(Rules.howlsActive(nil, "night"), true)
	eq(Rules.howlsActive(nil, "day"), false)
end)

test("howl delay stays inside the configured range and is shorter in the Wastes at night", function()
	near(Rules.nextHowlDelay("Downtown", "night", 0), Config.HOWL_MIN_SECONDS)
	near(Rules.nextHowlDelay("Downtown", "night", 1), Config.HOWL_MAX_SECONDS)
	near(Rules.nextHowlDelay("Downtown", "night", -3), Config.HOWL_MIN_SECONDS)
	near(Rules.nextHowlDelay("Wastes", "night", 1), Config.HOWL_MAX_SECONDS * 0.6)
	near(Rules.nextHowlDelay("Wastes", "day", 1), Config.HOWL_MAX_SECONDS)
end)

test("pickHowl always returns a listed id, even for r=1 or out of range", function()
	for _, r in { 0, 0.5, 0.999, 1, 7, -1 } do
		assert(table.find(Config.HOWL_IDS, Rules.pickHowl(r)))
	end
end)

test("warningLevel: 0 beyond the radius, 1 when touching, rising as it nears", function()
	eq(Rules.warningLevel(100, 50), 0)
	eq(Rules.warningLevel(50, 50), 0)
	eq(Rules.warningLevel(0, 50), 1)
	near(Rules.warningLevel(25, 50), 0.5)
	assert(Rules.warningLevel(10, 50) > Rules.warningLevel(30, 50))
	eq(Rules.warningLevel(0 / 0, 50), 0)
	eq(Rules.warningLevel(5, 0), 0)
	eq(Rules.warningLevel(-5, 50), 1)
end)

test("shouldWarn: in range once, then blocked by the cooldown, then allowed again", function()
	local r = Config.MONSTERS.Wastes_Howler.warnRadius
	eq(Rules.shouldWarn(r + 1, "Wastes_Howler", nil, 100), false)
	eq(Rules.shouldWarn(r - 1, "Wastes_Howler", nil, 100), true)
	eq(Rules.shouldWarn(r - 1, "Wastes_Howler", 100, 100 + Config.WARN_COOLDOWN - 1), false)
	eq(Rules.shouldWarn(r - 1, "Wastes_Howler", 100, 100 + Config.WARN_COOLDOWN), true)
	-- unknown monster uses the fallback radius
	eq(Rules.shouldWarn(Config.MONSTER_FALLBACK.warnRadius - 1, "Mystery", nil, 0), true)
	eq(Rules.shouldWarn(1, nil, nil, 0), true)
end)

test("bigger monsters warn from further away", function()
	assert(Config.MONSTERS.DeadZone_HiveMother.warnRadius > Config.MONSTERS.Downtown_Shambler.warnRadius)
end)

test("enginePitch rises with speed, clamps, and unknown kinds give 1", function()
	local v = Config.VEHICLES.Car
	near(Rules.enginePitch("Car", 0, 70), v.minPitch)
	near(Rules.enginePitch("Car", 70, 70), v.maxPitch)
	near(Rules.enginePitch("Car", 500, 70), v.maxPitch)
	near(Rules.enginePitch("Car", -70, 70), v.maxPitch)
	assert(Rules.enginePitch("Car", 40, 70) > Rules.enginePitch("Car", 10, 70))
	eq(Rules.enginePitch("Hovercraft", 10, 70), 1)
	near(Rules.enginePitch("Car", 10, 0), v.minPitch)
end)

test("fadeStep moves toward the target without overshooting", function()
	near(Rules.fadeStep(0, 1, 1, 4), 0.25)
	eq(Rules.fadeStep(0.9, 1, 1, 4), 1)
	near(Rules.fadeStep(1, 0, 1, 4), 0.75)
	eq(Rules.fadeStep(0.1, 0, 1, 4), 0)
	eq(Rules.fadeStep(0.5, 0.2, 1, 0), 0.2)
	eq(Rules.fadeStep(0.5, 0.5, 1, 4), 0.5)
end)

test("colorCorrection: DeadZone tints red (R above G and B)", function()
	local c = Rules.colorCorrection("DeadZone", 1)
	assert(c.tint[1] > c.tint[2] and c.tint[1] > c.tint[3])
	assert(c.brightness < Rules.colorCorrection("Downtown", 1).brightness)
end)

test("every zone has a music entry and an atmosphere entry with all fields", function()
	for _, z in ZONES do
		local m = Config.MUSIC[z]
		assert(m and type(m.day) == "string" and type(m.night) == "string" and m.volume > 0 and m.volume <= 1, z .. " music")
		local a = Config.ZONES[z]
		assert(a and #a.fogColor == 3 and #a.tint == 3 and type(a.fogScale) == "number", z .. " atmosphere")
	end
end)

test("DeadZone fog and tint are red-dominant (R>G, R>B) and darker than Downtown", function()
	local z = Config.ZONES.DeadZone
	assert(z.fogColor[1] > z.fogColor[2] and z.fogColor[1] > z.fogColor[3], "fogColor")
	assert(z.tint[1] > z.tint[2] and z.tint[1] > z.tint[3], "tint")
	for _, k in { 0, 1 } do
		local d, t = Rules.fog("DeadZone", k), Rules.fog("Downtown", k)
		assert(d.color[1] > d.color[2] and d.color[1] > d.color[3], "blended fog not red at " .. k)
		-- Downtown night fog is already near-black ({8,10,20}), so "darker than Downtown" is only meaningful by day;
		-- at night the Dead Zone is checked as dark in absolute terms instead.
		if k == 0 then
			assert(d.color[1] + d.color[2] + d.color[3] < t.color[1] + t.color[2] + t.color[3], "not darker by day")
		else
			assert(d.color[1] + d.color[2] + d.color[3] < 255, "not dark at night")
		end
		assert(d.finish < t.finish, "not thicker at " .. k)
	end
	assert(Rules.colorCorrection("DeadZone", 0).brightness < Rules.colorCorrection("Downtown", 0).brightness)
end)

test("night tracks differ from day tracks when distinct ids are configured (each zone has separate slots)", function()
	local saved = {}
	for i, z in ZONES do
		saved[z] = { Config.MUSIC[z].day, Config.MUSIC[z].night }
		Config.MUSIC[z].day = "rbxassetid://" .. (100 + i)
		Config.MUSIC[z].night = "rbxassetid://" .. (200 + i)
	end
	for _, z in ZONES do
		local day, night = Rules.music(z, "day"), Rules.music(z, "night")
		assert(day ~= night, z .. " day == night")
	end
	for _, z in ZONES do
		Config.MUSIC[z].day, Config.MUSIC[z].night = saved[z][1], saved[z][2]
	end
end)

test("fog and colour blend clamp at nightAmount 0 and 1", function()
	for _, z in ZONES do
		local f0, fm, f1 = Rules.fog(z, 0), Rules.fog(z, -5), Rules.fog(z, 1)
		local fp = Rules.fog(z, 9)
		for i = 1, 3 do
			near(f0.color[i], fm.color[i])
			near(f1.color[i], fp.color[i])
		end
		near(f0.start, fm.start)
		near(f1.finish, fp.finish)
		near(Rules.colorCorrection(z, 0).brightness, Rules.colorCorrection(z, -2).brightness)
		near(Rules.colorCorrection(z, 1).brightness, Rules.colorCorrection(z, 7).brightness)
	end
end)

test("howls are silent by day/dawn in safe zones and play at night", function()
	for _, z in { "Downtown", "Suburbs", "Industrial" } do
		eq(Rules.howlsActive(z, "day"), false)
		eq(Rules.howlsActive(z, "dawn"), false)
		eq(Rules.howlsActive(z, "night"), true)
	end
end)

test("every roster monster has a warning-sound profile with a positive range and volume", function()
	for id in Roster do
		local s = Rules.monsterSounds(id)
		assert(s ~= Config.MONSTER_FALLBACK, id .. " uses the fallback")
		assert(s.warnRadius > 0 and type(s.warn) == "string" and Config.WARN_VOLUME > 0, id)
		assert(Rules.shouldWarn(s.warnRadius / 2, id, nil, 100), id)
	end
end)

test("every vehicle kind has engine, horn and crash ids", function()
	for _, kind in { "Bicycle", "Motorbike", "Car", "ArmouredTruck" } do
		local v = Config.VEHICLES[kind]
		for _, k in { "engine", "horn", "crash" } do
			assert(type(v[k]) == "string", kind .. "." .. k)
		end
		assert(v.minPitch < v.maxPitch, kind)
	end
end)

-- ===== Lighting look: every zone x phase =====
local DN = require("../src/ReplicatedStorage/Configs/Atmosphere/DayNightConfig")
local PHASES = { "day", "dusk", "night", "dawn" }
local R = DN.RANGES
local function inRange(v, name, ctx)
	assert(type(v) == "number" and v == v, ctx .. " " .. name .. " not a number")
	assert(v >= R[name][1] and v <= R[name][2], ("%s %s=%s outside [%s,%s]"):format(ctx, name, tostring(v), R[name][1], R[name][2]))
end
local function rgbOk(c, ctx)
	assert(type(c) == "table" and #c == 3, ctx .. " not rgb")
	for i = 1, 3 do inRange(c[i], "Channel", ctx) end
end
local function avg(c) return (c[1] + c[2] + c[3]) / 3 end
local function checkLook(l, ctx)
	for _, f in { "ambient", "outdoorAmbient", "fogColor", "ccTint", "atmoColor", "decay" } do rgbOk(l[f], ctx .. " " .. f) end
	inRange(l.brightness, "Brightness", ctx)
	inRange(l.fogStart, "FogStart", ctx)
	inRange(l.fogEnd, "FogEnd", ctx)
	assert(l.fogStart < l.fogEnd, ctx .. " fogStart >= fogEnd")
	inRange(l.ccSaturation, "Saturation", ctx)
	inRange(l.ccBrightness, "CcBrightness", ctx)
	inRange(l.ccContrast, "Contrast", ctx)
	inRange(l.density, "Density", ctx)
	inRange(l.offset, "Offset", ctx)
	inRange(l.glare, "Glare", ctx)
	inRange(l.haze, "Haze", ctx)
	inRange(l.bloomIntensity, "BloomIntensity", ctx)
	inRange(l.bloomSize, "BloomSize", ctx)
	inRange(l.bloomThreshold, "BloomThreshold", ctx)
	inRange(l.sunRaysIntensity, "SunRaysIntensity", ctx)
	inRange(l.sunRaysSpread, "SunRaysSpread", ctx)
end
local function checkFloors(l, ctx)
	assert(l.brightness >= DN.MIN_NIGHT_BRIGHTNESS, ctx .. " brightness below MIN_NIGHT_BRIGHTNESS")
	assert(avg(l.ambient) >= DN.MIN_NIGHT_AMBIENT - 1e-9, ctx .. " ambient below floor: " .. avg(l.ambient))
	assert(avg(l.outdoorAmbient) >= DN.MIN_NIGHT_AMBIENT - 1e-9, ctx .. " outdoor ambient below floor")
	assert(l.fogEnd >= DN.MIN_FOG_END, ctx .. " FogEnd below floor: " .. l.fogEnd)
	assert(l.ccBrightness >= DN.MIN_CC_BRIGHTNESS, ctx .. " cc brightness below floor")
end

test("every zone x phase has a complete look with values inside RANGES", function()
	for _, z in ZONES do
		for _, ph in PHASES do
			local l = Rules.look(z, ph)
			checkLook(l, z .. "/" .. ph)
			checkLook(Rules.safeLook(z, ph), z .. "/" .. ph .. " safe")
		end
	end
end)

test("every zone profile and phase look has all the new fields", function()
	for _, z in ZONES do
		local p = Config.ZONES[z]
		for _, f in { "ambientTint", "atmoColor" } do rgbOk(p[f], z .. "." .. f) end
		for _, f in { "hazeAdd", "densityAdd", "contrast", "bloomScale", "sunRaysScale", "atmoWeight" } do
			assert(type(p[f]) == "number", z .. "." .. f)
		end
		assert(p.bloomScale >= 0 and p.sunRaysScale >= 0 and p.atmoWeight >= 0 and p.atmoWeight <= 1, z)
	end
	for _, ph in PHASES do
		local fx = DN.PHASE_FX[ph]
		assert(fx and fx.atmosphere and fx.bloom and fx.sunRays and type(fx.contrast) == "number", ph)
	end
end)

test("night never goes below the brightness, ambient and fog floors in any zone, and at dusk/dawn", function()
	for _, z in ZONES do
		for _, ph in PHASES do
			checkFloors(Rules.look(z, ph), z .. "/" .. ph)
			checkFloors(Rules.safeLook(z, ph), z .. "/" .. ph .. " safe")
		end
	end
end)

test("the raw night lighting config meets the floors and DayNightMath keeps them", function()
	local N = DN.NIGHT_LIGHTING
	assert(N.Brightness >= DN.MIN_NIGHT_BRIGHTNESS and avg(N.Ambient) >= DN.MIN_NIGHT_AMBIENT
		and avg(N.OutdoorAmbient) >= DN.MIN_NIGHT_AMBIENT and N.FogEnd >= DN.MIN_FOG_END)
	local DNM = require("../src/ReplicatedStorage/Shared/DayNightMath")
	for i = 0, 20 do
		local v = DNM.lerpLighting(i / 20)
		assert(v.Brightness >= DN.MIN_NIGHT_BRIGHTNESS and avg(v.Ambient) >= DN.MIN_NIGHT_AMBIENT and v.FogEnd >= DN.MIN_FOG_END)
		local a = DNM.lerpAtmosphere(i / 20)
		inRange(a.Density, "Density", "atmo") inRange(a.Haze, "Haze", "atmo") inRange(a.Glare, "Glare", "atmo") inRange(a.Offset, "Offset", "atmo")
	end
end)

test("safeLook rescues a config that is too dark", function()
	local N = DN.NIGHT_LIGHTING
	local old = { N.Brightness, N.Ambient, N.FogEnd }
	N.Brightness, N.Ambient, N.FogEnd = 0, { 0, 0, 0 }, 10
	local ok, err = pcall(function()
		local l = Rules.safeLook("DeadZone", "night")
		checkFloors(l, "dark config")
	end)
	N.Brightness, N.Ambient, N.FogEnd = old[1], old[2], old[3]
	assert(ok, err)
end)

test("night is darker than day in every zone but dusk/dawn sit between", function()
	for _, z in ZONES do
		local d, n, u = Rules.look(z, "day"), Rules.look(z, "night"), Rules.look(z, "dusk")
		assert(n.brightness < d.brightness and avg(n.ambient) < avg(d.ambient) and n.fogEnd < d.fogEnd, z)
		assert(u.brightness <= d.brightness and u.brightness >= n.brightness, z)
		assert(n.sunRaysIntensity <= d.sunRaysIntensity, z)
	end
end)

test("zone moods: Suburbs quiet and misty", function()
	local s, d = Config.ZONES.Suburbs, Config.ZONES.Downtown
	assert(s.hazeAdd > d.hazeAdd and s.densityAdd > d.densityAdd and s.fogScale < d.fogScale and s.fogWeight > d.fogWeight)
	assert(s.bloomScale < 1 and s.sunRaysScale < 1, "muted glow")
	assert(math.abs(s.fogColor[1] - s.fogColor[3]) < 25, "neutral grey mist")
	for _, ph in { "day", "dusk" } do
		assert(Rules.look("Suburbs", ph).haze > Rules.look("Downtown", ph).haze)
	end
end)

test("zone moods: Industrial hazy and orange", function()
	local p = Config.ZONES.Industrial
	for _, c in { p.fogColor, p.tint, p.ambientTint, p.atmoColor } do
		assert(c[1] > c[2] and c[2] > c[3] and c[1] >= c[3] * 1.3, "warm orange")
	end
	for z, o in Config.ZONES do
		if z ~= "Industrial" then assert(p.hazeAdd > o.hazeAdd, "haziest vs " .. z) end
	end
	for _, ph in PHASES do
		local l = Rules.look("Industrial", ph)
		assert(l.atmoColor[1] > l.atmoColor[3], ph .. " orange atmosphere")
	end
end)

test("zone moods: Wastes cold", function()
	local p = Config.ZONES.Wastes
	for _, c in { p.fogColor, p.tint, p.ambientTint, p.atmoColor } do
		assert(c[3] > c[1], "blue over red")
	end
	for z, o in Config.ZONES do
		if z ~= "Wastes" then assert(p.saturation <= o.saturation, "most drained vs " .. z) end
	end
	for _, ph in { "day", "dusk", "night", "dawn" } do
		local l = Rules.look("Wastes", ph)
		assert(l.ambient[3] > l.ambient[1], ph .. " cold ambient")
	end
end)

test("zone moods: Dead Zone dark and red", function()
	local p = Config.ZONES.DeadZone
	assert(Rules.isRedDominant(p.fogColor) and Rules.isRedDominant(p.atmoColor) and p.tint[1] > p.tint[3] * 1.5)
	for z, o in Config.ZONES do
		if z ~= "DeadZone" then
			assert(p.fogScale <= o.fogScale and p.brightness <= o.brightness and p.contrast >= o.contrast, "darkest vs " .. z)
		end
	end
	for _, ph in PHASES do
		local l = Rules.look("DeadZone", ph)
		assert(Rules.isRedDominant(l.fogColor) or ph == "day", ph .. " red fog")
		assert(l.ambient[1] > l.ambient[2] and l.ambient[1] > l.ambient[3], ph .. " red ambient")
		assert(avg(l.ambient) <= avg(Rules.look("Downtown", ph).ambient) + 1e-9, ph .. " darker than Downtown")
	end
	assert(Rules.isRedDominant(Rules.look("DeadZone", "night").fogColor))
end)

test("unknown zone and phase fall back and stay valid", function()
	checkLook(Rules.safeLook(nil, "day"), "nil zone")
	checkLook(Rules.safeLook("Nowhere", "noon"), "odd")
end)

test("packLook/blendPacked blend smoothly and converge", function()
	local a = Rules.packLook(Rules.safeLook("Downtown", "day"))
	local b = Rules.packLook(Rules.safeLook("DeadZone", "night"))
	assert(#a == #b and #a == 34, "34 numbers, got " .. #a)
	local cur = table.clone(a)
	local first = Rules.blendPacked(cur, b, 0.1)
	for _ = 1, 200 do Rules.blendPacked(cur, b, 0.1) end
	assert(first > 0 and Rules.blendPacked(cur, b, 0.1) < 1e-3)
	local I = Rules.LOOK_INDEX
	assert(I.ambient == 1 and I.brightness == 7 and I.sunRaysSpread == 33)
end)

test("lookAt: every zone, phase and k stays clamped and above the night floors; continuous across phase edges", function()
	local DC = require("../src/ReplicatedStorage/Configs/Atmosphere/DayNightConfig")
	for zone in Config.ZONES do
		for _, phase in { "day", "dusk", "night", "dawn" } do
			for i = 0, 10 do
				local l = Rules.lookAt(zone, phase, i / 10)
				assert(l.brightness >= DC.MIN_NIGHT_BRIGHTNESS and l.fogEnd >= DC.MIN_FOG_END, zone .. phase)
				local o = l.outdoorAmbient
				assert((o[1] + o[2] + o[3]) / 3 >= DC.MIN_NIGHT_OUTDOOR_AMBIENT - 1e-6, zone .. phase)
			end
		end
		-- dusk end == night, dawn end == day, day -> dusk start matches
		local a, b = Rules.lookAt(zone, "dusk", 1), Rules.lookAt(zone, "night", 0)
		assert(math.abs(a.brightness - b.brightness) < 1e-6 and math.abs(a.fogEnd - b.fogEnd) < 1e-6, zone)
		local c, d = Rules.lookAt(zone, "dawn", 1), Rules.lookAt(zone, "day", 0)
		assert(math.abs(c.brightness - d.brightness) < 1e-6, zone)
	end
end)

test("zoneMood merges the phase override; dawn uses dusk; unknown zone -> Downtown", function()
	local m = Rules.zoneMood("Industrial", "night")
	assert(m.fogScale == 0.7 and m.bloomScale == 1.5 and m.phases == nil)
	assert(Rules.zoneMood("Suburbs", "dawn").fogScale == Rules.zoneMood("Suburbs", "dusk").fogScale)
	assert(Rules.zoneMood("Nowhere", "day").fogScale == Rules.zoneMood("Downtown", "day").fogScale)
end)

test("DayNightMath.phaseTarget: day -> dusk -> night -> dawn -> day is smooth and floored", function()
	local M = require("../src/ReplicatedStorage/Shared/DayNightMath")
	local DC = require("../src/ReplicatedStorage/Configs/Atmosphere/DayNightConfig")
	local prev = M.phaseTarget("day", 0).lighting.Brightness
	local worst = 0
	for _, ph in { "dusk", "night", "dawn", "day" } do
		for i = 0, 20 do
			local t = M.phaseTarget(ph, i / 20)
			assert(t.lighting.Brightness >= DC.MIN_NIGHT_BRIGHTNESS and t.lighting.FogEnd >= DC.MIN_FOG_END)
			worst = math.max(worst, math.abs(t.lighting.Brightness - prev))
			prev = t.lighting.Brightness
		end
	end
	assert(worst < 0.4, "jump " .. worst)
	assert(M.phaseTarget("dusk", 0.5).lighting.Brightness == DC.DUSK_LIGHTING.Brightness)
	assert(M.targetAtTime(0).exposure == DC.EXPOSURE.day)
end)

-- Step 5: blended looks (lookAt) for every zone x phase x several k
local KS = { 0, 0.1, 0.25, 0.5, 0.75, 0.9, 1 }
local NUM = { "brightness", "fogStart", "fogEnd", "ccSaturation", "ccBrightness", "ccContrast", "density", "offset", "glare", "haze",
	"bloomIntensity", "bloomSize", "bloomThreshold", "sunRaysIntensity", "sunRaysSpread", "exposure" }
local RGB = { "ambient", "outdoorAmbient", "fogColor", "ccTint", "atmoColor", "decay" }

test("lookAt: every field exists, is a number/RGB in RANGES, exposure in range, floors hold, for every zone x phase x k", function()
	for zone in Config.ZONES do
		for _, ph in PHASES do
			for _, k in KS do
				local ctx = ("%s/%s/%.2f"):format(zone, ph, k)
				local l = Rules.lookAt(zone, ph, k)
				checkLook(l, ctx)
				inRange(l.exposure, "Exposure", ctx)
				checkFloors(l, ctx)
			end
		end
	end
end)

test("lookAt: night (k 0..1) never drops below MIN_NIGHT_BRIGHTNESS, ambient, outdoor ambient or FogEnd floors in any zone incl. DeadZone", function()
	for zone in Config.ZONES do
		for _, k in KS do
			local l = Rules.lookAt(zone, "night", k)
			assert(l.brightness >= DN.MIN_NIGHT_BRIGHTNESS, zone)
			assert(avg(l.ambient) >= DN.MIN_NIGHT_AMBIENT - 1e-9, zone)
			assert(avg(l.outdoorAmbient) >= DN.MIN_NIGHT_OUTDOOR_AMBIENT - 1e-9, zone)
			assert(l.fogEnd >= DN.MIN_FOG_END, zone)
		end
	end
	assert(DN.MIN_NIGHT_BRIGHTNESS > 0 and DN.MIN_FOG_END > 0)
end)

test("lookAt moods at blend points: Industrial fog redder than blue, Wastes bluer than red, DeadZone red and darker than Downtown", function()
	for _, ph in PHASES do
		for _, k in { 0, 0.5, 1 } do
			local i = Rules.lookAt("Industrial", ph, k)
			assert(i.fogColor[1] > i.fogColor[3], "Industrial fog " .. ph)
			local w = Rules.lookAt("Wastes", ph, k)
			assert(w.fogColor[3] > w.fogColor[1], "Wastes fog " .. ph)
			local d, t = Rules.lookAt("DeadZone", ph, k), Rules.lookAt("Downtown", ph, k)
			assert(d.fogColor[1] > d.fogColor[2] and d.fogColor[1] > d.fogColor[3], "DeadZone fog red " .. ph)
			assert(d.ambient[1] > d.ambient[3], "DeadZone ambient red " .. ph)
			assert(avg(d.ambient) < avg(t.ambient) and d.fogEnd < t.fogEnd, "DeadZone darker/denser " .. ph)
		end
	end
end)

test("lookAt is continuous: no jump at phase edges and small steps inside every phase, for all fields", function()
	local order = { "day", "dusk", "night", "dawn", "day" }
	local function diff(a, b)
		local m = 0
		for _, f in NUM do
			local range = math.max(math.abs(a[f]) + math.abs(b[f]), 1e-9)
			m = math.max(m, math.abs(a[f] - b[f]) / math.max(range, 1))
		end
		for _, f in RGB do
			for c = 1, 3 do m = math.max(m, math.abs(a[f][c] - b[f][c]) / 255) end
		end
		return m
	end
	for zone in Config.ZONES do
		for n = 1, 4 do
			-- end of this phase == start of the next one
			local e = Rules.lookAt(zone, order[n], 1)
			local s = Rules.lookAt(zone, order[n + 1], 0)
			assert(diff(e, s) < 0.02, ("%s edge %s->%s jumps %.3f"):format(zone, order[n], order[n + 1], diff(e, s)))
		end
		for _, ph in PHASES do
			local prev = Rules.lookAt(zone, ph, 0)
			for i = 1, 20 do
				local cur = Rules.lookAt(zone, ph, i / 20)
				assert(diff(prev, cur) < 0.2, ("%s/%s step %d jumps %.3f"):format(zone, ph, i, diff(prev, cur)))
				prev = cur
			end
		end
	end
end)

test("lookAt does not mutate config tables", function()
	local before = Config.ZONES.DeadZone.fogColor[1]
	for _, ph in PHASES do Rules.lookAt("DeadZone", ph, 0.5) end
	assert(Config.ZONES.DeadZone.fogColor[1] == before)
end)

print(("%d passed, %d failed"):format(passed, failed))
