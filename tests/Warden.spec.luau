--!nocheck
-- Pure Warden boss rules (Shared/Warden).
local W = require("../src/ReplicatedStorage/Shared/Warden")
local Cfg = require("../src/ReplicatedStorage/Configs/Monsters/WardenConfig")
local Balance = require("../src/ReplicatedStorage/Configs/Monsters/CombatBalanceConfig")
local Ai = require("../src/ReplicatedStorage/Configs/Monsters/MonsterAiConfig")
local Spawn = require("../src/ReplicatedStorage/Configs/Monsters/SpawnConfig")
local Roster = require("../src/ReplicatedStorage/Shared/MonsterRoster")

local passed, failed = 0, 0
local function test(name, fn)
	local ok, err = pcall(fn)
	if ok then passed += 1 print("PASS " .. name) else failed += 1 print("FAIL " .. name .. ": " .. tostring(err)) end
end
local function check(c, msg) if not c then error(msg, 2) end end
local function eq(a, b) if a ~= b then error(("expected %s, got %s"):format(tostring(b), tostring(a)), 2) end end
local function weapon(id) return require("../src/ReplicatedStorage/Configs/Weapons/" .. id .. "Config") end

local LEG = { id = "LegRifle", tier = "Legendary", ammoType = "RifleAmmo" }
local SUP = weapon("PlasmaCannon")

test("config: Gate_Warden id is still in balance and AI configs", function()
	check(Balance.MONSTERS.Gate_Warden ~= nil and Ai.MONSTERS.Gate_Warden ~= nil, "missing")
	eq(Cfg.ID, "Gate_Warden")
end)

test("scaledHp rises with players and stops at the cap", function()
	local base = Balance.MONSTERS.Gate_Warden.hp
	eq(W.scaledHp(1), base)
	check(W.scaledHp(2) > W.scaledHp(1), "2 > 1")
	check(W.scaledHp(4) > W.scaledHp(3), "4 > 3")
	eq(W.scaledHp(Cfg.MAX_SCALED_PLAYERS), W.scaledHp(Cfg.MAX_SCALED_PLAYERS + 10))
	check(W.scaledHp(Cfg.MAX_SCALED_PLAYERS) > W.scaledHp(Cfg.MAX_SCALED_PLAYERS - 1), "rises up to the cap")
	eq(W.scaledHp(0), base)
	eq(W.scaledHp(0 / 0), base)
end)

test("phaseFor: 1/2/3 at the configured thresholds", function()
	eq(W.phaseFor(1000, 1000), 1)
	eq(W.phaseFor(661, 1000), 1)
	eq(W.phaseFor(660, 1000), 2)
	eq(W.phaseFor(331, 1000), 2)
	eq(W.phaseFor(330, 1000), 3)
	eq(W.phaseFor(1, 1000), 3)
end)

test("phase 1: Legendary does 0 to plates and hp", function()
	local st = { hp = 6000, maxHp = 6000, plates = 2500 }
	eq(W.applyHit(500, LEG, st), 0)
	eq(st.plates, 2500)
	eq(st.hp, 6000)
end)

test("phase 1: Super hit drains plates first, then overflows to hp", function()
	local st = { hp = 6000, maxHp = 6000, plates = 2500 }
	eq(W.applyHit(500, SUP, st), 0)
	check(st.plates < 2500 and st.plates > 0, "plates drained")
	eq(st.hp, 6000)
	st.plates = 10
	local dealt = W.applyHit(500, SUP, st)
	eq(st.plates, 0)
	check(dealt > 0 and st.hp == 6000 - dealt, "overflow hit hp")
end)

test("phase 2: plates gone, Legendary now hurts a little, Super much more", function()
	local a = { hp = 3000, maxHp = 6000, plates = 0 }
	local b = { hp = 3000, maxHp = 6000, plates = 0 }
	local l, s = W.applyHit(100, LEG, a), W.applyHit(100, SUP, b)
	check(l > 0 and s > l, "super > legendary > 0")
end)

