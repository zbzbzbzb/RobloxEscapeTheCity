--!strict
-- Pure loot rules: container rolls per zone, respawn timing, monster drops scaled by level. No Roblox globals.
-- Data lives in Configs/Loot/LootTablesConfig. rng is `() -> number` in [0, 1) (default math.random).
local Config = require(script.Parent.Parent.Configs.Loot.LootTablesConfig)
local SuperWeaponSources = require(script.Parent.Parent.Configs.Weapons.SuperWeaponSources)
local VehicleSpawnConfig = require(script.Parent.Parent.Configs.Vehicles.VehicleSpawnConfig)
local ZoneGatesConfig = require(script.Parent.Parent.Configs.Zones.ZoneGatesConfig)
local Balance = require(script.Parent.Parent.Configs.Monsters.CombatBalanceConfig)
local AmmoTypes = require(script.Parent.AmmoTypes)
local HealthConfig = require(script.Parent.Parent.Configs.Health.HealthConfig)
local MonsterRoster = require(script.Parent.MonsterRoster)
local WeaponTiers = require(script.Parent.WeaponTiers)
local SliceRules = require(script.Parent.SliceRules)

export type Rng = () -> number
-- category: weapon | ammo | medkit | bandage | armour | key | part. tier is set for weapons only.
export type Item = { category: string, item: string, qty: number, tier: string? }

local LootTables = {}

LootTables.ZONE_ORDER = { "Downtown", "Suburbs", "Industrial", "Wastes", "DeadZone" } :: { string }
LootTables.KINDS = { "Crate", "Locker", "Car", "Body" } :: { string }

local ARMOUR_ID = "Armour"
local MEDKIT_ID = "Medkit"
local BANDAGE_ID = "Bandage"

local function sortedKeys(t: { [string]: any }): { string }
	local out = {}
	for k in t do
		table.insert(out, k)
	end
	table.sort(out)
	return out
end

local function tierIndex(tier: string): number
	return table.find(WeaponTiers.TIERS, tier) or 0
end

-- Index of a pick in `weights` ({[name] = weight}); keys are walked in sorted order so a seed gives one result.
local function pickWeighted(weights: { [string]: number }, rng: Rng): string?
	local keys = sortedKeys(weights)
	local total = 0
	for _, k in keys do
		total += math.max(0, weights[k])
	end
	if total <= 0 then
		return nil
	end
	local target = math.clamp(rng(), 0, 0.9999999999) * total
	local acc = 0
	for _, k in keys do
		local w = math.max(0, weights[k])
		acc += w
		if w > 0 and target < acc then
			return k
		end
	end
	return nil
end

local function randInt(min: number, max: number, rng: Rng): number
	return math.min(max, min + math.floor(rng() * (max - min + 1)))
end

local function zoneLoot(zone: any): Config.ZoneLoot?
	if type(zone) ~= "string" then
		return nil
	end
	return Config.ZONES[zone]
end

local function clampLevel(level: any): number
	if type(level) ~= "number" or level ~= level then
		return 1
	end
	return math.clamp(math.floor(level), 1, Config.MONSTER_DROP.MAX_LEVEL)
end

-- Weapon ids of one tier from the container weapon list, sorted.
local function weaponsOfTier(tier: string): { string }
	local out = {}
	for _, id in Config.WEAPON_IDS do
		local cfg: any = MonsterRoster.weaponConfig(id)
		if cfg and cfg.tier == tier then
			table.insert(out, id)
		end
	end
	table.sort(out)
	return out
end

