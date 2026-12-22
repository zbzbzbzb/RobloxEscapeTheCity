--!nocheck
local passed, failed = 0, 0
local function test(name, fn)
	local ok, err = pcall(fn)
	if ok then passed += 1 print("PASS " .. name) else failed += 1 print("FAIL " .. name .. ": " .. tostring(err)) end
end
local function eq(a, b) if a ~= b then error(("expected %s, got %s"):format(tostring(b), tostring(a)), 2) end end

local Nav = require("../src/ReplicatedStorage/Shared/NavRules")
local O = { x = 0, z = 0 }

test("nearest picks the closest target and returns its distance", function()
	local t, d = Nav.nearest(O, { { id = "a", x = 30, z = 40 }, { id = "b", x = 3, z = 4 } })
	eq(t.id, "b") eq(d, 5)
end)
test("nearest tie-break is the lower id, whatever the list order", function()
	eq((Nav.nearest(O, { { id = "z", x = 5, z = 0 }, { id = "c", x = 0, z = 5 } })).id, "c")
	eq((Nav.nearest(O, { { id = "c", x = 0, z = 5 }, { id = "z", x = 5, z = 0 } })).id, "c")
end)
test("nearest handles empty, nil, bad origin and malformed entries", function()
	eq(Nav.nearest(O, {}), nil)
	eq(Nav.nearest(O, nil), nil)
	eq(Nav.nearest(nil, { { id = "a", x = 1, z = 1 } }), nil)
	local t = Nav.nearest(O, { { id = "bad", x = "1", z = 0 }, { id = "ok", x = 9, z = 0 }, 5 })
	eq(t.id, "ok")
	eq(Nav.nearest(O, { { id = "bad" } }), nil)
end)
test("goal: no keycard -> find keycard", function() eq(Nav.goal({ hasKeycard = false }).kind, "FindKeycard") end)
test("goal: keycard held -> no goal, the gate is not marked", function() eq(Nav.goal({ hasKeycard = true }).kind, "None") end)
test("goal: escaped or done -> none, even with keycard", function()
	eq(Nav.goal({ hasKeycard = true, escaped = true }).kind, "None")
	eq(Nav.goal({ hasKeycard = false, done = true }).kind, "None")
	eq(Nav.goal({ escaped = true }).label, "")
end)
test("goal tolerates a missing stage", function() eq(Nav.goal(nil).kind, "None") end)
test("label shows rounded distance", function()
	eq(Nav.label("Car", 41.6), "Car 42")
	eq(Nav.label("Car", nil), "Car")
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then error("spec failed") end
return { passed = passed, failed = failed }
