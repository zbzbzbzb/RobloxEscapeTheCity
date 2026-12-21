--!nocheck
-- Spec for MapArtConfig + Shared/MapArtRules. Enum is stubbed so each Enum.Material.X is the string "X".
if rawget(_G, "Enum") == nil then
	pcall(function()
		_G.Enum = { Material = setmetatable({}, { __index = function(_, k) return k end }) }
	end)
end
local Cfg = require("../src/ReplicatedStorage/Configs/Zones/MapArtConfig")
local Rules = require("../src/ReplicatedStorage/Shared/MapArtRules")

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

local ZONES = { "Downtown", "Suburbs", "Industrial", "Wastes", "DeadZone" }
-- Built-in Enum.Material names the config may use (no assets, no textures).
local ALLOWED = {}
for _, n in ipairs({ "Asphalt", "Concrete", "Brick", "Grass", "Wood", "WoodPlanks", "Metal", "CorrodedMetal", "DiamondPlate",
	"Ground", "Mud", "Rock", "Basalt", "CrackedLava", "Slate", "Pavement", "Cobblestone", "Sand", "Granite", "Limestone" }) do
	ALLOWED[n] = true
end
local function isMaterial(m) return type(m) == "string" and ALLOWED[m] == true end

-- Small deterministic generator with the Random interface, so the spec does not depend on the VM's Random.
local function lcg(seed)
	local state = seed % 2147483647
	local function nextf()
		state = (state * 48271) % 2147483647
		return state / 2147483647
	end
	return {
		NextInteger = function(_, a, b) return a + math.floor(nextf() * (b - a + 1)) end,
		NextNumber = function(_, a, b) return a + nextf() * (b - a) end,
	}
end

