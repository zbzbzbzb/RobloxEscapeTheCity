--!strict
-- Scrap maths and catalogue checks. Pure: no Roblox globals. All numbers come from Configs/Economy/ScrapConfig.
-- Used by the server only for decisions; the client uses the same catalogue to show fixed item + price before buying.
local DefaultConfig = require("../Configs/Economy/ScrapConfig")
local AmmoTypes = require("./AmmoTypes")
local InventoryConfig = require("../Configs/Inventory/InventoryConfig")
local SuperWeaponSources = require("../Configs/Weapons/SuperWeaponSources")

local ScrapRules = {}

local TIER_RANK = { Common = 1, Uncommon = 2, Rare = 3, Epic = 4, Legendary = 5, Super = 6 } :: { [string]: number }

local function cfg(config: any): any
	return config or DefaultConfig
end

local function isInt(n: any): boolean
	return type(n) == "number" and n == n and n % 1 == 0 and n > -math.huge and n < math.huge
end

local function round(n: number): number
	return math.floor(n + 0.5)
end

function ScrapRules.clamp(n: any, config: any?): number
	local c = cfg(config)
	if type(n) ~= "number" or n ~= n then
		return 0
	end
	return math.clamp(math.floor(n), 0, c.MAX_SCRAP)
end

function ScrapRules.zoneMult(zone: any, config: any?): number
	local m = cfg(config).ZONE_MULT[zone]
	return if type(m) == "number" then m else 1
end

local function tierOf(monsterId: any, isElite: any, isBoss: any, c: any): string
	if isBoss then
		return c.BOSS_TIER
	end
	local t = c.MONSTER_TIER[monsterId] or c.DEFAULT_TIER
	if isElite and (c.TIER_BASE[t] or 0) < c.TIER_BASE[c.ELITE_TIER] then
		return c.ELITE_TIER
	end
	return t
end

-- Scrap a killed monster drops (integer >= 1, <= MAX_SCRAP).
function ScrapRules.dropFor(monsterId: any, zone: any, isElite: any, isBoss: any, config: any?): number
	local c = cfg(config)
	local base = c.TIER_BASE[tierOf(monsterId, isElite, isBoss, c)] or c.TIER_BASE[c.DEFAULT_TIER]
	return math.clamp(math.max(1, round(base * ScrapRules.zoneMult(zone, c))), 1, c.MAX_SCRAP)
end

-- Scrap in one opened container. r is a roll in [0, 1); the caller supplies it (the rules stay deterministic).
function ScrapRules.containerScrap(containerType: any, zone: any, r: any, config: any?): number
	local c = cfg(config)
	local range = c.CONTAINER_RANGE[containerType]
	if range == nil then
		return 0
	end
	local roll = if type(r) == "number" and r == r then math.clamp(r, 0, 0.999999) else 0
	local base = range.min + math.floor(roll * (range.max - range.min + 1))
	return math.clamp(math.max(1, round(base * ScrapRules.zoneMult(zone, c))), 1, c.MAX_SCRAP)
end

-- Splits `total` between contributors by damage dealt. damage = { [key] = amount }. Whole numbers; the shares add up to
-- `total` exactly (the rounding remainder goes to the top damager; ties break by key so the result is deterministic).
function ScrapRules.splitShares(total: any, damage: any): { [any]: number }
	local out: { [any]: number } = {}
	if type(total) ~= "number" or total ~= total or total < 1 or type(damage) ~= "table" then
		return out
	end
	total = math.floor(total)
	local sum, top, topDmg = 0, nil, 0
	for k, d in damage do
		if type(d) == "number" and d == d and d > 0 and d < math.huge then
			sum += d
			if d > topDmg or (d == topDmg and top ~= nil and tostring(k) < tostring(top)) then
				top, topDmg = k, d
			end
		end
	end
	if sum <= 0 or top == nil then
		return out
	end
	local given = 0
	for k, d in damage do
		if type(d) == "number" and d == d and d > 0 and d < math.huge then
			local share = math.floor(total * d / sum)
			out[k] = share
			given += share
		end
	end
	out[top] = (out[top] or 0) + (total - given)
	return out
end

function ScrapRules.findEntry(houseName: any, entryId: any, config: any?): any?
	local list = cfg(config).CATALOGUE[houseName]
	if type(list) ~= "table" or type(entryId) ~= "string" then
		return nil
	end
	for _, e in ipairs(list) do
		if e.id == entryId then
			return e
		end
	end
	return nil
end

-- inventoryState = { cosmetics = { [id] = true }?, count = { [itemId] = n }?, canFit = ((itemId, qty) -> boolean)? }
function ScrapRules.canBuy(balance: any, entry: any, inventoryState: any?): (boolean, string?)
	if type(entry) ~= "table" or not isInt(entry.price) or entry.price <= 0 or not isInt(entry.qty) or entry.qty <= 0 then
		return false, "bad entry"
	end
	if not isInt(balance) or balance < entry.price then
		return false, "not enough Scrap"
	end
	local st = inventoryState or {}
	if entry.kind == "cosmetic" and st.cosmetics and st.cosmetics[entry.itemId] then
		return false, "already owned"
	end
	if st.canFit and entry.kind ~= "cosmetic" and not st.canFit(entry.itemId, entry.qty) then
		return false, "no room"
	end
	return true, nil
end

-- Returns the new balance (never negative) and a grant { kind, itemId, qty }, or nil + reason.
function ScrapRules.applyBuy(balance: any, entry: any, inventoryState: any?): (number?, any?)
	local ok, why = ScrapRules.canBuy(balance, entry, inventoryState)
	if not ok then
		return nil, why
	end
	return balance - entry.price, { kind = entry.kind, itemId = entry.itemId, qty = entry.qty }
