--!nocheck
-- Spec for SpawnRules (pure zone spawner logic) and SpawnConfig. Run from the repo root.
local R = require("../src/ReplicatedStorage/Shared/SpawnRules")
local Cfg = require("../src/ReplicatedStorage/Configs/Monsters/SpawnConfig")
local Balance = require("../src/ReplicatedStorage/Configs/Monsters/CombatBalanceConfig")
local AiCfg = require("../src/ReplicatedStorage/Configs/Monsters/MonsterAiConfig")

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
local function seq(...)
	local vals, i = { ... }, 0
	return function()
		i += 1
		return vals[(i - 1) % #vals + 1]
	end
end
local ZERO = { perPlayer = 0, server = 0 }
local function plan(zone, phase, counts, r) return R.spawnPlan(zone, phase, counts or ZERO, r or seq(0.1, 0.5, 0.9)) end
local function maxLevel(p)
	local m = 0
	for _, e in ipairs(p) do m = math.max(m, e.level) end
	return m
end
local PHASES = { "day", "dusk", "night", "dawn" }
local ZONES = { "Downtown", "Suburbs", "Industrial", "Wastes", "DeadZone" }

test("config ids exist in CombatBalanceConfig and MonsterAiConfig", function()
	for zone, z in pairs(Cfg.ZONES) do
		for _, e in ipairs(z.monsters) do
			assert(Balance.MONSTERS[e.id], zone .. " " .. e.id .. " missing in balance")
			assert(AiCfg.MONSTERS[e.id], zone .. " " .. e.id .. " missing in ai")
		end
	end
end)

test("Downtown, Suburbs and Industrial: no spawns by day or dawn", function()
	for _, zone in ipairs({ "Downtown", "Suburbs", "Industrial" }) do
		for _, ph in ipairs({ "day", "dawn" }) do
			eq(#plan(zone, ph), 0)
			for _, e in ipairs(Cfg.ZONES[zone].monsters) do eq(R.canSpawn(zone, ph, e.id), false) end
		end
	end
end)

test("Downtown and Suburbs spawn at night, not at dusk", function()
	for _, zone in ipairs({ "Downtown", "Suburbs" }) do
		assert(#plan(zone, "night") > 0)
		eq(#plan(zone, "dusk"), 0)
	end
end)

test("Industrial spawns at dusk and night; Suburbs does not at dusk", function()
	assert(#plan("Industrial", "dusk") > 0)
	assert(#plan("Industrial", "night") > 0)
	eq(R.canSpawn("Industrial", "dusk", "Industrial_Brute"), true)
	eq(R.canSpawn("Suburbs", "dusk", "Suburbs_Runner"), false)
	eq(#plan("Suburbs", "dusk"), 0)
end)

test("Wastes spawns by day; more and higher-level at night", function()
	local d, n = plan("Wastes", "day"), plan("Wastes", "night")
	assert(#d > 0)
	assert(#n > #d, "night count")
	assert(maxLevel(n) > maxLevel(d), "night level")
	for _, e in ipairs(d) do assert(e.id ~= "Wastes_Wraith", "night variant by day") end
end)

test("DeadZone spawns elites in every phase", function()
	for _, ph in ipairs(PHASES) do
		local p = plan("DeadZone", ph)
		assert(#p > 0, ph)
		local ok = { DeadZone_Juggernaut = true, DeadZone_Wraith = true, DeadZone_HiveMother = true }
		for _, e in ipairs(p) do
			assert(ok[e.id], "unexpected " .. e.id) -- never the Hiveling (weight 0)
		end
	end
end)

test("Gate and unknown zones spawn nothing", function()
	for _, ph in ipairs(PHASES) do eq(#plan("Gate", ph), 0) end
	eq(#plan("Nowhere", "night"), 0)
end)

test("plan levels stay inside the zone range", function()
	for _, zone in ipairs(ZONES) do
		local z = Cfg.ZONES[zone]
		for _, r in ipairs({ 0, 0.25, 0.5, 0.75, 0.999, 1 }) do
			for _, e in ipairs(plan(zone, "night", ZERO, seq(r))) do
				assert(e.level >= z.levelMin, zone .. " low")
				assert(e.level <= math.floor(z.levelMax * z.nightLevelMult + 0.5), zone .. " high")
			end
		end
	end
end)

test("caps: per-player and per-server never exceeded", function()
	for _, zone in ipairs(ZONES) do
		for _, ph in ipairs(PHASES) do
			for pp = 0, Cfg.MAX_PER_PLAYER + 1 do
				local p = plan(zone, ph, { perPlayer = pp, server = 0 })
				assert(pp + #p <= math.max(pp, Cfg.MAX_PER_PLAYER), "per player")
			end
			for sv = Cfg.MAX_PER_SERVER - 4, Cfg.MAX_PER_SERVER + 2 do
				local p = plan(zone, ph, { perPlayer = 0, server = sv })
				assert(sv + #p <= math.max(sv, Cfg.MAX_PER_SERVER), "per server")
			end
		end
	end
	eq(#plan("DeadZone", "night", { perPlayer = Cfg.MAX_PER_PLAYER, server = 0 }), 0)
	eq(#plan("DeadZone", "night", { perPlayer = 0, server = Cfg.MAX_PER_SERVER }), 0)
	eq(#plan("DeadZone", "night", { perPlayer = Cfg.MAX_PER_PLAYER - 1, server = 0 }), 1)
	eq(#plan("DeadZone", "night", { perPlayer = 0, server = Cfg.MAX_PER_SERVER - 2 }), 2)
end)

local PL = { { pos = P(0, 0, 0) } }
local never = function() return false end
test("pickSpawnPoint: accepts a point inside the ring and out of sight", function()
	local pt, idx = R.pickSpawnPoint({ P(70, 0, 0) }, PL, never, seq(0.3))
	eq(pt.x, 70)
	eq(idx, 1)
end)
test("pickSpawnPoint: rejects visible points", function()
	local pt = R.pickSpawnPoint({ P(70, 0, 0) }, PL, function() return true end, seq(0.3))
	eq(pt, nil)
	local seen = function(p) return p.x == 70 end
	eq(R.pickSpawnPoint({ P(70, 0, 0), P(0, 0, 80) }, PL, seen, seq(0.1)).z, 80)
end)
test("pickSpawnPoint: rejects too-close and too-far points", function()
	eq(R.pickSpawnPoint({ P(Cfg.MIN_SPAWN_DISTANCE - 1) }, PL, never, seq(0.3)), nil)
	eq(R.pickSpawnPoint({ P(Cfg.MAX_SPAWN_DISTANCE + 1) }, PL, never, seq(0.3)), nil)
	assert(R.pickSpawnPoint({ P(Cfg.MIN_SPAWN_DISTANCE) }, PL, never, seq(0.3)))
end)
test("pickSpawnPoint: too close to ANY player is rejected", function()
	local two = { { pos = P(0) }, { pos = P(100) } }
	eq(R.pickSpawnPoint({ P(60) }, two, never, seq(0.3)), nil) -- 40 from player 2
	eq(R.pickSpawnPoint({ P(50) }, two, never, seq(0.3)).x, 50)
end)
test("pickSpawnPoint: visible to a second player is rejected", function()
	local two = { { pos = P(0), name = "a" }, { pos = P(100), name = "b" } }
	local seen = function(_, pl) return pl.name == "b" end
	eq(R.pickSpawnPoint({ P(50) }, two, seen, seq(0.3)), nil)
end)

test("ringCandidates: every point lies in the 45-110 ring around the player, any zone size", function()
	local center = P(5000, 7, -3000) -- far from the origin, like an outer-zone player
	local pts = R.ringCandidates(center, 64, math.random)
	eq(#pts, 64)
	for _, c in ipairs(pts) do
		local d = math.sqrt((c.x - center.x) ^ 2 + (c.z - center.z) ^ 2)
		assert(d >= Cfg.MIN_SPAWN_DISTANCE and d <= Cfg.MAX_SPAWN_DISTANCE, "out of ring: " .. d)
	end
	eq(#R.ringCandidates(nil, 5, math.random), 0)
	eq(#R.ringCandidates(center, "x", math.random), 0)
end)
test("ringCandidates + pickSpawnPoint: open ground gives a spawn point for every zone's player", function()
	local never2 = function() return false end
	for _, pos in ipairs({ P(0), P(800, 0, 100), P(3000, 0, -2000), P(-9000, 0, 9000) }) do
		local players = { { pos = pos } }
		local pt, idx = R.pickSpawnPoint(R.ringCandidates(pos, Cfg.SPAWN_ATTEMPTS, math.random), players, never2, math.random, 1)
		assert(pt ~= nil, "no point for player at x=" .. pos.x)
		eq(idx, 1)
	end
end)
test("pickSpawnPoint co-op: a point in both rings is credited to the TARGET player, not the first", function()
	local two = { { pos = P(0) }, { pos = P(20) } } -- standing near each other
	local pt, idx = R.pickSpawnPoint({ P(90) }, two, never, seq(0.3), 2)
	assert(pt ~= nil)
	eq(idx, 2)
	local pt1, idx1 = R.pickSpawnPoint({ P(90) }, two, never, seq(0.3), 1)
	assert(pt1 ~= nil)
	eq(idx1, 1)
end)
test("pickSpawnPoint co-op: a point only in another player's ring is not given to the target", function()
	local two = { { pos = P(0) }, { pos = P(200) } }
	eq(R.pickSpawnPoint({ P(70) }, two, never, seq(0.3), 2), nil) -- 130 from player 2
	eq(R.pickSpawnPoint({ P(70) }, two, never, seq(0.3), 3), nil) -- no such player
end)

test("shouldDespawn: night-only types go at dawn and day, not at night/dusk", function()
	local m = { id = "Suburbs_Runner", nightOnly = true, pos = P(10) }
	local pp = { P(0) }
	eq(R.shouldDespawn(m, "dawn", pp), true)
	eq(R.shouldDespawn(m, "day", pp), true)
	eq(R.shouldDespawn(m, "night", pp), false)
	eq(R.shouldDespawn(m, "dusk", pp), false)
end)
test("shouldDespawn: Wastes and DeadZone types stay at dawn and day", function()
	local pp = { P(0) }
	for _, id in ipairs({ "Wastes_Ghoul", "Wastes_Stalker", "Wastes_Howler", "Wastes_MutantHound", "DeadZone_Juggernaut", "DeadZone_Wraith", "DeadZone_HiveMother" }) do
		local m = { id = id, nightOnly = R.isNightOnly(string.sub(id, 1, 9) == "DeadZone_" and "DeadZone" or "Wastes", id), pos = P(10) }
		eq(m.nightOnly, false)
		eq(R.shouldDespawn(m, "dawn", pp), false)
		eq(R.shouldDespawn(m, "day", pp), false)
	end
	eq(R.isNightOnly("Downtown", "Downtown_Shambler"), true)
	eq(R.isNightOnly("Wastes", "Wastes_Wraith"), true)
end)
test("shouldDespawn: far from every player despawns, near one does not", function()
	local m = { id = "Wastes_Ghoul", nightOnly = false, pos = P(0) }
	eq(R.shouldDespawn(m, "night", { P(Cfg.DESPAWN_DISTANCE + 10), P(0, 0, Cfg.DESPAWN_DISTANCE + 50) }), true)
	eq(R.shouldDespawn(m, "night", { P(Cfg.DESPAWN_DISTANCE + 10), P(20) }), false)
	eq(R.shouldDespawn(m, "night", { P(Cfg.DESPAWN_DISTANCE - 1) }), false)
end)

test("rate and level rise outward Downtown -> DeadZone", function()
	local prevRate, prevLvl = 0, 0
	for _, zone in ipairs(ZONES) do
		local z = Cfg.ZONES[zone]
		local rate = z.batch / z.interval
		assert(rate > prevRate, zone .. " rate")
		assert(z.levelMax > prevLvl and z.levelMin >= 1, zone .. " level")
		prevRate, prevLvl = rate, z.levelMax
	end
	local prevMin = 0
	for _, zone in ipairs(ZONES) do
		assert(Cfg.ZONES[zone].levelMin > prevMin, zone .. " levelMin")
		prevMin = Cfg.ZONES[zone].levelMin
	end
end)

test("levelStats scales hp and damage with level", function()
	local a, b = R.levelStats("Wastes_Ghoul", 1), R.levelStats("Wastes_Ghoul", 10)
	eq(a.hp, Balance.MONSTERS.Wastes_Ghoul.hp)
	eq(a.damage, AiCfg.MONSTERS.Wastes_Ghoul.attackDamage)
	assert(b.hp > a.hp and b.damage > a.damage)
	eq(R.levelStats("Wastes_Ghoul", -5).level, 1)
	eq(R.levelStats("Wastes_Ghoul", "x").level, 1)
	eq(R.levelStats("Nope", 3), nil)
end)

test("bad input is safe", function()
	eq(R.canSpawn(nil, nil, nil), false)
	eq(R.canSpawn("Downtown", 5, {}), false)
	eq(#R.spawnPlan(nil, nil, nil, nil), 0)
	eq(#R.spawnPlan("Wastes", "night", { perPlayer = "x", server = 0 }, nil), 0)
	eq(#R.spawnPlan("Wastes", "night", { perPlayer = 0 / 0, server = 0 }, nil), 0)
	assert(#R.spawnPlan("Wastes", "night", ZERO, nil) > 0) -- nil rand falls back
	assert(#R.spawnPlan("Wastes", "night", ZERO, function() return "x" end) > 0)
	assert(#R.spawnPlan("Wastes", "night", ZERO, function() error("boom") end) > 0)
	eq(R.pickSpawnPoint(nil, nil, nil, nil), nil)
	eq(R.pickSpawnPoint({ "x", {} }, { "y", {} }, never, seq(0.5)), nil)
	eq(R.pickSpawnPoint({ P(70) }, {}, never, seq(0.5)), nil)
	eq(R.pickSpawnPoint({ P(70) }, PL, function() error("x") end, seq(0.5)), nil)
	eq(R.shouldDespawn(nil, "night", nil), false)
	eq(R.shouldDespawn({ pos = P(0) }, "night", {}), false)
	eq(R.shouldDespawn({ pos = "x" }, "night", { P(0) }), false)
	eq(R.levelStats(nil, nil), nil)
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then error("MonsterSpawner.spec failed") end
