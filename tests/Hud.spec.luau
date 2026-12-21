--!nocheck
-- Spec for HudRules (pure). Run from the repo root on the real Luau VM (output/luau_run.mjs).
local Rules = require("../src/ReplicatedStorage/Shared/HudRules")
local ZoneMap = require("../src/ReplicatedStorage/Shared/ZoneMap")
local GX = ZoneMap.WALL_INNER
local DayNightMath = require("../src/ReplicatedStorage/Shared/DayNightMath")
local ZONE_CONFIGS = {}
for _, n in ipairs({ "Downtown", "Suburbs", "Industrial", "Wastes", "DeadZone" }) do
	ZONE_CONFIGS[#ZONE_CONFIGS + 1] = require("../src/ReplicatedStorage/Configs/Zones/" .. n .. "Config")
end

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

local ORDER = { "Downtown", "Suburbs", "Industrial", "Wastes", "DeadZone" }

test("dangerLevel: day levels rise with the ring (night-only zones one lower)", function()
	eq(Rules.dangerLevel("Downtown", "day").level, 1)
	eq(Rules.dangerLevel("Suburbs", "day").level, 1)
	eq(Rules.dangerLevel("Industrial", "day").level, 2)
	eq(Rules.dangerLevel("Wastes", "day").level, 4)
	eq(Rules.dangerLevel("DeadZone", "day").level, 5)
end)

test("dangerLevel: night is always one higher, capped at 5", function()
	eq(Rules.dangerLevel("Downtown", "night").level, 2)
	eq(Rules.dangerLevel("Industrial", "night").level, 4)
	eq(Rules.dangerLevel("Wastes", "night").level, 5)
	eq(Rules.dangerLevel("DeadZone", "night").level, 5)
	eq(Rules.dangerLevel("Gate", "night").level, 5)
end)

test("dangerLevel: dusk keeps the base level; labels and levels stay in 1..5", function()
	eq(Rules.dangerLevel("Industrial", "dusk").level, 3)
	for _, z in ipairs(ORDER) do
		for _, p in ipairs({ "day", "dusk", "night", "dawn" }) do
			local d = Rules.dangerLevel(z, p)
			assert(d.level >= 1 and d.level <= 5, z .. p)
			assert(type(d.label) == "string" and #d.color == 3)
		end
	end
end)

test("dangerLevel: never lower at night than by day, and Wastes/DeadZone never drop below 4", function()
	for _, z in ipairs(ORDER) do
		assert(Rules.dangerLevel(z, "night").level >= Rules.dangerLevel(z, "day").level, z)
	end
	for _, p in ipairs({ "day", "dusk", "night", "dawn" }) do
		assert(Rules.dangerLevel("Wastes", p).level >= 4)
		assert(Rules.dangerLevel("DeadZone", p).level >= 4)
	end
end)

test("dangerLevel: unknown zone or bad input gives level 0 and never errors", function()
	eq(Rules.dangerLevel("Mars", "day").level, 0)
	eq(Rules.dangerLevel(nil, nil).level, 0)
	eq(Rules.dangerLevel(5, {}).label, "Unknown")
	eq(Rules.dangerLevel("Downtown", nil).level, 1)
end)

test("night-only zones agree with DayNightMath.isNightDanger", function()
	for _, z in ipairs(ORDER) do
		local nightOnly = DayNightMath.isNightDanger(z, "night")
		eq(Rules.isAlwaysDangerous(z), not nightOnly)
	end
end)

test("zone names and order match the Zone configs", function()
	for i, cfg in ipairs(ZONE_CONFIGS) do
		eq(cfg.name, ORDER[i])
		eq(cfg.order, i)
		local b = Rules.zoneBanner(cfg.name, nil)
		assert(b, cfg.name)
		eq(b.subtitle, ("Zone %d of 5"):format(i))
	end
	eq(#Rules.zoneNames(), 6)
	eq(Rules.zoneNames()[6], "Gate")
end)

test("zoneBanner: shows on entering, not for same zone, unknown zone or bad type", function()
	eq(Rules.zoneBanner("Wastes", "Industrial").title, "The Wastes")
	eq(Rules.zoneBanner("Wastes", "Wastes"), nil)
	eq(Rules.zoneBanner("Narnia", nil), nil)
	eq(Rules.zoneBanner(nil, nil), nil)
	eq(Rules.zoneBanner(7, nil), nil)
	eq(Rules.zoneBanner("Gate", "DeadZone").subtitle, "The way out")
end)

test("compassHeading: -Z is north, +X east, +Z south, -X west", function()
	local h, c = Rules.compassHeading(0, -1)
	eq(h, 0)
	eq(c, "N")
	h, c = Rules.compassHeading(1, 0)
	eq(h, 90)
	eq(c, "E")
	h, c = Rules.compassHeading(0, 1)
	eq(h, 180)
	eq(c, "S")
	h, c = Rules.compassHeading(-1, 0)
	eq(h, 270)
	eq(c, "W")
	h, c = Rules.compassHeading(1, -1)
	eq(h, 45)
	eq(c, "NE")
end)

test("compassHeading: zero vector is N/0, result always in [0,360), tiny west of north wraps", function()
	local h, c = Rules.compassHeading(0, 0)
	eq(h, 0)
	eq(c, "N")
	h = Rules.compassHeading(-0.001, -1)
	eq(h, 0)
	for i = 0, 719 do
		local a = math.rad(i * 0.5)
		local hh = Rules.compassHeading(math.sin(a), -math.cos(a))
		assert(hh >= 0 and hh < 360 and hh == math.floor(hh), tostring(hh))
	end
end)

test("exitHint: from the centre the exit is due east, WALL_INNER studs", function()
	local e = Rules.exitHint(0, 0)
	eq(e.bearing, 90)
	eq(e.cardinal, "E")
	eq(e.distance, GX)
	eq(e.text, ("Exit: E %d studs"):format(GX))
end)

test("exitHint: bearing follows the player; at the Gate it says so", function()
	eq(Rules.exitHint(GX, 500).cardinal, "N") -- gate is at z=0, player at z=+500 (south) so go north
	eq(Rules.exitHint(GX - 10, 0).text, "Exit: you are at the Gate")
	eq(Rules.exitHint(-GX, 0).distance, 2 * GX)
	eq(Rules.exitHint(-GX, 0).cardinal, "E")
end)

test("relativeAngle wraps across north", function()
	eq(Rules.relativeAngle(350, 10), 20)
	eq(Rules.relativeAngle(10, 350), -20)
	eq(Rules.relativeAngle(0, 180), 180)
	eq(Rules.relativeAngle(90, 90), 0)
end)

print(("%d passed, %d failed"):format(passed, failed))
