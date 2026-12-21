--!nocheck
-- Spec for MonsterBrain (pure monster AI logic) and MonsterAiConfig. Run from the repo root.
local B = require("../src/ReplicatedStorage/Shared/MonsterBrain")
local Cfg = require("../src/ReplicatedStorage/Configs/Monsters/MonsterAiConfig")
local Balance = require("../src/ReplicatedStorage/Configs/Monsters/CombatBalanceConfig")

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

local function P(x, y, z) return { x = x, y = y or 0, z = z or 0 } end
local S = {
	sightRange = 50, sightAngle = 90, hearingRange = 40, attackRange = 5, attackDamage = 10,
	attackCooldown = 1.5, giveUpDistance = 100, loseSightTime = 5,
}
local ORIGIN, LOOK = P(0, 0, 0), P(1, 0, 0)
local function player(id, x, extra)
	local p = { id = id, pos = P(x, 0, 0), alive = true, downed = false, hasLineOfSight = true }
	for k, v in pairs(extra or {}) do p[k] = v end
	return p
end
local function ctx(over)
	local c = { pos = ORIGIN, stats = S, home = ORIGIN, target = nil, detected = false }
	for k, v in pairs(over or {}) do c[k] = v end
	return c
end
local function chasing(now)
	local s = B.newState(ORIGIN, 0)
	s, _ = B.step(s, ctx({ target = player("a", 20), detected = true }), now or 0)
	return s
end

