--!strict
-- The Warden (Gate_Warden) boss tuning. Plain data only. Base hp / resistance / armour stay in CombatBalanceConfig,
-- speed / range / attack in MonsterAiConfig (the id Gate_Warden is shared, never renamed).
local ZoneMap = require(script.Parent.Parent.Parent.Shared.ZoneMap)

local ARENA_RADIUS = 60 -- studs; arena spans 2 * radius, so it fits the Dead Zone ring (width 150) with the road margin
local ARENA_MARGIN = 10 -- studs between the arena and the wall

return {
	ID = "Gate_Warden",
	DISPLAY_NAME = "The Warden",
	-- Hp scaling: maxHp = baseHp * (1 + HP_PER_EXTRA_PLAYER * (min(players, MAX_SCALED_PLAYERS) - 1)).
	HP_PER_EXTRA_PLAYER = 0.75,
	MAX_SCALED_PLAYERS = 6, -- no extra hp beyond this many players
	-- Phase thresholds as a fraction of max hp: P1 above PHASE2_AT, P2 above PHASE3_AT, else P3.
	PHASE2_AT = 0.66,
	PHASE3_AT = 0.33,
	-- Phase 1 plates: pool = PLATE_HP_PER_PLAYER * scaled player count. Only Super weapons (tier) hurt them;
	-- while phase 1 lasts every non-Super hit does 0 to plates and hp. Plates drain first, overflow hits hp.
	PLATE_TIER = "Super",
	PLATE_HP_PER_PLAYER = 2500,
	-- Phase 2 summons: Dead Zone elites only (never the Hiveling minion).
	SUMMON_IDS = { "DeadZone_Juggernaut", "DeadZone_Wraith", "DeadZone_HiveMother" },
	SUMMON_INTERVAL = 25, -- seconds between waves (phase 2 and 3)
	SUMMON_PER_WAVE = 2,
	SUMMON_MAX_LIVE = 3, -- live summons at once (also clamped by SpawnConfig MAX_PER_PLAYER / MAX_PER_SERVER)
	SUMMON_RADIUS = 30,
	-- Phase 3 enrage multipliers.
	ENRAGE_DAMAGE = 1.5,
	ENRAGE_SPEED = 1.4,
	-- Summons also continue in phase 3 only if true.
	SUMMON_IN_PHASE3 = false,
	RESET_AFTER = 20, -- seconds with nobody in the arena before the fight resets
	-- Arena (built by MapBuilder in front of the gate; studs).
	-- Radius must fit the Dead Zone ring (150 wide): the arena is placed against the wall, ARENA_MARGIN short of it.
	ARENA_RADIUS = ARENA_RADIUS,
	ARENA_CENTER_X = ZoneMap.WALL_INNER - ARENA_RADIUS - ARENA_MARGIN, -- inside the Dead Zone, west of the gate
	TRIGGER_RADIUS = ARENA_RADIUS + 15, -- players inside this radius fight and count for scaling
}
