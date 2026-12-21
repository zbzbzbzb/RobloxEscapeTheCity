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

-- zoneConfigs: ZoneMap.ZONE_CONFIGS entries to fill; counts[zone] = wanted buildings.
-- Returns { [zone] = { {x, z, sx, sy, sz} } }. Attempts per zone are capped at wanted * 30, as before.
function BuildingLayout.place(zoneConfigs: { any }, roads: { ZoneMap.Road }, counts: { [string]: number }, rng: Rng, avoid: { Rect }?): { [string]: { any } }
	local out: { [string]: { any } } = {}
	local avoidList = avoid or {}
	for _, cfg in zoneConfigs do
		local boxes = ZoneMap.getRingBoxes(cfg.name)
		local wanted = counts[cfg.name] or 0
		local placed, attempts = 0, 0
		out[cfg.name] = {}
		while placed < wanted and attempts < wanted * 30 do
			attempts += 1
			local box = boxes[rng.int(1, #boxes)]
			local sx, sz = rng.int(16, 50), rng.int(16, 50)
			local height = rng.int(12, 60)
			local x = box.cx + rng.num(-1, 1) * math.max(box.sx / 2 - sx / 2 - BuildingLayout.EDGE_INSET, 0)
			local z = box.cz + rng.num(-1, 1) * math.max(box.sz / 2 - sz / 2 - BuildingLayout.EDGE_INSET, 0)
			if not BuildingLayout.nearRoad(x, z, sx / 2, sz / 2, roads) and not BuildingLayout.overlapsRect(x, z, sx / 2 + 1, sz / 2 + 1, avoidList) then
				placed += 1
				table.insert(out[cfg.name], { x = x, z = z, sx = sx, sy = height, sz = sz })
			end
		end
	end
	return out
end

return BuildingLayout
