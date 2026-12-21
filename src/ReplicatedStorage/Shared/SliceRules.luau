--!strict
-- Pure rules for the vertical slice (Downtown + Suburbs). No Roblox globals, no requires.
-- The config table (VerticalSliceConfig) is passed in by the caller, so tests can use any config.
-- When cfg.ENABLED is not true, every function passes its input through unchanged (isXAllowed = true, isGateOpenable = true).

local SliceRules = {}

local function enabled(cfg: any): boolean
	return type(cfg) == "table" and cfg.ENABLED == true
end

local function inList(list: any, value: any): boolean
	if type(list) ~= "table" or type(value) ~= "string" then
		return false
	end
	for _, v in list do
		if v == value then
			return true
		end
	end
	return false
end

-- Id of a list entry: a string, or a table with an `id` field.
local function entryId(entry: any): any
	if type(entry) == "table" then
		return entry.id
	end
	return entry
end

local function filterList(list: any, cfg: any, allowed: { any }): any
	if not enabled(cfg) or type(list) ~= "table" then
		return list
	end
	local out = {}
	for _, entry in list do
		if inList(allowed, entryId(entry)) then
			table.insert(out, entry)
		end
	end
	return out
end

function SliceRules.isEnabled(cfg: any): boolean
	return enabled(cfg)
end

function SliceRules.isZoneAllowed(cfg: any, zone: any): boolean
	if not enabled(cfg) then
		return true
	end
	return inList(cfg.ZONES, zone)
end

function SliceRules.isWeaponAllowed(cfg: any, weaponId: any): boolean
	if not enabled(cfg) then
		return true
	end
	return inList(cfg.GUNS, weaponId) or inList(cfg.MELEE, weaponId)
end

function SliceRules.isMonsterAllowed(cfg: any, monsterId: any): boolean
	if not enabled(cfg) then
		return true
	end
	return inList(cfg.MONSTERS, monsterId)
end

function SliceRules.isVehicleAllowed(cfg: any, kind: any): boolean
	if not enabled(cfg) then
		return true
	end
	return inList(cfg.VEHICLES, kind)
end

-- Zone names, in order. Disabled: same list back.
function SliceRules.filterZones(cfg: any, zones: any): any
	return filterList(zones, cfg, if enabled(cfg) then cfg.ZONES else {})
end

-- Zone config entries (ZoneMap.ZONE_CONFIGS, keyed by `name`). Disabled: same list back.
function SliceRules.filterZoneConfigs(cfg: any, list: any): any
	if not enabled(cfg) or type(list) ~= "table" then
		return list
	end
	local out = {}
	for _, z in list do
		if type(z) == "table" and inList(cfg.ZONES, z.name) then
			table.insert(out, z)
		end
	end
	return out
end

-- Outer half-size of the largest allowed zone (map is built out to here). Nil when disabled or nothing is allowed.
function SliceRules.extent(cfg: any, zoneConfigs: any): number?
	if not enabled(cfg) then
		return nil
	end
	local best: number? = nil
	for _, z in SliceRules.filterZoneConfigs(cfg, zoneConfigs) do
		if type(z.outerHalfSize) == "number" and (best == nil or z.outerHalfSize > best) then
			best = z.outerHalfSize
		end
	end
	return best
end

-- Roads ({cx, cz, sx, sz, ...}) clipped to the square [-extent - pad, extent + pad]; roads fully outside are dropped.
-- Returns new tables (input untouched). Disabled: same list back.
function SliceRules.clipRoads(cfg: any, roads: any, zoneConfigs: any, pad: number?): any
	if not enabled(cfg) or type(roads) ~= "table" then
		return roads
	end
	local e = SliceRules.extent(cfg, zoneConfigs)
	if e == nil then
		return {}
	end
	local lim = e + (pad or 0)
	local out = {}
	for _, r in roads do
		local x0, x1 = math.max(r.cx - r.sx / 2, -lim), math.min(r.cx + r.sx / 2, lim)
		local z0, z1 = math.max(r.cz - r.sz / 2, -lim), math.min(r.cz + r.sz / 2, lim)
		if x1 > x0 and z1 > z0 then
			local c = table.clone(r)
			c.cx, c.cz, c.sx, c.sz = (x0 + x1) / 2, (z0 + z1) / 2, x1 - x0, z1 - z0
			table.insert(out, c)
		end
	end
	return out
end

-- Outer wall, escape Gate and Warden arena only exist in the full game.
function SliceRules.buildsOuterWorld(cfg: any): boolean
	return not enabled(cfg)
end

-- Weapon ids (strings) or entries with an `id`. Keeps the allowed guns and melee.
function SliceRules.filterWeapons(cfg: any, list: any): any
	if not enabled(cfg) then
		return list
	end
	local allowed = table.clone(cfg.GUNS)
	for _, m in cfg.MELEE do
		table.insert(allowed, m)
	end
	return filterList(list, cfg, allowed)
end

-- Monster ids or spawn entries with an `id` (SpawnConfig zone `monsters`).
function SliceRules.filterMonsters(cfg: any, list: any): any
	return filterList(list, cfg, if enabled(cfg) then cfg.MONSTERS else {})
end

-- Map { [kind] = weight } (VehicleSpawnConfig zone `weights`). Returns a new map with only allowed kinds.
function SliceRules.filterVehicleWeights(cfg: any, weights: any): any
	if not enabled(cfg) or type(weights) ~= "table" then
		return weights
	end
	local out: { [string]: number } = {}
	for kind, w in weights do
		if inList(cfg.VEHICLES, kind) then
			out[kind] = w
		end
	end
	return out
end

-- Whether a gate may be opened. Everything not listed stays sealed while the slice is on.
function SliceRules.isGateOpenable(cfg: any, gateId: any): boolean
	if not enabled(cfg) then
		return true
	end
	return inList(cfg.OPEN_GATES, gateId)
end

-- Message shown at the edge of the slice (a sealed gate or the last allowed zone). Nil when the slice is off.
function SliceRules.endOfSliceMessage(cfg: any): string?
	if not enabled(cfg) then
		return nil
	end
	local m = cfg.END_OF_SLICE_MESSAGE
	if type(m) == "string" and m ~= "" then
		return m
	end
	return "This part of the city is sealed in the vertical slice."
end

return SliceRules
