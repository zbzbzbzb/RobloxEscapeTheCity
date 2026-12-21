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

return MapArtRules
