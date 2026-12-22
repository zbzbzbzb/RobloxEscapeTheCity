--!nocheck
-- Loot spots (pure, seeded): none in a road, a building footprint (so none on a roof), a protected area or a prop;
-- same seed = same spots; every Downtown/Suburbs street point has a spot within 50 studs; spacing is roughly 40-50.
local ZoneMap = require("../src/ReplicatedStorage/Shared/ZoneMap")
local Fixed = require("../src/ReplicatedStorage/Shared/FixedPositions")
local Buildings = require("../src/ReplicatedStorage/Shared/BuildingLayout")
local Spots = require("../src/ReplicatedStorage/Shared/LootSpots")
local Detail = require("../src/ReplicatedStorage/Shared/MapDetailRules")
local Perf = require("../src/ReplicatedStorage/Shared/PerfRules")
local MapLayout = require("../src/ReplicatedStorage/Shared/MapLayout")
local Art = require("../src/ReplicatedStorage/Configs/Zones/MapArtConfig")
local Gates = require("../src/ReplicatedStorage/Configs/Zones/ZoneGatesConfig")
local Houses = require("../src/ReplicatedStorage/Configs/Zones/SafehouseConfig")
local Vehicles = require("../src/ReplicatedStorage/Configs/Vehicles/VehicleSpawnConfig")

local passed, failed = 0, 0
local function test(name, fn)
	local ok, err = pcall(fn)
	if ok then passed += 1 print("PASS " .. name) else failed += 1 print("FAIL " .. name .. ": " .. tostring(err)) end
end
local function makeRng(seed)
	local state = seed % 2147483647
	if state <= 0 then state = 1 end
	local function nxt() state = (state * 48271) % 2147483647 return state / 2147483647 end
	return {
		int = function(a, b) return math.min(b, a + math.floor(nxt() * (b - a + 1))) end,
		num = function(a, b) return a + (b - a) * nxt() end,
	}
end

local ZC = ZoneMap.ZONE_CONFIGS
local roads = ZoneMap.getRoadSegments()
local spawn = MapLayout.spawn()
local PROT = Detail.collectProtected({
	gates = Gates, safehouses = Houses, vehicleSpawns = Vehicles,
	spawn = { x = spawn.x, z = spawn.z, sx = 12, sz = 12 },
	wall = { inner = ZoneMap.WALL_INNER, outer = ZoneMap.WALL_OUTER, gateWidth = ZoneMap.GATE_WIDTH },
})
local FREE = { Bin = true, Bench = true, Fence = true, Tree = true, Wreck = true, Container = true, Pipe = true, Tank = true, DeadTree = true, Rock = true, Rubble = true, Porch = true }

local function build(seed)
	local counts = {}
	for _, c in ZC do counts[c.name] = c.buildings.count end
	local rng = makeRng(seed)
	local buildings = Buildings.place(ZC, roads, counts, rng, Fixed.avoidRects())
	local props, wrecks = {}, {}
	for _, cfg in ZC do
		local named = {}
		for i, b in buildings[cfg.name] do named[i] = { name = cfg.name .. i, x = b.x, z = b.z, sx = b.sx, sy = b.sy, sz = b.sz, facing = b.facing } end
		local res = Detail.generate(cfg.name, Art.seed, named, roads, PROT, Perf.detailLimit(cfg.name), {
			art = Art.zones[cfg.name], bounds = { inner = cfg.innerHalfSize, outer = cfg.outerHalfSize }, castShadow = false,
		})
		for _, p in res.parts do
			if FREE[p.group] then
				for _, r in Detail.footprints({ p }) do table.insert(props, r) end
			end
			if p.group == "Wreck" and p.name:find("Body") then table.insert(wrecks, { x = p.position[1], z = p.position[3] }) end
		end
	end
	local out = Spots.generate({ seed = seed, zones = ZC, roads = roads, buildings = buildings, protected = PROT, props = props, wrecks = wrecks })
	return out, buildings, props
end