end

-- Returns a list of error strings (empty = fine). ctx.weaponTiers = { [weaponId] = tier } (from WeaponConfigs) is optional:
-- when given, weapon ids must exist in it and the entry tier must match.
function ScrapRules.validate(config: any, ctx: any?): { string }
	local c = cfg(config)
	local errs: { string } = {}
	local function bad(s: string)
		errs[#errs + 1] = s
	end
	if not isInt(c.MAX_SCRAP) or c.MAX_SCRAP <= 0 then
		bad("MAX_SCRAP must be a positive integer")
	end
	-- zones strictly rising
	local prev = 0
	for _, z in ipairs(c.ZONE_ORDER) do
		local m = c.ZONE_MULT[z]
		if type(m) ~= "number" or m <= prev then
			bad("ZONE_MULT must rise strictly outward: " .. tostring(z))
		else
			prev = m
		end
	end
	for k, v in pairs(c.TIER_BASE) do
		if not isInt(v) or v <= 0 then
			bad("TIER_BASE." .. tostring(k) .. " must be a positive integer")
		end
	end
	if not (c.TIER_BASE.weak < c.TIER_BASE.normal and c.TIER_BASE.normal < c.TIER_BASE.tough and c.TIER_BASE.tough < c.TIER_BASE.elite and c.TIER_BASE.elite < c.TIER_BASE.boss) then
		bad("TIER_BASE must rise weak < normal < tough < elite < boss")
	end
	for id, t in pairs(c.MONSTER_TIER) do
		if c.TIER_BASE[t] == nil then
			bad("MONSTER_TIER." .. tostring(id) .. " has unknown tier")
		end
	end
	for k, r in pairs(c.CONTAINER_RANGE) do
		if not (isInt(r.min) and isInt(r.max) and r.min >= 1 and r.max >= r.min) then
			bad("CONTAINER_RANGE." .. tostring(k) .. " is not a valid range")
		end
	end

	local ammoIds: { [string]: boolean } = {}
	for _, a in pairs(AmmoTypes.AMMO_BY_CLASS) do
		ammoIds[a] = true
	end
	local stack = InventoryConfig.STACK_SIZES
	local fixed = { medkit = "Medkit", armour = "ArmourPlate", repair = "RepairKit" } :: { [string]: string }
	local kindOk: { [string]: boolean } = {}
	for _, k in ipairs(c.KINDS) do
		kindOk[k] = true
	end
	local maxRank = TIER_RANK[c.MAX_WEAPON_TIER] or 2

	for house, list in pairs(c.CATALOGUE) do
		local seen: { [string]: boolean } = {}
		local kinds: { [string]: boolean } = {}
		for _, e in ipairs(list) do
			local tag = tostring(house) .. "/" .. tostring(e.id)
			if type(e.id) ~= "string" or seen[e.id] then
				bad(tag .. ": id missing or duplicated")
			end
			seen[tostring(e.id)] = true
			kinds[tostring(e.kind)] = true
			if not kindOk[e.kind] then
				bad(tag .. ": unknown kind")
			end
			if not isInt(e.price) or e.price <= 0 or e.price > c.MAX_PRICE then
				bad(tag .. ": price must be a positive integer <= MAX_PRICE")
			end
			if not isInt(e.qty) or e.qty <= 0 then
				bad(tag .. ": qty must be a positive integer")
			end
			if e.kind == "ammo" then
				if not ammoIds[e.itemId] or stack[e.itemId] == nil then
					bad(tag .. ": unknown ammo id " .. tostring(e.itemId))
				end
			elseif fixed[e.kind] then
				if e.itemId ~= fixed[e.kind] or stack[e.itemId] == nil then
					bad(tag .. ": unknown item id " .. tostring(e.itemId))
				end
			elseif e.kind == "cosmetic" then
				if c.COSMETICS[e.itemId] == nil then
					bad(tag .. ": unknown cosmetic id " .. tostring(e.itemId))
				end
			elseif e.kind == "weapon" then
				if SuperWeaponSources.SOURCES[e.itemId] ~= nil or e.tier == "Super" then
					bad(tag .. ": super weapons are never sold")
				end
				local rank = TIER_RANK[e.tier]
				if rank == nil then
					bad(tag .. ": unknown weapon tier")
				elseif rank > maxRank then
					bad(tag .. ": weapon tier above " .. tostring(c.MAX_WEAPON_TIER))
				end
				if ctx and ctx.weaponTiers then
					local actual = ctx.weaponTiers[e.itemId]
					if actual == nil then
						bad(tag .. ": unknown weapon id " .. tostring(e.itemId))
					else
						if actual == "Super" then
							bad(tag .. ": super weapons are never sold")
						elseif (TIER_RANK[actual] or 99) > maxRank then
							bad(tag .. ": weapon tier above " .. tostring(c.MAX_WEAPON_TIER))
						end
						if actual ~= e.tier then
							bad(tag .. ": tier does not match the weapon config")
						end
					end
				end
			end
		end
		for _, k in ipairs(c.KINDS) do
			if not kinds[k] then
				bad(tostring(house) .. ": trader offers no " .. k)
			end
		end
	end
	for _, z in ipairs(c.ZONE_ORDER) do
		if c.CATALOGUE[z] == nil then
			bad("no trader catalogue for " .. z)
		end
	end
	return errs
end

return ScrapRules
