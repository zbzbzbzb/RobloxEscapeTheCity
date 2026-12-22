--!strict
-- Pure Game Pass rules: no Roblox globals. The server decides ownership; these functions only compute.
-- `owned` is a set { [passKey] = true }. Nothing here gives damage, better weapons or zone access.
local Config = require("../Configs/Monetization/GamePassConfig")

local GamePassRules = {}

GamePassRules.CONFIG = Config
GamePassRules.BASE_BACKPACK_SLOTS = 8 -- mirrors Configs/Inventory/InventoryConfig.BACKPACK_SLOTS
GamePassRules.BASE_STASH_SLOTS = 16 -- mirrors SafehouseRules STASH_SLOTS

local ALLOWED_EFFECTS = {
	backpackSlots = true,
	scrapMultiplier = true,
	garage = true,
	fastTravel = true,
	stashSlots = true,
	vip = true,
	starterKit = true,
} :: { [string]: boolean }

local FORBIDDEN_WORDS = { "damage", "penetration", "firerate", "dmg" }
local ZONE_WORDS = { "zone", "gate", "unlock" }
local TIER_RANK = { Common = 1, Uncommon = 2 } :: { [string]: number } -- the highest allowed tier is Uncommon
local EXPECTED_KEYS = { "BiggerBackpack", "DoubleScrap", "Garage", "FastTravel", "BiggerStash", "VIP", "StarterKit" }

local function isOwned(owned: any, key: string): boolean
	return type(owned) == "table" and owned[key] == true
end

local function hasWord(name: string, words: { string }): string?
	local lower = string.lower(name)
	for _, w in words do
		if string.find(lower, w, 1, true) then
			return w
		end
	end
	return nil
end

-- Recursively reject forbidden field names anywhere in a table. Returns a reason or nil.
local function scan(value: any, path: string, depth: number): string?
	if type(value) ~= "table" then
		return nil
	end
	if depth > 6 then
		return path .. ": too deep"
	end
	for k, v in value do
		local name = tostring(k)
		local bad = hasWord(name, FORBIDDEN_WORDS)
		if bad then
			return ("%s.%s: forbidden field (%s)"):format(path, name, bad)
		end
		bad = hasWord(name, ZONE_WORDS)
		if bad then
			return ("%s.%s: zone/gate unlock not allowed"):format(path, name)
		end
		local sub = scan(v, path .. "." .. name, depth + 1)
		if sub then
			return sub
		end
	end
	return nil
end

local function isPosInt(n: any): boolean
	return type(n) == "number" and n == n and n >= 1 and n == math.floor(n) and n < 1000
end

