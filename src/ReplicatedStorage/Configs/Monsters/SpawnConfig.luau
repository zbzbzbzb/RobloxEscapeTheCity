--!strict
-- Zone-based monster spawner settings. Plain data only.
-- Phases: "day" | "dusk" | "night" | "dawn" (see DayNightMath). Distances in studs, intervals in seconds.
-- Every monster id must exist in CombatBalanceConfig.MONSTERS and MonsterAiConfig.MONSTERS.
-- Per zone:
--   monsters  = list of { id, phases = { [phase] = true }, weight }
--   interval  = seconds between spawn attempts per player in this zone
--   batch     = monsters per attempt (base, before night multiplier)
--   levelMin / levelMax = monster level range (base)
--   nightCountMult / nightLevelMult = multipliers applied at night (1 = none)
-- Rate (batch / interval) and levels rise from Downtown to DeadZone.
return {
	TICK = 1, -- seconds between spawner steps (a zone's interval is counted in these)
	DESPAWN_CHECK = 5, -- seconds between despawn distance checks
	CORPSE_SECONDS = 5, -- a dead monster model stays this long before it is destroyed
	HOWLER_MIN_RADIUS = 15, -- Howler-called monsters appear between this and the Howler's callRadius
	HP_PER_LEVEL = 0.08, -- +8% hp per level above 1
	DAMAGE_PER_LEVEL = 0.04, -- +4% damage per level above 1
	MAX_PER_PLAYER = 5, -- live spawned monsters attributed to one player
	MAX_PER_SERVER = 80,
	MIN_SPAWN_DISTANCE = 45, -- never closer than this to any player
	MAX_SPAWN_DISTANCE = 90, -- map is half size: stays inside the narrowest ring (150) with room to spare -- never farther than this from the target player
	DESPAWN_DISTANCE = 200, -- despawn when farther than this from every player
	SPAWN_ATTEMPTS = 16, -- ring positions around the player tried per spawn
	PHASE_ORDER = { "day", "dusk", "night", "dawn" },

	ZONES = {
		Downtown = {
			monsters = {
				{ id = "Downtown_Shambler", phases = { night = true }, weight = 1 },
			},
			interval = 30, batch = 1, levelMin = 1, levelMax = 3,
			nightCountMult = 2, nightLevelMult = 1,
		},
		Suburbs = {
			monsters = {
				{ id = "Suburbs_Runner", phases = { night = true }, weight = 2 },
				{ id = "Suburbs_Crawler", phases = { night = true }, weight = 1 },
			},
			interval = 24, batch = 2, levelMin = 3, levelMax = 6,
			nightCountMult = 1.5, nightLevelMult = 1,
		},
		Industrial = {
			monsters = {
				{ id = "Industrial_Brute", phases = { dusk = true, night = true }, weight = 2 },
				{ id = "Industrial_Spitter", phases = { dusk = true, night = true }, weight = 1 },
			},
			interval = 20, batch = 2, levelMin = 5, levelMax = 9,
			nightCountMult = 2, nightLevelMult = 1.1,
		},
		Wastes = {
			-- Night-only stat multiplier for every Wastes monster (all > 1). A roster entry's nightBuff overrides it.
			nightStatMult = { hp = 1.3, damage = 1.25, speed = 1.1 },
			monsters = {
				{ id = "Wastes_Ghoul", phases = { day = true, dusk = true, night = true, dawn = true }, weight = 3 },
				{ id = "Wastes_Stalker", phases = { day = true, dusk = true, night = true, dawn = true }, weight = 1.5 },
				{ id = "Wastes_Howler", phases = { day = true, dusk = true, night = true, dawn = true }, weight = 1 },
				{ id = "Wastes_MutantHound", phases = { day = true, dusk = true, night = true, dawn = true }, weight = 2 },
				{ id = "Wastes_Wraith", phases = { dusk = true, night = true }, weight = 2 }, -- night variant, never by day
			},
			interval = 12, batch = 2, levelMin = 8, levelMax = 13,
			nightCountMult = 1.5, nightLevelMult = 1.1,
		},
		DeadZone = {
			monsters = {
				{ id = "DeadZone_Juggernaut", phases = { day = true, dusk = true, night = true, dawn = true }, weight = 2 },
				{ id = "DeadZone_Wraith", phases = { day = true, dusk = true, night = true, dawn = true }, weight = 2 },
				{ id = "DeadZone_HiveMother", phases = { day = true, dusk = true, night = true, dawn = true }, weight = 1 },
				-- Spawned only by the Hive Mother. weight 0 keeps it out of natural spawns (SpawnRules skips weight <= 0).
				{ id = "DeadZone_Hiveling", phases = { day = true, dusk = true, night = true, dawn = true }, weight = 0 },
			},
			interval = 8, batch = 2, levelMin = 12, levelMax = 18,
			nightCountMult = 1.5, nightLevelMult = 1.1,
		},
		Gate = {
			monsters = {},
			interval = 0, batch = 0, levelMin = 1, levelMax = 1,
			nightCountMult = 1, nightLevelMult = 1,
		},
	},
}
