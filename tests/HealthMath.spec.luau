--!nocheck
-- Spec for HealthMath. Run under Lune/Luau from the repo root, e.g. `lune run tests/HealthMath.spec`.
local Math = require("../src/ReplicatedStorage/Shared/HealthMath")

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

test("armour absorbs first and overflow hits health (50,30,40)", function()
	local h, a, abs = Math.applyDamage(50, 30, 40)
	eq(h, 40)
	eq(a, 0)
	eq(abs, 30)
end)
test("armour absorbs everything when enough (50,30,10)", function()
	local h, a, abs = Math.applyDamage(50, 30, 10)
	eq(h, 50)
	eq(a, 20)
	eq(abs, 10)
end)
test("negative damage changes nothing", function()
	local h, a = Math.applyDamage(50, 30, -10)
	eq(h, 50)
	eq(a, 30)
end)
test("NaN damage changes nothing", function()
	local h, a = Math.applyDamage(50, 30, 0 / 0)
	eq(h, 50)
	eq(a, 30)
end)
test("zero armour: all damage hits health", function()
	local h, a, abs = Math.applyDamage(50, 0, 20)
	eq(h, 30)
	eq(a, 0)
	eq(abs, 0)
end)
test("health never goes below 0", function()
	local h, a = Math.applyDamage(10, 0, 999)
	eq(h, 0)
	eq(a, 0)
end)
test("heal clamps to max", function()
	eq(Math.heal(90, 100, 25), 100)
	eq(Math.heal(50, 100, 25), 75)
	eq(Math.heal(50, 100, -5), 50)
	eq(Math.heal(50, 100, 0 / 0), 50)
end)
test("addArmour clamps to max", function()
	eq(Math.addArmour(90, 100, 50), 100)
	eq(Math.addArmour(10, 100, 20), 30)
	eq(Math.addArmour(10, 100, -20), 10)
end)
test("shouldGoDowned", function()
	eq(Math.shouldGoDowned(0, 1, false), true) -- with a teammate
	eq(Math.shouldGoDowned(0, 0, false), false)
	eq(Math.shouldGoDowned(0, 2, true), false)
	eq(Math.shouldGoDowned(10, 2, false), false)
end)
test("pickRespawnPoint uses checkpoint, falls back to DowntownSpawn", function()
	local pts = { DowntownSpawn = "spawn", Checkpoint_Suburbs = "sub" }
	local p, n = Math.pickRespawnPoint(pts, "Checkpoint_Suburbs")
	eq(p, "sub")
	eq(n, "Checkpoint_Suburbs")
	p, n = Math.pickRespawnPoint(pts, nil)
	eq(p, "spawn")
	eq(n, "DowntownSpawn")
	p, n = Math.pickRespawnPoint(pts, "Checkpoint_Missing")
	eq(p, "spawn")
	p = Math.pickRespawnPoint({}, nil)
	eq(p, nil)
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then
	error("spec failed")
end