-- Vertical slice: a weapon item outside the slice list becomes a random allowed weapon (rng-picked, sorted ids);
-- nothing else changes. `slice` nil or disabled returns `items` untouched (same table).
local function applySlice(items: { Item }, slice: any, rng: Rng): { Item }
	if not SliceRules.isEnabled(slice) then
		return items
	end
	local allowed: { string } = SliceRules.filterWeapons(slice, Config.WEAPON_IDS)
	table.sort(allowed)
	local out: { Item } = {}
	for _, item in items do
		if item.category ~= "weapon" or SliceRules.isWeaponAllowed(slice, item.item) then
			table.insert(out, item)
		elseif #allowed > 0 then
			local id = allowed[math.min(#allowed, math.floor(rng() * #allowed) + 1)]
			local cfg: any = MonsterRoster.weaponConfig(id)
			table.insert(out, { category = "weapon", item = id, qty = 1, tier = if cfg then cfg.tier else nil })
		end
	end
	return out
end

-- One item from a zone table. `kind` applies that container's category bias (nil = none); level >= 1 shifts weapon tiers up.
local function rollItem(zone: string, kind: string?, level: number, rng: Rng): Item?
	local z = zoneLoot(zone)
	if not z then
		return nil
	end
	local bias: { [string]: number } = {}
	if kind then
		local k = Config.CONTAINER_KINDS[kind]
		if k then
			bias = k.categoryBias
		end
	end
	local weights: { [string]: number } = {}
	for _, c in Config.CATEGORIES do
		weights[c] = (z.categories[c] or 0) * (bias[c] or 1)
	end
	-- A category without anything to give cannot be picked.
	if #z.keys == 0 then
		weights.key = 0
	end
	if #z.parts == 0 then
		weights.part = 0
	end
	local category = pickWeighted(weights, rng)
	if category == nil then
		return nil
	end
	if category == "weapon" then
		local tw: { [string]: number } = {}
		for tier, w in z.weaponTiers do
			tw[tier] = w * (1 + Config.MONSTER_DROP.TIER_BIAS_PER_LEVEL * (level - 1) * (math.max(1, tierIndex(tier)) - 1))
		end
		local tier = pickWeighted(tw, rng)
		if tier == nil then
			return nil
		end
		local ids = weaponsOfTier(tier)
		if #ids == 0 then
			return nil
		end
		local id = ids[math.min(#ids, math.floor(rng() * #ids) + 1)]
		return { category = "weapon", item = id, qty = 1, tier = tier }
	elseif category == "ammo" then
		local id = pickWeighted(z.ammo, rng)
		if id == nil then
			return nil
		end
		return { category = "ammo", item = id, qty = randInt(z.ammoQty.min, z.ammoQty.max, rng) }
	elseif category == "medkit" then
		return { category = "medkit", item = MEDKIT_ID, qty = 1 }
	elseif category == "bandage" then
		return { category = "bandage", item = BANDAGE_ID, qty = randInt(1, 2, rng) }
	elseif category == "armour" then
		return { category = "armour", item = ARMOUR_ID, qty = randInt(z.armour.min, z.armour.max, rng) }
	elseif category == "key" then
		return { category = "key", item = z.keys[math.min(#z.keys, math.floor(rng() * #z.keys) + 1)], qty = 1 }
	else
		return { category = "part", item = z.parts[math.min(#z.parts, math.floor(rng() * #z.parts) + 1)], qty = 1 }
	end
end

-- One extra item from a zone's table with weapon tiers shifted up by `level` (what monster drops add on top of roster loot).
function LootTables.rollZoneItem(zone: any, level: any, rng: Rng?): Item?
	if type(zone) ~= "string" then
		return nil
	end
	return rollItem(zone, nil, clampLevel(level), rng or math.random)
end

-- Expected weapon tier index (Common = 1) of a zone's weapon rolls at a monster level; 0 for the Gate/unknown zones.
function LootTables.averageWeaponTier(zone: any, level: any): number
	local z = zoneLoot(zone)
	if not z then
		return 0
	end
	local lv = clampLevel(level)
	local total, sum = 0, 0
	for tier, w in z.weaponTiers do
		local i = tierIndex(tier)
		local e = w * (1 + Config.MONSTER_DROP.TIER_BIAS_PER_LEVEL * (lv - 1) * (math.max(1, i) - 1))
		total += e
		sum += e * i
	end
	return if total > 0 then sum / total else 0
end

-- Items from opening one container. Unknown zone, the Gate, or an unknown kind roll nothing.
function LootTables.rollContainer(zone: any, kind: any, rng: Rng?, slice: any?): { Item }
	local out: { Item } = {}
	local r: Rng = rng or math.random
	if type(kind) ~= "string" or type(zone) ~= "string" then
		return out
	end
	local k = Config.CONTAINER_KINDS[kind]
	if not k or not zoneLoot(zone) then
		return out
	end
	local n = randInt(k.items.min, k.items.max, r)
	for _ = 1, n do
		local item = rollItem(zone, kind, 1, r)
		if item then
			table.insert(out, item)
		end
	end
	return applySlice(out, slice, r)
end

-- Containers of each kind placed per region of a zone ({} for the Gate or unknown zones).
function LootTables.containersPerRegion(zone: any): { [string]: number }
	local z = zoneLoot(zone)
	return if z then z.containersPerRegion else {}
end

-- Respawn multiplier for planned loot spots in a zone (1 = none).
function LootTables.plannedRespawnMult(zone: any): number
	local m = if type(zone) == "string" then (Config.PLANNED_RESPAWN_MULT :: any)[zone] else nil
	return if type(m) == "number" and m >= 1 then m else 1
end

function LootTables.respawnSeconds(kind: any): number?
	if type(kind) ~= "string" then
		return nil
	end
	local k = Config.CONTAINER_KINDS[kind]
	return if k then k.respawnSeconds else nil
end

-- openedAt: time the container was opened (nil = never opened, so it is ready). Ready exactly at openedAt + respawn time.
-- Unknown kinds, non-numbers, NaN and a clock that went backwards are never ready.
function LootTables.isRespawnReady(openedAt: any, now: any, kind: any, mult: any?): boolean
	local seconds = LootTables.respawnSeconds(kind)
	if seconds ~= nil and type(mult) == "number" and mult >= 1 then
		seconds *= mult
	end
	if seconds == nil or type(now) ~= "number" or now ~= now then
		return false
	end
	if openedAt == nil then
		return true
	end
	if type(openedAt) ~= "number" or openedAt ~= openedAt then
		return false
	end
	return now - openedAt >= seconds
end

-- Level 1..MAX_LEVEL from monster max hp (one level per HP_LEVELS threshold reached).
function LootTables.levelForHp(hp: any): number
	if type(hp) ~= "number" or hp ~= hp then
		return 1
	end
	local level = 1
	for _, t in Config.MONSTER_DROP.HP_LEVELS do
		if hp >= t then
			level += 1
		end
	end
	return math.min(level, Config.MONSTER_DROP.MAX_LEVEL)
end

-- Level of a monster id from its CombatBalanceConfig hp; 1 for unknown ids.
function LootTables.levelOfMonster(monsterId: any): number
	local p: any = if type(monsterId) == "string" then (Balance.MONSTERS :: any)[monsterId] else nil
	return if p then LootTables.levelForHp(p.hp) else 1
end

-- Monster death drops: the roster's own loot (MonsterRoster.rollLoot, quantities grown by level) plus
-- floor((level - 1) / 2) extra items from the monster's zone table, with weapon tiers shifted up by level.
-- Unknown monsters drop nothing. The Gate has no zone table, so only roster loot can drop there.
function LootTables.rollMonsterDrop(monsterId: any, level: any, rng: Rng?, slice: any?): { Item }
	local out: { Item } = {}
	local profile: any = if type(monsterId) == "string" then (Balance.MONSTERS :: any)[monsterId] else nil
	if profile == nil then
		return out
	end
	local r: Rng = rng or math.random
	local lv = clampLevel(level)
	local d = Config.MONSTER_DROP
	local mult = 1 + d.QTY_BONUS_PER_LEVEL * (lv - 1)
	for _, drop in MonsterRoster.rollLoot(monsterId :: string, r) do
		local cfg: any = if drop.kind == "weapon" then MonsterRoster.weaponConfig(drop.item) else nil
		local qty = if drop.kind == "weapon" then drop.qty else math.max(drop.qty, math.floor(drop.qty * mult + 0.5))
		table.insert(out, {
			category = if drop.kind == "weapon" then "weapon" else "ammo",
			item = drop.item,
			qty = qty,
			tier = if cfg then cfg.tier else nil,
		})
	end
	if zoneLoot(profile.zone) then
		for _ = 1, math.floor((lv - 1) / 2) * d.EXTRA_ITEMS_PER_2_LEVELS do
			local item = rollItem(profile.zone, nil, lv, r)
			if item then
				table.insert(out, item)
			end
		end
	end
	return applySlice(out, slice, r)
end

-- Error strings for a bad config; empty when valid.
function LootTables.validate(): { string }
	local errs: { string } = {}
	local function bad(msg: string)
		table.insert(errs, msg)
	end

	local ammoIds: { [string]: boolean } = {}
	for _, id in AmmoTypes.AMMO_BY_CLASS do
		if id ~= "None" then
			ammoIds[id] = true
		end
	end
	local keyIds: { [string]: boolean } = {}
	for id in VehicleSpawnConfig.KEYS do
		keyIds[id] = true
	end
	for id in SuperWeaponSources.KEYS do
		keyIds[id] = true
	end
	for _, g in ZoneGatesConfig.GATES do
		if g.kind == "Keycard" then
			keyIds[g.key] = true
		end
	end

	-- containers
	for _, kind in LootTables.KINDS do
		local k = Config.CONTAINER_KINDS[kind]
		if not k then
			bad("missing container kind " .. kind)
		else
			if type(k.respawnSeconds) ~= "number" or k.respawnSeconds <= 0 then
				bad(kind .. ": respawnSeconds must be > 0")
			end
			if k.items.min < 1 or k.items.max < k.items.min then
				bad(kind .. ": items range")
			end
		end
	end
	for kind in Config.CONTAINER_KINDS do
		if not table.find(LootTables.KINDS, kind) then
			bad("unknown container kind " .. kind)
		end
	end

	-- weapon list
	for _, id in Config.WEAPON_IDS do
		local cfg: any = MonsterRoster.weaponConfig(id)
		if cfg == nil then
			bad("unknown weapon " .. id)
		elseif cfg.tier == "Super" then
			bad("Super weapon in WEAPON_IDS: " .. id)
		end
	end

	-- zones
	if Config.ZONES.Gate ~= nil then
		bad("Gate must not have a loot table")
	end
	for zone in Config.ZONES do
		if not table.find(LootTables.ZONE_ORDER, zone) then
			bad("unknown zone " .. zone)
		end
	end
	for _, zone in LootTables.ZONE_ORDER do
		local z = Config.ZONES[zone]
		if not z then
			bad(zone .. ": missing table")
			continue
		end
		for _, kind in LootTables.KINDS do
			local n = z.containersPerRegion[kind]
			if type(n) ~= "number" or n < 0 or n ~= math.floor(n) then
				bad(zone .. ": containersPerRegion." .. kind)
			end
		end
		local total = 0
		for c, w in z.categories do
			if not table.find(Config.CATEGORIES, c) then
				bad(zone .. ": unknown category " .. c)
			end
			if type(w) ~= "number" or w < 0 then
				bad(zone .. ": category weight " .. c)
			else
				total += w
			end
		end
		if total <= 0 then
			bad(zone .. ": no category weight")
		end
		-- weapon tiers
		local tierTotal = 0
		for tier, w in z.weaponTiers do
			if not table.find(WeaponTiers.TIERS, tier) then
				bad(zone .. ": unknown tier " .. tier)
			elseif tier == "Super" then
				bad(zone .. ": Super must never be rolled")
			elseif w > 0 then
				tierTotal += w
				if #weaponsOfTier(tier) == 0 then
					bad(zone .. ": no weapon of tier " .. tier)
				end
			end
			if zone == "Downtown" and w > 0 and tier ~= "Common" and tier ~= "Uncommon" then
				bad("Downtown weapons must be Common/Uncommon, got " .. tier)
			end
			if zone == "DeadZone" and w > 0 and tier ~= "Epic" and tier ~= "Legendary" then
				bad("DeadZone weapons must be Epic/Legendary, got " .. tier)
			end
		end
		if (z.categories.weapon or 0) > 0 and tierTotal <= 0 then
			bad(zone .. ": weapon category has no tier weight")
		end
		-- other items
		for id, w in z.ammo do
			if not ammoIds[id] then
				bad(zone .. ": unknown ammo " .. id)
			end
			if w < 0 then
				bad(zone .. ": ammo weight " .. id)
			end
		end
		if (z.categories.ammo or 0) > 0 and next(z.ammo) == nil then
			bad(zone .. ": ammo category has no ammo")
		end
		for _, id in z.keys do
			if not keyIds[id] then
				bad(zone .. ": unknown key " .. id)
			end
		end
		if (z.categories.key or 0) > 0 and #z.keys == 0 then
			bad(zone .. ": key category has no keys")
		end
		for _, id in z.parts do
			if (SuperWeaponSources.PARTS :: any)[id] == nil then
				bad(zone .. ": unknown part " .. id)
			end
		end
		if (z.categories.part or 0) > 0 and #z.parts == 0 then
			bad(zone .. ": part category has no parts")
		end
		if (HealthConfig.HEALING_ITEMS :: any)[MEDKIT_ID] == nil or (HealthConfig.HEALING_ITEMS :: any)[BANDAGE_ID] == nil then
			bad("HealthConfig lacks Medkit/Bandage")
		end
		if z.armour.min < 1 or z.armour.max < z.armour.min or z.armour.max > HealthConfig.MAX_ARMOUR then
			bad(zone .. ": armour range")
		end
		if z.ammoQty.min < 1 or z.ammoQty.max < z.ammoQty.min then
			bad(zone .. ": ammoQty range")
		end
	end

	local d = Config.MONSTER_DROP
	if d.MAX_LEVEL < 1 or d.QTY_BONUS_PER_LEVEL < 0 or d.TIER_BIAS_PER_LEVEL < 0 or d.EXTRA_ITEMS_PER_2_LEVELS < 0 then
		bad("MONSTER_DROP values")
	end
	return errs
end

-- Every id a container of any zone can hand out, for tests: { category = { id = true } }.
function LootTables.allItemIds(): { [string]: { [string]: boolean } }
	local out: { [string]: { [string]: boolean } } = { weapon = {}, ammo = {}, key = {}, part = {}, medkit = {}, bandage = {}, armour = {} }
	for _, zone in LootTables.ZONE_ORDER do
		local z = Config.ZONES[zone]
		for tier, w in z.weaponTiers do
			if w > 0 then
				for _, id in weaponsOfTier(tier) do
					out.weapon[id] = true
				end
			end
		end
		for id in z.ammo do
			out.ammo[id] = true
		end
		for _, id in z.keys do
			out.key[id] = true
		end
		for _, id in z.parts do
			out.part[id] = true
		end
	end
	out.medkit[MEDKIT_ID] = true
	out.bandage[BANDAGE_ID] = true
	out.armour[ARMOUR_ID] = true
	return out
end

return LootTables