local function flat(buildings)
	local all = {}
	for _, list in buildings do for _, b in list do table.insert(all, b) end end
	return all
end
local function dist(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end

for _, seed in { Art.seed, 11, 2024 } do
	local res, buildings, props = build(seed)
	local all = flat(buildings)
	test("seed " .. seed .. ": spots exist in Downtown and Suburbs only", function()
		local n = { Downtown = 0, Suburbs = 0 }
		for _, s in res.spots do
			assert(n[s.zone] ~= nil, "spot in " .. s.zone)
			n[s.zone] += 1
			assert(Fixed.zoneOf(s.x, s.z) == s.zone)
		end
		assert(n.Downtown >= 12 and n.Suburbs >= 25, ("Downtown %d Suburbs %d"):format(n.Downtown, n.Suburbs))
	end)
	test("seed " .. seed .. ": no spot in a road, on or inside a building, in a protected area or touching a prop", function()
		for i, s in res.spots do
			assert(not Spots.inRoad(s.x, s.z, roads, 0), ("spot %d in a road"):format(i))
			assert(not Spots.inBuilding(s.x, s.z, all, 0), ("spot %d inside/on a building"):format(i))
			for _, r in PROT do
				assert(not (math.abs(s.x - r.x) < r.hx and math.abs(s.z - r.z) < r.hz), ("spot %d in protected %s"):format(i, r.name))
			end
			for _, r in props do
				assert(not (math.abs(s.x - r.x) < r.hx and math.abs(s.z - r.z) < r.hz), ("spot %d inside a prop"):format(i))
			end
		end
	end)
	test("seed " .. seed .. ": every Downtown/Suburbs street point is within 50 studs of a spot", function()
		local worst = 0
		for _, p in res.streetPoints do
			local best = math.huge
			for _, s in res.spots do best = math.min(best, dist(p, s)) end
			worst = math.max(worst, best)
		end
		print(("  max street-point distance to nearest spot: %.1f (%d street points, %d spots)"):format(worst, #res.streetPoints, #res.spots))
		assert(#res.streetPoints > 100)
		assert(worst <= 50, "worst distance " .. worst)
	end)
	test("seed " .. seed .. ": spots are spread (min separation, no big empty block, mixed sources and kinds)", function()
		local src, kinds = {}, {}
		for i, s in res.spots do
			src[s.source] = (src[s.source] or 0) + 1
			kinds[s.kind] = (kinds[s.kind] or 0) + 1
			for j = i + 1, #res.spots do assert(dist(s, res.spots[j]) >= Spots.MIN_SEPARATION - 1e-6, "spots too close") end
		end
		for _, k in { "door", "street" } do assert((src[k] or 0) > 0 or k == "street", "no " .. k .. " spots") end
		assert((src.door or 0) >= 10 and (src.wreck or 0) + (src.alley or 0) + (src.yard or 0) >= 5, "too little variety")
		assert(kinds.gun and kinds.Crate, "need guns and containers")
		print(("  sources: door %d alley %d wreck %d yard %d street %d"):format(src.door or 0, src.alley or 0, src.wreck or 0, src.yard or 0, src.street or 0))
	end)
end

test("same seed gives identical spots, another seed differs", function()
	local function dump(seed)
		local out = {}
		for _, s in build(seed).spots do table.insert(out, ("%s,%.2f,%.2f,%s,%s"):format(s.zone, s.x, s.z, s.source, s.kind)) end
		return table.concat(out, ";")
	end
	assert(dump(5) == dump(5))
	assert(dump(5) ~= dump(6))
end)

test("inBuilding rejects a point above a roof footprint; inRoad rejects road points", function()
	local b = { { x = 0, z = 0, sx = 10, sz = 10 } }
	assert(Spots.inBuilding(4, 4, b, 0) and not Spots.inBuilding(6, 0, b, 0) and Spots.inBuilding(6, 0, b, 1.5))
	assert(Spots.inRoad(0, 5, roads, 0))
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then error("LootSpots spec failed") end
