--!strict
-- Pure entry point for enterable-building layouts (no Roblox globals). One call picks the buildings for a seed and
-- returns, per building, everything the map needs as plain data:
--   walls (with the doorway gap, window openings and glass), ceiling, interior walls (partitions), furniture, lamps
--   -> entry.built.parts, grouped by part.group ("Floor", "Wall", "Ceiling", "Partition", "Furniture", "Lamp", ...)
--   rooms, furniture rects, indoor loot points (floor or furniture top, never in a wall) -> entry.built.*
--   walkable grid                                                      -> entry.grid
--   part estimate                                                      -> entry.partEstimate, result.estimate[zone]
--
-- Selection (InteriorPlan): the seed picks about FRACTION of the Downtown and Suburbs buildings; exactly one
-- PoliceStation is forced onto the building nearest the ZoneGatesConfig keyPickup coord; each VehicleSpawnConfig key
-- spot (Garage / House) SNAPS to the nearest free building, which gets the matching type (the building is chosen,
-- the config coord is not moved; it stays only as the fallback when no building fits).
--
-- Doorway: 6 wide x 9 tall (InteriorsConfig.DOOR). Largest Downtown/Suburbs monster (Brute) is 3.5 x 7.5 studs and the
-- pathfinding agent is radius 2, height 5, so 6 x 9 leaves clearance on both sides and above the head.
-- Deterministic: only the seed and the building list feed the result; no os.time, no math.random.
local Plan = require(script.Parent.InteriorPlan)
local Config = require(script.Parent.Parent.Configs.Zones.InteriorsConfig)

local InteriorLayout = {}

InteriorLayout.CELL = 2 -- studs per grid cell
InteriorLayout.AGENT = { radius = 2, height = 5 } -- same agent as MonsterAiConfig.PATH_AGENT

-- Walkable grid over a building's footprint (world axis-aligned). grid.cells[j][i] is true when an agent of
-- AGENT.radius centred in the cell clears every collidable part reaching into the agent's height band.
function InteriorLayout.walkGrid(built: any, building: any): any
	local cell = InteriorLayout.CELL
	local a = InteriorLayout.AGENT
	local obstacles = {}
	for _, p in built.parts do
		if p.canCollide then
			local y0, y1 = p.position[2] - p.size[2] / 2, p.position[2] + p.size[2] / 2
			if y0 < a.height and y1 > 0.5 then
				table.insert(obstacles, {
					x0 = p.position[1] - p.size[1] / 2, x1 = p.position[1] + p.size[1] / 2,
					z0 = p.position[3] - p.size[3] / 2, z1 = p.position[3] + p.size[3] / 2,
				})
			end
		end
	end
	local nx, nz = math.ceil(building.sx / cell), math.ceil(building.sz / cell)
	local x0, z0 = building.x - building.sx / 2, building.z - building.sz / 2
	local cells = {}
	for j = 1, nz do
		local row = {}
		for i = 1, nx do
			local cx, cz = x0 + (i - 0.5) * cell, z0 + (j - 0.5) * cell
			local free = true
			for _, o in obstacles do
				if cx > o.x0 - a.radius and cx < o.x1 + a.radius and cz > o.z0 - a.radius and cz < o.z1 + a.radius then
					free = false
					break
				end
			end
			row[i] = free
		end
		cells[j] = row
	end
	return { cell = cell, x0 = x0, z0 = z0, nx = nx, nz = nz, cells = cells }
end

-- Part count of a built interior, by group, plus the total.
function InteriorLayout.estimateParts(built: any): { [string]: number }
	local byGroup: { [string]: number } = { total = 0 }
	for _, p in built.parts do
		byGroup[p.group] = (byGroup[p.group] or 0) + 1
		byGroup.total += 1
	end
	return byGroup
end

-- opts: { seed, buildings = { [zone] = { building } }, keySpots = VehicleSpawnConfig.KEYS, gates = ZoneGatesConfig.GATES }
-- Returns the InteriorPlan result (zones, counts, keySpots, keycard) with entry.grid and entry.partEstimate added,
-- and result.estimate[zone] = total interior parts.
function InteriorLayout.generate(opts: any): any
	local result = Plan.generate(opts)
	result.estimate = {}
	for zone, entries in result.zones do
		local total = 0
		for _, e in entries do
			e.grid = InteriorLayout.walkGrid(e.built, e.building)
			e.partEstimate = InteriorLayout.estimateParts(e.built)
			total += e.partEstimate.total
		end
		result.estimate[zone] = total
	end
	return result
end

InteriorLayout.DOOR = Config.DOOR

return InteriorLayout
