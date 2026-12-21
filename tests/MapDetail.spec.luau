--!nocheck
-- Spec for Shared/MapDetailRules (pure, seeded), PerformanceConfig.detailPartLimits and the vertical-slice filter.
-- Enum and Color3 are stubbed by output/luau_run.mjs. ZoneMap cannot be required here (it reads script.Parent), so the
-- road list below is built from the zone configs with the same formula as ZoneMap.getRoadSegments.
local Rules = require("../src/ReplicatedStorage/Shared/MapDetailRules")
local Perf = require("../src/ReplicatedStorage/Shared/PerfRules")
local PerfCfg = require("../src/ReplicatedStorage/Configs/PerformanceConfig")
local Slice = require("../src/ReplicatedStorage/Shared/SliceRules")
local SliceCfg = require("../src/ReplicatedStorage/Configs/VerticalSliceConfig")
local Art = require("../src/ReplicatedStorage/Configs/Zones/MapArtConfig")
local Gates = require("../src/ReplicatedStorage/Configs/Zones/ZoneGatesConfig")
local Houses = require("../src/ReplicatedStorage/Configs/Zones/SafehouseConfig")
local Vehicles = require("../src/ReplicatedStorage/Configs/Vehicles/VehicleSpawnConfig")
local ZC = {
	require("../src/ReplicatedStorage/Configs/Zones/DowntownConfig"),
	require("../src/ReplicatedStorage/Configs/Zones/SuburbsConfig"),
	require("../src/ReplicatedStorage/Configs/Zones/IndustrialConfig"),
	require("../src/ReplicatedStorage/Configs/Zones/WastesConfig"),
	require("../src/ReplicatedStorage/Configs/Zones/DeadZoneConfig"),
}

local passed, failed = 0, 0
local function test(name, fn)
	local ok, err = pcall(fn)
	if ok then
		passed += 1
	else
		failed += 1
		print("FAIL " .. name .. ": " .. tostring(err))
	end
end

local ZM = require("../src/ReplicatedStorage/Shared/ZoneMap")
local WALL_INNER, WALL_OUTER, GATE_WIDTH, W = ZM.WALL_INNER, ZM.WALL_OUTER, ZM.GATE_WIDTH, ZM.ROAD_WIDTH -- derived, not typed
local SEED = Art.seed

