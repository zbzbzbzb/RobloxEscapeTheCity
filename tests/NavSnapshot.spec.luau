--!nocheck
local passed, failed = 0, 0
local function test(name, fn)
	local ok, err = pcall(fn)
	if ok then passed += 1 print("PASS " .. name) else failed += 1 print("FAIL " .. name .. ": " .. tostring(err)) end
end
local function eq(a, b) if a ~= b then error(("expected %s, got %s"):format(tostring(b), tostring(a)), 2) end end

local S = require("../src/ReplicatedStorage/Shared/NavSnapshot")
local Gates = require("../src/ReplicatedStorage/Configs/Zones/ZoneGatesConfig")
local Perf = require("../src/ReplicatedStorage/Configs/PerformanceConfig")
local Guard = require("../src/ReplicatedStorage/Shared/RemoteGuardRules")

local function base() return {
	origin = { x = 0, z = 0 },
	vehicles = { { id = "far", x = 100, z = 0, kind = "Car" }, { id = "near", x = 10, z = 0, kind = "Bicycle" } },
	houses = { { id = "A", x = 0, z = 50, name = "Downtown" } },
	stage = { hasKeycard = false },
	keycard = { x = 20, z = 0 },
	party = {}, seen = {}, hints = { Keyboard = true, Touch = false },
} end

test("snapshot marks the nearest vehicle and safehouse with distance", function()
	local s = S.build(base())
	eq(s.vehicle.kind, "Bicycle") eq(s.vehicle.d, 10)
	eq(s.safehouse.name, "Downtown") eq(s.safehouse.d, 50)
end)
test("goal: keycard first, then nothing (the gate is never marked)", function()
	local i = base()
	eq(S.build(i).goal.kind, "FindKeycard") eq(S.build(i).goal.x, 20)
	i.stage = { hasKeycard = true }
	eq(S.build(i).goal, nil)
	i.stage = { hasKeycard = true, done = true }
	eq(S.build(i).goal, nil)
	i.stage = { escaped = true }
	eq(S.build(i).goal, nil)
end)
test("goal without a revealed keycard spot has a label but no position", function()
	local i = base() i.keycard = nil
	local g = S.build(i).goal
	eq(g.kind, "FindKeycard") eq(g.x, nil) eq(g.d, nil)
end)
test("every discovered safehouse is sent, the compass gets the nearest", function()
	local i = base()
	table.insert(i.houses, { id = "B", x = 0, z = 400, name = "Suburbs" })
	local s = S.build(i)
	eq(#s.safehouses, 2) eq(s.safehouse.name, "Downtown")
end)
test("empty vehicle and house lists give no markers", function()
	local i = base() i.vehicles = {} i.houses = {}
	local s = S.build(i)
	eq(s.vehicle, nil) eq(s.safehouse, nil)
end)
test("zoneUnlocked: first zone always, others only behind an open gate", function()
	local none = function() return false end
	eq(S.zoneUnlocked("Downtown", "Downtown", Gates.GATES, none), true)
	eq(S.zoneUnlocked("Suburbs", "Downtown", Gates.GATES, none), false)
	eq(S.zoneUnlocked("Suburbs", "Downtown", Gates.GATES, function(id) return id == "DowntownSuburbs" end), true)
	eq(S.zoneUnlocked("Industrial", "Downtown", Gates.GATES, function(id) return id == "DowntownSuburbs" end), false)
end)
test("payload never carries gate codes or notes, even if the input has extra fields", function()
	local i = base()
	i.keycard = { x = 20, z = 0, code = "7413", text = "secret" }
	i.vehicles[2].code = "7413"
	i.houses[1].notes = { "x" }
	i.party = { { id = "1", name = "Zahir", x = 1, z = 1, code = "7413" } }
	local function scan(t, depth)
		for k, v in pairs(t) do
			assert(k ~= "code" and k ~= "text" and k ~= "notes", "leaked key " .. tostring(k))
			assert(v ~= "7413" and v ~= "secret", "leaked value")
			if type(v) == "table" then scan(v, depth + 1) end
		end
	end
	scan(S.build(i), 0)
end)
test("party and seen vehicles are copied; hints are plain booleans", function()
	local i = base()
	i.party = { { id = "5", name = "Z", x = 3, z = 4 } }
	i.seen = { { id = "1", x = 7, z = 8, kind = "Car" } }
	i.hints = { Keyboard = true, Touch = "yes" }
	local s = S.build(i)
	eq(s.party[1].name, "Z") eq(s.seen[1].kind, "Car") eq(s.hints.Keyboard, true) eq(s.hints.Touch, false)
end)
test("new client-to-server remotes have explicit limits in PerformanceConfig", function()
	assert(Perf.REMOTES.RequestNavMap and Perf.REMOTES.HintShown)
	eq(Guard.limitFor("HintShown").burst, Perf.REMOTES.HintShown.burst)
	eq(Guard.limitFor("RequestNavMap").perSecond, Perf.REMOTES.RequestNavMap.perSecond)
end)
print(("RESULT passed=%d failed=%d"):format(passed, failed))
if failed > 0 then error("failures") end
