--!strict
-- Pure maths for the concentric-square zone layout. No Instances are created here.

local ZONE_CONFIGS = {
	require(script.Parent.Parent.Configs.Zones.DowntownConfig),
	require(script.Parent.Parent.Configs.Zones.SuburbsConfig),
	require(script.Parent.Parent.Configs.Zones.IndustrialConfig),
	require(script.Parent.Parent.Configs.Zones.WastesConfig),
	require(script.Parent.Parent.Configs.Zones.DeadZoneConfig),
}

local WALL_THICKNESS = 30
local WALL_INNER = ZONE_CONFIGS[#ZONE_CONFIGS].outerHalfSize -- the wall's inner face is the Dead Zone's outer edge
local WALL_OUTER = WALL_INNER + WALL_THICKNESS
local GATE_WIDTH = 40 -- opening in the +X wall, centred on z = 0
local ROAD_WIDTH = 24

export type Box = { cx: number, cz: number, sx: number, sz: number }
export type Road = { name: string, kind: string, cx: number, cz: number, sx: number, sz: number }
type XZ = { X: number, Z: number }

local ZoneMap = {
	WALL_INNER = WALL_INNER,
	WALL_OUTER = WALL_OUTER,
	GATE_WIDTH = GATE_WIDTH,
	ROAD_WIDTH = ROAD_WIDTH,
	ZONE_CONFIGS = ZONE_CONFIGS,
}

-- Zone name for a position; "Gate" inside the wall opening; nil outside the map / in solid wall.
function ZoneMap.getZoneAt(position: XZ): string?
	local x, z = position.X, position.Z
	local m = math.max(math.abs(x), math.abs(z))
	for _, cfg in ZONE_CONFIGS do
		if m >= cfg.innerHalfSize and m < cfg.outerHalfSize then
			return cfg.name
		end
	end
	if x >= WALL_INNER and x <= WALL_OUTER and math.abs(z) <= GATE_WIDTH / 2 then
		return "Gate"
	end
	return nil
end

function ZoneMap.getConfig(zone: string)
	for _, cfg in ZONE_CONFIGS do
		if cfg.name == zone then
			return cfg
		end
	end
	return nil
end

-- 1 box for Downtown (solid square), 4 boxes (N, S, W, E strips) for a ring.
function ZoneMap.getRingBoxes(zone: string): { Box }
	local cfg = ZoneMap.getConfig(zone)
	if not cfg then
		return {}
	end
	local o, i = cfg.outerHalfSize, cfg.innerHalfSize
	if i == 0 then
		return { { cx = 0, cz = 0, sx = 2 * o, sz = 2 * o } }
	end
	local t = o - i
	local mid = (o + i) / 2
	return {
		{ cx = 0, cz = -mid, sx = 2 * o, sz = t }, -- north (-Z)
		{ cx = 0, cz = mid, sx = 2 * o, sz = t }, -- south (+Z)
		{ cx = -mid, cz = 0, sx = t, sz = 2 * i }, -- west
		{ cx = mid, cz = 0, sx = t, sz = 2 * i }, -- east
	}
end

-- 4 arterials (centre to wall; +X one runs through the Gate) + a ring road on each zone boundary.
function ZoneMap.getRoadSegments(): { Road }
	local w = ROAD_WIDTH
	local roads: { Road } = {}
	-- Arterials run from -w/2 (overlap at centre) to the wall.
	local gateEnd = WALL_OUTER
	roads[#roads + 1] = { name = "Arterial_Gate", kind = "Arterial", cx = gateEnd / 2, cz = 0, sx = gateEnd, sz = w }
	roads[#roads + 1] = { name = "Arterial_West", kind = "Arterial", cx = -WALL_INNER / 2, cz = 0, sx = WALL_INNER, sz = w }
	roads[#roads + 1] = { name = "Arterial_North", kind = "Arterial", cx = 0, cz = -WALL_INNER / 2, sx = w, sz = WALL_INNER }
	roads[#roads + 1] = { name = "Arterial_South", kind = "Arterial", cx = 0, cz = WALL_INNER / 2, sx = w, sz = WALL_INNER }
	-- Ring roads on each boundary between zones (outer edge of every zone but the last).
	for index = 1, #ZONE_CONFIGS - 1 do
		local h = ZONE_CONFIGS[index].outerHalfSize
		local len = 2 * h + w
		local n = ZONE_CONFIGS[index].name
		roads[#roads + 1] = { name = "Ring_" .. n .. "_N", kind = "Ring", cx = 0, cz = -h, sx = len, sz = w }
		roads[#roads + 1] = { name = "Ring_" .. n .. "_S", kind = "Ring", cx = 0, cz = h, sx = len, sz = w }
		roads[#roads + 1] = { name = "Ring_" .. n .. "_W", kind = "Ring", cx = -h, cz = 0, sx = w, sz = len }
		roads[#roads + 1] = { name = "Ring_" .. n .. "_E", kind = "Ring", cx = h, cz = 0, sx = w, sz = len }
	end
	for _, side in ZoneMap.getSideStreets() do
		roads[#roads + 1] = side
	end
	return roads
end

-- Side streets from each zone's `sideStreets` config (Downtown, Suburbs). They cut the zone into blocks. Each entry is
-- { axis = "x", at, from, to } (a street along z at x = at) or { axis = "z", ... } (along x at z = at). The offsets are
-- chosen so no fixed position (safehouse, vehicle slot, key spot...) stands on one; the specs check it.
-- Names are "Side_<Zone>_<n>", kind "Side". Pure data, same result every call.
function ZoneMap.getSideStreets(): { Road }
	local out: { Road } = {}
	for _, cfg in ZONE_CONFIGS do
		local def = cfg.sideStreets
		if def then
			for n, st in def.streets do
				local mid, len = (st.from + st.to) / 2, st.to - st.from
				local alongZ = st.axis == "x"
				out[#out + 1] = {
					name = ("Side_%s_%d"):format(cfg.name, n),
					kind = "Side",
					cx = if alongZ then st.at else mid,
					cz = if alongZ then mid else st.at,
					sx = if alongZ then def.width else len,
					sz = if alongZ then len else def.width,
				}
			end
		end
	end
	return out
end

return ZoneMap
