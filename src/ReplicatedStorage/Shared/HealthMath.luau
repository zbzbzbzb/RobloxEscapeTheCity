--!strict
-- Pure health/armour maths. No Instances, no services.

local HealthMath = {}

local function isValidAmount(n: number): boolean
	return n == n and n > 0 -- false for NaN, zero and negatives
end

local function clamp(n: number, lo: number, hi: number): number
	return math.max(lo, math.min(hi, n))
end

-- Armour absorbs damage first; the rest hits health. Nothing goes below 0.
-- Negative, zero or NaN damage is ignored. Returns (newHealth, newArmour, absorbed by armour).
function HealthMath.applyDamage(health: number, armour: number, dmg: number): (number, number, number)
	if not isValidAmount(dmg) then
		return health, armour, 0
	end
	local absorbed = math.min(math.max(armour, 0), dmg)
	local newArmour = math.max(armour - absorbed, 0)
	local newHealth = math.max(health - (dmg - absorbed), 0)
	return newHealth, newArmour, absorbed
end

-- Adds healing, clamped to [0, max]. Invalid amounts change nothing.
function HealthMath.heal(health: number, max: number, amount: number): number
	if not isValidAmount(amount) then
		return health
	end
	return clamp(health + amount, 0, max)
end

function HealthMath.addArmour(armour: number, max: number, amount: number): number
	if not isValidAmount(amount) then
		return armour
	end
	return clamp(armour + amount, 0, max)
end

-- A lethal hit puts the player down only if a teammate can revive them and they are not down already.
function HealthMath.shouldGoDowned(health: number, aliveTeammates: number, alreadyDowned: boolean): boolean
	return health <= 0 and aliveTeammates > 0 and not alreadyDowned
end

-- Picks the respawn point: the named checkpoint if it exists, else the "DowntownSpawn" entry.
-- Returns (point or nil if even the fallback is missing, name used).
function HealthMath.pickRespawnPoint<T>(checkpoints: { [string]: T }, lastCheckpointName: string?): (T?, string)
	if lastCheckpointName ~= nil then
		local found = checkpoints[lastCheckpointName]
		if found ~= nil then
			return found, lastCheckpointName
		end
	end
	return checkpoints.DowntownSpawn, "DowntownSpawn"
end

return HealthMath
