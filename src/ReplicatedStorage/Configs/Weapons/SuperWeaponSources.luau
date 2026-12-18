--!strict
-- Where each super weapon is found. Plain data (not a weapon config; WeaponConfigs only loads <Name>Config modules).
-- Coordinates are world x/z in studs; each must lie inside `zone` (checked by tests/SuperWeapons.spec).
-- Source types: Bunker (hidden hatch + keycard), Puzzle (switch sequence), BossDrop, Crafting (rare parts + workbench).
return {
	SOURCE_TYPES = { "Bunker", "Puzzle", "BossDrop", "Crafting" },
	INTERACT_RANGE = 14, -- studs; server re-checks it (prompt range is 10, the rest is latency slack)
	BOSS_MIN_SHARE = 0.15, -- a player needs >= 15% of the boss's damage taken to get the drop
	BOSS_RESPAWN_SECONDS = 600, -- a dead boss returns after this long (players who own the weapon cannot get it twice)

	SOURCES = {
		-- Hidden bunker in the Wastes. The hatch looks like a manhole cover (no marker); needs the WastesKeycard.
		Railgun = {
			type = "Bunker",
			zone = "Wastes",
			name = "Wastes Bunker",
			x = -1250,
			z = 1300,
			requiresKeys = { "WastesKeycard" },
			hint = "Survivors talk about a sealed hatch north-west of the wasteland pylons.",
		},
		-- Foundry bunker in Industrial; needs the FoundryKeycard.
		Minigun = {
			type = "Bunker",
			zone = "Industrial",
			name = "Foundry Bunker",
			x = -950,
			z = 900,
			requiresKeys = { "FoundryKeycard" },
			hint = "The old foundry has a vault under the furnace hall.",
		},
		-- Escape-room: pull the four breakers in the right order in the substation.
		TeslaRifle = {
			type = "Puzzle",
			zone = "Industrial",
			name = "Substation Puzzle",
			x = -1000,
			z = -300,
			-- Switch labels as placed (clockwise); the note on the wall gives the order by load: lowest to highest.
			switches = { "Breaker_1", "Breaker_2", "Breaker_3", "Breaker_4" },
			solution = { "Breaker_3", "Breaker_1", "Breaker_4", "Breaker_2" },
			clue = "Bring the grid up from the smallest load to the largest: 3, 1, 4, 2.",
		},
		-- Wastes boss. Everyone who did enough damage gets the Daybreaker.
		Daybreaker = {
			type = "BossDrop",
			zone = "Wastes",
			name = "Broodmother's Nest",
			x = -1300,
			z = -1250,
			boss = "Wastes_Broodmother",
		},
		-- Craft it at the workbench from rare parts scattered across three zones.
		PlasmaCannon = {
			type = "Crafting",
			zone = "Wastes",
			name = "Salvage Workbench",
			x = 1150,
			z = 600,
			recipe = { PlasmaCore = 1, CoolantCell = 2, FocusLens = 1 },
		},
	},

	-- Keycards for bunkers: one pickup each, every player may take it once.
	KEYS = {
		WastesKeycard = { zone = "Wastes", x = 1200, z = -1150 },
		FoundryKeycard = { zone = "Industrial", x = -800, z = -750 },
	},

	-- Rare crafting parts: a list of pickup spots per part; every player may take each spot once.
	PARTS = {
		PlasmaCore = { { zone = "Wastes", x = 1400, z = -1200 } },
		CoolantCell = { { zone = "Industrial", x = 850, z = 900 }, { zone = "Industrial", x = -900, z = 1050 } },
		FocusLens = { { zone = "Suburbs", x = 450, z = -500 } },
	},
}
