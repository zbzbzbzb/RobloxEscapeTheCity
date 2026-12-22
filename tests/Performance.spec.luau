--!nocheck
-- Spec for PerformanceConfig, PerfRules (caps, pool, idle despawn, AI tiers, LOD) and RemoteGuardRules. Run from the repo root.
local Cfg = require("../src/ReplicatedStorage/Configs/PerformanceConfig")
local Spawn = require("../src/ReplicatedStorage/Configs/Monsters/SpawnConfig")
local Perf = require("../src/ReplicatedStorage/Shared/PerfRules")
local G = require("../src/ReplicatedStorage/Shared/RemoteGuardRules")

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

-- ===== config =====
test("config: every spawn zone has a zone cap and an LOD level", function()
	for zone in pairs(Spawn.ZONES) do
		assert(Cfg.MONSTERS.ZONE_CAPS[zone], zone .. " has no zone cap")
		assert(Cfg.LOD.ZONE_LEVELS[zone], zone .. " has no LOD level")
		assert(Cfg.LOD.LEVELS[Cfg.LOD.ZONE_LEVELS[zone]], zone .. " LOD level unknown")
	end
end)
test("config: the global cap is not above SpawnConfig and zone caps stay under it", function()
	assert(Cfg.MONSTERS.GLOBAL_CAP <= Spawn.MAX_PER_SERVER)
	for zone, cap in pairs(Cfg.MONSTERS.ZONE_CAPS) do
		assert(cap >= 1 and cap <= Cfg.MONSTERS.GLOBAL_CAP, zone)
	end
end)
test("config: idle despawn sits inside the SpawnConfig despawn distance", function()
	assert(Cfg.MONSTERS.IDLE_DESPAWN_DISTANCE < Spawn.DESPAWN_DISTANCE)
	assert(Cfg.MONSTERS.IDLE_DESPAWN_DISTANCE > Spawn.MAX_SPAWN_DISTANCE, "idle despawn must not remove a fresh spawn")
end)
test("config: AI tiers are sorted by distance and slow down with distance", function()
	local lastD, lastHz = 0, math.huge
	for _, t in ipairs(Cfg.AI_TIERS) do
		assert(t.maxDistance > lastD and t.hz < lastHz and t.hz > 0)
		lastD, lastHz = t.maxDistance, t.hz
	end
end)
test("config: streaming is on with a min radius below the target radius", function()
	eq(Cfg.STREAMING.ENABLED, true)
	assert(Cfg.STREAMING.MIN_RADIUS < Cfg.STREAMING.TARGET_RADIUS)
end)
test("config: every remote limit is sane", function()
	for name, l in pairs(Cfg.REMOTES) do
		assert(l.burst >= 1 and l.perSecond > 0, name)
		assert(l.reach == nil or l.reach > 0, name)
	end
end)

