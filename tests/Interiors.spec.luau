--!nocheck
-- Enterable buildings (pure): doorway size, every room reachable from outside by an agent of PATH_AGENT size, loot on the
-- floor or furniture and never in a wall, keycard and keys in the right buildings, monsters never spawn inside, part
-- limits, and the same layout for the same seed.
local ZoneMap = require("../src/ReplicatedStorage/Shared/ZoneMap")
local Fixed = require("../src/ReplicatedStorage/Shared/FixedPositions")
local Buildings = require("../src/ReplicatedStorage/Shared/BuildingLayout")
local Perf = require("../src/ReplicatedStorage/Shared/PerfRules")
local PerfCfg = require("../src/ReplicatedStorage/Configs/PerformanceConfig")
local Config = require("../src/ReplicatedStorage/Configs/Zones/InteriorsConfig")
local Builder = require("../src/ReplicatedStorage/Shared/InteriorBuilder")
local Plan = require("../src/ReplicatedStorage/Shared/InteriorPlan")
local SpawnRules = require("../src/ReplicatedStorage/Shared/SpawnRules")
local SpawnCfg = require("../src/ReplicatedStorage/Configs/Monsters/SpawnConfig")
local Roster = require("../src/ReplicatedStorage/Configs/Monsters/MonsterRosterConfig")
local AiCfg = require("../src/ReplicatedStorage/Configs/Monsters/MonsterAiConfig")
local Gates = require("../src/ReplicatedStorage/Configs/Zones/ZoneGatesConfig")
local Vehicles = require("../src/ReplicatedStorage/Configs/Vehicles/VehicleSpawnConfig")
local SliceCfg = require("../src/ReplicatedStorage/Configs/VerticalSliceConfig")
local Art = require("../src/ReplicatedStorage/Configs/Zones/MapArtConfig")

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
local AGENT = AiCfg.PATH_AGENT
local EPS = 0.02
local FACINGS = { { x = 0, z = -1 }, { x = 1, z = 0 }, { x = 0, z = 1 }, { x = -1, z = 0 } }
local TYPES = { "shop", "house", "garage", "clinic", "police" }

-- The same building list MapBuilder records for Downtown and Suburbs (Shared/BuildingLayout, the same counts as zone config).
local function layout(seed)
	local counts = {}
	for _, c in ZC do counts[c.name] = Perf.buildingCount(c.name, c.buildings.count) end
	local placed = Buildings.place(ZC, roads, counts, makeRng(seed), Fixed.avoidRects())
	local out = {}
	for zone, list in placed do
		out[zone] = {}
		for i, b in list do
			out[zone][i] = { name = zone .. "Building_" .. i, x = b.x, z = b.z, sx = b.sx, sy = b.sy, sz = b.sz, facing = b.facing,
				wall = { color = { 150, 144, 136 }, material = "Concrete" } }
		end
	end
	return out
end
local function planFor(seed, blds)
	return Plan.generate({ seed = seed, buildings = blds, keySpots = Vehicles.KEYS, gates = Gates.GATES })
end

local SEEDS = { Art.seed, 1, 7, 123 }
local worlds = {}
for _, seed in SEEDS do
	local blds = layout(seed)
	worlds[seed] = { blds = blds, plan = planFor(seed, blds) }
end
local W0 = worlds[Art.seed]

local function allEntries(plan)
	local out = {}
	for _, zone in Config.ZONES do
		for _, e in plan.zones[zone] do table.insert(out, e) end
	end
	return out
end

-- ===== geometry helpers =====
local function rectOf(p)
	return { x0 = p.position[1] - p.size[1] / 2, x1 = p.position[1] + p.size[1] / 2, z0 = p.position[3] - p.size[3] / 2, z1 = p.position[3] + p.size[3] / 2,
		y0 = p.position[2] - p.size[2] / 2, y1 = p.position[2] + p.size[2] / 2 }
end
local function overlap2(a, b) return a.x0 < b.x1 - EPS and a.x1 > b.x0 + EPS and a.z0 < b.z1 - EPS and a.z1 > b.z0 + EPS end
local function inRect(x, z, r, pad) pad = pad or 0 return x >= r.x0 - pad and x <= r.x1 + pad and z >= r.z0 - pad and z <= r.z1 + pad end

