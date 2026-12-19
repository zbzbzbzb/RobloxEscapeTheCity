--!strict
-- Pure inventory rules: no Roblox globals. The server owns the state; the client only displays it.
-- State: { hotbar = { [slot] = weaponId }, backpack = { [slot] = { id = string, qty = number } } }.
-- Slots are 1..limit; an empty slot is nil. Weapons live only in the hotbar, everything else in the backpack.
-- Every mutating function returns a result table and never exceeds a limit.
--   add result: { ok, status, added, left, slot }
--     status "added"   everything fitted
--     status "partial" some of a stack fitted (left > 0)
--     status "full"    nothing fitted. For a weapon, `swapSlot` is a hotbar slot the caller may replace with
--                      swapIn(); for an item, the caller must refuse (or drop something first).
--     status "invalid" bad argument
local DefaultConfig = require("../Configs/Inventory/InventoryConfig")

export type Entry = { id: string, qty: number }
export type State = { hotbar: { [number]: string }, backpack: { [number]: Entry } }
export type Result = {
	ok: boolean,
	status: string,
	added: number,
	left: number,
	slot: number?,
	swapSlot: number?,
	reason: string?,
}

local InventoryRules = {}

InventoryRules.CONFIG = DefaultConfig

local function cfg(config: any): any
	return config or DefaultConfig
end

local function isCount(n: any): boolean
	return type(n) == "number" and n == n and n >= 1 and n == math.floor(n) and n < 1e9
end

function InventoryRules.newState(): State
	return { hotbar = {}, backpack = {} }
end

function InventoryRules.stackMax(id: string, config: any?): number
	local c = cfg(config)
	local n = c.STACK_SIZES[id]
	return if type(n) == "number" and n >= 1 then math.floor(n) else c.DEFAULT_STACK
end

function InventoryRules.hotbarCount(state: State, config: any?): number
	local n = 0
	for i = 1, cfg(config).HOTBAR_SLOTS do
		if state.hotbar[i] ~= nil then
			n += 1
		end
	end
	return n
end

function InventoryRules.backpackCount(state: State, config: any?): number
	local n = 0
	for i = 1, cfg(config).BACKPACK_SLOTS do
		if state.backpack[i] ~= nil then
			n += 1
		end
	end
	return n
end

function InventoryRules.countOf(state: State, id: string): number
	local n = 0
	for _, e in state.backpack do
		if e.id == id then
			n += e.qty
		end
	end
	return n
end

function InventoryRules.hasWeapon(state: State, weaponId: string): boolean
	for _, id in state.hotbar do
		if id == weaponId then
			return true
		end
	end
	return false
end

local function firstEmpty(t: { [number]: any }, limit: number): number?
	for i = 1, limit do
		if t[i] == nil then
			return i
		end
	end
	return nil
end

-- How many of `qty` of an item id would fit in the backpack right now.
local function itemRoom(state: State, id: string, config: any): number
	local c = cfg(config)
	local max = InventoryRules.stackMax(id, c)
	local room = 0
	for i = 1, c.BACKPACK_SLOTS do
		local e = state.backpack[i]
		if e == nil then
			room += max
		elseif e.id == id then
			room += max - e.qty
		end
	end
	return room
end

-- Can the whole thing be added without swapping or dropping anything? (reason is set when not)
function InventoryRules.canAdd(state: State, kind: string, id: string, qty: number?, config: any?): (boolean, string?)
	local c = cfg(config)
	if type(id) ~= "string" or id == "" then
		return false, "invalid"
	end
	if kind == "weapon" then
		if InventoryRules.hasWeapon(state, id) then
			return false, "duplicate"
		end
		if firstEmpty(state.hotbar, c.HOTBAR_SLOTS) == nil then
			return false, "full"
		end
		return true, nil
	elseif kind == "item" then
		local n = if qty == nil then 1 else qty
		if not isCount(n) then
			return false, "invalid"
		end
		if itemRoom(state, id, c) < n then
			return false, "full"
		end
		return true, nil
	end
	return false, "invalid"
end

local function result(ok: boolean, status: string, added: number, left: number, slot: number?): Result
	return { ok = ok, status = status, added = added, left = left, slot = slot }
end

-- Adds a weapon (kind "weapon") or items (kind "item"). A full hotbar changes nothing and returns
-- status "full" with swapSlot = `preferSlot` (the held slot) or 1, so the caller can ask the player or call swapIn.
function InventoryRules.add(state: State, kind: string, id: string, qty: number?, config: any?, preferSlot: number?): Result
	local c = cfg(config)
	if type(id) ~= "string" or id == "" then
		local r = result(false, "invalid", 0, 0, nil)
		r.reason = "bad id"
		return r
	end
	if kind == "weapon" then
		if InventoryRules.hasWeapon(state, id) then
			local r = result(false, "invalid", 0, 1, nil)
			r.reason = "duplicate"
			return r
		end
		local slot = firstEmpty(state.hotbar, c.HOTBAR_SLOTS)
		if slot == nil then
			local r = result(false, "full", 0, 1, nil)
			local p = preferSlot
			r.swapSlot = if p ~= nil and p >= 1 and p <= c.HOTBAR_SLOTS and p == math.floor(p) then p else 1
			return r
		end
		state.hotbar[slot] = id
		return result(true, "added", 1, 0, slot)
	elseif kind == "item" then
		local n = if qty == nil then 1 else qty
		if not isCount(n) then
			local r = result(false, "invalid", 0, 0, nil)
			r.reason = "bad quantity"
			return r
		end
		local max = InventoryRules.stackMax(id, c)
		local left = n :: number
		local firstSlot: number? = nil
		-- top up existing stacks first
		for i = 1, c.BACKPACK_SLOTS do
			local e = state.backpack[i]
			if left > 0 and e ~= nil and e.id == id and e.qty < max then
				local put = math.min(left, max - e.qty)
				e.qty += put
				left -= put
				firstSlot = firstSlot or i
			end
		end
		-- then open new slots
		while left > 0 do
			local slot = firstEmpty(state.backpack, c.BACKPACK_SLOTS)
			if slot == nil then
				break
			end
			local put = math.min(left, max)
			state.backpack[slot] = { id = id, qty = put }
			left -= put
			firstSlot = firstSlot or slot
		end
		local added = (n :: number) - left
		if left == 0 then
			return result(true, "added", added, 0, firstSlot)
		elseif added > 0 then
			return result(true, "partial", added, left, firstSlot)
		end
		return result(false, "full", 0, left, nil)
	end
	local r = result(false, "invalid", 0, 0, nil)
	r.reason = "bad kind"
	return r
