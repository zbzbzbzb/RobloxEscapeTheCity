--!strict
-- Pure safehouse rules: no Roblox globals. Used by MonsterSpawnerService (spawn refusal), MonsterAiService
-- (no attacks on, and no entry into, a safehouse), HealthService (respawn point), SafehouseService (unlock, stash, trader).
-- Positions are plain x/z numbers. Unlocked safehouses are stored as a comma-separated string (a Player attribute).
local DefaultConfig = require("../Configs/Zones/SafehouseConfig")
local InventoryRules = require("./InventoryRules")

local SafehouseRules = {}
SafehouseRules.CONFIG = DefaultConfig
SafehouseRules.FALLBACK = "DowntownSpawn"

local function cfg(config: any): any
	return config or DefaultConfig
end

local function isNum(n: any): boolean
	return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

local function dist(house: any, x: number, z: number): number
	local dx, dz = x - house.x, z - house.z
	return math.sqrt(dx * dx + dz * dz)
end

-- Returns a list of error strings (empty = ok). zoneConfigs (optional) lets the caller check each house is inside its zone.
function SafehouseRules.validate(config: any, zoneConfigs: { any }?): { string }
	local c = cfg(config)
	local errors: { string } = {}
	local expected = { "Downtown", "Suburbs", "Industrial", "Wastes", "DeadZone" }
	if type(c.HOUSES) ~= "table" or #c.HOUSES ~= #expected then
		table.insert(errors, "need exactly " .. #expected .. " safehouses")
		return errors
	end
	for _, k in { "UNLOCK_RADIUS", "INTERACT_RANGE", "RATE_SECONDS", "STASH_SLOTS", "SPAWN_MARGIN" } do
		if not isNum(c[k]) or c[k] < 0 then
			table.insert(errors, k .. " must be a number >= 0")
		end
	end
	local seen: { [string]: boolean } = {}
	for i, h in c.HOUSES do
		local tag = "house " .. i
		if h.name ~= expected[i] then
			table.insert(errors, tag .. ": expected " .. expected[i] .. " got " .. tostring(h.name))
		end
		if seen[tostring(h.name)] then
			table.insert(errors, tag .. ": duplicate name")
		end
		seen[tostring(h.name)] = true
		if h.zone ~= h.name then
			table.insert(errors, tag .. ": zone must equal name")
		end
		if h.checkpoint ~= "Checkpoint_" .. tostring(h.zone) then
			table.insert(errors, tag .. ": checkpoint must be Checkpoint_<Zone>")
		end
		if not isNum(h.x) or not isNum(h.z) or not isNum(h.radius) or h.radius <= 0 then
			table.insert(errors, tag .. ": bad x/z/radius")
		elseif c.UNLOCK_RADIUS > h.radius then
			table.insert(errors, tag .. ": UNLOCK_RADIUS must fit inside the safehouse radius")
		end
		if h.trader ~= nil then
			if type(h.trader.offers) ~= "table" or #h.trader.offers == 0 then
				table.insert(errors, tag .. ": trader needs offers")
			else
				for j, o in h.trader.offers do
					local okOffer = type(o) == "table" and type(o.give) == "table" and type(o.cost) == "table"
					if not okOffer or type(o.give.id) ~= "string" or type(o.cost.id) ~= "string" then
						table.insert(errors, tag .. " offer " .. j .. ": bad give/cost")
					elseif not (isNum(o.give.qty) and o.give.qty >= 1 and isNum(o.cost.qty) and o.cost.qty >= 1) then
						table.insert(errors, tag .. " offer " .. j .. ": qty must be >= 1")
					elseif o.give.id == o.cost.id then
						table.insert(errors, tag .. " offer " .. j .. ": give and cost are the same item")
					end
				end
			end
		end
		if zoneConfigs and isNum(h.x) and isNum(h.z) and isNum(h.radius) then
			local zc
			for _, z in zoneConfigs do
				if z.name == h.zone then
					zc = z
				end
			end
			if not zc then
				table.insert(errors, tag .. ": unknown zone")
			else
				local lo, hi = math.max(math.abs(h.x), math.abs(h.z)) - h.radius, math.max(math.abs(h.x), math.abs(h.z)) + h.radius
				if lo < zc.innerHalfSize - 0.001 and zc.innerHalfSize > 0 or hi > zc.outerHalfSize then
					table.insert(errors, tag .. ": radius leaves its zone")
				end
			end
		end
	end
	-- safehouses must not overlap
	for i = 1, #c.HOUSES do
		for j = i + 1, #c.HOUSES do
			local a, b = c.HOUSES[i], c.HOUSES[j]
			if isNum(a.x) and isNum(b.x) and dist(a, b.x, b.z) < a.radius + b.radius then
				table.insert(errors, "houses " .. i .. " and " .. j .. " overlap")
			end
		end
	end
	return errors
end

function SafehouseRules.houseByName(name: any, config: any?): any?
	for _, h in cfg(config).HOUSES do
		if h.name == name or h.checkpoint == name then
			return h
		end
	end
	return nil
end

-- The safehouse whose radius (+ extra studs) contains x/z, else nil. Bad input is never inside.
function SafehouseRules.houseAt(x: any, z: any, extra: number?, config: any?): any?
	if not isNum(x) or not isNum(z) then
		return nil
	end
	for _, h in cfg(config).HOUSES do
		if dist(h, x, z) <= h.radius + (extra or 0) then
			return h
		end
	end
	return nil
end

-- Spawner: true when a spawn point must be refused (inside radius + SPAWN_MARGIN).
function SafehouseRules.blocksSpawn(x: any, z: any, config: any?): boolean
	return SafehouseRules.houseAt(x, z, cfg(config).SPAWN_MARGIN, config) ~= nil
end

-- Spawner: keeps only points ({x=,z=} or Vector3-like with X/Z via the getter) that are not blocked.
function SafehouseRules.filterSpawnPoints(points: { any }, getXZ: (any) -> (number, number), config: any?): { any }
	local out = {}
	for _, p in points do
		local x, z = getXZ(p)
		if not SafehouseRules.blocksSpawn(x, z, config) then
			table.insert(out, p)
		end
	end
	return out
end

-- AI: true when a player at x/z may not be targeted or attacked.
function SafehouseRules.protects(x: any, z: any, config: any?): boolean
	return SafehouseRules.houseAt(x, z, 0, config) ~= nil
end

-- AI: true when ACID (or any delayed area damage) centred at landing x/z may hurt a player at x/z with the given radius.
-- Checked when the damage is applied, so a player who stepped into a safehouse after being targeted is safe.
function SafehouseRules.areaDamageAllowed(px: any, pz: any, lx: any, lz: any, radius: any, config: any?): boolean
	if not (isNum(px) and isNum(pz) and isNum(lx) and isNum(lz) and isNum(radius)) then
		return false
	end
	if SafehouseRules.protects(px, pz, config) then
		return false
	end
	local dx, dz = px - lx, pz - lz
	return math.sqrt(dx * dx + dz * dz) <= radius
end

-- AI: if a monster stands inside a safehouse, returns the nearest x/z just outside (radius + 1), else nil.
function SafehouseRules.pushOut(x: any, z: any, config: any?): (number?, number?)
	local h = SafehouseRules.houseAt(x, z, 0, config)
	if not h then
		return nil, nil
	end
	local dx, dz = (x :: number) - h.x, (z :: number) - h.z
	local d = math.sqrt(dx * dx + dz * dz)
	if d < 0.001 then
		dx, dz, d = 1, 0, 1
	end
	local r = h.radius + 1
	return h.x + dx / d * r, h.z + dz / d * r
end

-- Unlock: the safehouse a player at x/z has reached (within UNLOCK_RADIUS of the marker), else nil.
function SafehouseRules.reached(x: any, z: any, config: any?): any?
	if not isNum(x) or not isNum(z) then
		return nil
	end
	for _, h in cfg(config).HOUSES do
		if dist(h, x, z) <= cfg(config).UNLOCK_RADIUS then
			return h
		end
	end
	return nil
end

-- ===== unlocked list (attribute string) =====
function SafehouseRules.parse(s: any, config: any?): { string }
	local list: { string } = {}
	if type(s) ~= "string" then
		return list
	end
	local seen: { [string]: boolean } = {}
	for part in string.gmatch(s, "[^,]+") do
		if SafehouseRules.houseByName(part, config) and not seen[part] then
			seen[part] = true
			table.insert(list, part)
		end
	end
	return list
end

function SafehouseRules.serialize(list: { string }): string
	return table.concat(list, ",")
end

-- Returns (newList, isNew). Unlocking keeps order; an already unlocked house is not added twice. Input is not mutated.
function SafehouseRules.unlock(list: { string }, name: string, config: any?): ({ string }, boolean)
	local out = table.clone(list)
	local h = SafehouseRules.houseByName(name, config)
	if not h then
		return out, false
	end
	for _, n in out do
		if n == h.name then
			return out, false
		end
	end
	table.insert(out, h.name)
	return out, true
end

function SafehouseRules.isUnlocked(list: { string }, name: any): boolean
	return table.find(list, name) ~= nil
end

-- Respawn: returns the checkpoint marker name to respawn at, or "DowntownSpawn".
-- Uses `last` (the player's LastCheckpoint) when that safehouse is unlocked, else the most recently unlocked one,
-- else the fallback. A LastCheckpoint that was never unlocked is ignored.
function SafehouseRules.respawnName(unlockedList: { string }, last: any, config: any?): string
	local lastHouse = SafehouseRules.houseByName(last, config)
	if lastHouse and SafehouseRules.isUnlocked(unlockedList, lastHouse.name) then
		return lastHouse.checkpoint
	end
	local newest = unlockedList[#unlockedList]
	local h = if newest then SafehouseRules.houseByName(newest, config) else nil
	return if h then h.checkpoint else SafehouseRules.FALLBACK
end

-- ===== requests =====
function SafehouseRules.rateOk(last: number?, now: number, config: any?): boolean
	return last == nil or now - last >= cfg(config).RATE_SECONDS
end

-- Server check for stash / trader requests: the player must be near a safehouse that is unlocked for them.
-- Returns (house, nil) or (nil, reason).
function SafehouseRules.canUse(unlockedList: { string }, x: any, z: any, config: any?): (any?, string?)
	if not isNum(x) or not isNum(z) then
		return nil, "bad position"
	end
	local h = SafehouseRules.houseAt(x, z, cfg(config).INTERACT_RANGE, config)
	if not h then
		return nil, "not in a safehouse"
	end
	if not SafehouseRules.isUnlocked(unlockedList, h.name) then
		return nil, "locked"
	end
	return h, nil
end

function SafehouseRules.isCount(n: any): boolean
	return type(n) == "number" and n == math.floor(n) and n >= 1 and n <= 1000
end

function SafehouseRules.isSlot(n: any, limit: number): boolean
	return type(n) == "number" and n == math.floor(n) and n >= 1 and n <= limit
end

-- ===== stash: { [slot] = { id, qty } }, STASH_SLOTS slots, stacks up to InventoryRules.stackMax =====
export type Stash = { [number]: { id: string, qty: number } }

function SafehouseRules.newStash(): Stash
	return {}
end

-- How many of `id` fit (0..qty) without changing anything.
function SafehouseRules.stashRoom(stash: Stash, id: string, qty: number, config: any?): number
	local max = InventoryRules.stackMax(id)
	local room = 0
	for i = 1, cfg(config).STASH_SLOTS do
		local e = stash[i]
		if e == nil then
			room += max
		elseif e.id == id then
			room += max - e.qty
		end
	end
	return math.min(room, qty)
end

-- Adds up to qty; returns how many were added (0 for bad input).
function SafehouseRules.stashAdd(stash: Stash, id: any, qty: any, config: any?): number
	if type(id) ~= "string" or not SafehouseRules.isCount(qty) then
		return 0
	end
	local max = InventoryRules.stackMax(id)
	local left = qty :: number
	for i = 1, cfg(config).STASH_SLOTS do
		local e = stash[i]
		if left > 0 and e and e.id == id and e.qty < max then
			local n = math.min(max - e.qty, left)
			e.qty += n
			left -= n
		end
	end
	for i = 1, cfg(config).STASH_SLOTS do
		if left > 0 and stash[i] == nil then
			local n = math.min(max, left)
			stash[i] = { id = id, qty = n }
			left -= n
		end
	end
	return (qty :: number) - left
end

-- Removes up to qty from a slot. Returns (id, removed) or (nil, 0).
function SafehouseRules.stashTake(stash: Stash, slot: any, qty: any, config: any?): (string?, number)
	if not SafehouseRules.isSlot(slot, cfg(config).STASH_SLOTS) or not SafehouseRules.isCount(qty) then
		return nil, 0
	end
	local e = stash[slot :: number]
	if not e then
		return nil, 0
	end
	local n = math.min(e.qty, qty :: number)
	e.qty -= n
	local id = e.id
	if e.qty <= 0 then
		stash[slot :: number] = nil
	end
	return id, n
end

-- ===== trader =====
function SafehouseRules.offerOf(house: any, index: any): any?
	if type(house) ~= "table" or house.trader == nil or not SafehouseRules.isSlot(index, #house.trader.offers) then
		return nil
	end
	return house.trader.offers[index :: number]
end

-- (ok, reason). `have` = how many of the cost item the player carries.
function SafehouseRules.canTrade(offer: any, have: number, roomForGive: boolean): (boolean, string?)
	if type(offer) ~= "table" then
		return false, "no such offer"
	end
	if have < offer.cost.qty then
		return false, "not enough " .. offer.cost.id
	end
	if not roomForGive then
		return false, "backpack full"
	end
	return true, nil
end

return SafehouseRules
