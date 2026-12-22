--!strict
-- Pure, seeded loot-spot placement. No Roblox globals: plain tables in, plain tables out, so the spec runs it as is.
--
-- generate(opts) -> { spots, streetPoints }
--   opts.seed        number; same seed and same inputs give the same spots
--   opts.zones       zone configs ({ name, innerHalfSize, outerHalfSize }); only LootSpots.ZONES get spots
--   opts.roads       ZoneMap road rectangles (already clipped for the vertical slice)
--   opts.buildings   { [zone] = { {x, z, sx, sz, facing = {x, z}, yard?} } }
--   opts.protected   rectangles { x, z, hx, hz } (gates, safehouses, spawn, vehicle slots...)
--   opts.props       free-standing detail footprints { x, z, hx, hz } (bins, trees, wrecks...)
--   opts.wrecks      { {x, z} } centres of wrecked cars
-- A spot: { x, z, zone, source = "door"|"alley"|"wreck"|"yard"|"street", kind = "gun"|"Crate"|"Locker"|"Car"|"Body" }.
-- A spot is never inside (or within CLEAR of) a road, a building footprint, a protected area or a prop, so it is on the
-- ground, never on a roof. Spots are chosen by walking every street: wherever the nearest spot is further than COVER from
-- the street point, one more is added within REACH of it (a door first, then a wreck, an alley, a yard, the pavement).
local LootSpots = {}

LootSpots.ZONES = { Downtown = true, Suburbs = true }
LootSpots.CLEAR = 1.5 -- studs between a spot and a road / building edge
LootSpots.PROP_CLEAR = 2.5 -- studs between a spot and a prop
LootSpots.COVER = 30 -- every street point has a spot within this
LootSpots.REACH = 28 -- a new spot is taken from candidates this close to the street point
LootSpots.MIN_SEPARATION = 18 -- two spots are never closer than this
LootSpots.STREET_STEP = 10 -- spacing of street points along a road

export type Rect = { x: number, z: number, hx: number, hz: number }
export type Spot = { x: number, z: number, zone: string, source: string, kind: string }

-- Park-Miller, seeded: independent of Roblox's Random.
local MOD = 2147483647
local function makeRng(seed: number)
	local state = (math.floor(seed) * 2654435761 + 977) % MOD
	if state == 0 then
		state = 1
	end
	local rng = {}
	function rng.next(): number
		state = (state * 48271) % MOD
		return state / MOD
	end
	function rng.int(a: number, b: number): number
		return a + math.floor(rng.next() * (b - a + 1))
	end
	return rng
end

local PRIORITY = { door = 1, wreck = 2, alley = 3, yard = 4, street = 5 }
local KINDS_BY_SOURCE: { [string]: { string } } = {
	door = { "gun", "Locker", "Crate" },
	wreck = { "Car", "gun", "Car" },
	alley = { "Crate", "Body", "gun" },
	yard = { "Crate", "gun", "Locker" },
	street = { "Crate", "gun", "Body" },
}

local function inRect(x: number, z: number, r: Rect, pad: number): boolean
	return math.abs(x - r.x) < r.hx + pad and math.abs(z - r.z) < r.hz + pad
end

function LootSpots.inRoad(x: number, z: number, roads: { any }, pad: number?): boolean
	local p = pad or 0
	for _, r in roads do
		if math.abs(x - r.cx) < r.sx / 2 + p and math.abs(z - r.cz) < r.sz / 2 + p then
			return true
		end
	end
	return false
end

-- True when (x, z) is within `pad` of any building footprint (a roof is above a footprint, so this covers roofs too).
function LootSpots.inBuilding(x: number, z: number, buildings: { any }, pad: number?): boolean
	local p = pad or 0
	for _, b in buildings do
		if math.abs(x - b.x) < b.sx / 2 + p and math.abs(z - b.z) < b.sz / 2 + p then
			return true
		end
	end
	return false
end

local function zoneAt(zones: { any }, x: number, z: number): string?
	local m = math.max(math.abs(x), math.abs(z))
	for _, cfg in zones do
		if m >= cfg.innerHalfSize and m < cfg.outerHalfSize then
			return cfg.name
		end
	end
	return nil
end

-- Sample points on the centre line of every road, in the order roads are listed, in LootSpots.ZONES only.
function LootSpots.streetPoints(zones: { any }, roads: { any }): { { x: number, z: number, zone: string } }
	local out = {}
	for _, road in roads do
		local alongX = road.sx >= road.sz
		local length = if alongX then road.sx else road.sz
		local steps = math.max(1, math.ceil(length / LootSpots.STREET_STEP))
		for i = 0, steps do
			local t = -length / 2 + length * i / steps
			local x, z = if alongX then road.cx + t else road.cx, if alongX then road.cz else road.cz + t
			local zone = zoneAt(zones, x, z)
			if zone and LootSpots.ZONES[zone] then
				table.insert(out, { x = x, z = z, zone = zone })
			end
		end
	end
	return out
end

