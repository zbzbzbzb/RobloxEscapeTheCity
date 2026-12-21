--!strict
-- Fixed positions worked out from the zone sizes (ZoneMap), so the map can be resized by editing the zone configs only.
-- Pure maths, no Roblox globals. A point is placed in a zone's ring by a sign (+1/-1) and a fraction (0..1) per axis:
-- coordinate = sign * (innerHalfSize + fraction * ringWidth). Both axes use the ring's width, so the point always lies in
-- that zone's corner area: clear of the arterial roads (x = 0 / z = 0) and of the ring roads on the zone edges.
local ZoneMap = require(script.Parent.ZoneMap)

local MapLayout = {}

MapLayout.SAFEHOUSE_Z = -60 -- studs from the +X axis; safehouses sit mid-ring in x (player-sized offset, not scaled)
MapLayout.SPAWN_FRACTION = 0.25 -- Downtown spawn: this fraction of the Downtown half size on both axes

local function config(zone: string): any
	for _, cfg in ZoneMap.ZONE_CONFIGS do
		if cfg.name == zone then
			return cfg
		end
	end
	error("MapLayout: unknown zone " .. tostring(zone))
end

function MapLayout.inner(zone: string): number
	return config(zone).innerHalfSize
end

function MapLayout.outer(zone: string): number
	return config(zone).outerHalfSize
end

-- Middle of the ring along an axis (distance from the centre).
function MapLayout.mid(zone: string): number
	local cfg = config(zone)
	return (cfg.innerHalfSize + cfg.outerHalfSize) / 2
end

-- One coordinate: sign * (inner + fraction * ring width).
function MapLayout.coord(zone: string, sign: number, fraction: number): number
	local cfg = config(zone)
	return sign * (cfg.innerHalfSize + fraction * (cfg.outerHalfSize - cfg.innerHalfSize))
end

-- Where the player first appears (Downtown, clear of the arterial roads).
function MapLayout.spawn(): { x: number, z: number }
	local v = MapLayout.coord("Downtown", 1, MapLayout.SPAWN_FRACTION)
	return { x = v, z = v }
end

-- Safehouse / checkpoint marker of a zone. Dead Zone: west side, so it never overlaps the Warden arena by the gate.
function MapLayout.safehouse(zone: string): { x: number, z: number }
	local side = if zone == "DeadZone" then -1 else 1
	return { x = side * MapLayout.mid(zone), z = MapLayout.SAFEHOUSE_Z }
end

-- Barrier spot on the axis road leaving a zone: outer edge of the zone, `side` = -1 / +1 on the z axis.
function MapLayout.exitZ(zone: string, side: number): number
	return side * MapLayout.outer(zone)
end

return MapLayout