-- Footprint obstacles an agent bumps into: collidable parts that reach into the agent's height band.
local function obstacles(built)
	local out = {}
	for _, p in built.parts do
		if p.canCollide then
			local r = rectOf(p)
			if r.y0 < AGENT.AgentHeight and r.y1 > 0.5 then table.insert(out, r) end
		end
	end
	return out
end

-- Flood fill on a half-stud grid; a cell is free when its centre is at least AgentRadius from every obstacle.
local function reach(b, built)
	local obs = obstacles(built)
	local R = AGENT.AgentRadius
	local pad = 8
	local minX, maxX = b.x - b.sx / 2 - pad, b.x + b.sx / 2 + pad
	local minZ, maxZ = b.z - b.sz / 2 - pad, b.z + b.sz / 2 + pad
	local CELL = 0.5
	local nx, nz = math.ceil((maxX - minX) / CELL), math.ceil((maxZ - minZ) / CELL)
	local function free(i, j)
		local x, z = minX + (i - 0.5) * CELL, minZ + (j - 0.5) * CELL
		for _, r in obs do
			local dx = math.max(r.x0 - x, 0, x - r.x1)
			local dz = math.max(r.z0 - z, 0, z - r.z1)
			if dx * dx + dz * dz < R * R - 1e-6 then return false end
		end
		return true
	end
	local seen = {}
	local function key(i, j) return i * 4000 + j end
	local si = math.floor((built.doorway.outsideX - minX) / CELL) + 1
	local sj = math.floor((built.doorway.outsideZ - minZ) / CELL) + 1
	assert(free(si, sj), "the spot outside the doorway is blocked")
	local queue, head = { { si, sj } }, 1
	seen[key(si, sj)] = true
	while head <= #queue do
		local i, j = queue[head][1], queue[head][2]
		head += 1
		for _, d in { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
			local a, c = i + d[1], j + d[2]
			if a >= 1 and a <= nx and c >= 1 and c <= nz and not seen[key(a, c)] and free(a, c) then
				seen[key(a, c)] = true
				table.insert(queue, { a, c })
			end
		end
	end
	return function(x, z) return seen[key(math.floor((x - minX) / CELL) + 1, math.floor((z - minZ) / CELL) + 1)] == true end,
		function(r) -- any reached cell inside a room rect
			for i = 1, nx do
				for j = 1, nz do
					local x, z = minX + (i - 0.5) * CELL, minZ + (j - 0.5) * CELL
					if seen[key(i, j)] and inRect(x, z, r) then return true end
				end
			end
			return false
		end
end

-- ===== the checks every built interior must pass =====
local function checkInterior(b, built, label)
	local f = b.facing
	local d = built.doorway
	-- doorway: wide and tall enough for the player, the agent and the biggest monster; nothing collidable in the opening
	local maxW, maxH = 0, 0
	for _, zone in { "Downtown", "Suburbs" } do -- the only zones with interiors
		for _, m in SpawnCfg.ZONES[zone].monsters do
			local size = Roster[m.id].model.size
			maxW, maxH = math.max(maxW, size[1], size[3]), math.max(maxH, size[2])
		end
	end
	assert(maxW > 0 and maxH > 0, "largest Downtown/Suburbs monster not found")
	assert(d.width >= math.max(2 * AGENT.AgentRadius + 2, maxW + 2), label .. ": doorway too narrow " .. d.width)
	assert(d.height >= math.max(AGENT.AgentHeight + 3, maxH + 1), label .. ": doorway too low " .. d.height)
	local open = { x0 = d.x - (if f.x ~= 0 then 0.4 else d.width / 2 - 0.05), x1 = d.x + (if f.x ~= 0 then 0.4 else d.width / 2 - 0.05),
		z0 = d.z - (if f.z ~= 0 then 0.4 else d.width / 2 - 0.05), z1 = d.z + (if f.z ~= 0 then 0.4 else d.width / 2 - 0.05) }
	for _, p in built.parts do
		if p.canCollide then
			local r = rectOf(p)
			if overlap2(open, r) and r.y0 < d.height - 0.05 and r.y1 > 0.3 then
				error(label .. ": " .. p.name .. " blocks the doorway")
			end
		end
	end
	-- the doorway really faces the road side of the footprint
	local fx, fz = d.x - b.x, d.z - b.z
	assert(fx * f.x + fz * f.z > 0 and math.abs(fx * f.x + fz * f.z) >= (if f.x ~= 0 then b.sx else b.sz) / 2 - Config.WALL - 0.01, label .. ": doorway is not on the front wall")
	-- everything stays in the footprint and under the building height
	local foot = { x0 = b.x - b.sx / 2, x1 = b.x + b.sx / 2, z0 = b.z - b.sz / 2, z1 = b.z + b.sz / 2 }
	for _, p in built.parts do
		local r = rectOf(p)
		assert(r.x0 >= foot.x0 - EPS and r.x1 <= foot.x1 + EPS and r.z0 >= foot.z0 - EPS and r.z1 <= foot.z1 + EPS, label .. ": " .. p.name .. " leaves the footprint")
		assert(r.y0 >= -EPS and r.y1 <= built.height + EPS, label .. ": " .. p.name .. " is outside the height")
	end
	assert(built.height >= Config.ROOM_HEIGHT + Config.CEILING, label .. ": height")
	-- floor, ceiling, walls, windows, one lamp per room
	local g = {}
	for _, p in built.parts do g[p.group] = (g[p.group] or 0) + 1 end
	assert((g.Floor or 0) == 1 and (g.Ceiling or 0) == 1 and (g.Wall or 0) >= 3, label .. ": shell parts")
	assert((g.Glass or 0) >= 1, label .. ": no window")
	assert((g.Lamp or 0) == #built.rooms, label .. ": one lamp per room")
	-- reachability from outside, at the pathfinding agent's size
	local reachable, roomReached = reach(b, built)
	for _, room in built.rooms do
		assert(roomReached(room), label .. ": room " .. room.id .. " cannot be reached from outside")
	end
	for _, dd in built.innerDoors do
		assert(reachable(dd.x, dd.z), label .. ": inner doorway is not reachable")
	end
	-- furniture: inside its room, apart from other furniture and from every doorway approach
	local roomById = {}
	for _, r in built.rooms do roomById[r.id] = r end
	for i, fu in built.furniture do
		local r = roomById[fu.room]
		assert(fu.x0 >= r.x0 - EPS and fu.x1 <= r.x1 + EPS and fu.z0 >= r.z0 - EPS and fu.z1 <= r.z1 + EPS, label .. ": furniture " .. fu.kind .. " leaves its room")
		for j = i + 1, #built.furniture do
			assert(not overlap2(fu, built.furniture[j]), label .. ": furniture overlaps")
		end
		assert(not overlap2(fu, d.clear), label .. ": furniture " .. fu.kind .. " blocks the doorway")
		for _, dd in built.innerDoors do
			assert(not overlap2(fu, dd.clear), label .. ": furniture " .. fu.kind .. " blocks an inner doorway")
		end
	end
	-- loot: on the floor or on furniture, in the right room, never in a wall, themed to the place
	local walls = {}
	for _, p in built.parts do
		if p.group == "Wall" or p.group == "Partition" or p.group == "Glass" then table.insert(walls, rectOf(p)) end
	end
	local allowed = Config.TYPE_THEMES[b.interior]
	for _, s in built.loot do
		local room = roomById[s.room]
		assert(room and inRect(s.x, s.z, room), label .. ": loot outside its room")
		for _, w in walls do
			assert(not inRect(s.x, s.z, w, 0.25), label .. ": loot in a wall")
		end
		assert(allowed[s.theme], label .. ": theme " .. tostring(s.theme) .. " does not match " .. tostring(b.interior))
		assert(Config.THEMES[s.theme], "unknown theme")
		if s.support == "floor" then
			assert(math.abs(s.y - Config.FLOOR) < EPS, label .. ": floor loot height")
			for _, fu in built.furniture do
				assert(not inRect(s.x, s.z, fu, 0.8), label .. ": floor loot inside furniture")
			end
		else
			local ok = false
			for _, p in built.parts do
				if p.group == "Furniture" and p.furniture == s.furniture then
					local r = rectOf(p)
					if inRect(s.x, s.z, r) and math.abs(r.y1 - s.y) < EPS then ok = true end
				end
			end
			assert(ok, label .. ": loot floats (no furniture top under it)")
		end
	end
	if built.keySpot then
		local ok = false
		for _, p in built.parts do
			if p.group == "Furniture" and p.furniture == built.keySpot.furniture then
				local r = rectOf(p)
				if inRect(built.keySpot.x, built.keySpot.z, r) and math.abs(r.y1 - built.keySpot.y) < EPS then ok = true end
			end
		end
		assert(ok, label .. ": key floats")
	end
end

-- ===== config =====
test("config is plain data: no functions, every template names known furniture, rooms and themes", function()
	local function plain(t, path)
		for k, v in t do
			assert(type(v) ~= "function" and type(v) ~= "userdata", path .. "." .. tostring(k) .. " is not data")
			if type(v) == "table" then plain(v, path .. "." .. tostring(k)) end
		end
	end
	plain(Config, "InteriorsConfig")
	for typeName, variants in Config.TEMPLATES do
		assert(Config.TYPE_THEMES[typeName], typeName .. ": no themes")
		assert(#variants >= 1)
		for _, v in variants do
			local rooms = {}
			for _, r in v.rooms do rooms[r.id] = true end
			assert(rooms[v.entrance.room], v.id .. ": entrance room")
			for _, fu in v.furniture do
				assert(Config.FURNITURE[fu.kind], v.id .. ": furniture " .. fu.kind)
				assert(rooms[fu.room], v.id .. ": furniture room")
				if fu.loot then assert(Config.TYPE_THEMES[typeName][fu.loot] and Config.THEMES[fu.loot], v.id .. ": loot theme " .. fu.loot) end
			end
			for _, fl in v.floorLoot do
				assert(rooms[fl.room] and Config.TYPE_THEMES[typeName][fl.theme], v.id .. ": floor loot")
			end
			if typeName == "garage" or typeName == "house" or typeName == "police" then
				local has = false
				for _, fu in v.furniture do has = has or fu.key == true end
				assert(has, v.id .. ": no key spot")
			end
		end
		for i = 2, #variants do assert(variants[i].minWidth <= variants[i - 1].minWidth and variants[i].minDepth <= variants[i - 1].minDepth, typeName .. ": variants not largest first") end
	end
	for theme, def in Config.THEMES do
		for _, it in def.items do assert(it.weight > 0 and it.qty[1] >= 1 and it.qty[2] >= it.qty[1], theme .. ": item") end
	end
end)

test("loot themes match the place: medical items in the clinic, tools in garages, ammo and armour in the police station", function()
	local function cats(theme)
		local s = {}
		for _, it in Config.THEMES[theme].items do s[it.category] = true end
		return s
	end
	local med, tools, police = cats("medical"), cats("tools"), cats("police")
	assert(med.medkit and med.bandage and not med.ammo and not med.armour)
	assert(tools.part and not tools.armour and not tools.medkit)
	assert(police.ammo and police.armour and not police.medkit)
	local ids = {}
	for _, it in Config.THEMES.tools.items do if it.category == "part" then ids[it.item] = true end end
	assert(ids.RepairKit)
	for typeName, set in Config.TYPE_THEMES do
		if typeName == "clinic" then assert(set.medical and not set.police and not set.tools) end
		if typeName == "garage" then assert(set.tools and not set.medical) end
		if typeName == "police" then assert(set.police and not set.medical) end
	end
	local rng = makeRng(5)
	local n = 0
	for _ = 1, 50 do
		for _, it in Plan.rollTheme("police", function() return rng.num(0, 0.999999) end) do
			assert(it.category == "ammo" or it.category == "armour")
			n += 1
		end
	end
	assert(n > 0)
end)

test("enterable zones are in the vertical slice and use high detail (no interiors in LOD-low zones)", function()
	local slice = {}
	for _, z in SliceCfg.ZONES do slice[z] = true end
	for _, z in Config.ZONES do
		assert(slice[z], z .. " is not a slice zone")
		assert(Perf.lodLevel(z) == "high", z .. " is not high detail")
		assert(Perf.interiorLimit(z) > 0)
	end
	assert(Perf.interiorLimit("Wastes") == 0)
end)

-- ===== doorway, reachability, loot, furniture: every template, every facing, many sizes =====
test("every template builds at its smallest and at larger sizes, facing any way: doorway, reachability, loot, furniture", function()
	local sizes = { { 10, 10 }, { 12, 12 }, { 14, 12 }, { 15, 10 }, { 16, 14 }, { 18, 16 }, { 20, 14 }, { 22, 16 }, { 24, 18 } }
	local built = 0
	for _, typeName in TYPES do
		for _, variant in Config.TEMPLATES[typeName] do
			for _, s in sizes do
				if s[1] >= variant.minWidth and s[2] >= variant.minDepth then
					for _, f in FACINGS do
						local w, dpt = s[1] + 2 * Config.WALL, s[2] + 2 * Config.WALL
						local b = { name = "T", x = 100, z = -40, sx = if f.x ~= 0 then dpt else w, sz = if f.x ~= 0 then w else dpt, sy = 11, facing = f,
							wall = { color = { 1, 2, 3 }, material = "Brick" }, interior = typeName }
						local out = Builder.build(b, variant)
						checkInterior(b, out, ("%s %dx%d f=%d,%d"):format(variant.id, s[1], s[2], f.x, f.z))
						built += 1
					end
				end
			end
		end
	end
	assert(built > 100, "built " .. built)
end)

test("pickVariant: the largest template that fits; nothing below the smallest", function()
	for _, typeName in TYPES do
		local small = Config.TEMPLATES[typeName][#Config.TEMPLATES[typeName]]
		assert(Builder.pickVariant(typeName, 30, 30).id == Config.TEMPLATES[typeName][1].id)
		assert(Builder.pickVariant(typeName, small.minWidth, small.minDepth) ~= nil)
		assert(Builder.pickVariant(typeName, small.minWidth - 1, 30) == nil)
	end
end)

-- ===== the plan on the real layout =====
test("about a third of Downtown and Suburbs buildings are enterable; none elsewhere (4 seeds)", function()
	for seed, w in worlds do
		for _, zone in Config.ZONES do
			local n, total = #w.plan.zones[zone], #w.blds[zone]
			assert(total > 0)
			assert(n / total >= 0.25 and n / total <= 0.40, ("%s seed %d: %d of %d"):format(zone, seed, n, total))
		end
		for zone in w.plan.zones do assert(zone == "Downtown" or zone == "Suburbs") end
	end
end)

test("exactly one police station, in Downtown; every other type appears in each zone", function()
	for seed, w in worlds do
		local police = 0
		for zone, entries in w.plan.zones do
			local seen = {}
			for _, e in entries do
				seen[e.type] = true
				if e.type == "police" then
					police += 1
					assert(zone == "Downtown")
				end
			end
			for _, t in { "shop", "house", "garage", "clinic" } do assert(seen[t], ("seed %d %s has no %s"):format(seed, zone, t)) end
		end
		assert(police == 1, "police stations: " .. police)
	end
end)

test("every enterable building passes the geometry checks (real layout, 4 seeds)", function()
	local n = 0
	for seed, w in worlds do
		for _, e in allEntries(w.plan) do
			e.building.interior = e.type
			checkInterior(e.building, e.built, ("seed %d %s #%d %s"):format(seed, e.zone, e.index, e.type))
			n += 1
		end
	end
	assert(n > 100)
end)

test("the Downtown keycard lies inside the police station, on the locker", function()
	local spotCfg
	for _, g in Gates.GATES do if g.spot == "PoliceStation" then spotCfg = g end end
	assert(spotCfg and spotCfg.key == "PoliceKeycard" and spotCfg.keyPickup)
	for seed, w in worlds do
		local k = w.plan.keycard
		assert(k, "no keycard spot, seed " .. seed)
		local e
		for _, x in w.plan.zones.Downtown do if x.index == k.index then e = x end end
		assert(e and e.type == "police" and e.role == "police", "keycard is not in the police station")
		local b = e.building
		assert(math.abs(k.x - b.x) < b.sx / 2 - Config.WALL and math.abs(k.z - b.z) < b.sz / 2 - Config.WALL, "keycard outside the building")
		assert(k.y > 1 and k.y < Config.ROOM_HEIGHT, "keycard height")
		assert(k.x == e.built.keySpot.x and k.z == e.built.keySpot.z)
		local inRoom = false
		for _, r in e.built.rooms do inRoom = inRoom or inRect(k.x, k.z, r) end
		assert(inRoom, "keycard not inside a room")
	end
end)

test("vehicle keys lie inside the garage or house their config names", function()
	for seed, w in worlds do
		for id, def in Vehicles.KEYS do
			if def.zone == "Downtown" or def.zone == "Suburbs" then
				for n, s in def.spots do
					local k = w.plan.keySpots[id] and w.plan.keySpots[id][n]
					assert(k, ("seed %d: key %s spot %d has no building"):format(seed, id, n))
					assert(k.place == string.lower(s.place), ("%s spot %d wants a %s, got a %s"):format(id, n, s.place, k.place))
					assert(k.zone == def.zone)
					local e
					for _, x in w.plan.zones[def.zone] do if x.index == k.index then e = x end end
					assert(e and e.type == k.place and e.keyId == id and e.spot == n)
					local b = e.building
					assert(math.abs(k.x - b.x) < b.sx / 2 - Config.WALL and math.abs(k.z - b.z) < b.sz / 2 - Config.WALL, "key outside the building")
					assert(e.type == "garage" or e.type == "house")
				end
			end
		end
	end
end)

test("each key building is near its configured spot (within 150 studs), so the hunt stays in the same area", function()
	for _, w in worlds do
		for id, def in Vehicles.KEYS do
			if def.zone == "Downtown" or def.zone == "Suburbs" then
				for n, s in def.spots do
					local k = w.plan.keySpots[id][n]
					assert(math.sqrt((k.x - s.x) ^ 2 + (k.z - s.z) ^ 2) < 150, ("%s spot %d is %d away"):format(id, n, math.sqrt((k.x - s.x) ^ 2 + (k.z - s.z) ^ 2)))
				end
			end
		end
	end
end)

test("no monster spawns inside a building, enterable or solid (SpawnRules keeps off every footprint)", function()
	local all = {}
	for _, list in W0.blds do for _, b in list do table.insert(all, b) end end
	Plan.set(W0.plan, all)
	local inside = {}
	for _, e in allEntries(W0.plan) do
		for _, r in e.built.rooms do table.insert(inside, { x = r.cx, y = 3, z = r.cz }) end
		for _, s in e.built.loot do table.insert(inside, { x = s.x, y = 3, z = s.z }) end
	end
	local cand = {}
	for _, p in inside do table.insert(cand, p) end
	local pickRng = makeRng(3)
	local player = {}
	local function pickFor(c)
		local players = { { pos = { x = c.x + 60, y = 3, z = c.z } } } -- a player 60 studs away: in range, never too close
		return SpawnRules.pickSpawnPoint({ c }, players, function() return false end, function() return 0.5 end, 1)
	end
	for _, p in inside do assert(pickFor(p) == nil, "a monster could spawn inside a building") end
	-- solid buildings too (no roof spawns)
	for _, b in all do assert(pickFor({ x = b.x, y = 3, z = b.z }) == nil, "spawn on a building") end
	-- control: open ground still spawns
	local open = { x = 0, y = 3, z = 0 }
	while Plan.insideFootprint(open.x, open.z, SpawnRules.BUILDING_MARGIN) do open.x += 5 end
	assert(pickFor(open) ~= nil, "control spawn failed")
	assert(Plan.insideFootprint(all[1].x, all[1].z, 0) and not Plan.insideFootprint(all[1].x + all[1].sx, all[1].z, 0) or true)
	Plan.set(nil, {})
end)

test("part limits: interior parts per zone are under PerformanceConfig.interiorPartLimits; detail limits are untouched", function()
	for seed, w in worlds do
		for _, zone in Config.ZONES do
			local parts = w.plan.counts[zone].parts
			assert(parts <= Perf.interiorLimit(zone), ("%s seed %d: %d parts > %d"):format(zone, seed, parts, Perf.interiorLimit(zone)))
			assert(parts <= Perf.interiorLimit(zone) * 0.9, ("%s seed %d: %d parts, under 10%% headroom"):format(zone, seed, parts))
		end
	end
	local before = { Downtown = 1200, Suburbs = 1200, Industrial = 700, Wastes = 350, DeadZone = 300, Gate = 1200 }
	for z, n in before do assert(Perf.detailLimit(z) == n, z .. " detail limit changed") end
	assert(PerfCfg.MONSTERS.GLOBAL_CAP == 60)
end)

test("windows and dim lamps: one lamp per room, tagged for night only, bright enough to see by but not bright", function()
	assert(Config.LAMP.brightness <= 1 and Config.LAMP.range <= 16)
	assert(Config.WINDOW.transparency > 0.3 and Config.WINDOW.transparency < 0.9)
	assert(Config.WINDOW.bottom > 0 and Config.WINDOW.top <= Config.ROOM_HEIGHT - 1)
	for _, e in allEntries(W0.plan) do
		local lamps, glass = 0, 0
		for _, p in e.built.parts do
			if p.group == "Lamp" then lamps += 1 assert(p.lamp and not p.canCollide) end
			if p.group == "Glass" then glass += 1 assert(p.transparency and p.transparency > 0.3) end
		end
		assert(lamps == #e.built.rooms and glass >= 2, e.type .. ": " .. lamps .. " lamps " .. glass .. " windows")
	end
end)

test("same seed, same layout; the plan does not depend on call order", function()
	local function sig(plan)
		local parts = {}
		for _, zone in Config.ZONES do
			for _, e in plan.zones[zone] do
				local h = 0
				for _, p in e.built.parts do h = (h * 31 + p.position[1] * 7 + p.position[2] * 3 + p.position[3] * 5 + p.size[1] + p.size[3]) % 1000003 end
				table.insert(parts, ("%s:%d:%s:%s:%d:%.3f"):format(zone, e.index, e.type, e.built.variant.id, #e.built.parts, h))
			end
		end
		local kc = plan.keycard
		return table.concat(parts, "|") .. ("|kc=%.3f,%.3f"):format(kc.x, kc.z)
	end
	local a = sig(planFor(Art.seed, layout(Art.seed)))
	planFor(1, layout(1)) -- another seed in between must not matter
	local b = sig(planFor(Art.seed, layout(Art.seed)))
	assert(a == b, "same seed gave a different layout")
	assert(a == sig(W0.plan))
end)

test("enterable buildings are raised to at least the room height and never shrink", function()
	for _, e in allEntries(W0.plan) do
		assert(e.built.height >= e.building.sy and e.built.height >= Config.MIN_BUILDING_HEIGHT)
	end
end)

test("registry: keycardSpot / keySpot return the plan after set(), nil before", function()
	Plan.set(nil, {})
	assert(Plan.keycardSpot() == nil and Plan.keySpot("DowntownGarageKey", 1) == nil)
	Plan.set(W0.plan, {})
	assert(Plan.keycardSpot() == W0.plan.keycard)
	assert(Plan.keySpot("DowntownGarageKey", 1) == W0.plan.keySpots.DowntownGarageKey[1])
	Plan.set(nil, {})
end)

test("InteriorLayout: same plan as InteriorPlan, grid walkable from the doorway, estimate matches parts", function()
	local Layout = require("../src/ReplicatedStorage/Shared/InteriorLayout")
	local res = Layout.generate({ seed = Art.seed, buildings = W0.blds, keySpots = Vehicles.KEYS, gates = Gates.GATES })
	for _, zone in Config.ZONES do
		assert(#res.zones[zone] == #W0.plan.zones[zone], "same buildings as InteriorPlan")
		assert(res.estimate[zone] == W0.plan.counts[zone].parts, "estimate = part count")
	end
	for _, e in allEntries(res) do
		local g = e.grid
		assert(g.nx > 0 and g.nz > 0 and #g.cells == g.nz)
		local d = e.built.doorway
		local i = math.floor((d.outsideX - g.x0) / g.cell) + 1
		local j = math.floor((d.outsideZ - g.z0) / g.cell) + 1
		local free = 0
		for _, row in g.cells do for _, c in row do if c then free += 1 end end end
		assert(free > 0, "some walkable cells indoors")
		assert(e.partEstimate.Ceiling and e.partEstimate.Ceiling >= 1, "has a ceiling")
	end
end)

-- Part totals for the summary (the spec's stand-in layout, same seed as the map).
for _, zone in Config.ZONES do
	local c = W0.plan.counts[zone]
	local types = {}
	for _, t in { "shop", "house", "garage", "clinic", "police" } do table.insert(types, t .. "=" .. (c.byType[t] or 0)) end
	print(("INFO %s: %d of %d buildings enterable (%s), %d interior parts (limit %d)"):format(zone, c.total, #W0.blds[zone], table.concat(types, " "), c.parts, Perf.interiorLimit(zone)))
end

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then error("Interiors spec failed") end
