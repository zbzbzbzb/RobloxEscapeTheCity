--!strict
-- Pure maths for the special effects of super weapons: night bonus, piercing, chain lightning.
-- Numbers come from the weapon config (nightMultiplier, pierce, chain). No Instances.

export type ChainCandidate = { model: any, x: number, y: number, z: number }
export type Vec3 = { x: number, y: number, z: number }
export type ChainHit = { model: any, damage: number, jump: number }

local SuperWeaponMath = {}

local function isNumber(v: any): boolean
	return type(v) == "number" and v == v
end

local function round2(v: number): number
	return math.floor(v * 100 + 0.5) / 100
end

function SuperWeaponMath.isSuper(config: any): boolean
	return type(config) == "table" and config.tier == "Super"
end

-- Damage multiplier against a monster. nightMultiplier only applies to night monsters; bad input gives 1.
function SuperWeaponMath.nightMultiplier(config: any, isNightMonster: boolean): number
	if type(config) ~= "table" or isNightMonster ~= true then
		return 1
	end
	local m = config.nightMultiplier
	if isNumber(m) and m >= 1 then
		return m
	end
	return 1
end

function SuperWeaponMath.scaleForNight(config: any, amount: number, isNightMonster: boolean): number
	if not isNumber(amount) or amount <= 0 then
		return 0
	end
	return round2(amount * SuperWeaponMath.nightMultiplier(config, isNightMonster))
end

-- Max models one shot passes through (1 when the weapon does not pierce).
function SuperWeaponMath.pierceLimit(config: any): number
	if type(config) == "table" and type(config.pierce) == "table" and isNumber(config.pierce.maxTargets) then
		return math.max(1, config.pierce.maxTargets)
	end
	return 1
end

-- Raw damage for the nth model along the shot (0 = first). Beyond the limit or on bad input: 0.
function SuperWeaponMath.pierceDamage(config: any, baseDamage: number, index: number): number
	if not isNumber(baseDamage) or baseDamage <= 0 or not isNumber(index) or index < 0 or index % 1 ~= 0 then
		return 0
	end
	if index >= SuperWeaponMath.pierceLimit(config) then
		return 0
	end
	local falloff = if type(config) == "table" and type(config.pierce) == "table" then config.pierce.falloff else 1
	if not isNumber(falloff) then
		return 0
	end
	return round2(baseDamage * falloff ^ index)
end

-- Chain lightning. The primary target is hit by the normal shot; this plans the arcs that follow.
-- Each jump goes to the nearest unvisited candidate within chain.range of the PREVIOUS target (start = the
-- primary target's position), at most chain.maxJumps jumps, damage = baseDamage * falloff^jump.
-- `primary` and `shooter` are never chosen. Returns hits in jump order (jump 1, 2, ...).
function SuperWeaponMath.chainPlan(config: any, base: number, start: Vec3, cands: { ChainCandidate }, primary: any, shooter: any): { ChainHit }
	local out: { ChainHit } = {}
	if type(config) ~= "table" or type(config.chain) ~= "table" or not isNumber(base) or base <= 0 then
		return out
	end
	local chain = config.chain
	if not (isNumber(chain.maxJumps) and isNumber(chain.range) and isNumber(chain.falloff)) then
		return out
	end
	local visited: { [any]: boolean } = {}
	if primary ~= nil then
		visited[primary] = true
	end
	if shooter ~= nil then
		visited[shooter] = true
	end
	local cx, cy, cz = start.x, start.y, start.z
	for jump = 1, chain.maxJumps do
		local bestModel, bestDist, bx, by, bz = nil, math.huge, 0, 0, 0
		for _, c in ipairs(cands) do
			if c.model ~= nil and not visited[c.model] and isNumber(c.x) and isNumber(c.y) and isNumber(c.z) then
				local dx, dy, dz = c.x - cx, c.y - cy, c.z - cz
				local d = math.sqrt(dx * dx + dy * dy + dz * dz)
				if d <= chain.range and d < bestDist then
					bestModel, bestDist, bx, by, bz = c.model, d, c.x, c.y, c.z
				end
			end
		end
		if bestModel == nil then
			break
		end
		visited[bestModel] = true
		table.insert(out, { model = bestModel, damage = round2(base * chain.falloff ^ jump), jump = jump })
		cx, cy, cz = bx, by, bz
	end
	return out
end

return SuperWeaponMath