end

-- Replaces the weapon in a hotbar slot. Returns the displaced weapon id (the caller drops it) or nil.
function InventoryRules.swapIn(state: State, slot: number, weaponId: string, config: any?): (boolean, string?)
	local c = cfg(config)
	if type(slot) ~= "number" or slot ~= math.floor(slot) or slot < 1 or slot > c.HOTBAR_SLOTS then
		return false, nil
	end
	if type(weaponId) ~= "string" or weaponId == "" or InventoryRules.hasWeapon(state, weaponId) then
		return false, nil
	end
	local old = state.hotbar[slot]
	state.hotbar[slot] = weaponId
	return true, old
end

local function limitOf(area: string, c: any): number?
	if area == "hotbar" then
		return c.HOTBAR_SLOTS
	elseif area == "backpack" then
		return c.BACKPACK_SLOTS
	end
	return nil
end

local function validSlot(n: any, limit: number): boolean
	return type(n) == "number" and n == math.floor(n) and n >= 1 and n <= limit
end

-- Moves/swaps two slots of the SAME area (weapons never enter the backpack, items never enter the hotbar).
-- Empty target: moves. Same item id in the backpack: merges up to the stack max (rest stays in `from`).
-- Otherwise the two slots swap places.
function InventoryRules.move(state: State, area: string, from: number, to: number, config: any?): boolean
	local c = cfg(config)
	local limit = limitOf(area, c)
	if limit == nil or not validSlot(from, limit) or not validSlot(to, limit) or from == to then
		return false
	end
	local t: { [number]: any } = if area == "hotbar" then state.hotbar else state.backpack
	local a, b = t[from], t[to]
	if a == nil then
		return false
	end
	if area == "backpack" and b ~= nil and a.id == b.id then
		local max = InventoryRules.stackMax(a.id, c)
		local put = math.min(a.qty, max - b.qty)
		if put > 0 then
			b.qty += put
			a.qty -= put
			if a.qty <= 0 then
				t[from] = nil
			end
			return true
		end
		-- both full stacks of the same id: nothing to merge, plain swap is a no-op
		return false
	end
	t[from], t[to] = b, a
	return true
end

-- Removes from a slot. Hotbar: the weapon. Backpack: `qty` (default the whole stack, clamped to what is there).
-- Returns the removed { kind, id, qty } or nil when the slot is empty/invalid.
function InventoryRules.drop(state: State, area: string, slot: number, qty: number?, config: any?): { kind: string, id: string, qty: number }?
	local c = cfg(config)
	local limit = limitOf(area, c)
	if limit == nil or not validSlot(slot, limit) then
		return nil
	end
	if area == "hotbar" then
		local id = state.hotbar[slot]
		if id == nil then
			return nil
		end
		state.hotbar[slot] = nil
		return { kind = "weapon", id = id, qty = 1 }
	end
	local e = state.backpack[slot]
	if e == nil then
		return nil
	end
	local n = if qty == nil then e.qty else qty
	if not isCount(n) then
		return nil
	end
	n = math.min(n :: number, e.qty)
	e.qty -= n
	if e.qty <= 0 then
		state.backpack[slot] = nil
	end
	return { kind = "item", id = e.id, qty = n }
end

-- Removes up to `qty` of an item id across stacks (e.g. using a medkit). Returns how many were removed.
function InventoryRules.consume(state: State, id: string, qty: number, config: any?): number
	local c = cfg(config)
	local left = qty
	if not isCount(qty) then
		return 0
	end
	for i = c.BACKPACK_SLOTS, 1, -1 do
		local e = state.backpack[i]
		if left > 0 and e ~= nil and e.id == id then
			local take = math.min(left, e.qty)
			e.qty -= take
			left -= take
			if e.qty <= 0 then
				state.backpack[i] = nil
			end
		end
	end
	return qty - left
end

-- Ammo counter text: "12 / 90". nil mag (melee/no weapon) gives "". Negative/NaN values clamp to 0.
function InventoryRules.ammoLabel(mag: number?, reserve: number?): string
	if mag == nil then
		return ""
	end
	local function clean(n: any): number
		if type(n) ~= "number" or n ~= n or n < 0 then
			return 0
		end
		return math.floor(n)
	end
	return ("%d / %d"):format(clean(mag), clean(reserve))
end

return InventoryRules
