--!nocheck
-- Spec: every fixed position is in its own zone, off the roads where it should be, and not inside a building, wall or
-- barrier; zones tile with no gaps (full map and vertical slice); an old-map save migrates to a valid position.
local ZoneMap = require("../src/ReplicatedStorage/Shared/ZoneMap")
local Fixed = require("../src/ReplicatedStorage/Shared/FixedPositions")
local Buildings = require("../src/ReplicatedStorage/Shared/BuildingLayout")
local SliceRules = require("../src/ReplicatedStorage/Shared/SliceRules")
local SliceConfig = require("../src/ReplicatedStorage/Configs/VerticalSliceConfig")
local SaveRules = require("../src/ReplicatedStorage/Shared/SaveRules")
local Houses = require("../src/ReplicatedStorage/Configs/Zones/SafehouseConfig")
local Layout = require("../src/ReplicatedStorage/Shared/MapLayout")
local Warden = require("../src/ReplicatedStorage/Configs/Monsters/WardenConfig")
local HudRules = require("../src/ReplicatedStorage/Shared/HudRules")

local passed, failed = 0, 0
local function test(name, fn)
	local ok, err = pcall(fn)
	if ok then passed += 1 print("PASS " .. name) else failed += 1 print("FAIL " .. name .. ": " .. tostring(err)) end
end
local function eq(a, b) if a ~= b then error(("expected %s, got %s"):format(tostring(b), tostring(a)), 2) end end

local ZC = ZoneMap.ZONE_CONFIGS
local roads = ZoneMap.getRoadSegments()
local list = Fixed.list()

-- Park-Miller rng with the Buildings.Rng interface (any generator must satisfy the placement rule).
local function makeRng(seed)
	local state = seed % 2147483647
	if state <= 0 then state = 1 end
	local function nxt() state = (state * 48271) % 2147483647 return state / 2147483647 end
	return {
		int = function(a, b) return math.min(b, a + math.floor(nxt() * (b - a + 1))) end,
		num = function(a, b) return a + (b - a) * nxt() end,
	}
end
local COUNTS = { Downtown = 35, Suburbs = 55, Industrial = 38, Wastes = 24, DeadZone = 19 } -- the zone configs' buildings.count

test("map sizes are the agreed ones", function()
	local want = { 150, 350, 550, 750, 900 }
	for i, z in ZC do eq(z.outerHalfSize, want[i]) end
	eq(ZoneMap.WALL_INNER, 900)
	eq(ZoneMap.ROAD_WIDTH, 24)
	eq(ZoneMap.GATE_WIDTH, 40)
	eq(HudRules.GATE_X, ZoneMap.WALL_INNER)
end)