function LootSpots.generate(opts: any): { spots: { Spot }, streetPoints: { any } }
	local zones, roads = opts.zones, opts.roads
	local protected: { Rect } = opts.protected or {}
	local props: { Rect } = opts.props or {}
	local allBuildings: { any } = {}
	for _, list in opts.buildings or {} do
		for _, b in list do
			table.insert(allBuildings, b)
		end
	end
	local rng = makeRng(opts.seed or 0)

	local function valid(x: number, z: number): string?
		local zone = zoneAt(zones, x, z)
		if not zone or not LootSpots.ZONES[zone] then
			return nil
		end
		for _, cfg in zones do -- keep off the zone edge, where a ring road is
			if cfg.name == zone and (math.max(math.abs(x), math.abs(z)) > cfg.outerHalfSize - 3) then
				return nil
			end
		end
		if LootSpots.inRoad(x, z, roads, LootSpots.CLEAR) or LootSpots.inBuilding(x, z, allBuildings, LootSpots.CLEAR) then
			return nil
		end
		for _, r in protected do
			if inRect(x, z, r, 1) then
				return nil
			end
		end
		for _, r in props do
			if inRect(x, z, r, LootSpots.PROP_CLEAR) then
				return nil
			end
		end
		return zone
	end

	-- ===== candidates =====
	local candidates: { { x: number, z: number, zone: string, source: string } } = {}
	local function offer(x: number, z: number, source: string)
		local zone = valid(x, z)
		if zone then
			table.insert(candidates, { x = x, z = z, zone = zone, source = source })
		end
	end
	for zone, list in opts.buildings or {} do
		if LootSpots.ZONES[zone] then
			for _, b in list do
				local f = b.facing or { x = 0, z = 1 }
				local px, pz = -f.z, f.x -- along the front wall
				local depth = if f.x ~= 0 then b.sx else b.sz
				local width = if f.x ~= 0 then b.sz else b.sx
				local lateral = rng.int(-3, 3)
				-- by the door: just outside the road-facing wall, nudged off the door itself
				for _, out in { 3, 4.5 } do
					offer(b.x + f.x * (depth / 2 + out) + px * (4 + lateral), b.z + f.z * (depth / 2 + out) + pz * (4 + lateral), "door")
				end
				-- alleys: beside and behind the building
				for _, side in { -1, 1 } do
					offer(b.x + px * side * (width / 2 + 3), b.z + pz * side * (width / 2 + 3), "alley")
					offer(b.x + px * side * (width / 2 + 3) - f.x * (depth / 2 + 3), b.z + pz * side * (width / 2 + 3) - f.z * (depth / 2 + 3), "alley")
				end
				offer(b.x - f.x * (depth / 2 + 3), b.z - f.z * (depth / 2 + 3), "alley")
				-- yard: inside the garden rectangle, beside the path to the door
				if b.yard then
					offer(b.yard.x + px * rng.int(-5, 5) * 0.6 + px * (width / 4), b.yard.z + pz * rng.int(-5, 5) * 0.6 + pz * (width / 4), "yard")
					offer(b.yard.x - px * (width / 4), b.yard.z - pz * (width / 4), "yard")
				end
			end
		end
	end
	for _, w in opts.wrecks or {} do
		local placed = false
		for _, r in { 8, 10 } do
			for _, d in { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
				local before = #candidates
				offer(w.x + d[1] * r, w.z + d[2] * r, "wreck")
				placed = placed or #candidates > before
			end
			if placed then
				break
			end
		end
	end

	-- ===== walk the streets =====
	local streetPoints = LootSpots.streetPoints(zones, roads)
	local spots: { Spot } = {}
	local function nearest(x: number, z: number): number
		local best = math.huge
		for _, s in spots do
			best = math.min(best, math.sqrt((s.x - x) ^ 2 + (s.z - z) ^ 2))
		end
		return best
	end
	local function take(c: any)
		local list = KINDS_BY_SOURCE[c.source]
		table.insert(spots, { x = c.x, z = c.z, zone = c.zone, source = c.source, kind = list[rng.int(1, #list)] })
	end
	for _, p in streetPoints do
		if nearest(p.x, p.z) > LootSpots.COVER then
			local best, bestScore = nil, -math.huge
			for _, c in candidates do
				local d = math.sqrt((c.x - p.x) ^ 2 + (c.z - p.z) ^ 2)
				if d <= LootSpots.REACH and nearest(c.x, c.z) >= LootSpots.MIN_SEPARATION then
					-- Prefer the better source, then the one furthest ahead (fewest spots), a little noise to break ties.
					local score = -PRIORITY[c.source] * 12 + d + rng.next() * 3
					if score > bestScore then
						best, bestScore = c, score
					end
				end
			end
			if not best then -- pavement beside the road, scanning along it
				local alongX, roadHalf, found = false, 0, nil
				for _, road in roads do
					if math.abs(p.x - road.cx) <= road.sx / 2 + 0.01 and math.abs(p.z - road.cz) <= road.sz / 2 + 0.01 then
						alongX = road.sx >= road.sz
						roadHalf = (if alongX then road.sz else road.sx) / 2
						break
					end
				end
				for _, along in { 0, 6, -6, 12, -12, 18, -18, 24, -24 } do
					for _, side in { 1, -1 } do
						for _, out in { 2.5, 3.5, 5, 7 } do
							local x = p.x + (if alongX then along else side * (roadHalf + out))
							local z = p.z + (if alongX then side * (roadHalf + out) else along)
							if not found and nearest(x, z) >= LootSpots.MIN_SEPARATION then
								local zone = valid(x, z)
								if zone then
									found = { x = x, z = z, zone = zone, source = "street" }
								end
							end
						end
					end
				end
				best = found
			end
			if best then
				take(best)
			end
		end
	end
	return { spots = spots, streetPoints = streetPoints }
end

-- Registry: MapBuilder stores the generated spots, LootService reads them.
local registered: { Spot } = {}
local registeredBuildings: { any } = {}
function LootSpots.set(spots: { Spot }, buildings: { any }?)
	registered = spots
	registeredBuildings = buildings or {}
end
function LootSpots.get(): { Spot }
	return registered
end
function LootSpots.buildings(): { any }
	return registeredBuildings
end

return LootSpots
