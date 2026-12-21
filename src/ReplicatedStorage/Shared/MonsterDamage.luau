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

-- True when the attacker stands behind the monster. look/from/to are {x,y,z} (only x,z used).
-- look = the monster's facing, monsterPos / attackerPos = positions. Degenerate input gives false.
function MonsterDamage.isBackHit(look: any, monsterPos: any, attackerPos: any): boolean
	if type(look) ~= "table" or type(monsterPos) ~= "table" or type(attackerPos) ~= "table" then
		return false
	end
	local lx, lz = look.x, look.z
	local dx, dz = attackerPos.x - monsterPos.x, attackerPos.z - monsterPos.z
	if not (isNumber(lx) and isNumber(lz) and isNumber(dx) and isNumber(dz)) then
		return false
	end
	local ll, dl = math.sqrt(lx * lx + lz * lz), math.sqrt(dx * dx + dz * dz)
	if ll < 1e-6 or dl < 1e-6 then
		return false
	end
	local cos = (lx * dx + lz * dz) / (ll * dl)
	return cos <= math.cos(math.rad(Config.BACK_HIT_MIN_ANGLE))
end

-- Raw damage of a vehicle ram at `speed` studs/s. 0 below RAM_MIN_SPEED or for bad input.
function MonsterDamage.ramRaw(speed: number): number
	if not isNumber(speed) or speed < Config.RAM_MIN_SPEED then
		return 0
	end
	return speed * Config.RAM_DAMAGE_PER_SPEED
end

-- Damage dealt to a monster. profile = { resistance, armourClass, energyOnly?, backMultiplier?, ramMultiplier? }.
-- hit (optional) = { back: boolean?, ram: boolean? }. Never negative, never heals.
--  * energyOnly profiles take 0 unless weaponConfig.ammoType == ENERGY_AMMO.
--  * back hits multiply by backMultiplier; rams multiply by ramMultiplier and ignore the armour penalty.
function MonsterDamage.apply(rawDamage: number, weaponConfig: any, profile: any, hit: any?): number
	if not isNumber(rawDamage) or rawDamage <= 0 or type(profile) ~= "table" then
		return 0
	end
	local isRam = type(hit) == "table" and hit.ram == true
	if profile.energyOnly == true then
		-- A ram is not an energy weapon either, so a Wraith ignores vehicles.
		if isRam or type(weaponConfig) ~= "table" then
			return 0
		end
		local uv = (Config.UV_WEAPON_IDS :: { [string]: boolean })[weaponConfig.id]
		if weaponConfig.ammoType ~= Config.ENERGY_AMMO and uv ~= true then
			return 0
		end
	end
	local pen = if isRam then math.max(MonsterDamage.penetrationOf(weaponConfig), Config.TIER_PENETRATION.Super) else MonsterDamage.penetrationOf(weaponConfig)
	local m = MonsterDamage.multiplier(pen, profile.armourClass, profile.resistance)
	if isRam and isNumber(profile.ramMultiplier) and profile.ramMultiplier > 1 then
		m = m * profile.ramMultiplier
	elseif type(hit) == "table" and hit.back == true and isNumber(profile.backMultiplier) and profile.backMultiplier > 1 then
		m = m * profile.backMultiplier
	end
	return math.floor(rawDamage * m * 100 + 0.5) / 100
end

-- Damage of a vehicle ram on a monster profile (see ramRaw). Convenience for the server.
function MonsterDamage.ram(speed: number, profile: any): number
	return MonsterDamage.apply(MonsterDamage.ramRaw(speed), { tier = "Super" }, profile, { ram = true })
end

return MonsterDamage
