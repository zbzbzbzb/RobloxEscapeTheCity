--!nocheck
-- Spec: distances tuned for the halved map, spawn safety (players + safehouses), and old-save migration.
local ZoneMap = require("../src/ReplicatedStorage/Shared/ZoneMap")
local Spawn = require("../src/ReplicatedStorage/Configs/Monsters/SpawnConfig")
local Ai = require("../src/ReplicatedStorage/Configs/Monsters/MonsterAiConfig")
local Perf = require("../src/ReplicatedStorage/Configs/PerformanceConfig")
local VSC = require("../src/ReplicatedStorage/Configs/Vehicles/VehicleSpawnConfig")
local SpawnRules = require("../src/ReplicatedStorage/Shared/SpawnRules")
local SaveRules = require("../src/ReplicatedStorage/Shared/SaveRules")
local SaveConfig = require("../src/ReplicatedStorage/Configs/Save/SaveConfig")
local Houses = require("../src/ReplicatedStorage/Configs/Zones/SafehouseConfig")
local Layout = require("../src/ReplicatedStorage/Shared/MapLayout")

local passed, failed = 0, 0
local function test(name, fn)
	local ok, err = pcall(fn)
	if ok then passed += 1 print("PASS " .. name) else failed += 1 print("FAIL " .. name .. ": " .. tostring(err)) end
end
local function eq(a, b) if a ~= b then error(("expected %s, got %s"):format(tostring(b), tostring(a)), 2) end end

local narrowest = math.huge
for _, z in ZoneMap.ZONE_CONFIGS do
	narrowest = math.min(narrowest, z.outerHalfSize - z.innerHalfSize)
end
narrowest = math.min(narrowest, ZoneMap.ZONE_CONFIGS[1].outerHalfSize)

test("spawn distances fit the half-size map", function()
	assert(Spawn.MIN_SPAWN_DISTANCE >= 30 and Spawn.MIN_SPAWN_DISTANCE < Spawn.MAX_SPAWN_DISTANCE)
	assert(Spawn.MAX_SPAWN_DISTANCE < narrowest, "spawn ring must fit the narrowest ring")
	assert(Perf.MONSTERS.IDLE_DESPAWN_DISTANCE > Spawn.MAX_SPAWN_DISTANCE)
	assert(Perf.MONSTERS.IDLE_DESPAWN_DISTANCE < Spawn.DESPAWN_DISTANCE)
	assert(Spawn.DESPAWN_DISTANCE <= Ai.ACTIVE_RADIUS + 40)
	assert(Spawn.DESPAWN_DISTANCE < ZoneMap.WALL_INNER / 4)
	assert(Perf.STREAMING.TARGET_RADIUS < ZoneMap.WALL_INNER)
	assert(VSC.ABANDON_MIN_PLAYER_DIST < Spawn.DESPAWN_DISTANCE)
	local top = Perf.AI_TIERS[#Perf.AI_TIERS].maxDistance
	assert(top <= Ai.ACTIVE_RADIUS)
	for id, m in Ai.MONSTERS do assert(m.giveUpDistance <= Ai.ACTIVE_RADIUS, id) end
end)

test("pickSpawnPoint refuses points near any player (even a non-target one)", function()
	local players = { { pos = { x = 0, y = 0, z = 0 } }, { pos = { x = 300, y = 0, z = 0 } } }
	local cands = { { x = 300 + Spawn.MIN_SPAWN_DISTANCE - 1, y = 0, z = 0 } }
	local p = SpawnRules.pickSpawnPoint(cands, players, function() return false end, function() return 0 end, 1)
	eq(p, nil)
	-- but a point far from player 2 and in ring of player 1 is fine
	local ok = SpawnRules.pickSpawnPoint({ { x = 0, y = 0, z = Spawn.MIN_SPAWN_DISTANCE + 5 } }, players, function() return false end, function() return 0 end, 1)
	assert(ok ~= nil)
end)

test("pickSpawnPoint refuses every point inside a safehouse radius + margin", function()
	for _, h in Houses.HOUSES do
		-- player stands far enough away; candidate lies in the safehouse
		local pl = { { pos = { x = h.x, y = 0, z = h.z + Spawn.MIN_SPAWN_DISTANCE + 10 } } }
		local inside = { x = h.x, y = 0, z = h.z + 1 }
		local edge = { x = h.x + h.radius + Houses.SPAWN_MARGIN - 1, y = 0, z = h.z }
		local r = function() return 0 end
		eq(SpawnRules.pickSpawnPoint({ inside, edge }, { { pos = { x = h.x + 60, y = 0, z = h.z + 60 } } }, function() return false end, r, 1), nil)
		local outside = { x = h.x + h.radius + Houses.SPAWN_MARGIN + 5, y = 0, z = h.z }
		assert(SpawnRules.pickSpawnPoint({ outside }, { { pos = { x = outside.x + 60, y = 0, z = outside.z } } }, function() return false end, r, 1) ~= nil)
		assert(pl)
	end
end)

-- The real respawn path: a stored record -> SaveRules.migrate -> SafehouseRules.respawnName (HealthService) -> the
-- Checkpoint_<Zone> part, which MapBuilder places at the safehouse's (x, z) on the CURRENT map.
local SafehouseRules = require("../src/ReplicatedStorage/Shared/SafehouseRules")
local HealthMath = require("../src/ReplicatedStorage/Shared/HealthMath")
local function respawnFor(rec)
	local p = SaveRules.migrate(rec)
	local points = { DowntownSpawn = Layout.spawn() }
	for _, h in Houses.HOUSES do points[h.checkpoint] = { x = h.x, z = h.z } end
	local name = SafehouseRules.respawnName(p.safehouses, p.lastCheckpoint)
	local pt = HealthMath.pickRespawnPoint(points, name)
	return pt, name
end

test("old v1 saves (no position field, as written by the old game) respawn at a valid point on the new map", function()
	local function valid(pt)
		assert(pt ~= nil)
		assert(math.abs(pt.x) < ZoneMap.WALL_INNER and math.abs(pt.z) < ZoneMap.WALL_INNER)
		assert(ZoneMap.getZoneAt({ X = pt.x, Z = pt.z }) ~= nil)
	end
	local pt, name = respawnFor({ version = 1 })
	valid(pt)
	eq(name, "DowntownSpawn")
	eq(pt.x, Layout.spawn().x)
	local all = {}
	for _, h in Houses.HOUSES do table.insert(all, h.name) end
	for i, h in Houses.HOUSES do
		local unlocked = {}
		for j = 1, i do table.insert(unlocked, all[j]) end
		pt, name = respawnFor({ version = 1, safehouses = unlocked, lastCheckpoint = h.name })
		valid(pt)
		eq(name, h.checkpoint)
		eq(pt.x, h.x)
		eq(ZoneMap.getZoneAt({ X = pt.x, Z = pt.z }), h.zone)
	end
	-- a checkpoint that was never unlocked, or a junk one, is ignored
	pt = respawnFor({ version = 1, safehouses = { "Downtown" }, lastCheckpoint = "DeadZone" })
	eq(pt.x, Houses.HOUSES[1].x)
	valid((respawnFor({ version = 1, lastCheckpoint = 42, safehouses = "x" })))
end)

test("the save record layout did not change: version 2 (adds scrap + cosmetics only), and no position is stored", function()
	eq(SaveConfig.SCHEMA_VERSION, 2)
	local rec = SaveRules.serialize(SaveRules.defaultProfile(), nil)
	eq(rec.position, nil)
	eq(SaveRules.respawnPoint, nil)
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then error("MapDistances spec failed") end
