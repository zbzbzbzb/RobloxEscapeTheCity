--!strict
-- The ONLY damage arithmetic. Guns and melee both go through WeaponDamage.compute.
-- Pure: no Instances, no services.

export type Hit = { distance: number, headshot: boolean, pellets: number }

local Balance = require(script.Parent.Parent.Configs.Monsters.CombatBalanceConfig)
local FALLOFF_START = Balance.FALLOFF_START
local FALLOFF_MIN = Balance.FALLOFF_MIN

local WeaponDamage = {}

-- Guns lose damage linearly from FALLOFF_START * range to range. Melee has none.
function WeaponDamage.falloff(config: any, distance: number): number
	if config.class == "Melee" or distance ~= distance then
		return 1
	end
	local startAt = FALLOFF_START * config.range
	if distance <= startAt then
		return 1
	end
	if distance >= config.range then
		return FALLOFF_MIN
	end
	local t = (distance - startAt) / (config.range - startAt)
	return 1 - t * (1 - FALLOFF_MIN)
end

-- Total damage for one shot. Pellets are clamped to [0, config.pellets]; invalid input gives 0.
function WeaponDamage.compute(config: any, hit: Hit): number
	local n = hit.pellets
	if n ~= n then
		return 0
	end
	n = math.clamp(n, 0, config.pellets)
	local dmg = config.damage * WeaponDamage.falloff(config, hit.distance)
	if hit.headshot then
		dmg = dmg * config.headshotMultiplier
	end
	return math.floor(dmg * n * 100 + 0.5) / 100
end

local SPLASH_EDGE = Balance.SPLASH_EDGE

-- Damage to one model at `distance` studs from the blast centre. Full at the centre, 50% at the edge, 0 outside.
function WeaponDamage.splash(config: any, distance: number): number
	local radius = config.splashRadius
	if type(radius) ~= "number" or radius <= 0 or distance ~= distance or distance < 0 or distance > radius then
		return 0
	end
	local scale = 1 - (1 - SPLASH_EDGE) * (distance / radius)
	return math.floor(config.damage * scale * 100 + 0.5) / 100
end

return WeaponDamage
