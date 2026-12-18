-- Server-side sanity check for a client-reported hit. Pure Lua 5.1.
-- Vectors are {x=,y=,z=} tables. This is only the first gate; the server must
-- still do its own raycast/overlap check before applying damage.
local function req(name)
	if script and script.Parent then
		return require(script.Parent[name])
	end
	return require("Weapons." .. name)
end
local WeaponConfig = req("WeaponConfig")

local HitValidator = {}

HitValidator.RANGE_TOLERANCE = 3        -- units of lag/position slack
HitValidator.ANGLE_TOLERANCE = 3        -- degrees of slack added to spread
HitValidator.FIRE_RATE_TOLERANCE = 0.9  -- allow 10% timing jitter

local function sub(a, b) return { x = a.x - b.x, y = a.y - b.y, z = a.z - b.z } end
local function dot(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end
local function len(a) return math.sqrt(dot(a, a)) end

local function isVec(v)
	return type(v) == "table" and type(v.x) == "number" and type(v.y) == "number" and type(v.z) == "number"
end

function HitValidator.angleBetween(a, b)
	local la, lb = len(a), len(b)
	if la == 0 or lb == 0 then return 0 end
	local c = dot(a, b) / (la * lb)
	if c > 1 then c = 1 elseif c < -1 then c = -1 end
	return math.deg(math.acos(c))
end

-- claim = {
--   weaponId, now, lastShotTime (nil if none),
--   shooter = {id, pos, alive}, target = {id, pos},
--   direction = {x,y,z} reported aim direction,
-- }
-- Returns true, or false + reason string.
function HitValidator.validate(claim)
	if type(claim) ~= "table" then return false, "bad_claim" end
	local config = type(claim.weaponId) == "string" and WeaponConfig.weapons[claim.weaponId] or nil
	if not config then return false, "unknown_weapon" end

	local shooter, target = claim.shooter, claim.target
	if type(shooter) ~= "table" or type(target) ~= "table" then return false, "bad_claim" end
	if not isVec(shooter.pos) or not isVec(target.pos) or not isVec(claim.direction) then
		return false, "bad_vector"
	end
	if type(claim.now) ~= "number" then return false, "bad_claim" end

	if not shooter.alive then return false, "shooter_dead" end
	if shooter.id ~= nil and shooter.id == target.id then return false, "self_hit" end

	if claim.lastShotTime ~= nil then
		local minGap = (1 / config.fireRate) * HitValidator.FIRE_RATE_TOLERANCE
		if claim.now - claim.lastShotTime < minGap then
			return false, "rate_limited"
		end
	end

	local toTarget = sub(target.pos, shooter.pos)
	local dist = len(toTarget)
	if dist > config.range + HitValidator.RANGE_TOLERANCE then
		return false, "out_of_range"
	end

	if len(claim.direction) == 0 then return false, "bad_vector" end
	if dist > 0 then
		local angle = HitValidator.angleBetween(claim.direction, toTarget)
		if angle > config.spread + HitValidator.ANGLE_TOLERANCE then
			return false, "outside_spread"
		end
	end

	return true
end

return HitValidator
