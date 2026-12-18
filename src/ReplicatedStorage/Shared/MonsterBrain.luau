--!strict
-- Pure monster AI logic: detection, target choice, state machine, activity radius, throttling.
-- No Roblox APIs. Positions and directions are plain { x = , y = , z = } tables.
-- The server (MonsterAiService) gathers the facts (line of sight, wander point, ...) and passes them in.

local MonsterBrain = {}

MonsterBrain.IDLE = "Idle"
MonsterBrain.WANDER = "Wander"
MonsterBrain.CHASE = "Chase"
MonsterBrain.ATTACK = "Attack"
MonsterBrain.GIVE_UP = "GiveUp"
MonsterBrain.RETURN = "Return"

local function dist(a: any, b: any): number
	local dx, dy, dz = a.x - b.x, a.y - b.y, a.z - b.z
	return math.sqrt(dx * dx + dy * dy + dz * dz)
end
MonsterBrain.distance = dist

-- Ground-plane distance (ignores height), used for ranges so hills do not break detection.
local function flatDist(a: any, b: any): number
	local dx, dz = a.x - b.x, a.z - b.z
	return math.sqrt(dx * dx + dz * dz)
end
MonsterBrain.flatDistance = flatDist

-- Sight: within sightRange, inside the cone (sightAngle = total width in degrees) and with a clear line.
function MonsterBrain.canSee(monsterPos: any, lookDir: any, targetPos: any, stats: any, hasLineOfSight: boolean): boolean
	if not hasLineOfSight then
		return false
	end
	local d = dist(monsterPos, targetPos)
	if d > stats.sightRange then
		return false
	end
	if d < 0.001 then
		return true
	end
	local ll = math.sqrt(lookDir.x * lookDir.x + lookDir.y * lookDir.y + lookDir.z * lookDir.z)
	if ll < 0.001 then
		return false
	end
	local dot = ((targetPos.x - monsterPos.x) * lookDir.x + (targetPos.y - monsterPos.y) * lookDir.y + (targetPos.z - monsterPos.z) * lookDir.z) / (d * ll)
	local half = math.rad(stats.sightAngle / 2)
	return dot >= math.cos(half) - 1e-9
end

-- Hearing: audible when within hearingRange * loudness. Walls do not block sound.
function MonsterBrain.canHear(monsterPos: any, soundPos: any, loudness: number, stats: any): boolean
	if loudness == nil or loudness <= 0 then
		return false
	end
	return dist(monsterPos, soundPos) <= stats.hearingRange * loudness
end

-- monster = { pos, look, stats }; players = list of { id, pos, alive, downed, hasLineOfSight, noise? }
-- noise = loudness number of a recent sound made at the player's position.
-- Returns (nearest detectable living, non-downed player or nil, "sight" | "sound" | nil).
function MonsterBrain.pickTarget(monster: any, players: { any }): (any, string?)
	local best: any = nil
	local bestHow: string? = nil
	local bestD = math.huge
	for _, p in ipairs(players) do
		if p.alive and not p.downed then
			local how: string? = nil
			if MonsterBrain.canSee(monster.pos, monster.look, p.pos, monster.stats, p.hasLineOfSight == true) then
				how = "sight"
			elseif p.noise and MonsterBrain.canHear(monster.pos, p.pos, p.noise, monster.stats) then
				how = "sound"
			end
			if how then
				local d = dist(monster.pos, p.pos)
				if d < bestD then
					best, bestHow, bestD = p, how, d
				end
			end
		end
	end
	return best, bestHow
end

-- True when the monster is within radius of any player position (squared compare, no sqrt).
function MonsterBrain.shouldBeActive(monsterPos: any, playerPositions: { any }, radius: number): boolean
	local r2 = radius * radius
	for _, p in ipairs(playerPositions) do
		local dx, dy, dz = monsterPos.x - p.x, monsterPos.y - p.y, monsterPos.z - p.z
		if dx * dx + dy * dy + dz * dz <= r2 then
			return true
		end
	end
	return false
end

-- Throttle: the scheduler runs schedulerHz times/s. Each monster is updated every `period` frames,
-- staggered by its index so N monsters spread evenly across frames.
function MonsterBrain.updatePeriod(schedulerHz: number, tickRate: number): number
	return math.max(1, math.floor(schedulerHz / tickRate + 0.5))
end

function MonsterBrain.shouldUpdate(index: number, frame: number, period: number): boolean
	return (frame + index) % period == 0
end

