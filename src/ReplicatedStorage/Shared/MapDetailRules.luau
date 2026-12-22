--!strict
-- Pure, seeded generator for building and street detail. No Roblox APIs (no game, Instance, workspace, Enum, Vector3):
-- everything is plain tables, so it runs in the specs and MapBuilder only turns the result into Parts.
--
-- generate(zone, seed, buildings, roads, protected, limit, options) -> { parts, stats }
--   buildings: { { name, x, z, sx, sy, sz, wall = {material,color}?, roof = {material,color}? } } (building = block from y 0 to sy)
--   roads:     { { name, kind, cx, cz, sx, sz } }  (ZoneMap.getRoadSegments shape, already clipped for the vertical slice)
--   protected: rectangles from collectProtected(): { name, kind, x, z, hx, hz } (centre + half extents, margin included)
--   limit:     max parts for this zone (PerformanceConfig.detailPartLimits via PerfRules.detailLimit)
--   options:   { art = MapArtConfig.zones[zone] (required), bounds = { inner, outer } half sizes of the zone ring (required),
--                litShare = 0.35, castShadow = true (shadow flag for the few big props; small ones never cast) }
--
-- A part: { name, group, kind = "Block"|"Wedge"|"Cylinder"|"Ball", size = {x,y,z}, position = {x,y,z} (centre),
--   color = {r,g,b}, material = (value from MapArtConfig) or materialName = "Glass" (an Enum.Material name),
--   canCollide, castShadow, lit? (windows and signs only), building? (name of the building it belongs to),
--   tag? ("Wreck" for wrecks; drivable vehicles are never given it), axis? ("x"|"y"|"z" for cylinders),
--   slopeDown? ("+x"|"-x"|"+z"|"-z" for wedges: the direction the sloped face falls toward) }
-- Cylinders: size = {length, diameter, diameter} along `axis`. Wedges and all footprints are axis aligned.
--
-- Rules: every part of a prop must be clear of roads and protected areas, or the whole prop is dropped. Only
-- Pavement, Kerb and Marking parts may touch roads: Marking lies flat (<= 0.1 high) inside a road; Pavement and Kerb sit
-- beside it. Free-standing props must also stay off buildings. Parts are capped at `limit` per zone.
local ArtRules = require(script.Parent.MapArtRules)

local MapDetailRules = {}

MapDetailRules.DEFAULT_MARGIN = 8 -- studs of clearance around every protected point
MapDetailRules.SMALL_MAX = 8 -- a part whose biggest side is at most this is a small prop: no collision, no shadow
MapDetailRules.EPS = 1e-4
MapDetailRules.ROAD_EXCEPTIONS = { Pavement = true, Kerb = true, Marking = true }

-- Share of the limit per group, per zone (normalised, so only the ratios matter). Groups missing here are not built.
MapDetailRules.WEIGHTS = {
	Downtown = { Door = 4, RoofEdge = 7, Window = 28, Sign = 6, Pavement = 8, Kerb = 7, Marking = 8, Bin = 5, Bench = 4, Fence = 4, Tree = 4, Wreck = 5 },
	Suburbs = { Door = 5, RoofEdge = 4, Window = 22, Pitched = 8, Porch = 8, Pavement = 7, Kerb = 6, Marking = 6, Bin = 4, Bench = 3, Fence = 10, Tree = 10, Wreck = 4 },
	Industrial = { Door = 5, RoofEdge = 6, Window = 12, Pavement = 6, Kerb = 5, Marking = 6, Fence = 8, Wreck = 6, Container = 14, Pipe = 12, Tank = 8, Bin = 3 },
	Wastes = { Door = 6, RoofEdge = 5, Window = 8, Pavement = 4, Kerb = 3, Marking = 4, Fence = 6, Wreck = 10, DeadTree = 28, Rock = 26 },
	DeadZone = { Door = 6, RoofEdge = 5, Window = 6, Pavement = 3, Kerb = 3, Marking = 3, Fence = 4, Wreck = 10, DeadTree = 8, Rock = 12, Rubble = 40 },
}
-- Pass 2 hands the unused budget out in this order.
MapDetailRules.PRIORITY = {
	"Door", "RoofEdge", "Pavement", "Kerb", "Marking", "Sign", "Pitched", "Porch", "Window", "Wreck", "Container", "Tank",
	"Pipe", "Tree", "DeadTree", "Bin", "Bench", "Fence", "Rock", "Rubble",
}
local FLAT_GROUPS = { Pavement = true, Kerb = true, Marking = true } -- thinned evenly, not at random

