--!strict
-- Pure performance rules (no Roblox globals): monster caps, pool bookkeeping, idle despawn, AI tick tiers, map LOD.
-- Numbers come from PerformanceConfig. The Roblox side is MonsterSpawnerService, MonsterAiService and MapBuilder.
local Config = require(script.Parent.Parent.Configs.PerformanceConfig)

local PerfRules = {}

local function isNum(v: any): boolean
	return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function isPos(p: any): boolean
	return type(p) == "table" and isNum(p.x) and isNum(p.y) and isNum(p.z)
end

local function dist(a: any, b: any): number
	local dx, dy, dz = a.x - b.x, a.y - b.y, a.z - b.z
	return math.sqrt(dx * dx + dy * dy + dz * dz)
end

-- ===== caps =====
-- How many more monsters may spawn in `zone`: the lowest of the global room and the zone room (never negative).
-- counts = { server = total live, zone = live in that zone }.
function PerfRules.capRoom(zone: any, counts: any): number
	local zoneCap = if type(zone) == "string" then (Config.MONSTERS.ZONE_CAPS :: any)[zone] else nil
	if zoneCap == nil or type(counts) ~= "table" or not isNum(counts.server) or not isNum(counts.zone) then
		return 0
	end
	return math.max(0, math.min(Config.MONSTERS.GLOBAL_CAP - counts.server, zoneCap - counts.zone))
end

-- Trims a spawn plan (list of entries) to the cap room.
function PerfRules.limitPlan(plan: { any }, zone: any, counts: any): { any }
	local room = PerfRules.capRoom(zone, counts)
	local out = {}
	for i = 1, math.min(room, #plan) do
		out[i] = plan[i]
	end
	return out
end

-- ===== pool =====
export type Pool = { byId: { [string]: { any } }, total: number }

-- Attributes the server sets on a monster while it lives; all are removed when a pooled model is reused.
PerfRules.POOL_CLEAR_ATTRIBUTES = { "CalledBy", "SpawnedBy", "SummonedBy", "PlateHp", "AiState", "NightBuffed", "Hidden", "EnrageSpeed", "EnrageDamage" }

function PerfRules.newPool(): Pool
	return { byId = {}, total = 0 }
end

-- Stores an item. Returns false when the pool is full for that id or overall (the caller destroys the item).
function PerfRules.poolPut(pool: Pool, id: string, item: any): boolean
	local list = pool.byId[id]
	if list == nil then
		list = {}
		pool.byId[id] = list
	end
	if #list >= Config.MONSTERS.POOL_MAX_PER_ID or pool.total >= Config.MONSTERS.POOL_MAX_TOTAL then
		return false
	end
	table.insert(list, item)
	pool.total += 1
	return true
end

function PerfRules.poolTake(pool: Pool, id: string): any?
	local list = pool.byId[id]
	if list == nil or #list == 0 then
		return nil
	end
	pool.total -= 1
	return table.remove(list)
end

-- Removes a specific item (for example a pooled model that got destroyed). Returns true if it was there.
function PerfRules.poolRemove(pool: Pool, id: string, item: any): boolean
	local list = pool.byId[id]
	local i = if list then table.find(list, item) else nil
	if list and i then
		table.remove(list, i)
		pool.total -= 1
		return true
	end
	return false
end

-- ===== idle despawn =====
-- monster = { pos, state, idleSince: number? (time it entered an idle state), hurt: boolean? }.
-- True when the monster has been idle long enough and is farther than IDLE_DESPAWN_DISTANCE from every player.
-- With no living player nothing is judged (false).
function PerfRules.shouldIdleDespawn(monster: any, now: number, playerPositions: any): boolean
	if type(monster) ~= "table" or not isPos(monster.pos) or type(playerPositions) ~= "table" or not isNum(now) then
		return false
	end
	if type(monster.state) ~= "string" or (Config.MONSTERS.IDLE_STATES :: any)[monster.state] ~= true or monster.hurt == true then
		return false
	end
	if not isNum(monster.idleSince) or now - monster.idleSince < Config.MONSTERS.IDLE_SECONDS then
		return false
	end
	local any = false
	for _, p in playerPositions do
		if isPos(p) then
			any = true
			if dist(monster.pos, p) <= Config.MONSTERS.IDLE_DESPAWN_DISTANCE then
				return false
			end
		end
	end
	return any
end

-- ===== AI throttle =====
-- Updates per second for a monster `distance` studs from the nearest living player. 0 = dormant.
function PerfRules.aiHz(distance: any): number
	if not isNum(distance) or distance < 0 then
		return 0
	end
	for _, tier in Config.AI_TIERS do
		if distance <= tier.maxDistance then
			return tier.hz
		end
	end
	return 0
end

-- Scheduler frames between updates for that distance (nil = dormant).
function PerfRules.aiPeriod(distance: any): number?
	local hz = PerfRules.aiHz(distance)
	if hz <= 0 then
		return nil
	end
	return math.max(1, math.floor(Config.AI_SCHEDULER_HZ / hz + 0.5))
end

-- Is the monster with this stagger `index` due on `frame`? Spreads monsters across frames like MonsterBrain.shouldUpdate.
-- Pathfinding budget: true while `used` computes this frame is below `limit`.
function PerfRules.pathBudgetLeft(used: number, limit: number): boolean
	return used < limit
end

function PerfRules.aiDue(distance: any, index: number, frame: number): boolean
	local period = PerfRules.aiPeriod(distance)
	return period ~= nil and (frame + index) % period == 0
end

-- ===== map LOD =====
function PerfRules.lodLevel(zone: any): string
	local level = if type(zone) == "string" then (Config.LOD.ZONE_LEVELS :: any)[zone] else nil
	return level or "high"
end

function PerfRules.lodSettings(zone: any): any
	return (Config.LOD.LEVELS :: any)[PerfRules.lodLevel(zone)]
end

-- Buildings to place in a zone: the base count scaled by the LOD, at least 1 when base >= 1.
function PerfRules.buildingCount(zone: any, base: number): number
	if base < 1 then
		return 0
	end
	return math.max(1, math.floor(base * PerfRules.lodSettings(zone).buildingMult + 0.5))
end

-- Max detail parts for a zone (PerformanceConfig.detailPartLimits). A zone with no entry gets the smallest limit.
function PerfRules.detailLimit(zone: any): number
	local limits = (Config :: any).detailPartLimits
	local v = if type(zone) == "string" then limits[zone] else nil
	if v then
		return v
	end
	local lowest = math.huge
	for _, n in limits do
		lowest = math.min(lowest, n)
	end
	return lowest
end

-- Max interior parts for a zone (PerformanceConfig.interiorPartLimits); 0 for a zone without enterable buildings.
function PerfRules.interiorLimit(zone: any): number
	local limits = (Config :: any).interiorPartLimits
	local v = if type(zone) == "string" then limits[zone] else nil
	return v or 0
end

return PerfRules
