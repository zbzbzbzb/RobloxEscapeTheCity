--!strict
-- Pure helpers for MapArtConfig: validation, seeded building looks, road splitting. No Roblox instances.
local MapArtRules = {}

MapArtRules.SURFACES = { "ground", "road", "pavement", "roof" }

local function validSurface(s: any, allowed: (any) -> boolean): boolean
	if type(s) ~= "table" or s.material == nil or not allowed(s.material) then
		return false
	end
	if string.find(tostring(s.material), "SmoothPlastic", 1, true) and s.allowSmoothPlastic ~= true then
		return false -- the greybox look is only allowed when the config says so on purpose
	end
	local c = s.color
	if type(c) ~= "table" or #c ~= 3 then
		return false
	end
	for i = 1, 3 do
		if type(c[i]) ~= "number" or c[i] < 0 or c[i] > 255 then
			return false
		end
	end
	return true
end

-- isMaterial(value) -> bool decides what a legal material is (EnumItem of Enum.Material in game).
-- Returns a list of problems (empty = valid). zoneNames: every zone that needs an entry.
function MapArtRules.validate(cfg: any, zoneNames: { string }, isMaterial: (any) -> boolean): { string }
	local problems = {}
	local function check(label: string, s: any)
		if not validSurface(s, isMaterial) then
			table.insert(problems, label .. " is invalid")
		end
	end
	for _, zone in zoneNames do
		local z = cfg.zones[zone]
		if z == nil then
			table.insert(problems, zone .. " missing")
		else
			for _, surface in MapArtRules.SURFACES do
				check(zone .. "." .. surface, z[surface])
			end
			local bw = z.buildingWall
			if type(bw) ~= "table" or type(bw.variants) ~= "table" or #bw.variants == 0 then
				table.insert(problems, zone .. ".buildingWall has no variants")
			else
				for i, v in bw.variants do
					check(("%s.buildingWall[%d]"):format(zone, i), v)
				end
				if type(bw.colorJitter) ~= "number" or bw.colorJitter < 0 or bw.colorJitter > 1 then
					table.insert(problems, zone .. ".buildingWall.colorJitter invalid")
				end
			end
		end
	end
	check("outerWall", cfg.outerWall)
	return problems
end

local function clamp255(v: number): number
	return math.clamp(math.floor(v + 0.5), 0, 255)
end