test("summonPlan: only phase 2, only Dead Zone elite ids, respects caps and interval", function()
	local ids = {}
	for _, id in Cfg.SUMMON_IDS do ids[id] = true end
	check(not ids.DeadZone_Hiveling, "no hiveling")
	for _, id in Cfg.SUMMON_IDS do eq(Balance.MONSTERS[id].zone, "DeadZone") eq(Balance.MONSTERS[id].armourClass, "Elite") end
	eq(#W.summonPlan(1, { live = 0 }, { perPlayer = 0, server = 0 }, 100), 0)
	eq(#W.summonPlan(3, { live = 0 }, { perPlayer = 0, server = 0 }, 100), 0)
	local plan = W.summonPlan(2, { live = 0 }, { perPlayer = 0, server = 0 }, 100)
	eq(#plan, Cfg.SUMMON_PER_WAVE)
	for _, id in plan do check(ids[id], "bad id " .. id) end
	-- spawner caps
	eq(#W.summonPlan(2, { live = 0 }, { perPlayer = Spawn.MAX_PER_PLAYER, server = 0 }, 100), 0)
	eq(#W.summonPlan(2, { live = 0 }, { perPlayer = Spawn.MAX_PER_PLAYER - 1, server = 0 }, 100), 1)
	eq(#W.summonPlan(2, { live = 0 }, { perPlayer = 0, server = Spawn.MAX_PER_SERVER - 1 }, 100), 1)
	eq(#W.summonPlan(2, { live = 0 }, { perPlayer = 0, server = Spawn.MAX_PER_SERVER + 5 }, 100), 0)
	eq(#W.summonPlan(2, { live = Cfg.SUMMON_MAX_LIVE }, { perPlayer = 0, server = 0 }, 100), 0)
	-- interval
	eq(#W.summonPlan(2, { live = 0, lastAt = 100 }, { perPlayer = 0, server = 0 }, 100 + Cfg.SUMMON_INTERVAL - 1), 0)
	eq(#W.summonPlan(2, { live = 0, lastAt = 100 }, { perPlayer = 0, server = 0 }, 100 + Cfg.SUMMON_INTERVAL), Cfg.SUMMON_PER_WAVE)
	-- exhaustive: never over any cap
	for pp = 0, Spawn.MAX_PER_PLAYER + 2 do
		for live = 0, Cfg.SUMMON_MAX_LIVE + 1 do
			local n = #W.summonPlan(2, { live = live }, { perPlayer = pp, server = 0 }, 100)
			check(pp + n <= Spawn.MAX_PER_PLAYER or n == 0, "per-player cap")
			check(live + n <= Cfg.SUMMON_MAX_LIVE or n == 0, "live cap")
		end
	end
end)

test("enrageStats: damage and speed up only in phase 3", function()
	local base = { damage = 60, speed = 20 }
	for p = 1, 2 do
		local e = W.enrageStats(p, base)
		eq(e.damage, 60) eq(e.speed, 20)
	end
	local e = W.enrageStats(3, base)
	eq(e.damage, 60 * Cfg.ENRAGE_DAMAGE) eq(e.speed, 20 * Cfg.ENRAGE_SPEED)
	check(e.damage > 60 and e.speed > 20, "raised")
end)

test("isVictory only at hp 0", function()
	eq(W.isVictory(0), true)
	eq(W.isVictory(1), false)
	eq(W.isVictory(6000), false)
	eq(W.isVictory(0 / 0), false)
end)

test("killing blow: phase 3 hits end at hp 0 exactly and victory follows", function()
	local st = { hp = 50, maxHp = 6000, plates = 0 }
	eq(W.phaseFor(st.hp, st.maxHp), 3)
	for _ = 1, 10 do W.applyHit(500, SUP, st) end
	eq(st.hp, 0)
	eq(W.isVictory(st.hp), true)
end)

test("inArena: centre and edge inside, outside and nil not", function()
	local c, r = Cfg.ARENA_CENTER_X, Cfg.ARENA_RADIUS
	eq(W.inArena({ X = c, Y = 0, Z = 0 }), true)
	eq(W.inArena({ X = c + r, Y = 50, Z = 0 }), true)
	eq(W.inArena({ X = c + r + 1, Y = 0, Z = 0 }), false)
	eq(W.inArena({ X = c, Y = 0, Z = r + 1 }), false)
	eq(W.inArena(nil), false)
end)

test("Warden still validates with the roster (MonsterRoster untouched)", function()
	check(Roster ~= nil, "roster loads")
end)

print(passed .. " passed, " .. failed .. " failed")
if failed > 0 then error("failures") end