function GamePassRules.validate(config: any): (boolean, string)
	if type(config) ~= "table" or type(config.PASSES) ~= "table" then
		return false, "config.PASSES missing"
	end
	local passes = config.PASSES
	if #passes ~= 7 then
		return false, ("expected exactly 7 passes, got %d"):format(#passes)
	end
	local seen: { [string]: boolean } = {}
	for i, p in passes do
		if type(p) ~= "table" or type(p.key) ~= "string" then
			return false, ("pass %d: key missing"):format(i)
		end
		local where = "pass " .. p.key
		if seen[p.key] then
			return false, where .. ": duplicate key"
		end
		seen[p.key] = true
		if type(p.passId) ~= "number" or p.passId < 0 or p.passId ~= math.floor(p.passId) then
			return false, where .. ": passId must be a non-negative integer (0 = placeholder)"
		end
		local pr = p.priceRange
		if type(pr) ~= "table" or type(pr.min) ~= "number" or type(pr.max) ~= "number" or pr.min <= 0 or pr.min > pr.max then
			return false, where .. ": bad priceRange"
		end
		if type(p.description) ~= "string" or p.description == "" then
			return false, where .. ": description missing"
		end
		-- Scan the whole pass (not only effects) so a stray field anywhere is caught.
		local bad = scan(p, where, 0)
		if bad then
			return false, bad
		end
		if type(p.effects) ~= "table" then
			return false, where .. ": effects missing"
		end
		for name, v in p.effects do
			if not ALLOWED_EFFECTS[tostring(name)] then
				return false, ("%s: effect '%s' not allowed"):format(where, tostring(name))
			end
			if name == "backpackSlots" or name == "stashSlots" then
				if not isPosInt(v) then
					return false, where .. ": " .. name .. " must be a positive integer"
				end
			elseif name == "scrapMultiplier" then
				if type(v) ~= "number" or v ~= v or v < 1 or v > 2 then
					return false, where .. ": scrapMultiplier must be 1..2"
				end
			elseif name == "garage" or name == "fastTravel" then
				if v ~= true then
					return false, where .. ": " .. name .. " must be true"
				end
			elseif name == "vip" then
				if type(v) ~= "table" then
					return false, where .. ": vip must be a table"
				end
				for k2 in v do
					if k2 ~= "nameTag" and k2 ~= "room" and k2 ~= "cosmeticPack" then
						return false, ("%s: vip.%s not allowed"):format(where, tostring(k2))
					end
				end
			elseif name == "starterKit" then
				if type(v) ~= "table" or #v == 0 then
					return false, where .. ": starterKit must be a weapon list"
				end
				for _, w in v do
					if type(w) ~= "table" or type(w.id) ~= "string" then
						return false, where .. ": starter weapon needs an id"
					end
					local rank = TIER_RANK[w.tier]
					if rank == nil then
						return false, ("%s: starter weapon %s above Uncommon (tier %s)"):format(where, w.id, tostring(w.tier))
					end
				end
			end
		end
	end
	for _, key in EXPECTED_KEYS do
		if not seen[key] then
			return false, "missing pass " .. key
		end
	end
	return true, "ok"
end

function GamePassRules.backpackSlots(owned: any): number
	return GamePassRules.BASE_BACKPACK_SLOTS + (if isOwned(owned, "BiggerBackpack") then 4 else 0)
end

function GamePassRules.stashSlots(owned: any): number
	return GamePassRules.BASE_STASH_SLOTS + (if isOwned(owned, "BiggerStash") then 8 else 0)
end

-- 1 / 2 / 1.1 / 2.2 (none / DoubleScrap / VIP / both).
function GamePassRules.scrapMultiplier(owned: any): number
	local m = 1
	if isOwned(owned, "DoubleScrap") then
		m *= 2
	end
	if isOwned(owned, "VIP") then
		m *= 1.1
	end
	return math.floor(m * 10 + 0.5) / 10
end

-- Integer Scrap after the multiplier. NaN, inf, negatives and non-numbers give 0.
function GamePassRules.applyScrap(amount: any, owned: any): number
	if type(amount) ~= "number" or amount ~= amount or amount <= 0 or amount == math.huge then
		return 0
	end
	local v = math.floor(amount * GamePassRules.scrapMultiplier(owned) + 1e-9)
	if v < 0 then
		return 0
	end
	return v
end

local function contains(list: any, value: any): boolean
	if type(list) ~= "table" then
		return false
	end
	for _, v in list do
		if v == value then
			return true
		end
	end
	return false
end

-- Like applyScrap, but the part below 1 Scrap is carried to the next award, so VIP's +10% still counts on small drops.
-- carry is in tenths (0..9); start at 0. Returns (whole Scrap, new carry).
function GamePassRules.earnScrap(amount: any, owned: any, carry: number): (number, number)
	if type(amount) ~= "number" or amount ~= amount or amount <= 0 or amount == math.huge then
		return 0, carry
	end
	local tenths = math.floor(amount) * math.floor(GamePassRules.scrapMultiplier(owned) * 10 + 0.5) + carry
	return tenths // 10, tenths % 10
end

-- Both safehouses must already be unlocked and different. Read-only: never unlocks anything.
function GamePassRules.canFastTravel(from: any, to: any, unlockedList: any): (boolean, string)
	if type(from) ~= "string" or type(to) ~= "string" then
		return false, "bad zone"
	end
	if from == to then
		return false, "same safehouse"
	end
	if not contains(unlockedList, from) then
		return false, "current safehouse locked"
	end
	if not contains(unlockedList, to) then
		return false, "target locked"
	end
	return true, "ok"
end

-- Only a vehicle kind the player has found can be stored.
function GamePassRules.canGarageStore(foundVehicles: any, kind: any): boolean
	if type(kind) ~= "string" then
		return false
	end
	if type(foundVehicles) ~= "table" then
		return false
	end
	return foundVehicles[kind] == true or contains(foundVehicles, kind)
end

-- One respawn per life.
function GamePassRules.canGarageRespawn(usedThisLife: any): boolean
	return usedThisLife ~= true and (type(usedThisLife) ~= "number" or usedThisLife < 1)
end

-- Weapon ids granted on spawn. Empty without the pass.
function GamePassRules.starterKit(owned: any): { string }
	local out: { string } = {}
	if isOwned(owned, "StarterKit") then
		for _, p in Config.PASSES do
			if p.key == "StarterKit" then
				for _, w in p.effects.starterKit do
					table.insert(out, w.id)
				end
			end
		end
	end
	return out
end

-- Slots in use for a player: the pass size, but never fewer than the highest slot that still holds something.
-- So losing a pass (refund) never deletes or hides items; it only means no NEW deposit can use slots beyond the pass size
-- (a free slot is only usable up to the pass size, see canDepositSlot).
function GamePassRules.visibleSlots(passSlots: any, occupied: any): number
	local n = if type(passSlots) == "number" and passSlots == passSlots then math.floor(passSlots) else 0
	if type(occupied) == "table" then
		for slot in occupied do
			if type(slot) == "number" and slot == slot and slot > n and slot < 1000 then
				n = math.floor(slot)
			end
		end
	end
	return n
end

-- A new item may only go into a slot inside the owned size.
function GamePassRules.canDepositSlot(slot: any, passSlots: any): boolean
	return type(slot) == "number" and type(passSlots) == "number" and slot == slot and slot >= 1 and slot <= passSlots
end

-- VIP rooms: only owners of VIP may be inside.
function GamePassRules.canEnterVipRoom(owned: any): boolean
	return isOwned(owned, "VIP")
end

-- The garage keeps one vehicle kind, and only one the player found (this server) or already stored.
function GamePassRules.garageStoreOk(owned: any, found: any, kind: any): boolean
	return isOwned(owned, "Garage") and GamePassRules.canGarageStore(found, kind)
end

return GamePassRules
