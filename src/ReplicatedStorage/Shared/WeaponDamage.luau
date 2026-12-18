--!strict
-- The ONLY damage arithmetic. Guns and melee both go through WeaponDamage.compute.
-- Pure: no Instances, no services.

export type Hit = { distance: number, headshot: boolean, pellets: number }

local FALLOFF_START = 0.5 -- fraction of range where falloff begins
local FALLOFF_MIN = 0.5 -- fraction of damage left at max range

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

return WeaponDamage
