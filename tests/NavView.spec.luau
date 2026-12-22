--!nocheck
local passed, failed = 0, 0
local function test(name, fn)
	local ok, err = pcall(fn)
	if ok then passed += 1 print("PASS " .. name) else failed += 1 print("FAIL " .. name .. ": " .. tostring(err)) end
end
local function eq(a, b) if a ~= b then error(("expected %s, got %s"):format(tostring(b), tostring(a)), 2) end end

local V = require("../src/ReplicatedStorage/Shared/NavView")
local H = require("../src/ReplicatedStorage/Shared/HintRules")

local snap = {
	vehicle = { x = 0, z = -100, kind = "Car" },
	safehouse = { x = 300, z = 0, name = "Suburbs" },
	safehouses = { { x = 300, z = 0, name = "Suburbs" }, { x = 75, z = -60, name = "Downtown" } },
	goal = { kind = "FindKeycard", label = "Find the keycard", x = -50, z = 0 },
	party = { { id = "1", name = "Ann", x = 5, z = 5 } },
	seen = { { id = "1", x = 9, z = 9, kind = "Bike" } },
}

test("compass: straight ahead is centred, behind clamps to an edge", function()
	local f, off = V.compassFraction(0, 0) eq(f, 0.5) eq(off, false)
	local f2, off2 = V.compassFraction(0, 180) eq(off2, true) eq(f2 > 0.9 or f2 < 0.1, true)
	local f3 = V.compassFraction(90, 0) eq(f3 < 0.5, true)
end)
test("compass entries: goal, vehicle, safehouse with distance from the player", function()
	local e = V.compassEntries(snap, 0, 0, 0)
	eq(#e, 3) eq(e[1].kind, "goal") eq(e[1].distance, 50) eq(e[1].bearing, 270)
	eq(e[2].kind, "vehicle") eq(e[2].distance, 100) eq(e[2].bearing, 0) eq(e[2].fraction, 0.5)
	eq(e[3].kind, "safehouse") eq(e[3].bearing, 90) eq(e[3].distance, 300)
	eq(V.distanceText(e[2]), "🚗 Car 100m")
end)
test("compass: no loot markers, missing targets skipped, nil snapshot safe", function()
	local e = V.compassEntries({ goal = { kind = "FindKeycard", label = "x" }, loot = { x = 1, z = 1 } }, 0, 0, 0)
	eq(#e, 0)
	eq(#V.compassEntries(nil, 0, 0, 0), 0)
end)
test("distance follows the player (target not streamed in is fine: positions are data)", function()
	eq(V.compassEntries(snap, 0, -90, 0)[2].distance, 10)
end)
test("map projection: centre, corners, clamped rect", function()
	local x, y = V.mapPoint(0, 0, 1000, 400) eq(x, 200) eq(y, 200)
	local a, b = V.mapPoint(-1000, 1000, 1000, 400) eq(a, 0) eq(b, 400)
	local r = V.mapRect(0, 0, 4000, 24, 1000, 400) eq(r.x, 0) eq(r.w, 400)
end)
test("map markers: safehouse, goal, nearest car, party, seen vehicles only", function()
	local m = V.mapMarkers(snap)
	local kinds = {}
	for _, k in m do kinds[k.kind] = (kinds[k.kind] or 0) + 1 end
	eq(kinds.safehouse, 2) eq(kinds.goal, 1) eq(kinds.party, 1) eq(kinds.seen, 1) eq(#m, 6)
	eq(#V.mapMarkers(nil), 0)
end)
test("input type mapping", function()
	eq(V.inputTypeOf("Touch"), "Touch") eq(V.inputTypeOf("Gamepad1"), "Gamepad")
	eq(V.inputTypeOf("Keyboard"), "Keyboard") eq(V.inputTypeOf("MouseMovement"), "Keyboard")
	eq(V.inputTypeOf("Focus"), nil)
end)
test("hint text per input and it stops after 4 showings", function()
	local s, shown = H.newState(), 0
	eq((select(2, V.onPromptShown(s, "Touch", "Take"))), "Tap to take")
	for _ = 1, 10 do
		local ns, text, tell = V.onPromptShown(s, "Keyboard", "Take")
		s = ns
		if text then shown += 1 eq(text, "Press E to take") eq(tell, true) end
	end
	eq(shown, 4)
	eq((select(2, V.onPromptShown(s, "Gamepad", "Take"))), "Press X to take")
end)
test("hint stops after a pickup, ignores non-loot prompts", function()
	local s = H.recordPickup(H.newState(), "Keyboard")
	eq((select(2, V.onPromptShown(s, "Keyboard", "Take"))), nil)
	eq((select(2, V.onPromptShown(H.newState(), "Keyboard", "Search"))), nil)
end)
test("server flag false stops the hint locally", function()
	local s = V.applyServerHints(H.newState(), { Keyboard = false, Touch = true })
	eq(H.shouldShow(s, "Keyboard"), false) eq(H.shouldShow(s, "Touch"), true)
end)

print(("NavView: %d passed, %d failed"):format(passed, failed))
if failed > 0 then error("failed") end
