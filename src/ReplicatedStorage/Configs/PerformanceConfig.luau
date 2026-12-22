--!strict
-- Performance and anti-exploit numbers. Plain data only; every cap, radius, rate and limit for task 29 lives here.
-- Distances in studs, times in seconds, rates per second.
return {
	-- StreamingEnabled is set in default.project.json (it cannot be set from a script at run time).
	-- The project file must match these two numbers; tests/Performance.spec.luau reads both through the spec runner.
	STREAMING = {
		ENABLED = true,
		TARGET_RADIUS = 512,
		MIN_RADIUS = 256,
	},

	-- Monster caps. These sit ON TOP of SpawnConfig (per player 8, server 80): the lowest limit wins.
	MONSTERS = {
		GLOBAL_CAP = 60, -- hard ceiling for the whole server, also after co-op scaling and Howler/Hive summons
		ZONE_CAPS = { Downtown = 10, Suburbs = 14, Industrial = 16, Wastes = 24, DeadZone = 14, Gate = 8 },
		POOL_MAX_PER_ID = 12, -- idle models kept per monster id; extra ones are destroyed
		POOL_MAX_TOTAL = 40,
		-- Idle monsters this far from EVERY player are returned to the pool (SpawnConfig.DESPAWN_DISTANCE still
		-- removes any monster farther than 200).
		IDLE_DESPAWN_DISTANCE = 130,
		IDLE_STATES = { Idle = true, Wander = true, Return = true },
		IDLE_SECONDS = 20, -- must have been idle this long (not hurt, not chasing)
	},

	-- AI tick rate by distance to the nearest living player. First tier whose maxDistance >= distance applies.
	-- hz = AI updates per second for that monster. Past the last tier the monster is dormant (no AI).
	AI_TIERS = {
		{ maxDistance = 60, hz = 10 },
		{ maxDistance = 120, hz = 5 },
		{ maxDistance = 180, hz = 2 },
	},
	AI_SCHEDULER_HZ = 30, -- scheduler frames per second; a tier period is SCHEDULER_HZ / hz frames
	AI_MAX_UPDATES_PER_FRAME = 10,
	AI_MAX_PATHS_PER_FRAME = 3, -- ComputeAsync calls allowed per scheduler frame; the rest reuse old waypoints or MoveTo

	-- Level of detail for MapBuilder. Zones not listed use "high".
	LOD = {
		ZONE_LEVELS = { Downtown = "high", Suburbs = "high", Industrial = "medium", Wastes = "low", DeadZone = "low", Gate = "high" },
		LEVELS = {
			-- lampSpacingMult: street lamp spacing multiplier; lights: PointLight on lamps; poles: separate pole part;
			-- castShadow: CastShadow on scenery parts; plasticMaterial: SmoothPlastic/Plastic only (no Neon glow)
			high = { lampSpacingMult = 1, lights = true, poles = true, castShadow = true, buildingMult = 1 },
			medium = { lampSpacingMult = 2, lights = true, poles = true, castShadow = false, buildingMult = 1 },
			low = { lampSpacingMult = 4, lights = false, poles = false, castShadow = false, buildingMult = 0.6 },
		},
	},

	-- Max detail parts (windows, doors, props...) MapBuilder may add per zone (Shared/MapDetailRules caps to this).
	-- Medium and low LOD zones get fewer parts than high ones; tests/Performance.spec.luau checks the order.
	detailPartLimits = { Downtown = 1200, Suburbs = 1200, Industrial = 700, Wastes = 350, DeadZone = 300, Gate = 1200 },

	-- Max parts of all enterable-building interiors (floors, walls, furniture, lamps) per zone (Configs/Zones/InteriorsConfig).
	-- Only high-detail zones have interiors. tests/Interiors.spec.luau checks the built totals against these.
	interiorPartLimits = { Downtown = 560, Suburbs = 680 },

	-- RemoteEvent limits per client-to-server remote. Token bucket: `burst` tokens, refilled `perSecond` per second.
	-- reach = max studs between the player's root and the world object the call names (omitted: no world object).
	REMOTES = {
		RequestFireWeapon = { burst = 12, perSecond = 14, reach = 650 },
		RequestReloadWeapon = { burst = 3, perSecond = 2 },
		UseHealingItem = { burst = 3, perSecond = 2 },
		ReviveRequest = { burst = 3, perSecond = 2, reach = 14 },
		RequestExitVehicle = { burst = 3, perSecond = 2 },
		EquipSlot = { burst = 6, perSecond = 6 },
		MoveSlot = { burst = 8, perSecond = 6 },
		DropSlot = { burst = 6, perSecond = 4 },
		SubmitGateCode = { burst = 3, perSecond = 1, reach = 20 },
		StashDeposit = { burst = 6, perSecond = 4 },
		StashWithdraw = { burst = 6, perSecond = 4 },
		TraderBuy = { burst = 4, perSecond = 3 },
		RequestSkipTutorial = { burst = 2, perSecond = 1 },
		TutorialSkip = { burst = 2, perSecond = 1 },
		TutorialStart = { burst = 2, perSecond = 1 },
		PartyInvite = { burst = 3, perSecond = 1 },
		PartyRespond = { burst = 3, perSecond = 1 },
		PartyLeave = { burst = 3, perSecond = 1 },
		PartyJoin = { burst = 2, perSecond = 0.5 },
		CosmeticBuyRobux = { burst = 2, perSecond = 0.5 },
		CosmeticBuyScrap = { burst = 2, perSecond = 0.5 },
		CosmeticEquip = { burst = 6, perSecond = 3 },
		CosmeticUnequip = { burst = 6, perSecond = 3 },
		FastTravel = { burst = 1, perSecond = 0.2 },
		PromptGamePassPurchase = { burst = 2, perSecond = 0.5 },
		RequestNavMap = { burst = 2, perSecond = 1 },
		HintShown = { burst = 6, perSecond = 3 },
	},
	DEFAULT_REMOTE = { burst = 4, perSecond = 2 },
	-- A player who trips the rate limit this many times inside ABUSE_WINDOW seconds is ignored for MUTE_SECONDS.
	ABUSE_LIMIT = 40,
	ABUSE_WINDOW = 10,
	MUTE_SECONDS = 15,
	MAX_STRING_LENGTH = 64,
}