-- Indices (1..count) due on this frame, capped at maxPerFrame (nil = no cap).
function MonsterBrain.dueIndices(count: number, frame: number, period: number, maxPerFrame: number?): { number }
	local out = {}
	for i = 1, count do
		if MonsterBrain.shouldUpdate(i, frame, period) then
			out[#out + 1] = i
			if maxPerFrame and #out >= maxPerFrame then
				break
			end
		end
	end
	return out
end

function MonsterBrain.newState(home: any, now: number): any
	return {
		mode = "Idle",
		home = home,
		targetId = nil,
		lastSeen = -1e9,
		lastAttack = -1e9,
		nextWanderAt = now,
		wanderUntil = 0,
	}
end

local function copy(s: any): any
	local c = {}
	for k, v in pairs(s) do
		c[k] = v
	end
	return c
end

-- State machine. state from newState; now in seconds. ctx:
--   pos, stats, config? (IDLE_MIN.. optional), home
--   target = { id, pos, alive, downed } or nil   (the player being tracked or newly detected)
--   detected = boolean (target seen or heard this update)
--   wanderPoint = {x,y,z}? (server-chosen random point, used when starting a wander)
--   idleTime = number? (seconds to idle before next wander)
-- Returns (newState, action). action = { kind = "None"|"Stop"|"MoveTo"|"Attack", pos?, targetId? }
function MonsterBrain.step(state: any, ctx: any, now: number): (any, any)
	local s = copy(state)
	local stats = ctx.stats
	local target = ctx.target
	local valid = target ~= nil and target.alive and not target.downed
	local mode = s.mode
	local hysteresis = ctx.hysteresis or 1.15

	if mode == "Idle" or mode == "Wander" or mode == "Return" then
		if valid and ctx.detected then
			s.mode, s.targetId, s.lastSeen = "Chase", target.id, now
			return s, { kind = "MoveTo", pos = target.pos, targetId = target.id }
		end
	end

	if s.mode == "Idle" then
		if now >= s.nextWanderAt and ctx.wanderPoint then
			s.mode = "Wander"
			s.wanderTarget = ctx.wanderPoint
			s.wanderUntil = now + (ctx.wanderTimeout or 8)
			return s, { kind = "MoveTo", pos = ctx.wanderPoint }
		end
		return s, { kind = "None" }
	elseif s.mode == "Wander" then
		local wt = s.wanderTarget
		if wt == nil or flatDist(ctx.pos, wt) <= (ctx.reached or 3) or now >= s.wanderUntil then
			s.mode, s.wanderTarget = "Idle", nil
			s.nextWanderAt = now + (ctx.idleTime or 3)
			return s, { kind = "Stop" }
		end
		return s, { kind = "MoveTo", pos = wt }
	elseif s.mode == "Chase" or s.mode == "Attack" then
		if not valid or target.id ~= s.targetId then
			s.mode, s.targetId = "GiveUp", nil
			return s, { kind = "Stop" }
		end
		local d = flatDist(ctx.pos, target.pos)
		if d > stats.giveUpDistance then
			s.mode, s.targetId = "GiveUp", nil
			return s, { kind = "Stop" }
		end
		if ctx.detected then
			s.lastSeen = now
		elseif now - s.lastSeen > stats.loseSightTime then
			s.mode, s.targetId = "GiveUp", nil
			return s, { kind = "Stop" }
		end
		if s.mode == "Chase" then
			if d <= stats.attackRange then
				s.mode = "Attack"
			else
				return s, { kind = "MoveTo", pos = target.pos, targetId = target.id }
			end
		elseif d > stats.attackRange * hysteresis then
			s.mode = "Chase"
			return s, { kind = "MoveTo", pos = target.pos, targetId = target.id }
		end
		-- Attack mode
		if now - s.lastAttack >= stats.attackCooldown then
			s.lastAttack = now
			return s, { kind = "Attack", targetId = target.id, damage = stats.attackDamage }
		end
		return s, { kind = "Stop" }
	elseif s.mode == "GiveUp" then
		s.mode = "Return"
		return s, { kind = "MoveTo", pos = s.home }
	elseif s.mode == "Return" then
		if flatDist(ctx.pos, s.home) <= (ctx.reached or 4) then
			s.mode = "Idle"
			s.nextWanderAt = now + (ctx.idleTime or 3)
			return s, { kind = "Stop" }
		end
		return s, { kind = "MoveTo", pos = s.home }
	end
	s.mode = "Idle"
	return s, { kind = "None" }
end

return MonsterBrain
