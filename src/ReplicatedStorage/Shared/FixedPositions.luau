--!strict
-- Every fixed world position in the configs, in one list, so MapBuilder and the layout spec agree on what is fixed.
-- Pure data gathering, no Roblox globals. Entry: { name, zone, x, z, half, offRoad }.
--   zone    zone the position must lie in (the declared zone of its config); altZone also allowed (barriers on a ring edge)
--   half    half size of what stands there (studs); buildings keep this clear
--   offRoad false for things that are meant to sit on a road (gate barriers and readers on the arterial / ring roads)
local Gates = require(script.Parent.Parent.Configs.Zones.ZoneGatesConfig)
local Houses = require(script.Parent.Parent.Configs.Zones.SafehouseConfig)
local Vehicles = require(script.Parent.Parent.Configs.Vehicles.VehicleSpawnConfig)
local Supers = require(script.Parent.Parent.Configs.Weapons.SuperWeaponSources)
local Tutorial = require(script.Parent.Parent.Configs.Tutorial.TutorialConfig)
local Warden = require(script.Parent.Parent.Configs.Monsters.WardenConfig)
local MapLayout = require(script.Parent.MapLayout)
local ZoneMap = require(script.Parent.ZoneMap)

local FixedPositions = {}

FixedPositions.SPAWN_HALF = 6 -- the 12 x 12 SpawnLocation
FixedPositions.MARKER_HALF = 7 -- the 14 x 14 safehouse marker

export type Entry = { name: string, zone: string, altZone: string?, x: number, z: number, half: number, offRoad: boolean }

function FixedPositions.zoneOf(x: number, z: number): string?
	return ZoneMap.getZoneAt({ X = x, Z = z })
end

function FixedPositions.list(): { Entry }
	local out: { Entry } = {}
	local function add(name: string, zone: string, p: any, half: number, offRoad: boolean?)
		table.insert(out, { name = name, zone = zone, x = p.x, z = p.z, half = half, offRoad = offRoad ~= false })
	end
	local spawn = MapLayout.spawn()
	add("Spawn", "Downtown", spawn, FixedPositions.SPAWN_HALF)
	for _, h in Houses.HOUSES do
		add("Safehouse_" .. h.name, h.zone, h, FixedPositions.MARKER_HALF)
	end
	for zone, z in Vehicles.ZONES do
		for i, s in z.slots do
			add(("VehicleSlot_%s_%d"):format(zone, i), zone, s, 8)
		end
		for i, s in z.fuel.spots do
			add(("Fuel_%s_%d"):format(zone, i), zone, s, 5)
		end
	end
	for id, key in Vehicles.KEYS do
		for i, s in key.spots do
			add(("KeySpot_%s_%d"):format(id, i), key.zone, s, 5)
		end
	end
	for _, g in Gates.GATES do
		-- Barrier and its reader stand on the road that leaves the zone: on purpose.
		add(g.id .. ".barrier", g.from, g.barrier, math.max(g.barrier.sx, g.barrier.sz) / 2, false)
		out[#out].altZone = g.to -- it stands on the ring edge, which getZoneAt gives to the outer zone
		if g.control then
			add(g.id .. ".control", g.from, g.control, 4, g.kind == "Power" or g.kind == "Bridge") -- reader / keypad sit beside the barrier, on the road
		end
		if g.keyPickup then
			add(g.id .. ".keyPickup", g.from, g.keyPickup, 4)
		end
		if g.lever then
			add(g.id .. ".lever", g.from, g.lever, 4)
		end
		for i, n in g.notes or {} do
			add(g.id .. ".note" .. i, g.from, n, 3)
		end
		for i, f in g.fuses or {} do
			add(g.id .. ".fuse" .. i, g.from, f, 3)
		end
	end
	for id, s in Supers.SOURCES do
		add("Super_" .. id, s.zone, s, 6)
	end
	for id, k in Supers.KEYS do
		add("SuperKey_" .. id, k.zone, k, 4)
	end
	for part, spots in Supers.PARTS do
		for i, s in spots do
			add(("Part_%s_%d"):format(part, i), s.zone, s, 4)
		end
	end
	for _, step in Tutorial.STEPS do
		if step.marker then
			add("Tutorial_" .. step.id, "Downtown", step.marker, 4)
		end
	end
	return out
end

-- The Warden arena: a square of half side ARENA_RADIUS centred on the z = 0 axis. It crosses the Gate road on purpose.
function FixedPositions.arena(): { x: number, z: number, hx: number, hz: number }
	return { x = Warden.ARENA_CENTER_X, z = 0, hx = Warden.ARENA_RADIUS, hz = Warden.ARENA_RADIUS }
end

-- Solid boxes (centre + half extents): the wall (gate opening left out) and every gate barrier.
function FixedPositions.solidBoxes(): { { name: string, x: number, z: number, hx: number, hz: number } }
	local inner, outer = ZoneMap.WALL_INNER, ZoneMap.WALL_OUTER
	local mid, half = (inner + outer) / 2, ZoneMap.GATE_WIDTH / 2
	local thick = (outer - inner) / 2
	local boxes = {
		{ name = "Wall_North", x = 0, z = -mid, hx = outer, hz = thick },
		{ name = "Wall_South", x = 0, z = mid, hx = outer, hz = thick },
		{ name = "Wall_West", x = -mid, z = 0, hx = thick, hz = inner },
		{ name = "Wall_East_A", x = mid, z = -(half + (inner - half) / 2), hx = thick, hz = (inner - half) / 2 },
		{ name = "Wall_East_B", x = mid, z = half + (inner - half) / 2, hx = thick, hz = (inner - half) / 2 },
	}
	for _, g in Gates.GATES do
		table.insert(boxes, { name = g.id .. ".barrier", x = g.barrier.x, z = g.barrier.z, hx = g.barrier.sx / 2, hz = g.barrier.sz / 2 })
	end
	return boxes
end

-- Rectangles buildings must stay off: every fixed position, the arena and the barriers.
function FixedPositions.avoidRects(): { { x: number, z: number, hx: number, hz: number } }
	local rects = {}
	for _, e in FixedPositions.list() do
		table.insert(rects, { x = e.x, z = e.z, hx = e.half + 2, hz = e.half + 2 })
	end
	for _, h in Houses.HOUSES do -- the whole sanctuary (monster-free radius) stays free of buildings too
		table.insert(rects, { x = h.x, z = h.z, hx = h.radius, hz = h.radius })
	end
	local a = FixedPositions.arena()
	table.insert(rects, { x = a.x, z = a.z, hx = a.hx + 2, hz = a.hz + 2 })
	for _, b in FixedPositions.solidBoxes() do
		table.insert(rects, { x = b.x, z = b.z, hx = b.hx + 2, hz = b.hz + 2 })
	end
	return rects
end

return FixedPositions
