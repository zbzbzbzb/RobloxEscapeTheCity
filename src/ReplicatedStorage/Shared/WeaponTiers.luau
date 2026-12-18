--!strict
-- Tier colours and per-zone loot weights. Pure data and maths: no Roblox globals (colours are RGB 0-255 tables).
-- Super weapons are NOT part of the loot roll; they are found through SuperWeaponService (Configs/Weapons/SuperWeaponSources).

export type Rgb = { r: number, g: number, b: number }
export type Weights = { [string]: number }

local WeaponTiers = {}

-- Ordered lowest to highest. Super is kept in the list but is never rolled (separate task).
WeaponTiers.TIERS = { "Common", "Uncommon", "Rare", "Epic", "Legendary", "Super" } :: { string }
WeaponTiers.ROLLABLE = { "Common", "Uncommon", "Rare", "Epic", "Legendary" } :: { string }
WeaponTiers.ROLLABLE_FLAGS = {
	Common = true,
	Uncommon = true,
	Rare = true,
	Epic = true,
	Legendary = true,
	Super = false,
} :: { [string]: boolean }

WeaponTiers.TIER_COLORS = {
	Common = { r = 158, g = 158, b = 158 }, -- grey
	Uncommon = { r = 76, g = 175, b = 80 }, -- green
	Rare = { r = 33, g = 150, b = 243 }, -- blue
	Epic = { r = 156, g = 39, b = 176 }, -- purple
	Legendary = { r = 255, g = 193, b = 7 }, -- gold
	Super = { r = 255, g = 23, b = 68 }, -- red, super weapons only
} :: { [string]: Rgb }
WeaponTiers.COLORS = WeaponTiers.TIER_COLORS -- older name

-- Relative weights per zone. Better tiers dominate further out. The Gate has no loot roll.
WeaponTiers.ZONE_TIER_WEIGHTS = {
	Downtown = { Common = 70, Uncommon = 25, Rare = 5, Epic = 0, Legendary = 0 },
	Suburbs = { Common = 40, Uncommon = 35, Rare = 20, Epic = 5, Legendary = 0 },
	Industrial = { Common = 20, Uncommon = 30, Rare = 30, Epic = 17, Legendary = 3 },
	Wastes = { Common = 8, Uncommon = 20, Rare = 32, Epic = 28, Legendary = 12 },
	DeadZone = { Common = 0, Uncommon = 5, Rare = 30, Epic = 40, Legendary = 25 },
} :: { [string]: Weights }

-- Array form in ROLLABLE order (derived).
WeaponTiers.ZONE_WEIGHTS = {} :: { [string]: { number } }
for zone, w in pairs(WeaponTiers.ZONE_TIER_WEIGHTS) do
	local arr = {}
	for i, tier in ipairs(WeaponTiers.ROLLABLE) do
		arr[i] = w[tier] or 0
	end
	WeaponTiers.ZONE_WEIGHTS[zone] = arr
end

function WeaponTiers.getColor(tier: any): Rgb
	if type(tier) == "string" and WeaponTiers.TIER_COLORS[tier] then
		return WeaponTiers.TIER_COLORS[tier]
	end
	return WeaponTiers.TIER_COLORS.Common
end

-- Color3 when Color3 exists (Roblox); otherwise the RGB table.
function WeaponTiers.colorOf(tier: any): any
	local c = WeaponTiers.getColor(tier)
	local c3 = (Color3 :: any)
	if c3 ~= nil then
		return c3.fromRGB(c.r, c.g, c.b)
	end
	return c
end

function WeaponTiers.isRollable(tier: any): boolean
	return type(tier) == "string" and WeaponTiers.ROLLABLE_FLAGS[tier] == true
end

-- Weights for a zone as { [tier] = weight }; nil for an unknown zone.
function WeaponTiers.getWeights(zone: any): Weights?
	if type(zone) ~= "string" then
		return nil
	end
	return WeaponTiers.ZONE_TIER_WEIGHTS[zone]
end

-- Deterministic: the same zone and rand01 in [0,1) always give the same tier.
-- nil for an unknown zone or the Gate. `rand01` defaults to math.random().
function WeaponTiers.rollTier(zone: any, rand01: number?): string?
	local w = WeaponTiers.getWeights(zone)
	if not w then
		return nil
	end
	local roll = rand01 or math.random()
	roll = math.clamp(roll, 0, 0.9999999999)
	local total = 0
	for _, tier in ipairs(WeaponTiers.ROLLABLE) do
		total += w[tier] or 0
	end
	local target = roll * total
	local acc = 0
	for _, tier in ipairs(WeaponTiers.ROLLABLE) do
		local v = w[tier] or 0
		acc += v
		if v > 0 and target < acc then
			return tier
		end
	end
	return nil
end

-- Expected tier index (Common = 1 .. Legendary = 5) for a zone.
function WeaponTiers.averageTier(zone: string): number
	local w = WeaponTiers.ZONE_WEIGHTS[zone]
	if not w then
		return 0
	end
	local total, sum = 0, 0
	for i, v in ipairs(w) do
		total += v
		sum += v * i
	end
	return if total > 0 then sum / total else 0
end

-- Ids of every config in `configs` ({[id] = config}) whose tier matches, sorted by id.
function WeaponTiers.weaponsForTier(tier: string, configs: { [string]: any }): { string }
	local out: { string } = {}
	for id, cfg in pairs(configs) do
		if type(cfg) == "table" and cfg.tier == tier then
			table.insert(out, id)
		end
	end
	table.sort(out)
	return out
end

-- Picks a weapon id of `tier` from configs ({[id] = config}). Sorted by id so the result is deterministic
-- for a given rng. If the tier has no weapon, falls back to the nearest lower tier, then higher.
function WeaponTiers.pickWeapon(configs: { [string]: any }, tier: string, rand01: number?): string?
	local byTier: { [string]: { string } } = {}
	for id, cfg in pairs(configs) do
		local t = cfg.tier
		if type(t) == "string" then
			local list = byTier[t] or {}
			byTier[t] = list
			table.insert(list, id)
		end
	end
	local start = table.find(WeaponTiers.ROLLABLE, tier) or 1
	local order = {}
	for i = start, 1, -1 do
		table.insert(order, WeaponTiers.ROLLABLE[i])
	end
	for i = start + 1, #WeaponTiers.ROLLABLE do
		table.insert(order, WeaponTiers.ROLLABLE[i])
	end
	for _, t in ipairs(order) do
		local list = byTier[t]
		if list and #list > 0 then
			table.sort(list)
			local r = rand01 or math.random()
			return list[math.min(#list, math.floor(r * #list) + 1)]
		end
	end
	return nil
end

return WeaponTiers
