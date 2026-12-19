--!strict
-- Monster AI settings. Plain data only. hp / resistance / armour live in CombatBalanceConfig (not copied here).
-- Distances in studs, speeds in studs/s, angles in degrees (total cone width), times in seconds.
return {
	-- Global settings.
	TICK_RATE = 8, -- AI updates per monster per second (must be 5-10)
	SCHEDULER_HZ = 30, -- how often the server scheduler runs; monsters are spread across these frames
	ACTIVE_RADIUS = 220, -- only monsters within this distance of a player run AI
	REPATH_INTERVAL = 0.75, -- min seconds between PathfindingService calls per monster
	REPATH_MOVE_DISTANCE = 8, -- also repath only if the target moved this far since the last path
	WAYPOINT_REACHED = 3, -- studs; a waypoint counts as reached inside this distance
	HOME_REACHED = 4, -- studs; Return ends inside this distance
	IDLE_MIN = 2, -- seconds standing still before wandering
	IDLE_MAX = 6,
	WANDER_TIMEOUT = 8, -- give up on a wander point after this long
	ATTACK_HYSTERESIS = 1.15, -- Attack -> Chase only when farther than attackRange * this
	MAX_UPDATES_PER_FRAME = 12, -- budget cap on AI updates in one scheduler frame
	NOISE_DECAY = 1.5, -- seconds a reported noise stays audible
	GUNSHOT_LOUDNESS = 1, -- loudness multipliers for reportNoise (hearingRange * loudness)
	SUPPRESSED_LOUDNESS = 0.3,
	FOOTSTEP_LOUDNESS = 0.15,
	PATH_AGENT = { AgentRadius = 2, AgentHeight = 5, AgentCanJump = true },

	-- Per-monster stats keyed by CombatBalanceConfig.MONSTERS ids.
	MONSTERS = {
		Downtown_Shambler = {
			walkSpeed = 6, chaseSpeed = 10, sightRange = 50, sightAngle = 100, hearingRange = 40,
			attackRange = 5, attackDamage = 8, attackCooldown = 1.5, giveUpDistance = 90, loseSightTime = 6, wanderRadius = 25,
		},
		Suburbs_Runner = {
			walkSpeed = 8, chaseSpeed = 20, sightRange = 70, sightAngle = 110, hearingRange = 55,
			attackRange = 5, attackDamage = 12, attackCooldown = 1.1, giveUpDistance = 130, loseSightTime = 5, wanderRadius = 35,
		},
		Suburbs_Crawler = {
			walkSpeed = 5, chaseSpeed = 14, sightRange = 25, sightAngle = 140, hearingRange = 45,
			attackRange = 4.5, attackDamage = 14, attackCooldown = 1.2, giveUpDistance = 70, loseSightTime = 4, wanderRadius = 10,
		},
		Industrial_Spitter = {
			walkSpeed = 7, chaseSpeed = 12, sightRange = 80, sightAngle = 110, hearingRange = 55,
			attackRange = 28, attackDamage = 10, attackCooldown = 2.2, giveUpDistance = 140, loseSightTime = 6, wanderRadius = 30,
		},
		Industrial_Brute = {
			walkSpeed = 7, chaseSpeed = 15, sightRange = 65, sightAngle = 100, hearingRange = 60,
			attackRange = 6.5, attackDamage = 25, attackCooldown = 1.8, knockback = 40, giveUpDistance = 140, loseSightTime = 7, wanderRadius = 30,
		},
		Wastes_Ghoul = {
			walkSpeed = 8, chaseSpeed = 16, sightRange = 80, sightAngle = 120, hearingRange = 65,
			attackRange = 5.5, attackDamage = 20, attackCooldown = 1.3, giveUpDistance = 160, loseSightTime = 7, wanderRadius = 45,
		},
		Wastes_Stalker = {
			walkSpeed = 10, chaseSpeed = 24, sightRange = 100, sightAngle = 130, hearingRange = 80,
			attackRange = 6, attackDamage = 30, attackCooldown = 1.0, giveUpDistance = 180, loseSightTime = 9, wanderRadius = 50,
		},
		Wastes_Howler = {
			walkSpeed = 8, chaseSpeed = 14, sightRange = 90, sightAngle = 130, hearingRange = 90,
			attackRange = 5, attackDamage = 14, attackCooldown = 1.4, giveUpDistance = 170, loseSightTime = 7, wanderRadius = 45,
		},
		Wastes_MutantHound = {
			walkSpeed = 12, chaseSpeed = 26, sightRange = 110, sightAngle = 120, hearingRange = 100,
			attackRange = 5, attackDamage = 18, attackCooldown = 0.9, giveUpDistance = 200, loseSightTime = 8, wanderRadius = 60,
		},
		Wastes_Wraith = {
			walkSpeed = 10, chaseSpeed = 22, sightRange = 110, sightAngle = 140, hearingRange = 90,
			attackRange = 6, attackDamage = 38, attackCooldown = 1.0, giveUpDistance = 190, loseSightTime = 9, wanderRadius = 50,
		},
		Wastes_Broodmother = {
			walkSpeed = 8, chaseSpeed = 18, sightRange = 110, sightAngle = 150, hearingRange = 90,
			attackRange = 9, attackDamage = 45, attackCooldown = 2.0, giveUpDistance = 220, loseSightTime = 12, wanderRadius = 40,
		},
		DeadZone_Juggernaut = {
			walkSpeed = 7, chaseSpeed = 14, sightRange = 120, sightAngle = 110, hearingRange = 90,
			attackRange = 9, attackDamage = 70, attackCooldown = 2.2, knockback = 55, giveUpDistance = 220, loseSightTime = 10, wanderRadius = 35,
		},
		DeadZone_Wraith = {
			walkSpeed = 12, chaseSpeed = 24, sightRange = 140, sightAngle = 150, hearingRange = 110,
			attackRange = 6, attackDamage = 45, attackCooldown = 1.0, giveUpDistance = 240, loseSightTime = 10, wanderRadius = 50,
		},
		DeadZone_HiveMother = {
			walkSpeed = 6, chaseSpeed = 11, sightRange = 130, sightAngle = 160, hearingRange = 110,
			attackRange = 8, attackDamage = 40, attackCooldown = 1.8, giveUpDistance = 230, loseSightTime = 12, wanderRadius = 25,
		},
		DeadZone_Hiveling = {
			walkSpeed = 12, chaseSpeed = 24, sightRange = 90, sightAngle = 140, hearingRange = 80,
			attackRange = 4.5, attackDamage = 10, attackCooldown = 0.8, giveUpDistance = 160, loseSightTime = 6, wanderRadius = 30,
		},
		Gate_Warden = {
			walkSpeed = 9, chaseSpeed = 20, sightRange = 160, sightAngle = 180, hearingRange = 120,
			attackRange = 10, attackDamage = 60, attackCooldown = 1.6, giveUpDistance = 300, loseSightTime = 15, wanderRadius = 30,
		},
	},
}
