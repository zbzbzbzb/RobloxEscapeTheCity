--!nocheck
-- Pure decision helpers used by MonsterAiService / MonsterSpawnerService (knock-back, spit, cover).
local R = require("../src/ReplicatedStorage/Shared/MonsterRoster")

local passed, failed = 0, 0
local function test(name, fn)
	local ok, err = pcall(fn)
	if ok then passed += 1 print("PASS " .. name) else failed += 1 print("FAIL " .. name .. ": " .. tostring(err)) end
end
local function eq(a, b) if a ~= b then error(("expected %s, got %s"):format(tostring(b), tostring(a)), 2) end end

test("attackKind: only Spitter is ranged", function()
	eq(R.attackKind("Industrial_Spitter"), "ranged")
	eq(R.attackKind("Industrial_Brute"), "melee")
	eq(R.attackKind("Downtown_Shambler"), "melee")
end)
test("knockback pushes away from attacker, Brute only", function()
	local v = R.knockbackVelocity("Industrial_Brute", { x = 0, y = 0, z = 0 }, { x = 10, y = 0, z = 0 })
	eq(v.x, 40) eq(v.z, 0)
	eq(R.knockbackVelocity("Suburbs_Runner", { x = 0, y = 0, z = 0 }, { x = 1, y = 0, z = 0 }), nil)
	local same = R.knockbackVelocity("Industrial_Brute", { x = 1, y = 0, z = 1 }, { x = 1, y = 0, z = 1 })
	eq(same.z, 40)
end)
test("projectilePlan respects range and speed", function()
	local p = R.projectilePlan("Industrial_Spitter", { x = 0, y = 0, z = 0 }, { x = 30, y = 0, z = 0 })
	eq(p.damage, 10) eq(p.flightTime, 0.5) eq(p.puddle.radius, 5)
	eq(R.projectilePlan("Industrial_Spitter", { x = 0, y = 0, z = 0 }, { x = 41, y = 0, z = 0 }), nil)
	eq(R.projectilePlan("Industrial_Brute", { x = 0, y = 0, z = 0 }, { x = 1, y = 0, z = 0 }), nil)
end)
test("pickCover picks the nearest within radius", function()
	local a, b = { x = 10, y = 0, z = 0 }, { x = 4, y = 0, z = 0 }
	eq(R.pickCover({ x = 0, y = 0, z = 0 }, { a, b }, 20), b)
	eq(R.pickCover({ x = 0, y = 0, z = 0 }, { a }, 5), nil)
end)
test("roster still validates", function() eq(#R.validate(), 0) end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then error("spec failed") end