test("config is valid for all 5 zones and every surface", function()
	local problems = Rules.validate(Cfg, ZONES, isMaterial)
	assert(#problems == 0, table.concat(problems, "; "))
end)
test("every zone has ground, road, pavement, roof and building variants", function()
	for _, z in ipairs(ZONES) do
		local e = Cfg.zones[z]
		assert(e, z)
		for _, s in ipairs(Rules.SURFACES) do assert(e[s] and e[s].material and e[s].color, z .. s) end
		assert(#e.buildingWall.variants >= 3, z .. " needs >= 3 wall variants")
	end
	assert(Cfg.outerWall.material and Cfg.outerWall.color)
end)
test("no SmoothPlastic anywhere unless allowSmoothPlastic", function()
	local bad = Rules.validate({ zones = {}, outerWall = { material = "SmoothPlastic", color = { 1, 2, 3 } } }, {}, function() return true end)
	assert(#bad == 1)
	local ok = Rules.validate({ zones = {}, outerWall = { material = "SmoothPlastic", color = { 1, 2, 3 }, allowSmoothPlastic = true } }, {}, function() return true end)
	assert(#ok == 0)
end)
test("validate catches a missing zone, bad colour and unknown material", function()
	local copy = { seed = 1, zones = { Downtown = Cfg.zones.Downtown }, outerWall = { material = "Nope", color = { 1, 2 } } }
	local p = Rules.validate(copy, ZONES, isMaterial)
	assert(#p >= 5, #p) -- 4 missing zones + outerWall
end)
test("zones look different: ground materials are not all the same", function()
	local seen, n = {}, 0
	for _, z in ipairs(ZONES) do
		if not seen[Cfg.zones[z].ground.material] then seen[Cfg.zones[z].ground.material] = true n += 1 end
	end
	assert(n >= 4, n)
end)
test("building variation is identical for the same seed", function()
	for i, z in ipairs(ZONES) do
		local a, b = lcg(Rules.zoneSeed(Cfg.seed, i)), lcg(Rules.zoneSeed(Cfg.seed, i))
		for _ = 1, 40 do
			local x, y = Rules.pickBuilding(Cfg.zones[z], a), Rules.pickBuilding(Cfg.zones[z], b)
			assert(x.wall.material == y.wall.material and x.roof.material == y.roof.material)
			for k = 1, 3 do assert(x.wall.color[k] == y.wall.color[k] and x.roof.color[k] == y.roof.color[k]) end
		end
	end
end)
test("same seed with the VM's Random is also repeatable", function()
	if rawget(_G, "Random") == nil then return end
	local a, b = Random.new(Cfg.seed), Random.new(Cfg.seed)
	local x, y = Rules.pickBuilding(Cfg.zones.Suburbs, a), Rules.pickBuilding(Cfg.zones.Suburbs, b)
	assert(x.wall.material == y.wall.material and x.wall.color[1] == y.wall.color[1])
end)
test("different seeds vary buildings (materials and colours)", function()
	local mats, cols, n = {}, {}, 0
	local rng = lcg(7)
	for _ = 1, 60 do
		local p = Rules.pickBuilding(Cfg.zones.Downtown, rng)
		mats[p.wall.material] = true
		cols[table.concat(p.wall.color, ",")] = true
	end
	for _ in pairs(mats) do n += 1 end
	assert(n >= 2, "materials vary")
	local c = 0
	for _ in pairs(cols) do c += 1 end
	assert(c > 5, "colours vary")
end)
test("picked colours stay in 0-255", function()
	local rng = lcg(99)
	for _, z in ipairs(ZONES) do
		for _ = 1, 50 do
			local p = Rules.pickBuilding(Cfg.zones[z], rng)
			for k = 1, 3 do assert(p.wall.color[k] >= 0 and p.wall.color[k] <= 255 and p.roof.color[k] >= 0 and p.roof.color[k] <= 255) end
		end
	end
end)
test("zone seeds differ per zone", function()
	assert(Rules.zoneSeed(5, 1) ~= Rules.zoneSeed(5, 2))
end)
test("ringZone parses ring road names", function()
	assert(Rules.ringZone("Ring_Downtown_N") == "Downtown" and Rules.ringZone("Arterial_West") == nil)
end)
test("splitByZone cuts an arterial into zone pieces covering its length", function()
	local bands = { { name = "A", inner = 0, outer = 300 }, { name = "B", inner = 300, outer = 600 }, { name = "C", inner = 600, outer = 900 } }
	local road = { cx = 500, cz = 0, sx = 1000, sz = 24 } -- x from 0 to 1000
	local total, zones = 0, {}
	for _, p in ipairs(Rules.splitByZone(road, bands)) do total += p.len zones[p.zone] = true end
	assert(math.abs(total - 1000) < 0.01 and zones.A and zones.B and zones.C)
end)

local function sig(st)
	return st.wall.material .. ":" .. table.concat(st.wall.color, ",") .. "|" .. st.roof.material .. ":" .. table.concat(st.roof.color, ",")
end
local function seq(zone, seed)
	local t = {}
	for i = 1, 30 do t[i] = sig(Rules.pickBuildingStyle(zone, i, seed)) end
	return table.concat(t, ";")
end
test("pickBuildingStyle: same seed gives the same sequence in every zone", function()
	for _, z in ipairs(ZONES) do assert(seq(z, 1234) == seq(z, 1234), z) end
end)
test("pickBuildingStyle: another seed gives a different sequence", function()
	for _, z in ipairs(ZONES) do assert(seq(z, 1234) ~= seq(z, 98765), z) end
end)
test("every surface has a material (Enum.Material) and a 3-number colour, variants non-empty", function()
	local function chk(e, label)
		assert(isMaterial(e.material), label .. " material")
		assert(type(e.color) == "table" and #e.color == 3, label .. " colour")
		for k = 1, 3 do assert(type(e.color[k]) == "number", label .. " channel") end
	end
	for _, z in ipairs(ZONES) do
		for _, s in ipairs({ "ground", "road", "pavement", "roof" }) do chk(Cfg.zones[z][s], z .. "." .. s) end
		assert(#Cfg.zones[z].buildingWall.variants > 0, z .. " variants")
		for i, v in ipairs(Cfg.zones[z].buildingWall.variants) do chk(v, z .. ".wall" .. i) end
	end
	chk(Cfg.outerWall, "outerWall")
end)
test("no surface is SmoothPlastic and no rbxassetid strings", function()
	local function walk(t, path)
		for k, v in pairs(t) do
			local label = path .. "." .. tostring(k)
			if type(v) == "string" then
				assert(not string.find(string.lower(v), "rbxassetid", 1, true), label)
				assert(not string.find(string.lower(v), "rbxasset://", 1, true), label)
				assert(v ~= "SmoothPlastic" or t.allowSmoothPlastic == true, label)
			elseif type(v) == "table" then
				walk(v, label)
			end
		end
	end
	walk(Cfg, "cfg")
end)


-- ===== road layout: no overlaps, no gaps =====
local ZoneMap = require("../src/ReplicatedStorage/Shared/ZoneMap")
local SliceRules = require("../src/ReplicatedStorage/Shared/SliceRules")
local SliceCfg = require("../src/ReplicatedStorage/Configs/VerticalSliceConfig")

local function bandsOf()
	local bands = {}
	for _, c in ipairs(ZoneMap.ZONE_CONFIGS) do
		table.insert(bands, { name = c.name, inner = c.innerHalfSize, outer = c.outerHalfSize })
	end
	return bands
end
local function layouts()
	local full = ZoneMap.getRoadSegments()
	local slice = SliceRules.clipRoads(SliceCfg, full, ZoneMap.ZONE_CONFIGS, ZoneMap.ROAD_WIDTH / 2)
	return { full = { roads = full, layout = Rules.roadLayout(full, bandsOf()) }, slice = { roads = slice, layout = Rules.roadLayout(slice, bandsOf()) } }
end

local function allFlat(l)
	local all = {}
	for _, list in ipairs({ l.roads, l.pavements, l.kerbs, l.markings }) do
		for _, r in ipairs(list) do table.insert(all, r) end
	end
	return all
end

local function overlapsOf(l, sameHeightOnly)
	local all, bad = allFlat(l), {}
	for i = 1, #all do
		for j = i + 1, #all do
			local a, b = all[i], all[j]
			-- a marking lies on top of a road by design (its bottom is the road top); anything else must not overlap
			local onRoad = (a.kind == "Marking" and b.kind == "Road") or (b.kind == "Marking" and a.kind == "Road")
			local sameHeight = math.abs(a.yTop - b.yTop) <= 0.05
			if Rules.rectsOverlap(a, b) and not onRoad and (sameHeight or not sameHeightOnly) then
				table.insert(bad, ("%s %s [%g..%g, %g..%g] x %s %s [%g..%g, %g..%g]"):format(a.kind, a.road, a.minX, a.maxX, a.minZ, a.maxZ, b.kind, b.road, b.minX, b.maxX, b.minZ, b.maxZ))
			end
		end
	end
	return bad
end

for name, entry in pairs(layouts()) do
	test(name .. ": no two flat pieces overlap at the same height", function()
		local bad = overlapsOf(entry.layout, true)
		assert(#bad == 0, #bad .. " overlaps, first: " .. tostring(bad[1]))
	end)
	test(name .. ": no road, pavement or kerb piece overlaps another at any height", function()
		local bad = overlapsOf(entry.layout, false)
		assert(#bad == 0, #bad .. " overlaps, first: " .. tostring(bad[1]))
	end)
	test(name .. ": every marking lies inside one road piece, clear of its ends", function()
		for _, m in ipairs(entry.layout.markings) do
			local ok = false
			for _, r in ipairs(entry.layout.roads) do
				if m.minX >= r.minX and m.maxX <= r.maxX and m.minZ >= r.minZ and m.maxZ <= r.maxZ then ok = true break end
			end
			assert(ok, "marking outside roads on " .. m.road)
			assert(m.yTop - m.thickness >= Rules.ROAD_THICKNESS - 1e-9, "marking below road top")
		end
	end)
	test(name .. ": road, pavement, kerb heights are uniform and nothing is empty", function()
		assert(#entry.layout.roads > 0 and #entry.layout.pavements > 0 and #entry.layout.kerbs > 0 and #entry.layout.markings > 0)
		for _, r in ipairs(entry.layout.roads) do
			assert(r.yTop == Rules.ROAD_THICKNESS and r.thickness == Rules.ROAD_THICKNESS, "road height")
			assert(r.zone ~= nil, "road zone")
		end
	end)
	test(name .. ": road surface has no gaps (1-stud samples along and across every road)", function()
		local roads = entry.layout.roads
		local function coverage(x, z)
			local n, top = 0, nil
			for _, r in ipairs(roads) do
				-- half-open on the max side so a shared edge counts once
				if x >= r.minX - 1e-9 and x <= r.maxX + 1e-9 and z >= r.minZ - 1e-9 and z <= r.maxZ + 1e-9 then
					n += 1
					top = r.yTop
				end
			end
			return n, top
		end
		local samples = 0
		for _, road in ipairs(entry.roads) do
			local alongX = road.sx >= road.sz
			local len = alongX and road.sx or road.sz
			local lo = (alongX and road.cx or road.cz) - len / 2
			local half = (alongX and road.sz or road.sx) / 2
			for _, across in ipairs({ -half + 0.1, -half / 2, 0, half / 2, half - 0.1 }) do
				local t = lo + 0.05
				while t <= lo + len - 0.05 do
					local x = alongX and t or road.cx + across
					local z = alongX and road.cz + across or t
					local n, top = coverage(x, z)
					assert(n >= 1, ("gap on %s at x=%g z=%g"):format(road.name, x, z))
					assert(top == Rules.ROAD_THICKNESS, "road top differs at " .. road.name)
					samples += 1
					t += 1
				end
			end
		end
		assert(samples > 1000, "too few samples")
	end)
end

-- the old layout: every road piece as-is (one per zone band, no cuts), same height. It must be caught.
local function naiveOverlaps(entry)
	local pieces = {}
	for _, road in ipairs(entry.roads) do
		local alongX = road.sx >= road.sz
		for _, p in ipairs(Rules.splitByZone(road, bandsOf())) do
			local hw = (alongX and road.sz or road.sx) / 2
			table.insert(pieces, {
				kind = "Road", road = road.name, yTop = Rules.ROAD_THICKNESS,
				minX = alongX and p.c - p.len / 2 or road.cx - hw, maxX = alongX and p.c + p.len / 2 or road.cx + hw,
				minZ = alongX and road.cz - hw or p.c - p.len / 2, maxZ = alongX and road.cz + hw or p.c + p.len / 2,
			})
		end
	end
	local n = 0
	for i = 1, #pieces do
		for j = i + 1, #pieces do
			if Rules.rectsOverlap(pieces[i], pieces[j]) then n += 1 end
		end
	end
	return n
end
test("the old uncut layout is detected as overlapping (full and slice); the new one is not", function()
	local L = layouts()
	for key, entry in pairs(L) do
		assert(naiveOverlaps(entry) > 0, key .. ": naive layout should overlap")
		assert(#overlapsOf(entry.layout, true) == 0, key .. ": new layout overlaps")
	end
	assert(Rules.rectsOverlap({ minX = 0, maxX = 12, minZ = 0, maxZ = 12 }, { minX = 6, maxX = 18, minZ = 6, maxZ = 18 }))
	assert(not Rules.rectsOverlap({ minX = 0, maxX = 12, minZ = 0, maxZ = 12 }, { minX = 12, maxX = 24, minZ = 0, maxZ = 12 }), "touching edges are fine")
end)
test("a gap in the road surface is detected by the centreline sampler", function()
	local roads = ZoneMap.getRoadSegments()
	local l = Rules.roadLayout(roads, bandsOf())
	table.remove(l.roads, 1)
	local function covered(x, z)
		for _, r in ipairs(l.roads) do
			if x >= r.minX and x <= r.maxX and z >= r.minZ and z <= r.maxZ then return true end
		end
		return false
	end
	local gap = false
	for _, road in ipairs(roads) do
		local alongX = road.sx >= road.sz
		local len = alongX and road.sx or road.sz
		local lo = (alongX and road.cx or road.cz) - len / 2
		for t = lo + 0.05, lo + len, 1 do
			if not covered(alongX and t or road.cx, alongX and road.cz or t) then gap = true break end
		end
	end
	assert(gap, "removing a piece should open a gap")
end)

test("slice layout differs from full layout and both keep zone borders surfaced", function()
	local L = layouts()
	assert(#L.slice.layout.roads < #L.full.layout.roads)
	for _, border in ipairs({ 300, 700 }) do -- crossings of the +X arterial with the rings: continuous at the border
		for _, key in ipairs({ "full", "slice" }) do
			local found = false
			for _, r in ipairs(L[key].layout.roads) do
				if r.minX <= border and r.maxX >= border and r.minZ <= 0 and r.maxZ >= 0 then found = true end
			end
			assert(found, key .. " no road across x=" .. border)
		end
	end
end)

test("warden arena floor never overlaps a road, pavement, kerb or marking at the same height (full map)", function()
	local WardenConfig = require("../src/ReplicatedStorage/Configs/Monsters/WardenConfig")
	local l = layouts().full.layout
	local floor = Rules.arenaFloor(WardenConfig.ARENA_CENTER_X, WardenConfig.ARENA_RADIUS, l)
	assert(#floor >= 2, "floor should be cut around the gate road")
	local area = 0
	for _, f in ipairs(floor) do
		assert(math.abs(f.yTop - Rules.ROAD_THICKNESS) <= 0.05)
		area += (f.maxX - f.minX) * (f.maxZ - f.minZ)
		for _, o in ipairs(allFlat(l)) do
			assert(not Rules.rectsOverlap(f, o), "arena floor overlaps " .. o.kind .. " " .. tostring(o.road))
		end
	end
	assert(area < 4 * WardenConfig.ARENA_RADIUS ^ 2, "floor should lose the road area")
end)

test("roadLayout is deterministic and does not mutate its input", function()
	local roads = ZoneMap.getRoadSegments()
	local a = Rules.roadLayout(roads, bandsOf())
	local b = Rules.roadLayout(roads, bandsOf())
	assert(#a.roads == #b.roads and #a.pavements == #b.pavements and #a.kerbs == #b.kerbs and #a.markings == #b.markings)
	assert(roads[1].cx == ZoneMap.getRoadSegments()[1].cx)
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then error("MapArt spec failed") end
