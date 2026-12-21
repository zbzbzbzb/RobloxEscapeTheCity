--!strict
-- Pure Warden boss rules. No Instances. Numbers from WardenConfig / CombatBalanceConfig / SpawnConfig.
local Cfg = require(script.Parent.Parent.Configs.Monsters.WardenConfig)
local Balance = require(script.Parent.Parent.Configs.Monsters.CombatBalanceConfig)
local SpawnCfg = require(script.Parent.Parent.Configs.Monsters.SpawnConfig)
local MonsterDamage = require(script.Parent.MonsterDamage)

local Warden = {}

local function isNum(v: any): boolean
	return type(v) == "number" and v == v
end

local function scaledPlayers(players: number): number
	if not isNum(players) then
		return 1
	end
	return math.clamp(math.floor(players), 1, Cfg.MAX_SCALED_PLAYERS)
end

-- Max hp for `players` fighters: base * (1 + perExtra * (n - 1)), n capped at MAX_SCALED_PLAYERS.
function Warden.scaledHp(players: number): number
	local base = (Balance.MONSTERS :: any)[Cfg.ID].hp
	return math.floor(base * (1 + Cfg.HP_PER_EXTRA_PLAYER * (scaledPlayers(players) - 1)))
end

function Warden.platePool(players: number): number
	return Cfg.PLATE_HP_PER_PLAYER * scaledPlayers(players)
end

-- 1, 2 or 3 from hp / maxHp. hp <= 0 (dead) stays 3.
function Warden.phaseFor(hp: number, maxHp: number): number
	if not isNum(hp) or not isNum(maxHp) or maxHp <= 0 then
		return 1
	end
	local f = hp / maxHp
	if f > Cfg.PHASE2_AT then
		return 1
	elseif f > Cfg.PHASE3_AT then
		return 2
	end
	return 3
end

-- Applies one hit. state = { hp, maxHp, plates } (mutated). Returns hp damage dealt (plate damage is in state).
-- Phase 1: only a weapon of PLATE_TIER hurts anything (plates first, overflow to hp); the rest do 0.
-- Phase 2/3: plates are gone; normal MonsterDamage scaling (Elite armour, resistance).
function Warden.applyHit(rawDamage: number, weaponConfig: any, state: any): number
	if type(state) ~= "table" or state.hp <= 0 then
		return 0
	end
	local profile = (Balance.MONSTERS :: any)[Cfg.ID]
	local phase = Warden.phaseFor(state.hp, state.maxHp)
	local dealt = MonsterDamage.apply(rawDamage, weaponConfig, profile, nil)
	if phase == 1 then
		if type(weaponConfig) ~= "table" or weaponConfig.tier ~= Cfg.PLATE_TIER then
			return 0
		end
		-- Plates take the full scaled hit; whatever is left over reaches hp.
		local pool = math.max(0, state.plates)
		if pool >= dealt then
			state.plates = pool - dealt
			return 0
		end
		state.plates = 0
		dealt = dealt - pool
	end
	dealt = math.min(dealt, state.hp)
	state.hp -= dealt
	return dealt
end

-- Elites to summon now. state = { lastAt: number?, live: number } (live summons of this Warden).
-- counts = { perPlayer, server } (spawner counts). Returns a list of ids; length never exceeds the room under
-- MAX_PER_PLAYER / MAX_PER_SERVER, SUMMON_MAX_LIVE and SUMMON_PER_WAVE. Only phase 2 (and 3 if SUMMON_IN_PHASE3).
function Warden.summonPlan(phase: number, state: any, counts: any, now: number, rand: ((number) -> number)?): { string }
	local out: { string } = {}
	if phase ~= 2 and not (phase == 3 and Cfg.SUMMON_IN_PHASE3) then
		return out
	end
	if type(state) ~= "table" or type(counts) ~= "table" or not isNum(now) then
		return out
	end
	if state.lastAt ~= nil and now - state.lastAt < Cfg.SUMMON_INTERVAL then
		return out
	end
	local room = math.min(
		SpawnCfg.MAX_PER_PLAYER - (counts.perPlayer or 0),
		SpawnCfg.MAX_PER_SERVER - (counts.server or 0),
		Cfg.SUMMON_MAX_LIVE - (state.live or 0),
		Cfg.SUMMON_PER_WAVE
	)
	local pick = rand or function(n: number): number
		return 1 + math.floor(os.clock() * 1000) % n
	end
	for _ = 1, math.max(0, room) do
		table.insert(out, Cfg.SUMMON_IDS[pick(#Cfg.SUMMON_IDS)])
	end
	return out
end

-- Phase-3 multipliers applied to the Warden's stats: { damage, speed }. Phases 1 and 2 give x1.
function Warden.enrageStats(phase: number, base: any): { damage: number, speed: number }
	local d = if type(base) == "table" and isNum(base.damage) then base.damage else 0
	local s = if type(base) == "table" and isNum(base.speed) then base.speed else 0
	if phase == 3 then
		return { damage = d * Cfg.ENRAGE_DAMAGE, speed = s * Cfg.ENRAGE_SPEED }
	end
	return { damage = d, speed = s }
end

-- The fight is won only at hp 0.
-- True when a position (x, z; y ignored) is inside the arena circle (centre on the X axis, z = 0).
function Warden.inArena(pos: any): boolean
	if pos == nil then
		return false
	end
	local dx = pos.X - Cfg.ARENA_CENTER_X
	local dz = pos.Z
	return dx * dx + dz * dz <= Cfg.ARENA_RADIUS * Cfg.ARENA_RADIUS
end

function Warden.isVictory(hp: number): boolean
	return isNum(hp) and hp <= 0
end

return Warden
