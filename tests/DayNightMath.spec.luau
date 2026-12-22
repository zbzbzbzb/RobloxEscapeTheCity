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
	eq(D, 300)
	eq(N, 480)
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

test("secondsUntilDay phase starts and middles", function()
	eq(Math.secondsUntilDay(0), 0) -- day start
	eq(Math.secondsUntilDay(D / 2), 0) -- day middle
	near(Math.secondsUntilDay(D), U + N + W) -- dusk start
	near(Math.secondsUntilDay(D + U / 2), U / 2 + N + W) -- dusk middle
	near(Math.secondsUntilDay(D + U), N + W) -- night start
	near(Math.secondsUntilDay(D + U + N / 2), N / 2 + W) -- night middle
	near(Math.secondsUntilDay(D + U + N), W) -- dawn start
	near(Math.secondsUntilDay(D + U + N + W / 2), W / 2) -- dawn middle
end)

test("secondsUntilDay phase boundaries", function()
	eq(Math.secondsUntilDay(D - 0.001), 0) -- just before dusk
	near(Math.secondsUntilDay(D + U - 0.001), N + W + 0.001) -- just before night
	near(Math.secondsUntilDay(D + U + N - 0.001), W + 0.001) -- just before dawn
	near(Math.secondsUntilDay(D + U + N + W - 0.001), 0.001) -- just before day
	eq(Math.secondsUntilDay(D + U + N + W), 0) -- exactly day
end)

test("secondsUntilDay wraps by cycle length", function()
	local C = D + U + N + W
	for _, t in { 0, 5, D, D + 7, D + U, D + U + 100, D + U + N, D + U + N + 10 } do
		near(Math.secondsUntilDay(t + C), Math.secondsUntilDay(t))
		near(Math.secondsUntilDay(t + 3 * C), Math.secondsUntilDay(t))
		near(Math.secondsUntilDay(t - C), Math.secondsUntilDay(t))
	end
end)

test("secondsUntilDay + elapsed matches cycle maths", function()
	local C = D + U + N + W
	-- Outside day, t + secondsUntilDay(t) is the next cycle start (a multiple of C).
	for _, t in { D, D + 1, D + U, D + U + 50, D + U + N, C - 1 } do
		local total = t + Math.secondsUntilDay(t)
		near(total, C)
		eq(Math.getPhase(total), "day")
	end
	-- Time already spent in the dark part (dusk start -> now) + remaining = U + N + W.
	for _, t in { D + 3, D + U + 20, D + U + N + 5 } do
		near((t - D) + Math.secondsUntilDay(t), U + N + W)
	end
end)

test("secondsUntilDay each phase", function()
	eq(Math.secondsUntilDay(0), 0)
	eq(Math.secondsUntilDay(D - 1), 0)
	near(Math.secondsUntilDay(D), U + N + W)
	near(Math.secondsUntilDay(D + 10), U - 10 + N + W)
	near(Math.secondsUntilDay(D + U), N + W)
	near(Math.secondsUntilDay(D + U + N - 5), 5 + W)
	near(Math.secondsUntilDay(D + U + N), W)
	near(Math.secondsUntilDay(D + U + N + W - 1), 1)
	eq(Math.secondsUntilDay(D + U + N + W), 0) -- wraps to day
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
