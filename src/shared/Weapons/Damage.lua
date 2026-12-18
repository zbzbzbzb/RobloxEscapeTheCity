-- The single damage pipeline. Guns and melee BOTH call Damage.apply.
-- hitInfo = { distance = number, headshot = bool, pellets = number (hits, default 1) }
-- Falloff: guns lose damage linearly from falloffStart*range to range, down to
-- falloffMin of base damage (config.falloffStart default 0.5, falloffMin default 0.5).
-- Melee has no falloff.
local Damage = {}

function Damage.falloff(config, distance)
	if config.class == "melee" or type(distance) ~= "number" then
		return 1
	end
	local startFrac = config.falloffStart or 0.5
	local minMul = config.falloffMin or 0.5
	local s = startFrac * config.range
	if distance <= s then return 1 end
	if distance >= config.range then return minMul end
	local t = (distance - s) / (config.range - s)
	return 1 - t * (1 - minMul)
end

function Damage.apply(config, hitInfo)
	hitInfo = hitInfo or {}
	local dmg = config.damage * Damage.falloff(config, hitInfo.distance)
	if hitInfo.headshot then
		dmg = dmg * (config.headshotMultiplier or 1)
	end
	local n = hitInfo.pellets or 1
	if n < 0 then n = 0 end
	if n > (config.pellets or 1) then n = config.pellets or 1 end
	dmg = dmg * n
	return math.floor(dmg * 100 + 0.5) / 100
end

return Damage