local function roads()
	local r = {}
	r[#r + 1] = { name = "Arterial_Gate", kind = "Arterial", cx = WALL_OUTER / 2, cz = 0, sx = WALL_OUTER, sz = W }
	r[#r + 1] = { name = "Arterial_West", kind = "Arterial", cx = -WALL_INNER / 2, cz = 0, sx = WALL_INNER, sz = W }
	r[#r + 1] = { name = "Arterial_North", kind = "Arterial", cx = 0, cz = -WALL_INNER / 2, sx = W, sz = WALL_INNER }
	r[#r + 1] = { name = "Arterial_South", kind = "Arterial", cx = 0, cz = WALL_INNER / 2, sx = W, sz = WALL_INNER }
	for i = 1, #ZC - 1 do
		local h, len = ZC[i].outerHalfSize, 2 * ZC[i].outerHalfSize + W
		r[#r + 1] = { name = "RingN" .. i, kind = "Ring", cx = 0, cz = -h, sx = len, sz = W }
		r[#r + 1] = { name = "RingS" .. i, kind = "Ring", cx = 0, cz = h, sx = len, sz = W }
		r[#r + 1] = { name = "RingW" .. i, kind = "Ring", cx = -h, cz = 0, sx = W, sz = len }
		r[#r + 1] = { name = "RingE" .. i, kind = "Ring", cx = h, cz = 0, sx = W, sz = len }
	end
	return r
end
local ROADS = roads()

-- Deterministic fake buildings on a grid inside a zone ring (clear of roads), like MapBuilder.buildBlockouts records.
local function buildingsFor(cfg)
	local out, n = {}, 0
	local step = 60
	local h = cfg.outerHalfSize
	local x = -h + 40
	while x < h - 30 do
		local z = -h + 40
		while z < h - 30 do
			local m = math.max(math.abs(x), math.abs(z))
			if m >= cfg.innerHalfSize + 40 and m < h - 40 and (n % 3) ~= 2 then
				local b = { name = ("%sBuilding_%d"):format(cfg.name, n), x = x, z = z, sx = 20 + (n % 3) * 4, sy = 14 + (n % 5) * 6, sz = 18 + (n % 4) * 3 }
				local clear = true
				for _, r in ipairs(ROADS) do
					if math.abs(b.x - r.cx) < b.sx / 2 + r.sx / 2 + 12 and math.abs(b.z - r.cz) < b.sz / 2 + r.sz / 2 + 12 then
						clear = false
					end
				end
				if clear then
					table.insert(out, b)
				end
			end
			n += 1
			z += step
		end
		x += step
	end
	return out
end

local function protected()
	return Rules.collectProtected({
		gates = Gates, safehouses = Houses, vehicleSpawns = Vehicles,
		spawn = { x = 40, z = 40, sx = 12, sz = 12 },
		wall = { inner = WALL_INNER, outer = WALL_OUTER, gateWidth = GATE_WIDTH },
	})
end
local PROT = protected()

local function run(cfg, seed, limit, prot)
	return Rules.generate(cfg.name, seed, buildingsFor(cfg), ROADS, prot or PROT, limit or Perf.detailLimit(cfg.name), {
		art = Art.zones[cfg.name],
		bounds = { inner = cfg.innerHalfSize, outer = cfg.outerHalfSize },
		castShadow = Perf.lodSettings(cfg.name).castShadow,
	})
end

local function signature(res)
	local t = {}
	for _, p in ipairs(res.parts) do
		table.insert(t, ("%s|%s|%s,%s,%s|%s,%s,%s|%s|%s"):format(p.name, p.kind, p.size[1], p.size[2], p.size[3], p.position[1], p.position[2], p.position[3], tostring(p.lit), tostring(p.canCollide)))
	end
	return table.concat(t, ";")
end

local CACHE = {}
local function gen(cfg) -- default seed, default limit, cached
	if not CACHE[cfg.name] then
		CACHE[cfg.name] = run(cfg, SEED)
	end
	return CACHE[cfg.name]
end

-- ===== limits =====
test("every zone has a positive detail limit and generates parts", function()
	for _, cfg in ipairs(ZC) do
		local lim = Perf.detailLimit(cfg.name)
		assert(lim > 0, cfg.name)
		assert(#gen(cfg).parts > 0, cfg.name .. " produced no parts")
	end
end)
test("part count per zone never exceeds its limit", function()
	for _, cfg in ipairs(ZC) do
		local n, lim = #gen(cfg).parts, Perf.detailLimit(cfg.name)
		assert(n <= lim, ("%s: %d > %d"):format(cfg.name, n, lim))
		assert(gen(cfg).stats.total == n)
	end
end)
test("a small custom limit is respected too", function()
	for _, lim in ipairs({ 1, 10, 57, 200 }) do
		for _, cfg in ipairs(ZC) do
			assert(#run(cfg, SEED, lim).parts <= lim, cfg.name .. " limit " .. lim)
		end
	end
end)
test("limits drop with LOD: medium and low are below high", function()
	local rank = { high = 3, medium = 2, low = 1 }
	local lim = PerfCfg.detailPartLimits
	local highMin, mediumMax, mediumMin, lowMax = math.huge, 0, math.huge, 0
	for zone, n in pairs(lim) do
		local lvl = Perf.lodLevel(zone)
		assert(rank[lvl], zone)
		assert(Perf.detailLimit(zone) == n)
		if lvl == "high" then highMin = math.min(highMin, n) end
		if lvl == "medium" then mediumMax, mediumMin = math.max(mediumMax, n), math.min(mediumMin, n) end
		if lvl == "low" then lowMax = math.max(lowMax, n) end
	end
	assert(mediumMax > 0 and lowMax > 0 and highMin < math.huge, "all three levels need a zone")
	assert(mediumMax < highMin, "medium must be below high")
	assert(lowMax < highMin, "low must be below high")
	assert(lowMax < mediumMin, "low must be below medium")
	assert(Perf.detailLimit("NoSuchZone") == math.min(table.unpack((function() local l = {} for _, v in pairs(lim) do table.insert(l, v) end return l end)())))
end)

-- ===== determinism =====
test("same seed gives an identical layout", function()
	for _, cfg in ipairs(ZC) do
		local a, b = signature(run(cfg, SEED)), signature(run(cfg, SEED))
		assert(a == b, cfg.name)
		assert(a == signature(gen(cfg)))
	end
end)
test("a different seed gives a different layout", function()
	for _, cfg in ipairs(ZC) do
		assert(signature(run(cfg, SEED)) ~= signature(run(cfg, SEED + 1)), cfg.name)
	end
end)

-- ===== overlaps =====
local function fp(p)
	local sx, sz = p.size[1], p.size[3]
	if p.kind == "Cylinder" then
		if p.axis == "x" then sx, sz = p.size[1], p.size[2]
		elseif p.axis == "z" then sx, sz = p.size[2], p.size[1]
		else sx, sz = p.size[2], p.size[2] end
	end
	return p.position[1], p.position[3], sx / 2, sz / 2
end
local function over(p, cx, cz, hx, hz)
	local x, z, ax, az = fp(p)
	return math.abs(x - cx) < ax + hx - 1e-3 and math.abs(z - cz) < az + hz - 1e-3
end
local ROAD_SURFACE = { Pavement = true, Kerb = true, Marking = true }

test("only pavement, kerb and marking parts touch a road; markings lie flat", function()
	for _, cfg in ipairs(ZC) do
		for _, p in ipairs(gen(cfg).parts) do
			local hit = nil
			for _, r in ipairs(ROADS) do
				if over(p, r.cx, r.cz, r.sx / 2, r.sz / 2) then hit = r.name break end
			end
			if hit then
				assert(p.group == "Marking", ("%s %s (%s) overlaps road %s"):format(cfg.name, p.name, p.group, hit))
				assert(p.size[2] <= 0.1 + 1e-6, p.name .. " marking is not flat")
			end
		end
	end
end)
test("no part overlaps a gate, safehouse, checkpoint, spawn or vehicle area", function()
	local kinds = {}
	for _, cfg in ipairs(ZC) do
		for _, p in ipairs(gen(cfg).parts) do
			for _, a in ipairs(PROT) do
				kinds[a.kind] = true
				assert(not over(p, a.x, a.z, a.hx, a.hz), ("%s %s overlaps %s"):format(cfg.name, p.name, a.name))
			end
		end
	end
	for _, k in ipairs({ "gate", "safehouse", "checkpoint", "spawn", "vehicle" }) do
		assert(kinds[k], "protected kind missing: " .. k)
	end
end)
test("loot spots never touch any detail prop (small ones included), using the same picker LootService uses", function()
	local rects = {}
	for _, cfg in ipairs(ZC) do
		for _, r in ipairs(Rules.footprints(gen(cfg).parts)) do table.insert(rects, r) end
	end
	assert(#rects > 1000, "too few exclusion rects")
	local rng = Rules.makeRng(7, "loot")
	local picked, rejected = 0, 0
	for _, cfg in ipairs(ZC) do
		local h = cfg.outerHalfSize
		for _ = 1, 600 do
			local function sample()
				-- same shape as a region part: any point in the zone's outer square
				return (rng.next() - 0.5) * 2 * h, (rng.next() - 0.5) * 2 * h
			end
			local x, z = Rules.pickLootSpot(sample, rects, 12)
			if x then
				picked += 1
				for _, r in ipairs(rects) do
					assert(not (math.abs(x - r.x) < r.hx + Rules.LOOT_CLEARANCE and math.abs(z - r.z) < r.hz + Rules.LOOT_CLEARANCE), "loot spot touches a prop in " .. cfg.name)
				end
			else
				rejected += 1
			end
		end
	end
	assert(picked > 0)
	-- a spot dead centre on a collidable prop and one on a no-collide prop are both refused
	local solid, small
	for _, cfg in ipairs(ZC) do
		for _, p in ipairs(gen(cfg).parts) do
			if p.canCollide and not solid then solid = p end
			if not p.canCollide and p.group ~= "Marking" and not small then small = p end
		end
	end
	assert(Rules.lootSpotBlocked(solid.position[1], solid.position[3], rects))
	assert(Rules.lootSpotBlocked(small.position[1], small.position[3], rects))
	assert(not Rules.lootSpotBlocked(1e6, 1e6, rects))
	-- every try blocked -> nil (LootService then skips that spawn)
	local nx = Rules.pickLootSpot(function() return solid.position[1], solid.position[3] end, rects, 5)
	assert(nx == nil)
end)
test("protected areas really cover the configs, with a margin", function()
	local byName = {}
	for _, a in ipairs(PROT) do byName[a.name] = a end
	assert(byName.Spawn and byName.Spawn.hx == 6 + Rules.DEFAULT_MARGIN)
	for _, h in ipairs(Houses.HOUSES) do
		local a = byName["Safehouse_" .. h.name]
		assert(a and a.x == h.x and a.z == h.z and a.hx == h.radius + Rules.DEFAULT_MARGIN)
		assert(byName["Checkpoint_" .. h.name])
	end
	local gateCount = 0
	for _, a in ipairs(PROT) do if a.kind == "gate" then gateCount += 1 end end
	assert(gateCount >= #Gates.GATES)
	assert(byName.WallGate)
	assert(Rules.collectProtected({ margin = 3, spawn = { x = 0, z = 0, sx = 2, sz = 2 } })[1].hx == 4)
end)
test("a prop dropped for overlap really is dropped (a protected block placed on a prop removes it)", function()
	local cfg = ZC[1]
	local base = gen(cfg)
	local victim
	for _, p in ipairs(base.parts) do
		if p.group == "Bin" or p.group == "Tree" or p.group == "Bench" then victim = p break end
	end
	assert(victim, "no free prop found")
	local extra = { { name = "Test", kind = "gate", x = victim.position[1], z = victim.position[3], hx = 2, hz = 2 } }
	for _, a in ipairs(PROT) do table.insert(extra, a) end
	local res = run(cfg, SEED, nil, extra)
	for _, p in ipairs(res.parts) do assert(not over(p, extra[1].x, extra[1].z, 2, 2), p.name) end
end)
test("free props stay off buildings", function()
	local free = { Bin = true, Bench = true, Fence = true, Tree = true, Wreck = true, Container = true, Pipe = true, Tank = true, DeadTree = true, Rock = true, Rubble = true }
	for _, cfg in ipairs(ZC) do
		local bs = buildingsFor(cfg)
		for _, p in ipairs(gen(cfg).parts) do
			if free[p.group] then
				for _, b in ipairs(bs) do
					assert(not over(p, b.x, b.z, b.sx / 2, b.sz / 2), p.name .. " on " .. b.name)
				end
			end
		end
	end
end)

-- ===== flags =====
test("small props have canCollide=false and castShadow=false", function()
	local small = 0
	for _, cfg in ipairs(ZC) do
		for _, p in ipairs(gen(cfg).parts) do
			local big = math.max(p.size[1], p.size[2], p.size[3])
			if big <= Rules.SMALL_MAX then
				small += 1
				assert(p.canCollide == false and p.castShadow == false, p.name)
			end
			if p.group == "Window" or p.group == "Door" or p.group == "Marking" then
				assert(p.canCollide == false, p.name .. " should not collide")
			end
			assert(type(p.canCollide) == "boolean" and type(p.castShadow) == "boolean", p.name)
		end
	end
	assert(small > 0)
end)
test("zones with LOD shadows off never cast shadows", function()
	for _, cfg in ipairs(ZC) do
		if not Perf.lodSettings(cfg.name).castShadow then
			for _, p in ipairs(gen(cfg).parts) do assert(p.castShadow == false, p.name) end
		end
	end
end)

-- ===== wrecks =====
test("wrecks are Wreck_*, tagged Wreck, and have no drive parts", function()
	local n = 0
	for _, cfg in ipairs(ZC) do
		for _, p in ipairs(gen(cfg).parts) do
			if p.group == "Wreck" then
				n += 1
				assert(p.name:sub(1, 6) == "Wreck_", p.name)
				assert(p.tag == "Wreck" and p.tag ~= "Car" and p.tag ~= "Bike", p.name)
				assert(p.kind ~= "Cylinder" and p.axis == nil, p.name .. " looks like a wheel")
				local low = p.name:lower()
				for _, bad in ipairs({ "seat", "wheel", "constraint", "hinge", "motor", "spring" }) do
					assert(not low:find(bad), p.name .. " has " .. bad)
				end
				assert(p.materialName == "CorrodedMetal" or p.materialName == "Slate" or p.material ~= nil)
			elseif p.tag then
				assert(p.tag == "Wreck" or p.lit, p.name .. " has an unexpected tag " .. tostring(p.tag))
			end
		end
	end
	assert(n > 0, "no wrecks generated")
end)

-- ===== required extras per zone =====
local function groups(res)
	local g = {}
	for _, p in ipairs(res.parts) do g[p.group] = (g[p.group] or 0) + 1 end
	return g
end
local REQUIRED = {
	Downtown = { "Window", "Door", "RoofEdge", "Sign", "Pavement", "Kerb", "Marking", "Bin", "Bench", "Fence", "Tree", "Wreck" },
	Suburbs = { "Window", "Door", "RoofEdge", "Pitched", "Porch", "Pavement", "Kerb", "Marking", "Bin", "Bench", "Fence", "Tree", "Wreck" },
	Industrial = { "Window", "Door", "RoofEdge", "Container", "Pipe", "Tank", "Wreck", "Fence" },
	Wastes = { "Door", "RoofEdge", "DeadTree", "Rock", "Wreck" },
	DeadZone = { "Door", "RoofEdge", "Rubble", "Wreck" },
}
test("every zone has its required extras", function()
	for _, cfg in ipairs(ZC) do
		local g = groups(gen(cfg))
		for _, name in ipairs(REQUIRED[cfg.name]) do
			assert((g[name] or 0) > 0, cfg.name .. " is missing " .. name)
		end
	end
end)
test("zone-only extras do not leak into other zones", function()
	local only = { Container = "Industrial", Pipe = "Industrial", Tank = "Industrial", DeadTree = "Wastes", Rubble = "DeadZone", Pitched = "Suburbs", Porch = "Suburbs", Sign = "Downtown" }
	for _, cfg in ipairs(ZC) do
		for group, zone in pairs(only) do
			if cfg.name ~= zone and not (group == "DeadTree" and cfg.name == "DeadZone") then
				assert((groups(gen(cfg))[group] or 0) == 0, cfg.name .. " has " .. group)
			end
		end
	end
end)
test("some windows are lit and lit parts are windows or signs", function()
	local lit, unlit = 0, 0
	for _, p in ipairs(gen(ZC[1]).parts) do
		if p.lit then
			lit += 1
			assert(p.group == "Window" or p.group == "Sign", p.name)
		elseif p.group == "Window" then
			unlit += 1
		end
	end
	assert(lit > 0 and unlit > 0, "need both lit and unlit windows")
end)
test("pavements and kerbs sit beside roads and are flat or low", function()
	for _, p in ipairs(gen(ZC[1]).parts) do
		if p.group == "Pavement" or p.group == "Kerb" then assert(p.size[2] <= 1, p.name) end
	end
end)
test("every part is plain data with a colour and a material", function()
	for _, cfg in ipairs(ZC) do
		for _, p in ipairs(gen(cfg).parts) do
			assert(type(p.name) == "string" and #p.size == 3 and #p.position == 3 and #p.color == 3, p.name)
			assert(p.material ~= nil or p.materialName ~= nil, p.name .. " has no material")
			assert(p.size[1] > 0 and p.size[2] > 0 and p.size[3] > 0, p.name)
		end
	end
end)

-- ===== vertical slice =====
test("vertical-slice filter keeps only allowed zones, and detail follows it", function()
	local allowed = Slice.filterZoneConfigs(SliceCfg, ZC)
	if SliceCfg.ENABLED then
		assert(#allowed == #SliceCfg.ZONES)
		for _, z in ipairs(allowed) do
			local ok = false
			for _, n in ipairs(SliceCfg.ZONES) do if n == z.name then ok = true end end
			assert(ok, z.name)
		end
		-- MapBuilder generates only for the filtered zones: roads clipped to the slice have no parts beyond it.
		local extent = Slice.extent(SliceCfg, ZC)
		local clipped = Slice.clipRoads(SliceCfg, ROADS, ZC, W / 2)
		for _, r in ipairs(clipped) do
			assert(r.cx - r.sx / 2 >= -extent - W / 2 - 1e-6 and r.cx + r.sx / 2 <= extent + W / 2 + 1e-6, r.name)
		end
		assert(not Slice.buildsOuterWorld(SliceCfg))
		for _, z in ipairs(allowed) do
			local res = Rules.generate(z.name, SEED, buildingsFor(z), clipped, PROT, Perf.detailLimit(z.name), { art = Art.zones[z.name], bounds = { inner = z.innerHalfSize, outer = z.outerHalfSize } })
			assert(#res.parts > 0 and #res.parts <= Perf.detailLimit(z.name))
			for _, p in ipairs(res.parts) do
				local m = math.max(math.abs(p.position[1]), math.abs(p.position[3]))
				assert(m <= extent + W, z.name .. " part past the slice edge: " .. p.name)
			end
		end
	end
	local off = Slice.filterZoneConfigs({ ENABLED = false, ZONES = {} }, ZC)
	assert(#off == #ZC, "disabled slice must pass every zone")
	assert(Slice.buildsOuterWorld({ ENABLED = false }))
end)
test("slice-disabled run includes the wall opening as protected and keeps parts off it", function()
	for _, cfg in ipairs(ZC) do
		for _, p in ipairs(gen(cfg).parts) do
			assert(not over(p, WALL_OUTER - 15, 0, 20 + 15 + 8, GATE_WIDTH / 2 + 8), p.name .. " blocks the gate opening")
		end
	end
end)

print(("MapDetail.spec: %d passed, %d failed"):format(passed, failed))
if failed > 0 then error("MapDetail.spec failed") end