-- ===== seeded RNG (Park-Miller; same seed => same numbers, independent of Roblox's Random) =====
local MOD = 2147483647
local function makeRng(seed: number, label: string)
	local state = (math.floor(seed) * 2654435761 + 12345) % MOD
	for i = 1, #label do
		state = (state * 31 + string.byte(label, i)) % MOD
	end
	if state <= 0 then
		state = 1
	end
	local rng = {}
	function rng.next(): number
		state = (state * 48271) % MOD
		return state / MOD
	end
	function rng.float(a: number, b: number): number
		return a + (b - a) * rng.next()
	end
	function rng.int(a: number, b: number): number
		return math.min(b, a + math.floor(rng.next() * (b - a + 1)))
	end
	function rng.pick(list: { any }): any
		return list[rng.int(1, #list)]
	end
	rng.next() -- burn one so near seeds diverge
	return rng
end
MapDetailRules.makeRng = makeRng

-- ===== footprints and overlap =====
local function footprint(p: any): (number, number, number, number) -- cx, cz, hx, hz
	local sx, sz = p.size[1], p.size[3]
	if p.kind == "Cylinder" then
		local d, len = p.size[2], p.size[1]
		if p.axis == "x" then
			sx, sz = len, d
		elseif p.axis == "z" then
			sx, sz = d, len
		else
			sx, sz = d, d
		end
	end
	return p.position[1], p.position[3], sx / 2, sz / 2
end

local function rectsOverlap(ax: number, az: number, ahx: number, ahz: number, bx: number, bz: number, bhx: number, bhz: number): boolean
	local e = MapDetailRules.EPS
	return math.abs(ax - bx) < ahx + bhx - e and math.abs(az - bz) < ahz + bhz - e
end

-- True when the part's footprint overlaps a road piece.
function MapDetailRules.overlapsRoad(part: any, roads: { any }): boolean
	local x, z, hx, hz = footprint(part)
	for _, r in roads do
		if rectsOverlap(x, z, hx, hz, r.cx, r.cz, r.sx / 2, r.sz / 2) then
			return true
		end
	end
	return false
end

function MapDetailRules.overlapsProtected(part: any, protected: { any }): boolean
	local x, z, hx, hz = footprint(part)
	for _, a in protected do
		if rectsOverlap(x, z, hx, hz, a.x, a.z, a.hx, a.hz) then
			return true
		end
	end
	return false
end

-- ===== loot container exclusion =====
-- Loot containers are placed at random spots at run time (LootService.randomSpot). They must never sit on or inside a
-- detail prop (small props have CanQuery = false, so a raycast cannot see them). MapBuilder registers every detail
-- footprint here; LootService re-rolls any spot that is blocked.
local registered: { any } = {}

-- Footprint rectangles {x, z, hx, hz} of every part (collidable or not).
function MapDetailRules.footprints(parts: { any }): { any }
	local out = {}
	for _, p in parts do
		local x, z, hx, hz = footprint(p)
		table.insert(out, { x = x, z = z, hx = hx, hz = hz })
	end
	return out
end

function MapDetailRules.setLootExclusions(rects: { any })
	registered = rects
end

function MapDetailRules.lootExclusions(): { any }
	return registered
end

MapDetailRules.LOOT_CLEARANCE = 3 -- studs of free space around a container (half its size plus a gap)

-- True when a container of half-size `half` centred on (x, z) touches any rect.
function MapDetailRules.lootSpotBlocked(x: number, z: number, rects: { any }, half: number?): boolean
	local h = (half or MapDetailRules.LOOT_CLEARANCE)
	for _, r in rects do
		if math.abs(x - r.x) < r.hx + h and math.abs(z - r.z) < r.hz + h then
			return true
		end
	end
	return false
end

-- Draws up to `tries` candidates from sample() -> (x, z) and returns the first unblocked one, or nil.
function MapDetailRules.pickLootSpot(sample: () -> (number, number), rects: { any }, tries: number?, half: number?): (number?, number?)
	for _ = 1, tries or 12 do
		local x, z = sample()
		if not MapDetailRules.lootSpotBlocked(x, z, rects, half) then
			return x, z
		end
	end
	return nil, nil
end

-- ===== protected areas =====
-- sources = { margin?, gates = ZoneGatesConfig, safehouses = SafehouseConfig, vehicleSpawns = VehicleSpawnConfig,
--   spawn = {x,z,sx,sz}, checkpoints = { {x,z,radius} }? (defaults to the safehouses, which ARE the checkpoints),
--   lootContainers = { {x,z} }? (fixed container spots), wall = { inner, outer, gateWidth }? }
-- Returns { {name, kind, x, z, hx, hz} } with the margin added on every side.
function MapDetailRules.collectProtected(sources: any): { any }
	local margin = sources.margin or MapDetailRules.DEFAULT_MARGIN
	local out = {}
	local function add(name: string, kind: string, x: number, z: number, hx: number, hz: number)
		table.insert(out, { name = name, kind = kind, x = x, z = z, hx = hx + margin, hz = hz + margin })
	end
	local function point(name: string, kind: string, p: any, half: number)
		if type(p) == "table" and p.x and p.z then
			add(name, kind, p.x, p.z, half, half)
		end
	end
	for _, gate in (sources.gates and sources.gates.GATES) or {} do
		local b = gate.barrier
		if b then
			add(gate.id .. ".barrier", "gate", b.x, b.z, (b.sx or 4) / 2, (b.sz or 4) / 2)
		end
		point(gate.id .. ".control", "gate", gate.control, 4)
		point(gate.id .. ".keyPickup", "gate", gate.keyPickup, 4)
		point(gate.id .. ".lever", "gate", gate.lever, 4)
		for i, n in gate.notes or {} do
			point(gate.id .. ".note" .. i, "gate", n, 3)
		end
		for i, f in gate.fuses or {} do
			point(gate.id .. ".fuse" .. i, "gate", f, 3)
		end
	end
	for _, h in (sources.safehouses and sources.safehouses.HOUSES) or {} do
		add("Safehouse_" .. h.name, "safehouse", h.x, h.z, h.radius, h.radius)
	end
	local checkpoints = sources.checkpoints
	if checkpoints == nil then
		checkpoints = {}
		for _, h in (sources.safehouses and sources.safehouses.HOUSES) or {} do
			table.insert(checkpoints, { name = h.name, x = h.x, z = h.z, radius = h.radius })
		end
	end
	for _, c in checkpoints do
		add("Checkpoint_" .. tostring(c.name or ""), "checkpoint", c.x, c.z, c.radius or 40, c.radius or 40)
	end
	if sources.spawn then
		add("Spawn", "spawn", sources.spawn.x, sources.spawn.z, (sources.spawn.sx or 12) / 2, (sources.spawn.sz or 12) / 2)
	end
	for i, c in sources.lootContainers or {} do
		point("Loot_" .. i, "loot", c, 3)
	end
	local vs = sources.vehicleSpawns
	if vs then
		for zone, z in vs.ZONES or {} do
			for i, s in z.slots or {} do
				point(("VehicleSlot_%s_%d"):format(zone, i), "vehicle", s, 8) -- a truck is ~14 long
			end
			for i, s in (z.fuel and z.fuel.spots) or {} do
				point(("Fuel_%s_%d"):format(zone, i), "vehicle", s, 5)
			end
		end
		for id, key in vs.KEYS or {} do
			for i, s in key.spots or {} do
				point(("KeySpot_%s_%d"):format(id, i), "vehicle", s, 5)
			end
		end
	end
	local w = sources.wall
	if w then -- wall opening plus the approach to it
		local mid, half = (w.inner + w.outer) / 2, (w.outer - w.inner) / 2
		add("WallGate", "gate", mid - 20, 0, half + 20, (w.gateWidth or 40) / 2)
	end
	return out
end

-- ===== part builders =====
local function round(v: number): number
	return math.floor(v * 1000 + 0.5) / 1000
end

local function newCtx(zone: string, seed: number, buildings: { any }, roads: { any }, protected: { any }, limit: number, options: any)
	local art = options.art
	assert(type(art) == "table", "MapDetailRules: options.art (MapArtConfig zone entry) is required")
	assert(type(options.bounds) == "table", "MapDetailRules: options.bounds is required")
	return {
		zone = zone,
		seed = seed,
		buildings = buildings,
		roads = roads,
		layout = options.layout,
		protected = protected,
		limit = limit,
		art = art,
		inner = options.bounds.inner,
		outer = options.bounds.outer,
		litShare = options.litShare or 0.35,
		castShadow = options.castShadow ~= false,
		counters = {},
	}
end

-- Builds one part. `spec` = { group, sub, kind, size, pos, color, material|materialName, ... }.
local function part(ctx: any, spec: any): any
	local n = (ctx.counters[spec.group] or 0)
	local size = { round(spec.size[1]), round(spec.size[2]), round(spec.size[3]) }
	local big = math.max(size[1], size[2], size[3]) > MapDetailRules.SMALL_MAX
	local canCollide = big and not spec.decor and spec.solid ~= false
	local p = {
		name = ("%s_%d_%s"):format(spec.group, n + 1, spec.sub),
		group = spec.group,
		kind = spec.kind or "Block",
		size = size,
		position = { round(spec.pos[1]), round(spec.pos[2]), round(spec.pos[3]) },
		color = spec.color,
		material = spec.material,
		materialName = spec.materialName,
		canCollide = canCollide,
		castShadow = big and ctx.castShadow and not spec.flat or false,
		lit = spec.lit,
		building = spec.building,
		tag = spec.tag,
		axis = spec.axis,
		slopeDown = spec.slopeDown,
	}
	return p
end

local function shade(c: { number }, k: number): { number }
	return { math.clamp(math.floor(c[1] * k + 0.5), 0, 255), math.clamp(math.floor(c[2] * k + 0.5), 0, 255), math.clamp(math.floor(c[3] * k + 0.5), 0, 255) }
end

local FACES = {
	{ nx = 1, nz = 0 }, { nx = -1, nz = 0 }, { nx = 0, nz = 1 }, { nx = 0, nz = -1 },
}

-- Position on a building face: t along the face, up = height, out = distance beyond the face. Returns x,y,z and
-- the part's (size along normal, size along tangent) mapped to world x/z.
local function onFace(b: any, face: any, t: number, up: number, out: number): (number, number, number)
	local half = if face.nx ~= 0 then b.sx / 2 else b.sz / 2
	local x, z
	if face.nx ~= 0 then
		x, z = b.x + face.nx * (half + out), b.z + t
	else
		x, z = b.x + t, b.z + face.nz * (half + out)
	end
	return x, up, z
end
local function faceSize(face: any, normalSize: number, tangent: number, height: number): { number }
	if face.nx ~= 0 then
		return { normalSize, height, tangent }
	end
	return { tangent, height, normalSize }
end
local function faceWidth(b: any, face: any): number
	return if face.nx ~= 0 then b.sz else b.sx
end

local DOOR_COLORS = { { 90, 55, 38 }, { 60, 70, 82 }, { 110, 40, 36 }, { 48, 80, 62 }, { 120, 100, 70 } }
local AWNING_COLORS = { { 150, 40, 40 }, { 40, 90, 140 }, { 200, 170, 60 }, { 50, 120, 80 } }

-- Seeded door face per building (stable: derived from its own stream).
local function doorFace(ctx: any, index: number): any
	local r = makeRng(ctx.seed + index * 31, ctx.zone .. "doorface")
	return FACES[r.int(1, 4)]
end

local function props(ctx: any): { [string]: { any } }
	local out: { [string]: { any } } = {}
	local art = ctx.art
	local function emit(group: string, parts: { any })
		if out[group] == nil then
			out[group] = {}
		end
		table.insert(out[group], { group = group, parts = parts })
		ctx.counters[group] = (ctx.counters[group] or 0) + 1
	end
	local W = MapDetailRules.WEIGHTS[ctx.zone] or {}
	local function want(g: string): boolean
		return W[g] ~= nil
	end

	-- ---- per-building detail ----
	local rng = makeRng(ctx.seed, ctx.zone .. "bld")
	for index, b in ctx.buildings do
		local bn = b.name or ("Building_" .. index)
		local face = doorFace(ctx, index)
		local doorT = 0
		local w = faceWidth(b, face)
		if want("Door") and not b.enterable then -- enterable buildings have a real doorway
			local dc = rng.pick(DOOR_COLORS)
			local x, y, z = onFace(b, face, doorT, 3.5, 0.2)
			emit("Door", { part(ctx, { group = "Door", sub = "Door", kind = "Block", size = faceSize(face, 0.4, 4, 7), pos = { x, y, z }, color = dc, materialName = "Wood", building = bn, decor = true }) })
		end
		if want("RoofEdge") then
			local c = (b.roof and b.roof.color) or art.roof.color
			local c2 = shade(c, 0.8)
			local m = (b.roof and b.roof.material) or art.roof.material
			local y = b.sy + 1 + 0.75
			local ps = {
				part(ctx, { group = "RoofEdge", sub = "N", size = { b.sx + 1, 1.5, 0.8 }, pos = { b.x, y, b.z - b.sz / 2 - 0.1 }, color = c2, material = m, building = bn, decor = true }),
				part(ctx, { group = "RoofEdge", sub = "S", size = { b.sx + 1, 1.5, 0.8 }, pos = { b.x, y, b.z + b.sz / 2 + 0.1 }, color = c2, material = m, building = bn, decor = true }),
				part(ctx, { group = "RoofEdge", sub = "W", size = { 0.8, 1.5, b.sz }, pos = { b.x - b.sx / 2 - 0.1, y, b.z }, color = c2, material = m, building = bn, decor = true }),
				part(ctx, { group = "RoofEdge", sub = "E", size = { 0.8, 1.5, b.sz }, pos = { b.x + b.sx / 2 + 0.1, y, b.z }, color = c2, material = m, building = bn, decor = true }),
			}
			emit("RoofEdge", ps)
		end
		if want("Window") and not b.enterable then -- enterable buildings have real windows (InteriorBuilder)
			for _, f in FACES do
				local fw = faceWidth(b, f)
				local cols = math.floor((fw - 4) / 6)
				local rows = {}
				local y = 5
				while y + 2 <= b.sy - 2 and #rows < 6 do
					table.insert(rows, y)
					y += 8
				end
				for c = 1, cols do
					local t = (c - (cols + 1) / 2) * 6
					for _, ry in rows do
						local lit = rng.next() < ctx.litShare
						local near = f == face and math.abs(t - doorT) < 5
						if not near then
							local x, yy, z = onFace(b, f, t, ry, 0.15)
							emit("Window", { part(ctx, {
								group = "Window", sub = "Pane", size = faceSize(f, 0.3, 2.6, 3.4), pos = { x, yy, z },
								color = if lit then { 255, 214, 140 } else { 38, 52, 68 },
								materialName = if lit then "Neon" else "Glass", lit = lit, building = bn, decor = true,
							}) })
						end
					end
				end
			end
		end
		if want("Sign") then
			local ac = rng.pick(AWNING_COLORS)
			local ax, ay, az = onFace(b, face, doorT, 8.5, 1.75)
			local sx_, sy_, sz_ = onFace(b, face, doorT, 11, 0.2)
			local lit = rng.next() < ctx.litShare + 0.2
			emit("Sign", {
				part(ctx, { group = "Sign", sub = "Awning", size = faceSize(face, 3.5, 7, 0.4), pos = { ax, ay, az }, color = ac, materialName = "Fabric", building = bn, decor = true }),
				part(ctx, { group = "Sign", sub = "Board", size = faceSize(face, 0.4, 8, 2), pos = { sx_, sy_, sz_ }, color = if lit then { 255, 120, 60 } else shade(ac, 0.6), materialName = if lit then "Neon" else "Metal", lit = lit, building = bn, decor = true }),
			})
		end
		if want("Pitched") then
			local c = (b.roof and b.roof.color) or art.roof.color
			local m = (b.roof and b.roof.material) or art.roof.material
			local h = math.min(7, math.min(b.sx, b.sz) / 3)
			local y = b.sy + 1 + 1.5 + h / 2
			if b.sx >= b.sz then
				emit("Pitched", {
					part(ctx, { group = "Pitched", sub = "A", kind = "Wedge", size = { b.sx, h, b.sz / 2 }, pos = { b.x, y, b.z - b.sz / 4 }, color = c, material = m, slopeDown = "-z", building = bn, decor = true }),
					part(ctx, { group = "Pitched", sub = "B", kind = "Wedge", size = { b.sx, h, b.sz / 2 }, pos = { b.x, y, b.z + b.sz / 4 }, color = c, material = m, slopeDown = "+z", building = bn, decor = true }),
				})
			else
				emit("Pitched", {
					part(ctx, { group = "Pitched", sub = "A", kind = "Wedge", size = { b.sx / 2, h, b.sz }, pos = { b.x - b.sx / 4, y, b.z }, color = c, material = m, slopeDown = "-x", building = bn, decor = true }),
					part(ctx, { group = "Pitched", sub = "B", kind = "Wedge", size = { b.sx / 2, h, b.sz }, pos = { b.x + b.sx / 4, y, b.z }, color = c, material = m, slopeDown = "+x", building = bn, decor = true }),
				})
			end
		end
		if want("Porch") and not b.enterable then -- a porch roof would sit in the doorway
			local pc = (art.pavement and art.pavement.color) or { 150, 150, 150 }
			local fx, fy, fz = onFace(b, face, doorT, 0.25, 3)
			local rx, ry, rz = onFace(b, face, doorT, 5.2, 3)
			local ps = {
				part(ctx, { group = "Porch", sub = "Floor", size = faceSize(face, 6, 8, 0.5), pos = { fx, fy, fz }, color = pc, materialName = "WoodPlanks", building = bn, decor = true }),
				part(ctx, { group = "Porch", sub = "Roof", size = faceSize(face, 6.5, 9, 0.4), pos = { rx, ry, rz }, color = shade(art.roof.color, 0.9), material = art.roof.material, building = bn, decor = true }),
			}
			for i, s in { -3.5, 3.5 } do
				local px, py, pz = onFace(b, face, doorT + s, 2.5, 5.7)
				table.insert(ps, part(ctx, { group = "Porch", sub = "Post" .. i, size = { 0.5, 5, 0.5 }, pos = { px, py, pz }, color = { 225, 220, 205 }, materialName = "Wood", building = bn, decor = true }))
			end
			emit("Porch", ps)
		end
	end

	-- ---- road-side detail ----
	local rr = makeRng(ctx.seed, ctx.zone .. "road")
	local function inZone(x: number, z: number): boolean
		local m = math.max(math.abs(x), math.abs(z))
		return m >= ctx.inner and m < ctx.outer
	end
	-- Walks both sides of every road, calling fn(x, z, alongX, side, roadHalf, index) every `step` studs.
	local function walkRoads(step: number, offset: number, fn: (number, number, boolean, number, number) -> ())
		for _, r in ctx.roads do
			local alongX = r.sx >= r.sz
			local len = if alongX then r.sx else r.sz
			local c = if alongX then r.cx else r.cz
			local half = if alongX then r.sz / 2 else r.sx / 2
			local fixed = if alongX then r.cz else r.cx
			local t = c - len / 2 + step / 2
			while t < c + len / 2 do
				for _, side in { -1, 1 } do
					local across = fixed + side * (half + offset)
					local x, z = if alongX then t else across, if alongX then across else t
					if inZone(x, z) then
						fn(x, z, alongX, side, half)
					end
				end
				t += step
			end
		end
	end
	local pave = art.pavement
	-- Pavement, kerb and marking rectangles come from MapArtRules.roadLayout (already cut at every crossing), so these
	-- parts never overlap a road or each other. options.layout is built once by MapBuilder; specs may omit it.
	local layout = ctx.layout or ArtRules.roadLayout(ctx.roads, nil)
	local function inside(r: any): boolean
		return inZone((r.minX + r.maxX) / 2, (r.minZ + r.maxZ) / 2)
	end
	local function dims(r: any): (number, number, number, number)
		return r.maxX - r.minX, r.maxZ - r.minZ, (r.minX + r.maxX) / 2, (r.minZ + r.maxZ) / 2
	end
	if want("Pavement") then
		for _, r in layout.pavements do
			if inside(r) then
				local sx, sz, x, z = dims(r)
				emit("Pavement", { part(ctx, { group = "Pavement", sub = "Slab", size = { sx, r.thickness, sz }, pos = { x, r.thickness / 2, z }, color = pave.color, material = pave.material, flat = true }) })
			end
		end
	end
	if want("Kerb") then
		for _, r in layout.kerbs do
			if inside(r) then
				local sx, sz, x, z = dims(r)
				emit("Kerb", { part(ctx, { group = "Kerb", sub = "Stone", size = { sx, r.thickness, sz }, pos = { x, r.thickness / 2, z }, color = shade(pave.color, 0.8), material = pave.material, flat = true }) })
			end
		end
	end
	if want("Marking") then
		for _, r in layout.markings do
			if inside(r) then
				local sx, sz, x, z = dims(r)
				emit("Marking", { part(ctx, { group = "Marking", sub = "Dash", size = { sx, r.thickness, sz }, pos = { x, r.yTop - r.thickness / 2, z }, color = r.color, materialName = "Concrete", flat = true }) })
			end
		end
	end
	local function sideProp(group: string, step: number, p: number, offset: number, build: (number, number, boolean, number) -> { any }?)
		if not want(group) then
			return
		end
		walkRoads(step, offset, function(x, z, alongX, side, _)
			if rr.next() < p then
				local ps = build(x, z, alongX, side)
				if ps then
					emit(group, ps)
				end
			end
		end)
	end
	sideProp("Bin", 36, 0.5, 3, function(x, z, _, _)
		return { part(ctx, { group = "Bin", sub = "Can", size = { 1.6, 2.4, 1.6 }, pos = { x, 1.7, z }, color = rr.pick({ { 50, 80, 55 }, { 70, 72, 76 } }), materialName = "Metal" }) }
	end)
	sideProp("Bench", 60, 0.4, 3, function(x, z, alongX, _)
		local sx, sz = if alongX then 5 else 1.8, if alongX then 1.8 else 5
		return {
			part(ctx, { group = "Bench", sub = "Seat", size = { sx, 0.4, sz }, pos = { x, 1.7, z }, color = { 120, 85, 55 }, materialName = "WoodPlanks" }),
			part(ctx, { group = "Bench", sub = "Frame", size = { sx - 0.4, 1.2, sz - 0.4 }, pos = { x, 0.9, z }, color = { 45, 45, 48 }, materialName = "Metal" }),
		}
	end)
	sideProp("Tree", 28, 0.6, 8.5, function(x, z, _, _)
		local h = rr.float(5, 8)
		local leaf = rr.pick({ { 60, 110, 50 }, { 80, 125, 55 }, { 50, 95, 45 } })
		return {
			part(ctx, { group = "Tree", sub = "Trunk", size = { 1.2, h, 1.2 }, pos = { x, 0.5 + h / 2, z }, color = { 90, 62, 40 }, materialName = "Wood" }),
			part(ctx, { group = "Tree", sub = "Canopy", kind = "Ball", size = { 7, 7, 7 }, pos = { x, h + 2.5, z }, color = leaf, materialName = "LeafyGrass" }),
		}
	end)
	sideProp("Fence", 44, 0.5, 6.5, function(x, z, alongX, _)
		local ps = {}
		for i = -1, 1 do
			local px, pz = if alongX then x + i * 6 else x, if alongX then z else z + i * 6
			table.insert(ps, part(ctx, { group = "Fence", sub = "Rail" .. (i + 2), size = if alongX then { 6, 0.3, 0.2 } else { 0.2, 0.3, 6 }, pos = { px, 2.2, pz }, color = { 130, 130, 135 }, materialName = "Metal" }))
		end
		for i = -1, 2 do
			local px, pz = if alongX then x + i * 6 - 3 else x, if alongX then z else z + i * 6 - 3
			table.insert(ps, part(ctx, { group = "Fence", sub = "Post" .. (i + 2), size = { 0.3, 3, 0.3 }, pos = { px, 1.5, pz }, color = { 100, 100, 105 }, materialName = "Metal" }))
		end
		return ps
	end)
	-- Wrecks: burnt or rusted hulks. Named Wreck_*, tagged "Wreck", no VehicleSeat, no wheels, no constraints.
	sideProp("Wreck", 120, 0.35, 5, function(x, z, alongX, _)
		local burnt = rr.next() < 0.5
		local body = if burnt then { 38, 34, 32 } else { 120, 64, 40 }
		local cab = if burnt then { 28, 26, 26 } else { 100, 70, 52 }
		local l, w = 8.5, 4.2
		local sx, sz = if alongX then l else w, if alongX then w else l
		local csx, csz = if alongX then 4 else 3.4, if alongX then 3.4 else 4
		local off = rr.float(-0.8, 0.8)
		return {
			part(ctx, { group = "Wreck", sub = "Body", size = { sx, 1.2, sz }, pos = { x, 1.0, z }, color = body, materialName = "CorrodedMetal", tag = "Wreck" }),
			part(ctx, { group = "Wreck", sub = "Cabin", size = { csx, 1.1, csz }, pos = { x + (if alongX then off else 0), 2.15, z + (if alongX then 0 else off) }, color = cab, materialName = "CorrodedMetal", tag = "Wreck" }),
			part(ctx, { group = "Wreck", sub = "Slab", size = { 1.4, 0.3, 1.4 }, pos = { x + (if alongX then 5 else 0), 0.55, z + (if alongX then 0 else 5) }, color = shade(body, 0.7), materialName = "Slate", tag = "Wreck" }),
		}
	end)

	-- ---- zone extras scattered across the ring ----
	local sr = makeRng(ctx.seed, ctx.zone .. "scatter")
	local function scatter(group: string, count: number, build: (number, number) -> { any })
		if not want(group) then
			return
		end
		local tries = 0
		local made = 0
		while made < count and tries < count * 6 do
			tries += 1
			local x, z = sr.float(-ctx.outer, ctx.outer), sr.float(-ctx.outer, ctx.outer)
			if inZone(x, z) then
				made += 1
				emit(group, build(x, z))
			end
		end
	end
	local n = math.max(40, math.floor(ctx.limit / 4))
	local iv = ctx.art.buildingWall.variants
	scatter("Container", n, function(x, z)
		local v = sr.pick(iv)
		local alongX = sr.next() < 0.5
		local sx, sz = if alongX then 12 else 2.6, if alongX then 2.6 else 12
		local ps = { part(ctx, { group = "Container", sub = "Box", size = { sx, 2.6, sz }, pos = { x, 1.3, z }, color = shade(v.color, sr.float(0.8, 1.1)), materialName = "CorrodedMetal" }) }
		if sr.next() < 0.4 then
			table.insert(ps, part(ctx, { group = "Container", sub = "Top", size = { sx, 2.6, sz }, pos = { x, 3.9, z }, color = shade(v.color, 0.9), materialName = "CorrodedMetal" }))
		end
		return ps
	end)
	scatter("Pipe", n, function(x, z)
		local alongX = sr.next() < 0.5
		local len = sr.float(14, 24)
		local sx, sz = if alongX then len else 1, if alongX then 1 else len
		return {
			part(ctx, { group = "Pipe", sub = "Run", kind = "Cylinder", axis = if alongX then "x" else "z", size = { len, 2, 2 }, pos = { x, 3, z }, color = { 120, 98, 80 }, materialName = "Metal" }),
			part(ctx, { group = "Pipe", sub = "PostA", size = { 1, 3, 1 }, pos = { x - sx / 2 + 1.5, 1.5, z - sz / 2 + 1.5 }, color = { 80, 80, 84 }, materialName = "Metal" }),
			part(ctx, { group = "Pipe", sub = "PostB", size = { 1, 3, 1 }, pos = { x + sx / 2 - 1.5, 1.5, z + sz / 2 - 1.5 }, color = { 80, 80, 84 }, materialName = "Metal" }),
		}
	end)
	scatter("Tank", math.floor(n / 2), function(x, z)
		local d, h = sr.float(9, 13), sr.float(10, 16)
		return { part(ctx, { group = "Tank", sub = "Drum", kind = "Cylinder", axis = "y", size = { h, d, d }, pos = { x, h / 2, z }, color = shade(ctx.art.roof.color, 1.1), material = ctx.art.roof.material }) }
	end)
	scatter("DeadTree", n, function(x, z)
		local h = sr.float(6, 11)
		local bark = sr.pick({ { 62, 50, 40 }, { 75, 64, 52 } })
		return {
			part(ctx, { group = "DeadTree", sub = "Trunk", size = { 1.3, h, 1.3 }, pos = { x, h / 2, z }, color = bark, materialName = "Wood" }),
			part(ctx, { group = "DeadTree", sub = "BranchA", size = { 4, 0.5, 0.5 }, pos = { x + 2, h * 0.7, z }, color = bark, materialName = "Wood" }),
			part(ctx, { group = "DeadTree", sub = "BranchB", size = { 0.5, 0.5, 3.4 }, pos = { x, h * 0.85, z - 1.7 }, color = bark, materialName = "Wood" }),
		}
	end)
	scatter("Rock", n, function(x, z)
		local s = sr.float(2, 9)
		return { part(ctx, { group = "Rock", sub = "Stone", size = { s, s * sr.float(0.5, 0.9), s * sr.float(0.7, 1) }, pos = { x, s * 0.25, z }, color = shade(ctx.art.pavement.color, sr.float(0.8, 1.1)), material = ctx.art.pavement.material }) }
	end)
	scatter("Rubble", n, function(x, z)
		local ps = {}
		for i = 1, sr.int(3, 5) do
			local s = sr.float(1, 4)
			table.insert(ps, part(ctx, { group = "Rubble", sub = "Chunk" .. i, size = { s, s * 0.6, s * sr.float(0.6, 1) }, pos = { x + sr.float(-2.5, 2.5), s * 0.3, z + sr.float(-2.5, 2.5) }, color = shade(ctx.art.buildingWall.variants[1].color, sr.float(0.7, 1.1)), material = ctx.art.buildingWall.variants[1].material }))
		end
		return ps
	end)
	return out
end

-- ===== main entry =====
function MapDetailRules.generate(zone: string, seed: number, buildings: { any }, roads: { any }, protected: { any }, limit: number, options: any): { parts: { any }, stats: any }
	local ctx = newCtx(zone, seed, buildings, roads, protected, limit, options)
	local byGroup = props(ctx)
	local stats = { candidates = 0, droppedRoad = 0, droppedProtected = 0, droppedBuilding = 0, perGroup = {} :: { [string]: number }, limit = limit, truncated = false }

	-- Drop props that break the rules.
	local W = MapDetailRules.WEIGHTS[zone] or {}
	local total = 0
	for _, w in W do
		total += w
	end
	local free = { Bin = true, Bench = true, Fence = true, Tree = true, Wreck = true, Container = true, Pipe = true, Tank = true, DeadTree = true, Rock = true, Rubble = true }
	local kept: { [string]: { any } } = {}
	for group, list in byGroup do
		kept[group] = {}
		for _, prop in list do
			stats.candidates += 1
			local ok = true
			for _, p in prop.parts do
				if not MapDetailRules.ROAD_EXCEPTIONS[group] and MapDetailRules.overlapsRoad(p, roads) then
					stats.droppedRoad += 1
					ok = false
				elseif MapDetailRules.overlapsProtected(p, protected) then
					stats.droppedProtected += 1
					ok = false
				elseif group == "Pavement" or group == "Kerb" then
					if MapDetailRules.overlapsRoad(p, roads) then
						stats.droppedRoad += 1
						ok = false
					end
				elseif free[group] then
					local x, z, hx, hz = footprint(p)
					for _, b in buildings do
						if rectsOverlap(x, z, hx, hz, b.x, b.z, b.sx / 2 + 1, b.sz / 2 + 1) then
							stats.droppedBuilding += 1
							ok = false
							break
						end
					end
				end
				if not ok then
					break
				end
			end
			if ok then
				table.insert(kept[group], prop)
			end
		end
	end

	-- Order each group: evenly thinned for flat strips, seeded shuffle for the rest.
	local mix = makeRng(seed, zone .. "order")
	local ordered: { [string]: { any } } = {}
	local quota: { [string]: number } = {}
	for group, list in kept do
		local q = if total > 0 then math.floor(limit * (W[group] or 0) / total) else 0
		quota[group] = q
		local l = {}
		if FLAT_GROUPS[group] then
			local n = #list
			local picked: { [number]: boolean } = {}
			local first = {}
			if n > 0 and q > 0 then
				for i = 0, math.min(q, n) - 1 do
					local idx = math.floor(i * n / math.min(q, n)) + 1
					picked[idx] = true
					table.insert(first, list[idx])
				end
			end
			for i, prop in list do
				if not picked[i] then
					table.insert(first, prop)
				end
			end
			l = first
		else
			for _, prop in list do
				table.insert(l, prop)
			end
			for i = #l, 2, -1 do
				local j = mix.int(1, i)
				l[i], l[j] = l[j], l[i]
			end
		end
		ordered[group] = l
	end

	-- Pass 1: each group up to its quota. Pass 2: leftover budget in priority order.
	local parts = {}
	local cursor: { [string]: number } = {}
	local used = 0
	local function take(group: string, cap: number)
		local list = ordered[group]
		if not list then
			return
		end
		local i = cursor[group] or 1
		local usedHere = stats.perGroup[group] or 0
		while i <= #list do
			local prop = list[i]
			local n = #prop.parts
			if used + n > limit or usedHere + n > cap then
				break
			end
			for _, p in prop.parts do
				table.insert(parts, p)
			end
			used += n
			usedHere += n
			i += 1
		end
		cursor[group] = i
		stats.perGroup[group] = usedHere
	end
	for _, group in MapDetailRules.PRIORITY do
		take(group, quota[group] or 0)
	end
	for _, group in MapDetailRules.PRIORITY do
		take(group, math.huge)
	end
	for group, list in ordered do
		if (cursor[group] or 1) <= #list then
			stats.truncated = true
		end
	end
	stats.total = #parts
	return { parts = parts, stats = stats }
end

return MapDetailRules
