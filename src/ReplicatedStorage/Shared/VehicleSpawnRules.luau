--!strict
-- Pure vehicle spawn rules: config validation, weighted kind roll, cap, abandonment, keys, refuelling. No Roblox APIs.
local Config = require("../Configs/Vehicles/VehicleSpawnConfig")
local BikeConfig = require("../Configs/Vehicles/BikeConfig")
local CarConfig = require("../Configs/Vehicles/CarConfig")
local DowntownConfig = require("../Configs/Zones/DowntownConfig")
local SuburbsConfig = require("../Configs/Zones/SuburbsConfig")
local IndustrialConfig = require("../Configs/Zones/IndustrialConfig")
local WastesConfig = require("../Configs/Zones/WastesConfig")
local DeadZoneConfig = require("../Configs/Zones/DeadZoneConfig")

local Rules = {}

local ZONE_BOUNDS: { [string]: any } = {}
for _, z in { DowntownConfig, SuburbsConfig, IndustrialConfig, WastesConfig, DeadZoneConfig } do
	ZONE_BOUNDS[z.name] = z
end

local function num(v: any): boolean
	return type(v) == "number" and v == v and v > -math.huge and v < math.huge
end

local function knownKind(kind: string): boolean
	return BikeConfig[kind] ~= nil and type(BikeConfig[kind]) == "table" and BikeConfig[kind].seats ~= nil
		or CarConfig[kind] ~= nil and type(CarConfig[kind]) == "table" and CarConfig[kind].seats ~= nil
end

local function inZone(zone: string, x: any, z: any): boolean
	local b = ZONE_BOUNDS[zone]
	if b == nil or not num(x) or not num(z) then
		return false
	end
	local m = math.max(math.abs(x), math.abs(z))
	return m >= b.innerHalfSize and m < b.outerHalfSize
end

-- Sorted kind names so rolls do not depend on table iteration order.
local function sortedKinds(weights: { [string]: number }): { string }
	local kinds = {}
	for k in weights do
		table.insert(kinds, k)
	end
	table.sort(kinds)
	return kinds
end

-- Average KIND_TIER of a zone's weights (used by the spec to prove outer zones are better).
function Rules.averageTier(config: any, zone: string): number?
	local z = config.ZONES[zone]
	if z == nil then
		return nil
	end
	local total, sum = 0, 0
	for kind, w in z.weights do
		total += w
		sum += w * (config.KIND_TIER[kind] or 0)
	end
	if total <= 0 then
		return nil
	end
	return sum / total
end

-- Returns a list of problems (empty = valid).
function Rules.validate(config: any): { string }
	local errs: { string } = {}
	local function bad(msg: string)
		table.insert(errs, msg)
	end
	if type(config) ~= "table" then
		return { "config is not a table" }
	end
	if not num(config.MAX_VEHICLES_PER_SERVER) or config.MAX_VEHICLES_PER_SERVER < 1 or config.MAX_VEHICLES_PER_SERVER % 1 ~= 0 then
		bad("MAX_VEHICLES_PER_SERVER must be a positive integer")
	end
	for _, f in { "ABANDON_SECONDS", "ABANDON_MIN_PLAYER_DIST", "RESPAWN_CHECK_INTERVAL", "RESPAWN_DELAY" } do
		if not num(config[f]) or config[f] <= 0 then
			bad(f .. " must be a positive number")
		end
	end
	local fs = config.FUEL_START_FRACTION
	if type(fs) ~= "table" or not num(fs.min) or not num(fs.max) or fs.min < 0 or fs.max > 1 or fs.min > fs.max then
		bad("FUEL_START_FRACTION must satisfy 0 <= min <= max <= 1")
	end
	if type(config.ZONES) ~= "table" or type(config.ZONE_ORDER) ~= "table" or type(config.KEYS) ~= "table" or type(config.KIND_TIER) ~= "table" then
		bad("ZONES, ZONE_ORDER, KEYS and KIND_TIER must be tables")
		return errs
	end
	if config.ZONES.Gate ~= nil then
		bad("the Gate must not have a vehicle table")
	end
	local totalSlots = 0
	local prevLocked = -1
	for _, zone in config.ZONE_ORDER do
		local z = config.ZONES[zone]
		if ZONE_BOUNDS[zone] == nil then
			bad("unknown zone " .. tostring(zone))
		elseif type(z) ~= "table" then
			bad(zone .. ": missing zone table")
		else
			local wsum = 0
			for kind, w in z.weights or {} do
				if not knownKind(kind) then
					bad(zone .. ": unknown vehicle kind " .. tostring(kind))
				end
				if config.KIND_TIER[kind] == nil then
					bad(zone .. ": kind without KIND_TIER " .. tostring(kind))
				end
				if not num(w) or w <= 0 then
					bad(zone .. ": weight for " .. tostring(kind) .. " must be > 0")
				else
					wsum += w
				end
			end
			if wsum <= 0 then
				bad(zone .. ": weights are empty")
			end
			if not num(z.lockedFraction) or z.lockedFraction < 0 or z.lockedFraction > 1 then
				bad(zone .. ": lockedFraction must be in [0,1]")
			elseif z.lockedFraction < prevLocked then
				bad(zone .. ": lockedFraction must not drop going outwards")
			else
				prevLocked = z.lockedFraction
			end
			if type(z.slots) ~= "table" or #z.slots == 0 then
				bad(zone .. ": needs at least one slot")
			else
				totalSlots += #z.slots
				for i, s in z.slots do
					if not inZone(zone, s.x, s.z) then
						bad(("%s: slot %d is outside the zone"):format(zone, i))
					end
				end
			end
			if (z.lockedFraction or 0) > 0 then
				if type(z.keyIds) ~= "table" or #z.keyIds == 0 then
					bad(zone .. ": locked vehicles need keyIds")
				end
			end
			for _, id in z.keyIds or {} do
				local k = config.KEYS[id]
				if type(k) ~= "table" then
					bad(zone .. ": keyId " .. tostring(id) .. " is not defined in KEYS")
				elseif k.zone ~= zone then
					bad("key " .. tostring(id) .. " is not in zone " .. zone)
				end
			end
			local fuel = z.fuel
			if type(fuel) ~= "table" or not num(fuel.amount) or fuel.amount <= 0 or type(fuel.spots) ~= "table" or #fuel.spots == 0 then
				bad(zone .. ": fuel needs amount > 0 and spots")
			else
				for i, s in fuel.spots do
					if not inZone(zone, s.x, s.z) then
						bad(("%s: fuel spot %d is outside the zone"):format(zone, i))
					end
				end
			end
		end
	end
	if num(config.MAX_VEHICLES_PER_SERVER) and totalSlots < 1 then
		bad("no slots at all")
	end
	for id, k in config.KEYS do
		if type(id) ~= "string" or id == "" or id:sub(1, 4) == "Key_" then
			bad("key id must be a non-empty name without the Key_ prefix: " .. tostring(id))
		end
		if type(k) ~= "table" or type(k.spots) ~= "table" or #k.spots == 0 then
			bad("key " .. tostring(id) .. " needs spots")
		else
			if not num(k.copies) or k.copies < 1 or k.copies > #k.spots then
				bad("key " .. tostring(id) .. ": copies must be 1..#spots")
			end
			for i, s in k.spots do
				if s.place ~= "House" and s.place ~= "Garage" then
					bad(("key %s spot %d: place must be House or Garage"):format(tostring(id), i))
				end
				if not inZone(k.zone, s.x, s.z) then
					bad(("key %s spot %d is outside zone %s"):format(tostring(id), i, tostring(k.zone)))
				end
			end
		end
	end
	return errs
