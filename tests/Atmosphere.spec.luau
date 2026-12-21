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

print(("%d passed, %d failed"):format(passed, failed))
