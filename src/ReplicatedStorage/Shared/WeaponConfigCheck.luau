--!strict
-- Pure validation of a weapon config table. Types data is passed in so this has no requires.

export type Types = { TIERS: { string }, AMMO_BY_CLASS: { [string]: string } }

local WeaponConfigCheck = {}

local NUMBER_FIELDS = { "damage", "fireRate", "range", "magSize", "reloadTime", "spread", "pellets", "headshotMultiplier" }

-- Returns (true, "") or (false, reason).
function WeaponConfigCheck.validate(config: any, types: Types): (boolean, string)
	if type(config) ~= "table" then
		return false, "config is not a table"
	end
	for _, key in ipairs(NUMBER_FIELDS) do
		local v = config[key]
		if type(v) ~= "number" or v ~= v then
			return false, "missing or non-numeric field: " .. key
		end
	end
	if type(config.id) ~= "string" or config.id == "" then
		return false, "missing id"
	end
	local expectedAmmo = nil
	if type(config.class) == "string" then
		expectedAmmo = types.AMMO_BY_CLASS[config.class]
	end
	if expectedAmmo == nil then
		return false, "invalid class"
	end
	if config.ammoType ~= expectedAmmo then
		return false, "ammoType does not match class"
	end
	if table.find(types.TIERS, config.tier) == nil then
		return false, "tier not in NAMING.md list"
	end
	if config.damage <= 0 or config.fireRate <= 0 or config.range <= 0 then
		return false, "damage, fireRate and range must be > 0"
	end
	if config.spread < 0 or config.spread >= 90 then
		return false, "spread must be in [0, 90)"
	end
	if config.pellets < 1 or config.pellets % 1 ~= 0 then
		return false, "pellets must be a positive integer"
	end
	if config.headshotMultiplier < 1 then
		return false, "headshotMultiplier must be >= 1"
	end
	if config.splashRadius ~= nil then
		local r = config.splashRadius
		if type(r) ~= "number" or r ~= r or r <= 0 or r > 50 then
			return false, "splashRadius must be a number in (0, 50]"
		end
	end
	if config.penetration ~= nil then
		local p = config.penetration
		if type(p) ~= "number" or p ~= p or p < 0 then
			return false, "penetration must be a number >= 0"
		end
	end
	if config.pierce ~= nil then
		local p = config.pierce
		if type(p) ~= "table" or type(p.maxTargets) ~= "number" or p.maxTargets < 2 or p.maxTargets % 1 ~= 0 then
			return false, "pierce.maxTargets must be an integer >= 2"
		end
		if type(p.falloff) ~= "number" or not (p.falloff > 0 and p.falloff <= 1) then
			return false, "pierce.falloff must be in (0, 1]"
		end
	end
	if config.chain ~= nil then
		local c = config.chain
		if type(c) ~= "table" or type(c.maxJumps) ~= "number" or c.maxJumps < 1 or c.maxJumps % 1 ~= 0 then
			return false, "chain.maxJumps must be an integer >= 1"
		end
		if type(c.range) ~= "number" or not (c.range > 0 and c.range <= 100) then
			return false, "chain.range must be in (0, 100]"
		end
		if type(c.falloff) ~= "number" or not (c.falloff > 0 and c.falloff <= 1) then
			return false, "chain.falloff must be in (0, 1]"
		end
	end
	if config.nightMultiplier ~= nil then
		local n = config.nightMultiplier
		if type(n) ~= "number" or n ~= n or n < 1 or n > 10 then
			return false, "nightMultiplier must be a number in [1, 10]"
		end
	end
	if config.class == "Melee" then
		if config.magSize ~= 0 or config.reloadTime ~= 0 then
			return false, "melee needs magSize 0 and reloadTime 0"
		end
	elseif config.magSize < 1 or config.magSize % 1 ~= 0 or config.reloadTime <= 0 then
		return false, "guns need magSize >= 1 and reloadTime > 0"
	end
	return true, ""
end

return WeaponConfigCheck