-- ===== caps =====
test("capRoom: the lower of global and zone room", function()
	eq(Perf.capRoom("Downtown", { server = 0, zone = 0 }), Cfg.MONSTERS.ZONE_CAPS.Downtown)
	eq(Perf.capRoom("Wastes", { server = Cfg.MONSTERS.GLOBAL_CAP - 3, zone = 0 }), 3)
	eq(Perf.capRoom("Wastes", { server = 0, zone = Cfg.MONSTERS.ZONE_CAPS.Wastes - 2 }), 2)
end)
test("capRoom: full or over gives 0, bad input gives 0", function()
	eq(Perf.capRoom("Suburbs", { server = 0, zone = 99 }), 0)
	eq(Perf.capRoom("Suburbs", { server = 999, zone = 0 }), 0)
	eq(Perf.capRoom("Nowhere", { server = 0, zone = 0 }), 0)
	eq(Perf.capRoom(nil, { server = 0, zone = 0 }), 0)
	eq(Perf.capRoom("Suburbs", { server = 0 / 0, zone = 0 }), 0)
	eq(Perf.capRoom("Suburbs", nil), 0)
end)
test("limitPlan: trims to the room and keeps order", function()
	local plan = { { id = "a" }, { id = "b" }, { id = "c" } }
	local out = Perf.limitPlan(plan, "Downtown", { server = 0, zone = Cfg.MONSTERS.ZONE_CAPS.Downtown - 2 })
	eq(#out, 2)
	eq(out[2].id, "b")
	eq(#plan, 3)
	eq(#Perf.limitPlan(plan, "Downtown", { server = 0, zone = 99 }), 0)
end)
test("a spawn loop never goes past the zone or global cap", function()
	local server, zones = 0, { Wastes = 0, DeadZone = 0 }
	for _ = 1, 500 do
		for zone in pairs(zones) do
			local got = Perf.limitPlan({ {}, {}, {} }, zone, { server = server, zone = zones[zone] })
			zones[zone] += #got
			server += #got
		end
	end
	assert(zones.Wastes <= Cfg.MONSTERS.ZONE_CAPS.Wastes and zones.DeadZone <= Cfg.MONSTERS.ZONE_CAPS.DeadZone)
	assert(server <= Cfg.MONSTERS.GLOBAL_CAP)
end)

-- ===== pool =====
test("pool: put then take reuses the same item (LIFO) and counts", function()
	local pool = Perf.newPool()
	local a, b = {}, {}
	assert(Perf.poolPut(pool, "X", a) and Perf.poolPut(pool, "X", b))
	eq(pool.total, 2)
	eq(Perf.poolTake(pool, "X"), b)
	eq(Perf.poolTake(pool, "X"), a)
	eq(Perf.poolTake(pool, "X"), nil)
	eq(pool.total, 0)
end)
test("pool: take for another id or an empty pool gives nil", function()
	local pool = Perf.newPool()
	Perf.poolPut(pool, "X", {})
	eq(Perf.poolTake(pool, "Y"), nil)
	eq(pool.total, 1)
end)
test("pool: per-id and total limits refuse extra items", function()
	local pool = Perf.newPool()
	for _ = 1, Cfg.MONSTERS.POOL_MAX_PER_ID do assert(Perf.poolPut(pool, "X", {})) end
	eq(Perf.poolPut(pool, "X", {}), false)
	for i = 1, 20 do
		for _ = 1, Cfg.MONSTERS.POOL_MAX_PER_ID do Perf.poolPut(pool, "Id" .. i, {}) end
	end
	eq(pool.total, Cfg.MONSTERS.POOL_MAX_TOTAL)
end)
test("pool: reuse clears every per-life attribute the server sets", function()
	local want = { "Hidden", "NightBuffed", "AiState", "CalledBy", "SpawnedBy", "SummonedBy", "PlateHp", "EnrageSpeed", "EnrageDamage" }
	for _, name in want do
		assert(table.find(Perf.POOL_CLEAR_ATTRIBUTES, name), "missing " .. name)
	end
end)
test("pool: poolRemove drops a specific item once", function()
	local pool = Perf.newPool()
	local a = {}
	Perf.poolPut(pool, "X", a)
	eq(Perf.poolRemove(pool, "X", a), true)
	eq(Perf.poolRemove(pool, "X", a), false)
	eq(pool.total, 0)
end)

-- ===== idle despawn =====
local T = Cfg.MONSTERS.IDLE_SECONDS
local FAR = Cfg.MONSTERS.IDLE_DESPAWN_DISTANCE + 10
local function idle(over)
	local m = { pos = P(0, 0, 0), state = "Idle", idleSince = 0, hurt = false }
	for k, v in pairs(over or {}) do m[k] = v end
	return m
end
test("idle despawn: idle, long enough, far from every player -> yes", function()
	eq(Perf.shouldIdleDespawn(idle(), T + 1, { P(FAR), P(0, 0, -FAR) }), true)
end)
test("idle despawn: near any player, chasing, hurt or not idle long enough -> no", function()
	eq(Perf.shouldIdleDespawn(idle(), T + 1, { P(FAR), P(10) }), false)
	eq(Perf.shouldIdleDespawn(idle({ state = "Chase" }), T + 1, { P(FAR) }), false)
	eq(Perf.shouldIdleDespawn(idle({ state = "Attack" }), T + 1, { P(FAR) }), false)
	eq(Perf.shouldIdleDespawn(idle({ hurt = true }), T + 1, { P(FAR) }), false)
	eq(Perf.shouldIdleDespawn(idle(), T - 1, { P(FAR) }), false)
	eq(Perf.shouldIdleDespawn(idle({ idleSince = "never" }), T + 1, { P(FAR) }), false)
end)
test("idle despawn: no players or bad input -> no", function()
	eq(Perf.shouldIdleDespawn(idle(), T + 1, {}), false)
	eq(Perf.shouldIdleDespawn(nil, T + 1, { P(FAR) }), false)
	eq(Perf.shouldIdleDespawn(idle({ pos = { x = 0 / 0, y = 0, z = 0 } }), T + 1, { P(FAR) }), false)
	eq(Perf.shouldIdleDespawn(idle(), 0 / 0, { P(FAR) }), false)
	eq(Perf.shouldIdleDespawn(idle(), T + 1, nil), false)
end)
test("idle despawn: exactly at the distance stays", function()
	eq(Perf.shouldIdleDespawn(idle(), T + 1, { P(Cfg.MONSTERS.IDLE_DESPAWN_DISTANCE) }), false)
end)

-- ===== AI throttle =====
test("aiHz: falls with distance and is 0 past the last tier", function()
	local last = math.huge
	for _, d in ipairs({ 0, 30, 60, 61, 120, 121, Cfg.AI_TIERS[#Cfg.AI_TIERS].maxDistance }) do
		local hz = Perf.aiHz(d)
		assert(hz > 0 and hz <= last, d)
		last = hz
	end
	eq(Perf.aiHz(Cfg.AI_TIERS[#Cfg.AI_TIERS].maxDistance + 1), 0)
	eq(Perf.aiHz(math.huge), 0)
	eq(Perf.aiHz(-1), 0)
	eq(Perf.aiHz(0 / 0), 0)
	eq(Perf.aiHz("x"), 0)
end)
test("aiPeriod: dormant is nil, nearer is shorter", function()
	eq(Perf.aiPeriod(500), nil)
	assert(Perf.aiPeriod(10) < Perf.aiPeriod(100) and Perf.aiPeriod(100) < Perf.aiPeriod(170))
end)
test("pathBudgetLeft: stops at the per-frame limit", function()
	eq(Perf.pathBudgetLeft(0, 3), true)
	eq(Perf.pathBudgetLeft(2, 3), true)
	eq(Perf.pathBudgetLeft(3, 3), false)
end)
test("aiDue: over one second the update counts follow the tier rates", function()
	for _, d in ipairs({ 10, 100, 200 }) do
		local n = 0
		for frame = 1, Cfg.AI_SCHEDULER_HZ do
			if Perf.aiDue(d, 1, frame) then n += 1 end
		end
		assert(math.abs(n - Perf.aiHz(d)) <= 1, ("d=%d got %d want %d"):format(d, n, Perf.aiHz(d)))
	end
	eq(Perf.aiDue(500, 1, 1), false)
end)
test("aiDue: far monsters cost at least 4x fewer updates than near ones", function()
	local near, far = 0, 0
	for frame = 1, 60 do
		for i = 1, 20 do
			if Perf.aiDue(10, i, frame) then near += 1 end
			if Perf.aiDue(200, i, frame) then far += 1 end
		end
	end
	assert(far * 4 <= near, ("near %d far %d"):format(near, far))
end)
test("aiDue: staggered, so monsters do not all update on the same frame", function()
	local per = {}
	for i = 1, 10 do
		for frame = 1, 3 do
			if Perf.aiDue(100, i, frame) then per[frame] = (per[frame] or 0) + 1 end
		end
	end
	local most = 0
	for _, c in pairs(per) do most = math.max(most, c) end
	assert(most < 10)
end)

-- ===== LOD =====
test("LOD: far zones are low detail, near zones high", function()
	eq(Perf.lodLevel("Downtown"), "high")
	eq(Perf.lodLevel("Wastes"), "low")
	eq(Perf.lodLevel("DeadZone"), "low")
	eq(Perf.lodLevel(nil), "high")
	eq(Perf.lodLevel("Gate"), "high")
end)
test("LOD: low detail is strictly cheaper than high", function()
	local hi, lo = Perf.lodSettings("Downtown"), Perf.lodSettings("DeadZone")
	assert(lo.lampSpacingMult > hi.lampSpacingMult and lo.buildingMult < hi.buildingMult)
	eq(lo.lights, false)
	eq(lo.poles, false)
	eq(lo.castShadow, false)
end)
test("LOD: buildingCount scales down in far zones but never to 0 for a positive base", function()
	eq(Perf.buildingCount("Downtown", 14), 14)
	assert(Perf.buildingCount("Wastes", 10) < 10 and Perf.buildingCount("Wastes", 10) >= 1)
	eq(Perf.buildingCount("DeadZone", 1), 1)
	eq(Perf.buildingCount("DeadZone", 0), 0)
end)

-- ===== detail part limits =====
test("detail limits: every zone has one and medium/low LOD zones get fewer than high", function()
	local high = math.huge
	local highMax = 0
	for zone, level in pairs(Cfg.LOD.ZONE_LEVELS) do
		local n = Cfg.detailPartLimits[zone]
		assert(n and n > 0, zone .. " has no detail limit")
		assert(Perf.detailLimit(zone) == n)
		if level == "high" then
			highMax = math.max(highMax, n)
		end
	end
	for zone, level in pairs(Cfg.LOD.ZONE_LEVELS) do
		if level ~= "high" then
			assert(Cfg.detailPartLimits[zone] < highMax, zone .. " limit not below high")
		end
	end
	assert(Cfg.detailPartLimits.Wastes <= Cfg.detailPartLimits.Industrial)
	assert(Perf.detailLimit("Nowhere") == 300)
end)

-- ===== RemoteGuardRules =====
test("bucket: allows a burst, then refuses, then refills over time", function()
	local l = { burst = 3, perSecond = 1 }
	local b = G.newBucket(l, 0)
	for _ = 1, 3 do eq(G.take(b, l, 0), true) end
	eq(G.take(b, l, 0), false)
	eq(G.take(b, l, 0.5), false)
	eq(G.take(b, l, 1.0), true)
	eq(G.take(b, l, 1.0), false)
end)
test("bucket: tokens never exceed the burst however long the wait", function()
	local l = { burst = 2, perSecond = 5 }
	local b = G.newBucket(l, 0)
	G.take(b, l, 0)
	for _ = 1, 2 do eq(G.take(b, l, 1000), true) end
	eq(G.take(b, l, 1000), false)
end)
test("bucket: a clock that goes backwards or NaN does not grant tokens", function()
	local l = { burst = 1, perSecond = 1 }
	local b = G.newBucket(l, 10)
	eq(G.take(b, l, 10), true)
	eq(G.take(b, l, 5), false)
	eq(G.take(b, l, 0 / 0), false)
end)
test("bucket: a flood gets the player muted, then unmuted after MUTE_SECONDS", function()
	local l = { burst = 1, perSecond = 0.001 }
	local b = G.newBucket(l, 0)
	G.take(b, l, 0)
	for i = 1, Cfg.ABUSE_LIMIT + 1 do G.take(b, l, 0.01 * i) end
	assert(b.mutedUntil > 0)
	eq(G.take(b, l, 1), false)
	local later = b.mutedUntil + 2000 -- also long enough for a token to refill
	eq(G.take(b, l, later), true)
end)
test("limitFor: known remotes use their limit, unknown ones the default", function()
	eq(G.limitFor("RequestFireWeapon").burst, Cfg.REMOTES.RequestFireWeapon.burst)
	eq(G.limitFor("SomethingNew").burst, Cfg.DEFAULT_REMOTE.burst)
	eq(G.limitFor(5).burst, Cfg.DEFAULT_REMOTE.burst)
end)
test("validators: isString respects the length and type", function()
	local v = G.isString(4)
	eq(v("abcd"), true)
	eq(v("abcde"), false)
	eq(v(5), false)
	eq(v(nil), false)
	eq(G.isString()(string.rep("a", Cfg.MAX_STRING_LENGTH + 1)), false)
end)
test("validators: isInt rejects floats, NaN, inf, out of range and strings", function()
	local v = G.isInt(1, 10)
	eq(v(1), true)
	eq(v(10), true)
	eq(v(0), false)
	eq(v(11), false)
	eq(v(2.5), false)
	eq(v(0 / 0), false)
	eq(v(math.huge), false)
	eq(v("3"), false)
	eq(v(nil), false)
	eq(v({}), false)
end)
test("validators: isBool, isFinite and optional", function()
	eq(G.isBool(true), true)
	eq(G.isBool(1), false)
	eq(G.isFinite(1e300), true)
	eq(G.isFinite(-math.huge), false)
	eq(G.optional(G.isBool)(nil), true)
	eq(G.optional(G.isBool)(false), true)
	eq(G.optional(G.isBool)("x"), false)
end)
test("checkArgs: all valid passes; the bad position is reported; extra arguments refused", function()
	local vs = { G.isString(8), G.isInt(1, 5), G.optional(G.isBool) }
	eq((G.checkArgs(vs, { "a", 2 }, 2)), true)
	eq((G.checkArgs(vs, { "a", 2, true }, 3)), true)
	local ok, at = G.checkArgs(vs, { "a", 9 }, 2)
	eq(ok, false)
	eq(at, 2)
	ok, at = G.checkArgs(vs, { "a", 2, true, "extra" }, 4)
	eq(ok, false)
	eq(at, 0)
	eq((G.checkArgs(vs, {}, 0)), false)
	eq((G.checkArgs({}, {}, 0)), true)
	eq((G.checkArgs({}, { 1 }, 1)), false)
end)
test("withinReach: inside passes, outside and bad points fail", function()
	eq(G.withinReach(P(0, 0, 0), P(3, 4, 0), 5), true)
	eq(G.withinReach(P(0, 0, 0), P(3, 4, 0.1), 5), false)
	eq(G.withinReach(P(0, 0, 0), nil, 5), false)
	eq(G.withinReach(P(0, 0, 0), { x = 0 / 0, y = 0, z = 0 }, 5), false)
	eq(G.withinReach(P(0, 0, 0), { x = math.huge, y = 0, z = 0 }, math.huge), false)
	eq(G.withinReach({ x = 1 }, P(0), 5), false)
end)
test("reach: a fire at a far target is refused, a revive from across the map is refused", function()
	local fire, revive = Cfg.REMOTES.RequestFireWeapon.reach, Cfg.REMOTES.ReviveRequest.reach
	eq(G.withinReach(P(0), P(fire + 1), fire), false)
	eq(G.withinReach(P(0), P(revive + 1), revive), false)
	eq(G.withinReach(P(0), P(revive - 1), revive), true)
end)
test("every client-to-server remote has an explicit limit", function()
	local names = {
		"RequestFireWeapon", "RequestReloadWeapon", "UseHealingItem", "ReviveRequest", "RequestExitVehicle",
		"EquipSlot", "MoveSlot", "DropSlot", "SubmitGateCode", "StashDeposit", "StashWithdraw", "TraderBuy",
		"RequestSkipTutorial", "TutorialSkip", "TutorialStart", "PartyInvite", "PartyRespond", "PartyLeave", "PartyJoin",
	}
	for _, n in ipairs(names) do
		assert(Cfg.REMOTES[n], n .. " missing")
	end
end)
test("fire and gate code have a reach, so world-object handlers get a distance check", function()
	assert(Cfg.REMOTES.RequestFireWeapon.reach and Cfg.REMOTES.ReviveRequest.reach and Cfg.REMOTES.SubmitGateCode.reach)
end)

-- ===== per-zone part counts (Map 2 layout) against PerformanceConfig =====
-- Parts per zone = building parts (wall, roof, door, +1 garden lawn for houses) + detail parts. Detail parts are capped by
-- detailPartLimits; building parts must be within the per-building budget and the zone's LOD scaling.
do
	local ZoneMap = require("../src/ReplicatedStorage/Shared/ZoneMap")
	local Fixed = require("../src/ReplicatedStorage/Shared/FixedPositions")
	local Buildings = require("../src/ReplicatedStorage/Shared/BuildingLayout")
	local Detail = require("../src/ReplicatedStorage/Shared/MapDetailRules")
	local MapLayout = require("../src/ReplicatedStorage/Shared/MapLayout")
	local Art = require("../src/ReplicatedStorage/Configs/Zones/MapArtConfig")
	local Gates = require("../src/ReplicatedStorage/Configs/Zones/ZoneGatesConfig")
	local Houses = require("../src/ReplicatedStorage/Configs/Zones/SafehouseConfig")
	local Vehicles = require("../src/ReplicatedStorage/Configs/Vehicles/VehicleSpawnConfig")
	local state = 4242
	local function nxt() state = (state * 48271) % 2147483647 return state / 2147483647 end
	local rng = {
		int = function(a, b) return math.min(b, a + math.floor(nxt() * (b - a + 1))) end,
		num = function(a, b) return a + (b - a) * nxt() end,
	}
	local ZC = ZoneMap.ZONE_CONFIGS
	local roads = ZoneMap.getRoadSegments()
	local spawn = MapLayout.spawn()
	local prot = Detail.collectProtected({
		gates = Gates, safehouses = Houses, vehicleSpawns = Vehicles,
		spawn = { x = spawn.x, z = spawn.z, sx = 12, sz = 12 },
		wall = { inner = ZoneMap.WALL_INNER, outer = ZoneMap.WALL_OUTER, gateWidth = ZoneMap.GATE_WIDTH },
	})
	local counts = {}
	for _, c in ZC do counts[c.name] = Perf.buildingCount(c.name, c.buildings.count) end
	local layout = Buildings.place(ZC, roads, counts, rng, Fixed.avoidRects())
	for _, c in ZC do
		test("part counts: " .. c.name .. " detail parts within detailPartLimits and buildings within budget", function()
			local blist = layout[c.name]
			local named, bparts = {}, 0
			for i, b in blist do
				named[i] = { name = c.name .. i, x = b.x, z = b.z, sx = b.sx, sy = b.sy, sz = b.sz, facing = b.facing }
				bparts += 3 + (if b.yard then 1 else 0)
			end
			local res = Detail.generate(c.name, Art.seed, named, roads, prot, Perf.detailLimit(c.name), {
				art = Art.zones[c.name], bounds = { inner = c.innerHalfSize, outer = c.outerHalfSize }, castShadow = false,
			})
			local limit = Cfg.detailPartLimits[c.name]
			assert(#res.parts <= limit, c.name .. " detail parts " .. #res.parts .. " > " .. limit)
			assert(#res.parts > 0, c.name .. " has no detail")
			assert(#blist <= c.buildings.max and #blist >= 1)
			assert(bparts <= 4 * #blist, "building parts over 4 per building")
			-- Low detail zones must not build more buildings than the config asks for.
			assert(#blist <= c.buildings.count)
			print(("PARTS %s buildings=%d buildingParts=%d detailParts=%d/%d total=%d"):format(c.name, #blist, bparts, #res.parts, limit, bparts + #res.parts))
		end)
	end
end

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then
	error("Performance spec failed")
end