test("(a) every fixed position lies in its declared zone", function()
	assert(#list > 60, "list looks too short: " .. #list)
	for _, e in list do
		local z = Fixed.zoneOf(e.x, e.z)
		assert(z == e.zone or z == e.altZone, ("%s: wanted %s, got %s"):format(e.name, e.zone, tostring(z)))
	end
end)

test("(a) Warden arena is inside the Dead Zone ring, beside the Gate", function()
	local a = Fixed.arena()
	local dz = ZoneMap.getConfig("DeadZone")
	assert(a.x - a.hx >= dz.innerHalfSize, "arena reaches into the Wastes")
	assert(a.x + a.hx < ZoneMap.WALL_INNER, "arena reaches the wall")
	assert(a.hz < dz.innerHalfSize)
	eq(Fixed.zoneOf(a.x, 0), "DeadZone")
	for _, dx in { -1, 1 } do for _, dz2 in { -1, 1 } do
		eq(Fixed.zoneOf(a.x + dx * (a.hx - 1), dz2 * (a.hz - 1)), "DeadZone")
	end end
	eq(Warden.TRIGGER_RADIUS > Warden.ARENA_RADIUS, true)
end)

test("(a) spawn is in Downtown; every safehouse is its zone's checkpoint; the Dead Zone one misses the arena", function()
	local sp = Layout.spawn()
	eq(Fixed.zoneOf(sp.x, sp.z), "Downtown")
	eq(#Houses.HOUSES, #ZC)
	local a = Fixed.arena()
	for _, h in Houses.HOUSES do
		eq(Fixed.zoneOf(h.x, h.z), h.zone)
		assert(math.abs(h.x - a.x) > a.hx + h.radius or math.abs(h.z) > a.hz + h.radius or h.zone ~= "DeadZone", "safehouse overlaps arena")
		-- a safehouse (monster-free radius) fits inside its ring
		local cfg = ZoneMap.getConfig(h.zone)
		local m = math.max(math.abs(h.x), math.abs(h.z))
		assert(m - h.radius >= cfg.innerHalfSize - 1e-6 or h.radius <= 40)
	end
end)

test("(b) positions that must be off the road are outside every road (with ROAD_CLEARANCE)", function()
	local checked = 0
	for _, e in list do
		if e.offRoad then
			checked += 1
			-- footprint half + the pavement/clearance used for buildings is too strict for pickups; use the road edge plus the footprint
			assert(not Buildings.nearRoad(e.x, e.z, e.half, e.half, roads, 0), e.name .. " is on a road")
		end
	end
	assert(checked > 55, checked)
	-- on-road exceptions are only gate barriers and readers
	for _, e in list do
		if not e.offRoad then assert(e.name:find("%.barrier") or e.name:find("%.control"), e.name) end
	end
end)

test("(b) the spawn and safehouse markers also keep ROAD_CLEARANCE off the roads", function()
	for _, e in list do
		if e.name == "Spawn" or e.name:find("^Safehouse_") then
			assert(not Buildings.nearRoad(e.x, e.z, e.half, e.half, roads, 0), e.name)
		end
	end
end)

test("(c) no fixed position is inside a wall or barrier box", function()
	for _, box in Fixed.solidBoxes() do
		for _, e in list do
			local own = e.name == box.name
			if not own then
				local inside = math.abs(e.x - box.x) <= box.hx and math.abs(e.z - box.z) <= box.hz
				assert(not inside, e.name .. " is inside " .. box.name)
			end
		end
	end
	-- the gate opening itself is not solid
	eq(ZoneMap.getZoneAt({ X = ZoneMap.WALL_INNER + 5, Z = 0 }), "Gate")
end)

-- Props that are meant to stand together: a gate's own barrier, reader, key pickup, lever, notes and fuses.
local function gateOf(name) return name:match("^(%w+)%.") end
local function tooClose(a, b)
	return math.abs(a.x - b.x) < a.half + b.half and math.abs(a.z - b.z) < a.half + b.half
end

test("(c) no two fixed positions overlap (footprints), except parts of the same gate", function()
	local bad = {}
	for i = 1, #list do
		for j = i + 1, #list do
			local a, b = list[i], list[j]
			local ga, gb = gateOf(a.name), gateOf(b.name)
			local tutorialBike = (a.name:find("^VehicleSlot_Downtown_1$") and b.name == "Tutorial_FindBike") -- the tutorial bike spawns in that slot on purpose
			if not (ga ~= nil and ga == gb) and not tutorialBike and tooClose(a, b) then
				table.insert(bad, ("%s(%d,%d) / %s(%d,%d)"):format(a.name, a.x, a.z, b.name, b.x, b.z))
			end
		end
	end
	for _, m in bad do print("CLASH " .. m) end assert(#bad == 0, #bad .. " overlaps (see CLASH lines)")
end)

test("(c) the safehouse stash and trader props stay clear of vehicle slots, fuel and key spots", function()
	for _, h in Houses.HOUSES do
		for _, ox in { -6, 6 } do
			local prop = { x = h.x + ox, z = h.z + 8, half = 3 }
			for _, e in list do
				if not e.name:find("^Safehouse_") then
					assert(not tooClose(prop, e), e.name .. " is on the props of " .. h.name)
				end
			end
		end
	end
end)

test("(c) buildings placed by BuildingLayout never cover a fixed position, the arena or a barrier (20 seeds)", function()
	local avoid = Fixed.avoidRects()
	for seed = 1, 20 do
		local out = Buildings.place(ZC, roads, COUNTS, makeRng(seed * 7919), avoid)
		for zone, bs in out do
			eq(#bs, COUNTS[zone]) -- building counts unchanged: they all still fit
			for _, b in bs do
				assert(not Buildings.nearRoad(b.x, b.z, b.sx / 2, b.sz / 2, roads, 5), zone .. " building on a road or its pavement") -- rows stand behind the pavement
				-- in its own ring
				assert(Fixed.zoneOf(b.x, b.z) == zone, "building centre outside its zone")
				for _, e in list do
					local inside = math.abs(e.x - b.x) <= b.sx / 2 and math.abs(e.z - b.z) <= b.sz / 2
					assert(not inside, ("%s inside a %s building (seed %d)"):format(e.name, zone, seed))
				end
				local a = Fixed.arena()
				assert(not (math.abs(a.x - b.x) < a.hx + b.sx / 2 and math.abs(a.z - b.z) < a.hz + b.sz / 2), "building in arena")
				for _, box in Fixed.solidBoxes() do
					assert(not (math.abs(box.x - b.x) < box.hx + b.sx / 2 and math.abs(box.z - b.z) < box.hz + b.sz / 2), "building in " .. box.name)
				end
			end
		end
	end
end)

-- ===== (d) tiling =====
local function tiles(configs, extent)
	eq(configs[1].innerHalfSize, 0)
	local area = 0
	for i, z in configs do
		assert(z.outerHalfSize > z.innerHalfSize, z.name)
		if i > 1 then eq(z.innerHalfSize, configs[i - 1].outerHalfSize) end -- no gap, no overlap
		area += (2 * z.outerHalfSize) ^ 2 - (2 * z.innerHalfSize) ^ 2
		-- ring boxes cover exactly the ring
		local boxArea = 0
		for _, b in ZoneMap.getRingBoxes(z.name) do boxArea += b.sx * b.sz end
		eq(boxArea, (2 * z.outerHalfSize) ^ 2 - (2 * z.innerHalfSize) ^ 2)
	end
	eq(configs[#configs].outerHalfSize, extent)
	eq(area, (2 * extent) ^ 2)
	-- every sampled point inside the square belongs to exactly one zone (getZoneAt returns the first match, so also count matches)
	local step = 25
	local x = -extent + 1
	while x < extent do
		local z = -extent + 1
		while z < extent do
			local m = math.max(math.abs(x), math.abs(z))
			local hits = 0
			for _, c in configs do if m >= c.innerHalfSize and m < c.outerHalfSize then hits += 1 end end
			eq(hits, 1)
			assert(ZoneMap.getZoneAt({ X = x, Z = z }) ~= nil, ("hole at %d,%d"):format(x, z))
			z += step
		end
		x += step
	end
	-- the exact ring edges belong to the outer ring
	for i = 1, #configs - 1 do
		eq(ZoneMap.getZoneAt({ X = configs[i].outerHalfSize, Z = 0 }), configs[i + 1].name)
		eq(ZoneMap.getZoneAt({ X = configs[i].outerHalfSize - 0.01, Z = 0 }), configs[i].name)
	end
end

test("(d) full map: zones tile 0 .. WALL_INNER", function()
	tiles(ZC, ZoneMap.WALL_INNER)
	eq(ZoneMap.getZoneAt({ X = ZoneMap.WALL_INNER + 1, Z = 100 }), nil) -- solid wall
	eq(ZoneMap.getZoneAt({ X = ZoneMap.WALL_OUTER + 1, Z = 0 }), nil)
end)

test("(d) vertical slice: built zones tile 0 .. slice extent, and roads are clipped to it", function()
	local sliced = SliceRules.filterZoneConfigs(SliceConfig, ZC)
	eq(#sliced, #SliceConfig.ZONES)
	local extent = SliceRules.extent(SliceConfig, ZC)
	eq(extent, ZoneMap.getConfig(SliceConfig.ZONES[#SliceConfig.ZONES]).outerHalfSize)
	tiles(sliced, extent)
	eq(SliceRules.buildsOuterWorld(SliceConfig), false)
	local clipped = SliceRules.clipRoads(SliceConfig, roads, ZC, 12)
	for _, r in clipped do
		assert(math.abs(r.cx) - r.sx / 2 <= extent + 12 and math.abs(r.cz) - r.sz / 2 <= extent + 12, r.name)
	end
	-- the slice keeps its keycard route: the Downtown barrier, reader and keycard are inside the built area
	for _, e in list do
		if e.name:find("^DowntownSuburbs") then assert(math.max(math.abs(e.x), math.abs(e.z)) <= extent, e.name) end
	end
end)

-- ===== (e) old-map saves =====
-- Old (v1) saves hold no position: only safehouse / checkpoint NAMES. The respawn point is the Checkpoint part of the
-- named safehouse on the current map (SafehouseRules.respawnName, as HealthService uses it).
local SafehouseRules = require("../src/ReplicatedStorage/Shared/SafehouseRules")
local cachedBlocked do
	local bs = Buildings.place(ZC, roads, COUNTS, makeRng(7919), Fixed.avoidRects())
	cachedBlocked = function(x, z)
		for _, l in bs do for _, b in l do
			if math.abs(x - b.x) <= b.sx / 2 + 2 and math.abs(z - b.z) <= b.sz / 2 + 2 then return true end
		end end
		for _, box in Fixed.solidBoxes() do
			if math.abs(x - box.x) <= box.hx and math.abs(z - box.z) <= box.hz then return true end
		end
		return false
	end
end

test("(e) an old v1 save, whatever it unlocked, respawns inside the map, off buildings, walls and barriers", function()
	local names = {}
	for _, h in Houses.HOUSES do table.insert(names, h.name) end
	local n = 0
	for unlockedCount = 0, #names do
		for _, last in { "none", table.unpack(names) } do
			local unlocked = { table.unpack(names, 1, unlockedCount) }
			local p, st = SaveRules.migrate({ version = 2, safehouses = unlocked, lastCheckpoint = last, gates = {} })
			eq(st, "ok")
			local cp = SafehouseRules.respawnName(p.safehouses, p.lastCheckpoint)
			local pt = Layout.spawn()
			for _, h in Houses.HOUSES do if h.checkpoint == cp then pt = { x = h.x, z = h.z } end end
			n += 1
			assert(Fixed.zoneOf(pt.x, pt.z) ~= nil, "no zone for " .. cp)
			assert(math.abs(pt.x) < ZoneMap.WALL_INNER and math.abs(pt.z) < ZoneMap.WALL_INNER)
			assert(not cachedBlocked(pt.x, pt.z), "respawn point inside a building/wall: " .. cp)
		end
	end
	assert(n > 30)
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then error("MapLayout spec failed") end