-- rng needs :NextInteger(a, b) and :NextNumber(a, b) (Random in game). Same rng state => same result.
-- Returns { material, color = {r,g,b} } for the walls; the roof is the zone's roof surface, tinted the same way.
function MapArtRules.pickBuilding(zoneArt: any, rng: any): { wall: any, roof: any }
	local bw = zoneArt.buildingWall
	local variant = bw.variants[rng:NextInteger(1, #bw.variants)]
	local k = 1 + rng:NextNumber(-bw.colorJitter, bw.colorJitter)
	local rk = 1 + rng:NextNumber(-bw.colorJitter, bw.colorJitter)
	local c, rc = variant.color, zoneArt.roof.color
	return {
		wall = { material = variant.material, color = { clamp255(c[1] * k), clamp255(c[2] * k), clamp255(c[3] * k) } },
		roof = {
			material = zoneArt.roof.material,
			color = { clamp255(rc[1] * rk), clamp255(rc[2] * rk), clamp255(rc[3] * rk) },
		},
	}
end

-- Pure, stateless pick: same (zone, index, seed) => same style. cfg defaults to MapArtConfig.
function MapArtRules.pickBuildingStyle(zone: string, index: number, seed: number?, cfg: any?): { wall: any, roof: any }
	local c = cfg or require(script.Parent.Parent.Configs.Zones.MapArtConfig)
	local state = ((seed or c.seed) * 2654435761 + index * 40503 + #zone * 977) % 2147483647
	local rng = {}
	function rng:NextNumber(a: number, b: number): number
		state = (state * 48271) % 2147483647
		return a + (b - a) * (state / 2147483647)
	end
	function rng:NextInteger(a: number, b: number): number
		return math.floor(self:NextNumber(a, b + 1 - 1e-9))
	end
	state = (state * 48271) % 2147483647
	return MapArtRules.pickBuilding(c.zones[zone], rng)
end

-- Seed for one zone's look stream, independent of the layout stream so layout never shifts.
function MapArtRules.zoneSeed(seed: number, zoneOrder: number): number
	return seed + zoneOrder * 7919
end

-- Zone of a ring road from its name ("Ring_Downtown_N" -> "Downtown"), else nil.
function MapArtRules.ringZone(roadName: string): string?
	return string.match(roadName, "^Ring_(%a+)_%a$")
end

-- Cuts a straight road into pieces, one per zone band along its long axis (bands by |coordinate|,
-- the last zone has no outer limit). bands = { {name, inner, outer}, ... } ordered centre to edge.
function MapArtRules.splitByZone(road: any, bands: { any }): { any }
	local alongX = road.sx >= road.sz
	local centre = if alongX then road.cx else road.cz
	local length = if alongX then road.sx else road.sz
	local lo, hi = centre - length / 2, centre + length / 2
	local pieces = {}
	for index, band in bands do
		local outer = if index == #bands then math.huge else band.outer
		for _, sign in { -1, 1 } do
			local a, b
			if sign == 1 then
				a, b = math.max(lo, band.inner), math.min(hi, outer)
			else
				a, b = math.max(lo, -outer), math.min(hi, -band.inner)
			end
			if b - a > 0.01 then
				table.insert(pieces, {
					zone = band.name,
					c = (a + b) / 2,
					len = b - a,
					alongX = alongX,
				})
			end
		end
	end
	return pieces
end

-- ===== road layout: final, non-overlapping flat rectangles =====
-- Every rectangle is {kind, zone?, road, minX, maxX, minZ, maxZ, yTop, thickness}. Roads, pavements and kerbs are cut so
-- no two overlap in XZ (no z-fighting). Markings lie flat on a road piece and stay clear of its ends (crossings).
MapArtRules.ROAD_THICKNESS = 0.4
MapArtRules.PAVEMENT_WIDTH = 5 -- kerb (0.5) + pavement slab (4.5), both beside the road
MapArtRules.KERB_WIDTH = 0.5
MapArtRules.KERB_HEIGHT = 0.7
MapArtRules.PAVEMENT_HEIGHT = 0.5
MapArtRules.MARKING_HEIGHT = 0.06 -- sits ON the road: bottom 0.4, top 0.46
MapArtRules.CHUNK = 20
local MIN_SIDE = 0.01
local GEO_EPS = 1e-6

local function rectOf(kind: string, road: string, x0: number, x1: number, z0: number, z1: number, yTop: number, thickness: number, zone: string?): any
	return { kind = kind, road = road, zone = zone, minX = x0, maxX = x1, minZ = z0, maxZ = z1, yTop = yTop, thickness = thickness }
end

local function overlaps2D(a: any, b: any): boolean
	return a.minX < b.maxX - GEO_EPS and b.minX < a.maxX - GEO_EPS and a.minZ < b.maxZ - GEO_EPS and b.minZ < a.maxZ - GEO_EPS
end
MapArtRules.rectsOverlap = overlaps2D

local function withBounds(r: any, x0: number, x1: number, z0: number, z1: number): any
	local c = table.clone(r)
	c.minX, c.maxX, c.minZ, c.maxZ = x0, x1, z0, z1
	return c
end

-- r minus c, as up to 4 rectangles that share exact edges with c. Slivers below minSide are dropped.
local function subtract(r: any, c: any, minSide: number): { any }
	if not overlaps2D(r, c) then
		return { r }
	end
	local out = {}
	local function add(x0: number, x1: number, z0: number, z1: number)
		if x1 - x0 > minSide and z1 - z0 > minSide then
			table.insert(out, withBounds(r, x0, x1, z0, z1))
		end
	end
	local ix0, ix1 = math.max(r.minX, c.minX), math.min(r.maxX, c.maxX)
	add(r.minX, ix0, r.minZ, r.maxZ) -- left of c, full height
	add(ix1, r.maxX, r.minZ, r.maxZ) -- right of c, full height
	add(ix0, ix1, r.minZ, math.min(r.maxZ, c.minZ)) -- above
	add(ix0, ix1, math.max(r.minZ, c.maxZ), r.maxZ) -- below
	return out
end

local function subtractAll(r: any, cutters: { any }, minSide: number): { any }
	local cur = { r }
	for _, c in cutters do
		local nxt = {}
		for _, piece in cur do
			for _, q in subtract(piece, c, minSide) do
				table.insert(nxt, q)
			end
		end
		cur = nxt
		if #cur == 0 then
			break
		end
	end
	return cur
end

local function zoneAtPoint(x: number, z: number, bands: { any }?): string?
	if bands == nil then
		return nil
	end
	local m = math.max(math.abs(x), math.abs(z))
	for index, band in bands do
		if m < band.outer or index == #bands then
			return band.name
		end
	end
	return nil
end

-- Splits a long strip into chunks of at most `chunk` studs along its long axis.
local function chunked(r: any, chunk: number): { any }
	local alongX = (r.maxX - r.minX) >= (r.maxZ - r.minZ)
	local len = if alongX then r.maxX - r.minX else r.maxZ - r.minZ
	local n = math.max(1, math.ceil(len / chunk - 1e-9))
	local out = {}
	for i = 1, n do
		local a, b = (i - 1) / n, i / n
		if alongX then
			table.insert(out, withBounds(r, r.minX + (r.maxX - r.minX) * a, r.minX + (r.maxX - r.minX) * b, r.minZ, r.maxZ))
		else
			table.insert(out, withBounds(r, r.minX, r.maxX, r.minZ + (r.maxZ - r.minZ) * a, r.minZ + (r.maxZ - r.minZ) * b))
		end
	end
	return out
end

-- roads: ZoneMap road segments ({name, kind, cx, cz, sx, sz}, already clipped for the slice). bands: zone bands as for
-- splitByZone (optional; only used to name each road piece's zone). Returns { roads, pavements, kerbs, markings }.
--  * Ring roads own their crossings: they are laid first (N and S whole, then W and E between them), so arterials stop
--    flush at a ring's edge and ring corners belong to the N/S sides.
--  * Arterials then claim the centre in order (Gate, West, then North, South), each cut to what is still free.
--  * Pavements and kerbs run beside every road piece, are cut by every road, and by each other (kerbs win).
function MapArtRules.roadLayout(roads: { any }, bands: { any }?): any
	local T = MapArtRules.ROAD_THICKNESS
	local placed: { any } = {}
	local function lay(road: any, zone: string?, alongX: boolean, a: number, b: number)
		local fixedC = if alongX then road.cz else road.cx
		local width = if alongX then road.sz else road.sx
		local r = if alongX
			then rectOf("Road", road.name, a, b, fixedC - width / 2, fixedC + width / 2, T, T, zone)
			else rectOf("Road", road.name, fixedC - width / 2, fixedC + width / 2, a, b, T, T, zone)
		for _, piece in subtractAll(r, placed, MIN_SIDE) do
			table.insert(placed, piece)
		end
	end
	for _, pass in { "Ring", "Other" } do
		for _, road in roads do
			if (road.kind == "Ring") == (pass == "Ring") then
				local alongX = road.sx >= road.sz
				local ringZone = MapArtRules.ringZone(road.name)
				if ringZone then
					local c, len = if alongX then road.cx else road.cz, if alongX then road.sx else road.sz
					lay(road, ringZone, alongX, c - len / 2, c + len / 2)
				else
					local pieces = if bands then MapArtRules.splitByZone(road, bands) else nil
					if pieces == nil then
						local c, len = if alongX then road.cx else road.cz, if alongX then road.sx else road.sz
						pieces = { { zone = nil, c = c, len = len } }
					end
					for _, piece in pieces do
						lay(road, piece.zone, alongX, piece.c - piece.len / 2, piece.c + piece.len / 2)
					end
				end
			end
		end
	end

	-- Strips beside every road piece.
	local K, PW = MapArtRules.KERB_WIDTH, MapArtRules.PAVEMENT_WIDTH
	local kerbs, pavements = {}, {}
	local function strips(kind: string, from: number, to: number, yTop: number, out: { any }, cutters: { any })
		for _, r in placed do
			local alongX = (r.maxX - r.minX) >= (r.maxZ - r.minZ)
			local sides = {}
			if alongX then
				table.insert(sides, rectOf(kind, r.road, r.minX, r.maxX, r.minZ - to, r.minZ - from, yTop, yTop))
				table.insert(sides, rectOf(kind, r.road, r.minX, r.maxX, r.maxZ + from, r.maxZ + to, yTop, yTop))
			else
				table.insert(sides, rectOf(kind, r.road, r.minX - to, r.minX - from, r.minZ, r.maxZ, yTop, yTop))
				table.insert(sides, rectOf(kind, r.road, r.maxX + from, r.maxX + to, r.minZ, r.maxZ, yTop, yTop))
			end
			for _, side in sides do
				for _, piece in subtractAll(side, cutters, 0.5) do
					for _, c in chunked(piece, MapArtRules.CHUNK) do
						table.insert(out, c)
					end
					table.insert(cutters, piece) -- later strips are cut by this one (whole, before chunking)
				end
			end
		end
	end
	local cutters = table.clone(placed)
	strips("Kerb", 0, K, MapArtRules.KERB_HEIGHT, kerbs, cutters)
	strips("Pavement", K, PW, MapArtRules.PAVEMENT_HEIGHT, pavements, cutters)

	-- Dashes down the middle of each road piece, clear of both ends (where other roads cross).
	local markings = {}
	for _, r in placed do
		local alongX = (r.maxX - r.minX) >= (r.maxZ - r.minZ)
		local lo, hi = if alongX then r.minX else r.minZ, if alongX then r.maxX else r.maxZ
		local midX, midZ = (r.minX + r.maxX) / 2, (r.minZ + r.maxZ) / 2
		local isArterial = string.sub(r.road, 1, 8) == "Arterial"
		local t = lo + 8
		while t < hi - 8 do
			local m = rectOf("Marking", r.road, 0, 0, 0, 0, T + MapArtRules.MARKING_HEIGHT, MapArtRules.MARKING_HEIGHT)
			if alongX then
				m.minX, m.maxX, m.minZ, m.maxZ = t - 3, t + 3, midZ - 0.2, midZ + 0.2
			else
				m.minX, m.maxX, m.minZ, m.maxZ = midX - 0.2, midX + 0.2, t - 3, t + 3
			end
			m.color = if isArterial then { 235, 200, 60 } else { 235, 235, 225 }
			table.insert(markings, m)
			t += 16
		end
	end

	for _, list in { kerbs, pavements, markings } do
		for _, r in list do
			r.zone = zoneAtPoint((r.minX + r.maxX) / 2, (r.minZ + r.maxZ) / 2, bands)
		end
	end
	return { roads = placed, pavements = pavements, kerbs = kerbs, markings = markings }
end

-- Warden arena floor: a square slab at road-top height, cut so it never overlaps a road, pavement or kerb piece.
-- Returns rectangles (kind "ArenaFloor"), same height and thickness as the road.
function MapArtRules.arenaFloor(cx: number, r: number, layout: any): { any }
	local T = MapArtRules.ROAD_THICKNESS
	local floor = rectOf("ArenaFloor", "ArenaFloor", cx - r, cx + r, -r, r, T, T, nil)
	local cutters = {}
	for _, list in { layout.roads, layout.pavements, layout.kerbs } do
		for _, c in list do
			if overlaps2D(floor, c) then
				table.insert(cutters, c)
			end
		end
	end
	return subtractAll(floor, cutters, MIN_SIDE)
end

return MapArtRules
