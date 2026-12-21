--!strict
-- Pure co-op scaling. No Instances. Numbers from CoopConfig.
local Cfg = require(script.Parent.Parent.Configs.Coop.CoopConfig)

local CoopScaling = {}

-- Player count clamped to 1..MAX_PLAYERS. Bad input (nil, NaN, non-number, inf) counts as 1.
function CoopScaling.clampPlayers(players: any): number
	if type(players) ~= "number" or players ~= players or players == math.huge or players == -math.huge then
		return 1
	end
	return math.clamp(math.floor(players), 1, Cfg.MAX_PLAYERS)
end

-- 1 at one player, never decreases with more players, flat above MAX_PLAYERS.
function CoopScaling.countMult(players: any): number
	return 1 + Cfg.COUNT_PER_EXTRA_PLAYER * (CoopScaling.clampPlayers(players) - 1)
end

function CoopScaling.hpMult(players: any): number
	return 1 + Cfg.HP_PER_EXTRA_PLAYER * (CoopScaling.clampPlayers(players) - 1)
end

-- Monsters per spawn batch (at least 1 when base >= 1).
function CoopScaling.batch(base: number, players: any): number
	if type(base) ~= "number" or base ~= base or base <= 0 then
		return 0
	end
	return math.max(1, math.floor(base * CoopScaling.countMult(players) + 0.5))
end

function CoopScaling.serverCap(base: number, players: any): number
	return math.min(math.floor(base * CoopScaling.countMult(players)), math.max(base, Cfg.HARD_MONSTER_CAP))
end

function CoopScaling.playerCap(base: number, players: any): number
	return math.floor(base * CoopScaling.countMult(players))
end

function CoopScaling.hp(base: number, players: any): number
	return math.floor(base * CoopScaling.hpMult(players) + 0.5)
end

return CoopScaling