end

function Rules.validateAll(): { string }
	return Rules.validate(Config)
end

-- Weighted pick of a vehicle kind for a zone. rand01 in [0,1). nil for zones with no table (Gate, unknown).
function Rules.rollKind(zone: string, rand01: number): string?
	local z = Config.ZONES[zone]
	if z == nil or not num(rand01) then
		return nil
	end
	local kinds = sortedKinds(z.weights)
	local total = 0
	for _, k in kinds do
		total += z.weights[k]
	end
	if total <= 0 then
		return nil
	end
	local r = math.clamp(rand01, 0, 0.999999999) * total
	local acc = 0
	for _, k in kinds do
		acc += z.weights[k]
		if r < acc then
			return k
		end
	end
	return kinds[#kinds]
end

-- True when one more vehicle fits under the server cap. Bad input never allows a spawn.
function Rules.canSpawn(activeCount: number, cap: number): boolean
	if not num(activeCount) or not num(cap) then
		return false
	end
	return activeCount < cap
end

-- Empty for ABANDON_SECONDS and no player within ABANDON_MIN_PLAYER_DIST (nil distance = no players at all).
function Rules.isAbandoned(emptySince: number?, now: number, nearestPlayerDist: number?): boolean
	if emptySince == nil or not num(emptySince) or not num(now) then
		return false
	end
	if now - emptySince < Config.ABANDON_SECONDS then
		return false
	end
	if nearestPlayerDist ~= nil and (not num(nearestPlayerDist) or nearestPlayerDist < Config.ABANDON_MIN_PLAYER_DIST) then
		return false
	end
	return true
end

-- A spawn entry is locked when it carries a RequiredKey id.
function Rules.needsKey(spawnEntry: any): boolean
	return type(spawnEntry) == "table" and type(spawnEntry.RequiredKey) == "string" and spawnEntry.RequiredKey ~= ""
end

-- attrs = the player's attributes as a table; keyId is the bare id (attribute is Key_<keyId>).
function Rules.hasKey(attrs: any, keyId: string?): boolean
	if type(attrs) ~= "table" or type(keyId) ~= "string" or keyId == "" then
		return false
	end
	return attrs["Key_" .. keyId] == true
end

-- Key gate for one seat. Driver: needs the key. Passenger: needs the key OR a keyed party member already
-- aboard (`keyedPartyAboard`). A solo player without the key is always refused.
function Rules.canRide(attrs: any, keyId: string?, isDriver: boolean, keyedPartyAboard: boolean): boolean
	if type(keyId) ~= "string" or keyId == "" then
		return true
	end
	if Rules.hasKey(attrs, keyId) then
		return true
	end
	return isDriver == false and keyedPartyAboard == true
end

-- New fuel after adding `amount`, clamped to [0, tankSize]. Bad amount adds nothing.
function Rules.refuel(fuel: number, amount: number, tankSize: number): number
	if not num(tankSize) or tankSize <= 0 then
		return 0
	end
	local f = if num(fuel) then fuel else 0
	local a = if num(amount) and amount > 0 then amount else 0
	return math.clamp(f + a, 0, tankSize)
end

return Rules
