--!strict
-- Building rows and side streets (pure): counts per zone, same seed = same layout, nothing on a road or fixed position.
local ZoneMap = require("../src/ReplicatedStorage/Shared/ZoneMap")
local Fixed = require("../src/ReplicatedStorage/Shared/FixedPositions")
local Buildings = require("../src/ReplicatedStorage/Shared/BuildingLayout")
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
local avoid = Fixed.avoidRects()
local counts = {}
for _, c in ZC do counts[c.name] = c.buildings.count end

test("side streets exist in Downtown and Suburbs and are part of the road list", function()
	local n = { Downtown = 0, Suburbs = 0 }
	for _, r in ZoneMap.getSideStreets() do
		local z = string.match(r.name, "^Side_(%a+)_")
		n[z] += 1
		assert(r.kind == "Side")
	end
	assert(n.Downtown >= 4 and n.Suburbs >= 12, "too few side streets")
	assert(#roads >= #ZoneMap.getSideStreets() + 4)
end)

for seed = 1, 10 do
	test("seed " .. seed .. ": counts in range, off roads and fixed positions, inside own zone", function()
		local out = Buildings.place(ZC, roads, counts, makeRng(seed * 7919), avoid)
		for _, c in ZC do
			local n = #out[c.name]
			assert(n >= c.buildings.min and n <= c.buildings.max, ("%s has %d buildings"):format(c.name, n))
			for _, b in out[c.name] do
				assert(not Buildings.nearRoad(b.x, b.z, b.sx / 2, b.sz / 2, roads, 5), c.name .. " building on a road")
				assert(not Buildings.overlapsRect(b.x, b.z, b.sx / 2, b.sz / 2, avoid), c.name .. " building on a protected spot")
				assert(Fixed.zoneOf(b.x, b.z) == c.name)
			end
		end
	end)
end

test("same seed gives the identical layout, another seed a different one", function()
	local function dump(seed)
		local out = Buildings.place(ZC, roads, counts, makeRng(seed), avoid)
		local parts = {}
		for _, c in ZC do for _, b in out[c.name] do table.insert(parts, ("%s:%.2f,%.2f,%d,%d,%d"):format(c.name, b.x, b.z, b.sx, b.sy, b.sz)) end end
		return table.concat(parts, ";")
	end
	assert(dump(42) == dump(42))
	assert(dump(42) ~= dump(43))
end)

test("buildings of one zone never overlap each other and face their road", function()
	local out = Buildings.place(ZC, roads, counts, makeRng(5), avoid)
	for zone, bs in out do
		for i, a in bs do
			assert(math.abs(a.facing.x) + math.abs(a.facing.z) == 1)
			for j = i + 1, #bs do
				local b = bs[j]
				assert(not (math.abs(a.x - b.x) < (a.sx + b.sx) / 2 and math.abs(a.z - b.z) < (a.sz + b.sz) / 2), zone .. " overlap")
			end
		end
	end
end)

test("Downtown is tall, Suburbs houses are low with a garden", function()
	local out = Buildings.place(ZC, roads, counts, makeRng(9), avoid)
	for _, b in out.Downtown do assert(b.sy >= 30 and not b.yard) end
	for _, b in out.Suburbs do assert(b.sy <= 11 and b.yard ~= nil) end
end)

-- ===== buildings vs the protected areas (gates, safehouses, spawn, vehicle slots) and the task-33 detail props =====
local spawn = MapLayout.spawn()
local PROT = Detail.collectProtected({
	gates = Gates, safehouses = Houses, vehicleSpawns = Vehicles,
	spawn = { x = spawn.x, z = spawn.z, sx = 12, sz = 12 },
	wall = { inner = ZoneMap.WALL_INNER, outer = ZoneMap.WALL_OUTER, gateWidth = ZoneMap.GATE_WIDTH },
})
local FREE = { Bin = true, Bench = true, Fence = true, Tree = true, Wreck = true, Container = true, Pipe = true, Tank = true, DeadTree = true, Rock = true, Rubble = true }
for _, seed in { Art.seed, 5, 99 } do
	test("seed " .. seed .. ": no building overlaps a protected area or a free-standing detail prop; Downtown 30-40, Suburbs 50-60", function()
		local out = Buildings.place(ZC, roads, counts, makeRng(seed), avoid)
		assert(#out.Downtown >= 30 and #out.Downtown <= 40, "Downtown " .. #out.Downtown)
		assert(#out.Suburbs >= 50 and #out.Suburbs <= 60, "Suburbs " .. #out.Suburbs)
		for _, cfg in ZC do
			for _, b in out[cfg.name] do
				for _, r in PROT do
					assert(not (math.abs(b.x - r.x) < b.sx / 2 + r.hx - Detail.DEFAULT_MARGIN and math.abs(b.z - r.z) < b.sz / 2 + r.hz - Detail.DEFAULT_MARGIN), cfg.name .. " building on protected " .. tostring(r.name))
				end
			end
			local named = {}
			for i, b in out[cfg.name] do named[i] = { name = cfg.name .. i, x = b.x, z = b.z, sx = b.sx, sy = b.sy, sz = b.sz, facing = b.facing } end
			local res = Detail.generate(cfg.name, Art.seed, named, roads, PROT, Perf.detailLimit(cfg.name), {
				art = Art.zones[cfg.name], bounds = { inner = cfg.innerHalfSize, outer = cfg.outerHalfSize }, castShadow = false,
			})
			for _, p in res.parts do
				if FREE[p.group] then
					for _, r in Detail.footprints({ p }) do
						for _, b in out[cfg.name] do
							assert(not (math.abs(b.x - r.x) < b.sx / 2 + r.hx and math.abs(b.z - r.z) < b.sz / 2 + r.hz), cfg.name .. " prop " .. p.name .. " overlaps a building")
						end
					end
				end
			end
		end
	end)
end

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then error("BuildingLayout spec failed") end
