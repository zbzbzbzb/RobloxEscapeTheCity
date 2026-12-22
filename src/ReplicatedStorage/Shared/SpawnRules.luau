--!strict
-- Pure spawn rules for the zone monster spawner. No Roblox APIs: positions are { x, y, z } tables.
-- All numbers come from SpawnConfig / CombatBalanceConfig / MonsterAiConfig.

local Spawn = require(script.Parent.Parent.Configs.Monsters.SpawnConfig)
local Balance = require(script.Parent.Parent.Configs.Monsters.CombatBalanceConfig)
local Ai = require(script.Parent.Parent.Configs.Monsters.MonsterAiConfig)
local CoopScaling = require(script.Parent.CoopScaling)
local SafehouseRules = require(script.Parent.SafehouseRules)
local InteriorPlan = require(script.Parent.InteriorPlan)

local SpawnRules = {}

SpawnRules.BUILDING_MARGIN = 2 -- studs kept between a spawn point and any building footprint (indoors, roofs)

local HP_PER_LEVEL = Spawn.HP_PER_LEVEL
local DAMAGE_PER_LEVEL = Spawn.DAMAGE_PER_LEVEL

local function isNumber(v: any): boolean
	return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function isPos(p: any): boolean
	return type(p) == "table" and isNumber(p.x) and isNumber(p.y) and isNumber(p.z)
end

local function dist(a: any, b: any): number
	local dx, dy, dz = a.x - b.x, a.y - b.y, a.z - b.z
	return math.sqrt(dx * dx + dy * dy + dz * dz)
end

local function roll(rand01: any): number
	if type(rand01) ~= "function" then
		return 0.5
	end
	local ok, v = pcall(rand01)
	if not ok or not isNumber(v) then
		return 0.5
	end
	return math.clamp(v, 0, 0.999999)
end

local function zoneCfg(zone: any): any
	if type(zone) ~= "string" then
		return nil
	end
	return Spawn.ZONES[zone]
end

local function entryFor(zone: any, monsterId: any): any
	local z = zoneCfg(zone)
	if z == nil then
		return nil
	end
	for _, e in ipairs(z.monsters) do
		if e.id == monsterId then
			return e
		end
	end
	return nil
end

-- True when monsterId may spawn in zone during phase.
function SpawnRules.canSpawn(zone: any, phase: any, monsterId: any): boolean
	local e = entryFor(zone, monsterId)
	if e == nil or type(phase) ~= "string" then
		return false
	end
	return e.phases[phase] == true
end

-- True for monsters that only appear at night/dusk (no "day" phase entry): despawn at dawn.
function SpawnRules.isNightOnly(zone: any, monsterId: any): boolean
	local e = entryFor(zone, monsterId)
	if e == nil then
		return false
	end
	return e.phases.day ~= true
end

