--!strict
-- Pure building placement (the maths MapBuilder used inline). No Roblox globals: the caller passes an rng with
-- int(a, b) and num(a, b), so the spec can run it on any generator. A building is dropped when it touches a road
-- (plus `clearance`) or any `avoid` rectangle, so fixed positions are never inside a building whatever the seed.
local ZoneMap = require(script.Parent.ZoneMap)

local BuildingLayout = {}

BuildingLayout.ROAD_CLEARANCE = 20 -- player-sized, roads are still 24 wide
BuildingLayout.EDGE_INSET = 4

export type Rng = { int: (number, number) -> number, num: (number, number) -> number }
export type Rect = { x: number, z: number, hx: number, hz: number } -- centre + half extents

-- True when the box centred (x, z) with half extents (hx, hz) is within `clearance` of a road.
function BuildingLayout.nearRoad(x: number, z: number, hx: number, hz: number, roads: { ZoneMap.Road }, clearance: number?): boolean
	local c = clearance or BuildingLayout.ROAD_CLEARANCE
	for _, road in roads do
		if math.abs(x - road.cx) < road.sx / 2 + hx + c and math.abs(z - road.cz) < road.sz / 2 + hz + c then
			return true
		end
	end
	return false
end

function BuildingLayout.overlapsRect(x: number, z: number, hx: number, hz: number, rects: { Rect }): boolean
	for _, r in rects do
		if math.abs(x - r.x) < hx + r.hx and math.abs(z - r.z) < hz + r.hz then
			return true
		end
	end
	return false
end

local DEFAULT_STYLE = { width = { 16, 40 }, depth = { 16, 30 }, height = { 12, 40 }, setback = 8, gap = 12, garden = false }
local MIN_GAP = 1 -- air kept between two buildings of the same zone
local PAVEMENT = 5 -- kerb + pavement beside a road (MapArtRules.PAVEMENT_WIDTH); no building stands on it

local function touchesBuilding(x: number, z: number, hx: number, hz: number, list: { any }): boolean
	for _, b in list do
		if math.abs(x - b.x) < hx + b.sx / 2 and math.abs(z - b.z) < hz + b.sz / 2 then
			return true
		end
	end
	return false
end

local function inZone(cfg: any, x: number, z: number): boolean
	local m = math.max(math.abs(x), math.abs(z))
	return m >= cfg.innerHalfSize and m < cfg.outerHalfSize
end

-- zoneConfigs: ZoneMap.ZONE_CONFIGS entries to fill; counts[zone] = wanted buildings.
-- Buildings stand in rows along both sides of every road, front to the road, `setback` studs from its edge (a garden
-- for houses). Every row slot is checked (roads, avoid rects, zone edge, other buildings); then `wanted` of them are
-- chosen: each row gets a share in proportion to its length and builds one run of neighbours, so the spread is even.
-- Returns { [zone] = { {x, z, sx, sy, sz, facing = {x, z}, road, row, yard?} } }. Fewer than wanted only when they do not fit.
function BuildingLayout.place(zoneConfigs: { any }, roads: { ZoneMap.Road }, counts: { [string]: number }, rng: Rng, avoid: { Rect }?): { [string]: { any } }
	local out: { [string]: { any } } = {}
	local avoidList = avoid or {}
	for _, cfg in zoneConfigs do
		local style = cfg.buildingStyle or DEFAULT_STYLE
		local wanted = counts[cfg.name] or 0
		local accepted: { any } = {}
		local rows: { { any } } = {}
		out[cfg.name] = {}
		if wanted > 0 then
			for _, road in roads do
				local alongX = road.sx >= road.sz
				local length = if alongX then road.sx else road.sz
				local half = (if alongX then road.sz else road.sx) / 2
				local c0 = if alongX then road.cx else road.cz
				for _, side in { -1, 1 } do
					local row: { any } = {}
					local pos = c0 - length / 2 + rng.int(0, 6)
					local stop = c0 + length / 2
					while pos < stop do
						local w, d = rng.int(style.width[1], style.width[2]), rng.int(style.depth[1], style.depth[2])
						local height = rng.int(style.height[1], style.height[2])
						local along = pos + w / 2
						local across = (if alongX then road.cz else road.cx) + side * (half + style.setback + d / 2)
						local x, z = if alongX then along else across, if alongX then across else along
						local sx, sz = if alongX then w else d, if alongX then d else w
						local ok = inZone(cfg, x, z)
							and inZone(cfg, x - sx / 2, z - sz / 2) and inZone(cfg, x + sx / 2, z - sz / 2)
							and inZone(cfg, x - sx / 2, z + sz / 2) and inZone(cfg, x + sx / 2, z + sz / 2)
							and not BuildingLayout.nearRoad(x, z, sx / 2, sz / 2, roads, PAVEMENT)
							and not BuildingLayout.overlapsRect(x, z, sx / 2 + 1, sz / 2 + 1, avoidList)
							and not touchesBuilding(x, z, sx / 2 + MIN_GAP, sz / 2 + MIN_GAP, accepted)
						if ok then
							local b: any = {
								x = x, z = z, sx = sx, sy = height, sz = sz,
								facing = { x = if alongX then 0 else -side, z = if alongX then -side else 0 },
								road = road.name, row = #rows + 1,
							}
							if style.garden then -- the garden: from the road's pavement edge to the house
								local gy = style.setback - PAVEMENT
								b.yard = {
									x = if alongX then x else road.cx + side * (half + PAVEMENT + gy / 2),
									z = if alongX then road.cz + side * (half + PAVEMENT + gy / 2) else z,
									sx = if alongX then w else gy, sz = if alongX then gy else w,
								}
							end
							table.insert(accepted, b)
							table.insert(row, b)
							pos += w + style.gap + rng.int(0, 4)
						else
							pos += 3
						end
					end
					if #row > 0 then
						table.insert(rows, row)
					end
				end
			end
			-- Rows overlap each other at crossings, so a row may have lost members; the quota uses what is left.
			local total = 0
			for _, row in rows do
				total += #row
			end
			local chosen: { any } = {}
			if total <= wanted then
				chosen = accepted
			else
				local quota: { number } = {}
				local given, order = 0, {}
				for r, row in rows do
					quota[r] = math.floor(wanted * #row / total)
					given += quota[r]
					table.insert(order, r)
				end
				-- Remainder to the rows with the biggest fractional share (ties: the lower row number, so it is stable).
				table.sort(order, function(a, b)
					local fa, fb = wanted * #rows[a] / total % 1, wanted * #rows[b] / total % 1
					if fa ~= fb then return fa > fb end
					return a < b
				end)
				local k = 1
				while given < wanted do
					local r = order[k]
					if quota[r] < #rows[r] then
						quota[r] += 1
						given += 1
					end
					k = k % #order + 1
				end
				for r, row in rows do
					local start = rng.int(1, #row - quota[r] + 1)
					for j = start, start + quota[r] - 1 do
						table.insert(chosen, row[j])
					end
				end
			end
			for _, b in chosen do
				table.insert(out[cfg.name], b)
			end
		end
	end
	return out
end

return BuildingLayout
