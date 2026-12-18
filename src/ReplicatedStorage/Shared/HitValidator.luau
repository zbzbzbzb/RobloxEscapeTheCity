--!strict
-- First gate for a client-reported hit. The server must still do its own raycast/overlap.
-- Vectors are { x, y, z } tables so this stays pure.

export type Vec = { x: number, y: number, z: number }
export type Claim = {
	config: any,
	now: number,
	lastShotTime: number?,
	shooterId: number,
	shooterAlive: boolean,
	targetId: number,
	shooterPos: Vec,
	targetPos: Vec,
	targetRadius: number, -- body size, so close shots at a limb are not rejected
	direction: Vec, -- aim direction from the shooter's origin
}

local HitValidator = {}

HitValidator.RANGE_TOLERANCE = 3 -- studs of lag slack
HitValidator.ANGLE_TOLERANCE = 3 -- degrees of slack added to spread
HitValidator.FIRE_RATE_TOLERANCE = 0.9 -- allow 10% timing jitter

local function dot(a: Vec, b: Vec): number
	return a.x * b.x + a.y * b.y + a.z * b.z
end

local function length(a: Vec): number
	return math.sqrt(dot(a, a))
end

local function isFinite(n: any): boolean
	return type(n) == "number" and n == n and math.abs(n) < 1e9
end

local function isVec(v: any): boolean
	return type(v) == "table" and isFinite(v.x) and isFinite(v.y) and isFinite(v.z)
end

function HitValidator.angleBetween(a: Vec, b: Vec): number
	local la, lb = length(a), length(b)
	if la == 0 or lb == 0 then
		return 0
	end
	return math.deg(math.acos(math.clamp(dot(a, b) / (la * lb), -1, 1)))
end

-- Returns (true, "") or (false, reason).
function HitValidator.validate(claim: Claim): (boolean, string)
	local config = claim.config
	if type(config) ~= "table" or not isFinite(claim.now) then
		return false, "bad_claim"
	end
	if not isVec(claim.shooterPos) or not isVec(claim.targetPos) or not isVec(claim.direction) then
		return false, "bad_vector"
	end
	if not isFinite(claim.targetRadius) or claim.targetRadius < 0 then
		return false, "bad_claim"
	end
	if not claim.shooterAlive then
		return false, "shooter_dead"
	end
	if claim.shooterId == claim.targetId then
		return false, "self_hit"
	end
	local last = claim.lastShotTime
	if last ~= nil and claim.now - last < (1 / config.fireRate) * HitValidator.FIRE_RATE_TOLERANCE then
		return false, "rate_limited"
	end
	local toTarget: Vec = {
		x = claim.targetPos.x - claim.shooterPos.x,
		y = claim.targetPos.y - claim.shooterPos.y,
		z = claim.targetPos.z - claim.shooterPos.z,
	}
	local dist = length(toTarget)
	if dist > config.range + HitValidator.RANGE_TOLERANCE + claim.targetRadius then
		return false, "out_of_range"
	end
	if length(claim.direction) == 0 then
		return false, "bad_vector"
	end
	if dist > 0 then
		local bodyAngle = math.deg(math.atan2(claim.targetRadius, dist))
		local limit = config.spread + HitValidator.ANGLE_TOLERANCE + bodyAngle
		if HitValidator.angleBetween(claim.direction, toTarget) > limit then
			return false, "outside_cone"
		end
	end
	return true, ""
end

return HitValidator