test("canSee: inside range and cone", function()
	eq(B.canSee(ORIGIN, LOOK, P(30, 0, 0), S, true), true)
end)
test("canSee: out of range, behind, blocked", function()
	eq(B.canSee(ORIGIN, LOOK, P(60, 0, 0), S, true), false)
	eq(B.canSee(ORIGIN, LOOK, P(-10, 0, 0), S, true), false)
	eq(B.canSee(ORIGIN, LOOK, P(30, 0, 0), S, false), false)
end)
test("canSee: cone edge (90 deg total = 45 each side)", function()
	eq(B.canSee(ORIGIN, LOOK, P(10, 0, 9), S, true), true)
	eq(B.canSee(ORIGIN, LOOK, P(10, 0, 11), S, true), false)
end)
test("canHear: range scales with loudness", function()
	eq(B.canHear(ORIGIN, P(30, 0, 0), 1, S), true)
	eq(B.canHear(ORIGIN, P(30, 0, 0), 0.5, S), false)
	eq(B.canHear(ORIGIN, P(10, 0, 0), 0, S), false)
	eq(B.canHear(ORIGIN, P(-30, 0, 0), 1, S), true) -- behind is fine for sound
end)
test("pickTarget: nearest detectable wins", function()
	local t, how = B.pickTarget({ pos = ORIGIN, look = LOOK, stats = S }, { player("far", 40), player("near", 15) })
	eq(t.id, "near")
	eq(how, "sight")
end)
test("pickTarget: ignores dead, downed and undetectable; falls back to sound", function()
	local m = { pos = ORIGIN, look = LOOK, stats = S }
	local t = B.pickTarget(m, { player("dead", 5, { alive = false }), player("down", 6, { downed = true }), player("hidden", 7, { hasLineOfSight = false }) })
	eq(t, nil)
	local t2, how = B.pickTarget(m, { player("loud", 30, { hasLineOfSight = false, noise = 1 }) })
	eq(t2.id, "loud")
	eq(how, "sound")
end)
test("Idle -> Wander after delay, then back to Idle on arrival", function()
	local s = B.newState(ORIGIN, 0)
	local s1, a1 = B.step(s, ctx({ wanderPoint = P(10, 0, 0) }), 1)
	eq(s1.mode, "Wander")
	eq(a1.kind, "MoveTo")
	local s2, a2 = B.step(s1, ctx({ pos = P(10, 0, 0) }), 2)
	eq(s2.mode, "Idle")
	eq(a2.kind, "Stop")
end)
test("Idle -> Chase on detection", function()
	local s, a = B.step(B.newState(ORIGIN, 0), ctx({ target = player("a", 20), detected = true }), 1)
	eq(s.mode, "Chase")
	eq(s.targetId, "a")
	eq(a.kind, "MoveTo")
end)
test("Chase -> Attack in range, attack respects cooldown", function()
	local s = chasing(0)
	local c = ctx({ pos = P(16, 0, 0), target = player("a", 20), detected = true })
	local s1, a1 = B.step(s, c, 1)
	eq(s1.mode, "Attack")
	eq(a1.kind, "Attack")
	eq(a1.damage, 10)
	local s2, a2 = B.step(s1, c, 1.5) -- 0.5s later: cooling down
	eq(a2.kind ~= "Attack", true)
	local s3, a3 = B.step(s2, c, 2.6) -- 1.6s later: ready
	eq(a3.kind, "Attack")
end)
test("Attack -> Chase when target steps out of range (hysteresis)", function()
	local s = chasing(0)
	local near = ctx({ pos = P(16, 0, 0), target = player("a", 20), detected = true })
	local sA = B.step(s, near, 1)
	local sB, a = B.step(sA, ctx({ pos = P(10, 0, 0), target = player("a", 20), detected = true }), 2)
	eq(sB.mode, "Chase")
	eq(a.kind, "MoveTo")
end)
test("Chase -> GiveUp past giveUpDistance, then Return, then Idle at home", function()
	local s = chasing(0)
	local s1, a1 = B.step(s, ctx({ target = player("a", 150), detected = true }), 1)
	eq(s1.mode, "GiveUp")
	eq(a1.kind, "Stop")
	local s2, a2 = B.step(s1, ctx({ pos = P(40, 0, 0) }), 1.1)
	eq(s2.mode, "Return")
	eq(a2.kind, "MoveTo")
	local s3 = B.step(s2, ctx({ pos = P(1, 0, 0) }), 5)
	eq(s3.mode, "Idle")
end)
test("Chase -> GiveUp after loseSightTime unseen, not before", function()
	local s = chasing(0)
	local unseen = ctx({ target = player("a", 30), detected = false })
	eq(B.step(s, unseen, 4).mode, "Chase")
	eq(B.step(s, unseen, 5.5).mode, "GiveUp")
end)
test("GiveUp when target dies or is downed mid-chase", function()
	local s = chasing(0)
	eq(B.step(s, ctx({ target = player("a", 10, { downed = true }), detected = true }), 1).mode, "GiveUp")
	eq(B.step(s, ctx({ target = nil }), 1).mode, "GiveUp")
end)
test("shouldBeActive: radius boundary and no players", function()
	local pl = { P(0, 0, 0), P(500, 0, 0) }
	eq(B.shouldBeActive(P(100, 0, 0), pl, 100), true)
	eq(B.shouldBeActive(P(101, 0, 0), pl, 100), false)
	eq(B.shouldBeActive(P(450, 0, 0), pl, 100), true)
	eq(B.shouldBeActive(P(0, 0, 0), {}, 100), false)
end)
test("throttling: every monster gets ~TICK_RATE updates/s, spread across frames", function()
	local hz, n = Cfg.SCHEDULER_HZ, 100
	local period = B.updatePeriod(hz, Cfg.TICK_RATE)
	local counts, perFrameMax = {}, 0
	for f = 0, hz - 1 do
		local due = B.dueIndices(n, f, period)
		if #due > perFrameMax then perFrameMax = #due end
		for _, i in ipairs(due) do counts[i] = (counts[i] or 0) + 1 end
	end
	for i = 1, n do
		local rate = counts[i]
		eq(math.abs(rate - Cfg.TICK_RATE) <= 1, true)
	end
	eq(perFrameMax <= math.ceil(n / period), true)
	eq(#B.dueIndices(n, 0, period, 5), 5) -- budget cap
end)
test("config: TICK_RATE 5-10, ACTIVE_RADIUS set, stats valid for every MONSTERS id, hp not duplicated", function()
	eq(Cfg.TICK_RATE >= 5 and Cfg.TICK_RATE <= 10, true)
	eq(Cfg.ACTIVE_RADIUS > 0, true)
	local keys = { "walkSpeed", "chaseSpeed", "sightRange", "sightAngle", "hearingRange", "attackRange", "attackDamage", "attackCooldown", "giveUpDistance", "loseSightTime", "wanderRadius" }
	for id in pairs(Balance.MONSTERS) do
		local st = Cfg.MONSTERS[id]
		eq(st ~= nil, true)
		for _, k in ipairs(keys) do
			eq(type(st[k]) == "number" and st[k] > 0, true)
		end
		eq(st.chaseSpeed >= st.walkSpeed, true)
		eq(st.sightAngle <= 360, true)
		eq(st.giveUpDistance > st.sightRange, true)
		eq(st.hp == nil and st.resistance == nil and st.armourClass == nil, true)
	end
	for id in pairs(Cfg.MONSTERS) do eq(Balance.MONSTERS[id] ~= nil, true) end
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then
	error("spec failed")
end
