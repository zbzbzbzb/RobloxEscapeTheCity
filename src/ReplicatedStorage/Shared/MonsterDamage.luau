--!strict
-- Scales raw weapon damage by monster resistance and armour class. Pure: no Instances.
-- Every number comes from CombatBalanceConfig.

local Config = require(script.Parent.Parent.Configs.Monsters.CombatBalanceConfig)

local MonsterDamage = {}

local function isNumber(v: any): boolean
	return type(v) == "number" and v == v
end

-- Weapon penetration: optional config.penetration overrides the tier default. Unknown tier gives 0.
function MonsterDamage.penetrationOf(weaponConfig: any): number
	if type(weaponConfig) ~= "table" then
		return 0
	end
	if weaponConfig.penetration ~= nil then
		if isNumber(weaponConfig.penetration) then
			return weaponConfig.penetration
		end
		return 0
	end
	local tiers = Config.TIER_PENETRATION :: { [string]: number }
	local p = if type(weaponConfig.tier) == "string" then tiers[weaponConfig.tier] else nil
	return p or 0
end

-- Damage multiplier in [0, 1]. armourClass may be a number or an ARMOUR_CLASSES key. Bad input gives 0.
function MonsterDamage.multiplier(penetration: number, armourClass: any, resistance: number): number
	if not isNumber(penetration) or not isNumber(resistance) then
		return 0
	end
	local class: any = armourClass
	if type(class) == "string" then
		class = (Config.ARMOUR_CLASSES :: { [string]: number })[class]
	end
	if not isNumber(class) then
		return 0
	end
	local res = math.clamp(resistance, 0, Config.MAX_RESISTANCE)
	local m = 1 - res
	if penetration < class then
		m = m * Config.UNDER_PENETRATION_MULTIPLIER
	end
	return m
end

-- Damage dealt to a monster. profile = { resistance, armourClass }. Never negative, never heals.
function MonsterDamage.apply(rawDamage: number, weaponConfig: any, profile: any): number
	if not isNumber(rawDamage) or rawDamage <= 0 or type(profile) ~= "table" then
		return 0
	end
	local m = MonsterDamage.multiplier(MonsterDamage.penetrationOf(weaponConfig), profile.armourClass, profile.resistance)
	return math.floor(rawDamage * m * 100 + 0.5) / 100
end

return MonsterDamage