-- Monsters to spawn this attempt: list of { id, level }. Never exceeds either cap.
-- counts = { perPlayer = live monsters of the target player, server = live monsters on server }.
function SpawnRules.spawnPlan(zone: any, phase: any, counts: any, rand01: any): { { id: string, level: number } }
	local plan = {}
	local z = zoneCfg(zone)
	if z == nil or type(phase) ~= "string" or type(counts) ~= "table" then
		return plan
	end
	local perPlayer, server = counts.perPlayer, counts.server
	if not isNumber(perPlayer) or not isNumber(server) then
		return plan
	end
	-- Co-op: counts.players (players fighting together, optional) scales batch size and both caps.
	local players = counts.players
	local room = math.min(
		CoopScaling.playerCap(Spawn.MAX_PER_PLAYER, players) - perPlayer,
		CoopScaling.serverCap(Spawn.MAX_PER_SERVER, players) - server
	)
	if room <= 0 then
		return plan
	end
	local allowed, total = {}, 0
	for _, e in ipairs(z.monsters) do
		if e.phases[phase] == true and e.weight > 0 then
			table.insert(allowed, e)
			total += e.weight
		end
	end
	if #allowed == 0 then
		return plan
	end
	local night = phase == "night"
	local n = z.batch
	local lvlMult = 1
	if night then
		n = math.floor(z.batch * z.nightCountMult + 0.5)
		lvlMult = z.nightLevelMult
	end
	n = math.min(CoopScaling.batch(n, players), math.floor(room))
	local lo = math.floor(z.levelMin * lvlMult + 0.5)
	local hi = math.floor(z.levelMax * lvlMult + 0.5)
	for _ = 1, n do
		local pick = roll(rand01) * total
		local chosen = allowed[#allowed]
		local acc = 0
		for _, e in ipairs(allowed) do
			acc += e.weight
			if pick < acc then
				chosen = e
				break
			end
		end
		local level = lo + math.floor(roll(rand01) * (hi - lo + 1))
		table.insert(plan, { id = chosen.id, level = level })
	end
	return plan
end

-- Candidate points around a player: uniform over the ring between MIN_SPAWN_DISTANCE and
-- MAX_SPAWN_DISTANCE (with a small margin), so the hit rate does not depend on zone size.
-- Returns a list of { x, y, z } with y = center.y (the caller snaps them to the ground).
function SpawnRules.ringCandidates(center: any, count: any, rand01: any): { any }
	local out = {}
	if not isPos(center) or not isNumber(count) then
		return out
	end
	local rMin = Spawn.MIN_SPAWN_DISTANCE + 2
	local rMax = Spawn.MAX_SPAWN_DISTANCE - 2
	for _ = 1, math.min(math.floor(count), 64) do
		local angle = roll(rand01) * 2 * math.pi
		-- sqrt keeps points uniform over the ring area
		local r = math.sqrt(rMin * rMin + roll(rand01) * (rMax * rMax - rMin * rMin))
		table.insert(out, { x = center.x + math.cos(angle) * r, y = center.y, z = center.z + math.sin(angle) * r })
	end
	return out
end

-- Picks a candidate point inside the min/max ring of the TARGET player (players[targetIndex]),
-- at least min distance from every player, and not visible to any player.
-- If targetIndex is nil, any player's ring qualifies (first one is credited).
-- Returns point, playerIndex (or nil). isVisibleFn(point, player) -> true when the player can see it.
function SpawnRules.pickSpawnPoint(
	candidates: any,
	players: any,
	isVisibleFn: any,
	rand01: any,
	targetIndex: number?
): (any, number?)
	if type(candidates) ~= "table" or type(players) ~= "table" or type(isVisibleFn) ~= "function" then
		return nil, nil
	end
	if targetIndex ~= nil then
		local t = players[targetIndex]
		if type(t) ~= "table" or not isPos(t.pos) then
			return nil, nil
		end
	end
	local valid = {}
	for _, c in ipairs(candidates) do
		if isPos(c) and not SafehouseRules.blocksSpawn(c.x, c.z) and not InteriorPlan.insideFootprint(c.x, c.z, SpawnRules.BUILDING_MARGIN) then -- never inside a safehouse (radius + margin), nor inside or on a building
			local near, ok = nil, true
			for i, p in ipairs(players) do
				if type(p) == "table" and isPos(p.pos) then
					local d = dist(c, p.pos)
					if d < Spawn.MIN_SPAWN_DISTANCE then
						ok = false
						break
					end
					if d <= Spawn.MAX_SPAWN_DISTANCE and near == nil and (targetIndex == nil or i == targetIndex) then
						near = i
					end
					local vok, seen = pcall(isVisibleFn, c, p)
					if not vok or seen then
						ok = false
						break
					end
				end
			end
			if ok and near ~= nil then
				table.insert(valid, { point = c, index = near })
			end
		end
	end
	if #valid == 0 then
		return nil, nil
	end
	local v = valid[math.floor(roll(rand01) * #valid) + 1]
	return v.point, v.index
end

-- monster = { id, nightOnly, pos }. Despawn night-only types at dawn/day, and anything
-- farther than DESPAWN_DISTANCE from every player.
function SpawnRules.shouldDespawn(monster: any, phase: any, playerPositions: any): boolean
	if type(monster) ~= "table" then
		return false
	end
	if monster.nightOnly == true and (phase == "dawn" or phase == "day") then
		return true
	end
	if not isPos(monster.pos) or type(playerPositions) ~= "table" then
		return false
	end
	local any = false
	for _, p in ipairs(playerPositions) do
		if isPos(p) then
			any = true
			if dist(monster.pos, p) <= Spawn.DESPAWN_DISTANCE then
				return false
			end
		end
	end
	return any
end

-- Scaled stats for a monster id at a level (levels below 1 count as 1). nil for unknown ids.
function SpawnRules.levelStats(id: any, level: any): { hp: number, damage: number, level: number }?
	if type(id) ~= "string" then
		return nil
	end
	local b, a = Balance.MONSTERS[id], Ai.MONSTERS[id]
	if b == nil or a == nil then
		return nil
	end
	local lv = 1
	if isNumber(level) then
		lv = math.max(1, math.floor(level))
	end
	return {
		level = lv,
		hp = b.hp * (1 + HP_PER_LEVEL * (lv - 1)),
		damage = a.attackDamage * (1 + DAMAGE_PER_LEVEL * (lv - 1)),
	}
end

-- Night buff for a zone. base = { hp, damage, speed }. Only phase "night" in a zone with
-- nightStatMult (all > 1) is buffed; otherwise base is returned unchanged. multOverride replaces the zone mult.
-- Returns { hp, damage, speed, buffed } (a new table; base is not modified).
function SpawnRules.phaseStats(zone: any, phase: any, base: any, multOverride: any?): { hp: number, damage: number, speed: number, buffed: boolean }
	local hp, dmg, spd = base.hp, base.damage, base.speed
	local z = zoneCfg(zone)
	local m: any = multOverride or (z and z.nightStatMult)
	if phase == "night" and type(m) == "table" and isNumber(m.hp) and isNumber(m.damage) and isNumber(m.speed) and m.hp > 1 and m.damage > 1 and m.speed > 1 then
		return { hp = hp * m.hp, damage = dmg * m.damage, speed = spd * m.speed, buffed = true }
	end
	return { hp = hp, damage = dmg, speed = spd, buffed = false }
end

return SpawnRules
