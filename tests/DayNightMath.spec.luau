--!nocheck
-- Spec for DayNightMath. Run under Lune with Roblox-style requires, e.g. `lune run tests/DayNightMath.spec`.
-- Requires use relative paths to the shared modules (no Roblox services needed).
local Math = require("../src/ReplicatedStorage/Shared/DayNightMath")
local Config = require("../src/ReplicatedStorage/Configs/Atmosphere/DayNightConfig")

local passed, failed = 0, 0
local function test(name: string, fn: () -> ())
	local ok, err = pcall(fn)
	if ok then
		passed += 1
		print("PASS " .. name)
	else
		failed += 1
		print("FAIL " .. name .. ": " .. tostring(err))
	end
end
local function eq(a: any, b: any)
	if a ~= b then
		error(("expected %s, got %s"):format(tostring(b), tostring(a)), 2)
	end
end
local function near(a: number, b: number)
	if math.abs(a - b) > 1e-6 then
		error(("expected ~%s, got %s"):format(tostring(b), tostring(a)), 2)
	end
end

local D, U, N, W = Config.DAY_SECONDS, Config.DUSK_SECONDS, Config.NIGHT_SECONDS, Config.DAWN_SECONDS
local CYCLE = D + U + N + W

test("config defaults", function()
	eq(D, 480)
	eq(N, 300)
	eq(Math.cycleLength(), CYCLE)
end)

test("phase boundaries", function()
	eq(Math.getPhase(0), "day")
	eq(Math.getPhase(D - 0.001), "day")
	eq(Math.getPhase(D), "dusk")
	eq(Math.getPhase(D + U - 0.001), "dusk")
	eq(Math.getPhase(D + U), "night")
	eq(Math.getPhase(D + U + N - 0.001), "night")
	eq(Math.getPhase(D + U + N), "dawn")
	eq(Math.getPhase(CYCLE - 0.001), "dawn")
end)

test("wrap-around", function()
	eq(Math.getPhase(CYCLE), "day")
	eq(Math.getPhase(CYCLE + D), "dusk")
	eq(Math.getPhase(5 * CYCLE + D + U), "night")
	near(Math.getClockTime(CYCLE), Math.getClockTime(0))
end)

test("clock time ranges", function()
	near(Math.getClockTime(0), 7)
	near(Math.getClockTime(D), 17)
	near(Math.getClockTime(D + U), 19)
	near(Math.getClockTime(D + U + N / 2), 24 % 24) -- 19 + 5 = 24 -> 0
	near(Math.getClockTime(D + U + N), 5)
end)

test("secondsUntilNight", function()
	near(Math.secondsUntilNight(0), D + U)
	near(Math.secondsUntilNight(D - 10), 10 + U)
	near(Math.secondsUntilNight(D), U)
	near(Math.secondsUntilNight(D + U - 5), 5)
	eq(Math.secondsUntilNight(D + U), 0)
	eq(Math.secondsUntilNight(D + U + N - 1), 0)
	near(Math.secondsUntilNight(D + U + N), W + D + U)
end)

test("isNightDanger true for zones 1-3 at night only", function()
	for _, zone in { "Downtown", "Suburbs", "Industrial" } do
		eq(Math.isNightDanger(zone, "night"), true)
		eq(Math.isNightDanger(zone, "day"), false)
		eq(Math.isNightDanger(zone, "dusk"), false)
		eq(Math.isNightDanger(zone, "dawn"), false)
	end
end)

test("isNightDanger false for other zones", function()
	for _, zone in { "Wastes", "DeadZone", "Gate", "Nowhere" } do
		eq(Math.isNightDanger(zone, "night"), false)
		eq(Math.isNightDanger(zone, "day"), false)
	end
end)

test("lerpLighting night is darker with closer fog", function()
	local day, night = Math.lerpLighting(0), Math.lerpLighting(1)
	eq(day.Brightness, Config.DAY_LIGHTING.Brightness)
	eq(night.FogEnd, Config.NIGHT_LIGHTING.FogEnd)
	eq(night.Brightness < day.Brightness, true)
	eq(night.FogEnd < day.FogEnd, true)
	eq(night.Ambient[1] < day.Ambient[1], true)
	eq(Math.lerpLighting(5).Brightness, night.Brightness) -- clamped
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then
	error("tests failed")
end
