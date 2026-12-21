--!strict
-- The four barriers between zones. Plain data; every decision lives in Shared/GateRules (pure).
-- Positions are world x/z in studs. Barrier, control and pickups sit in the `from` zone (checked by tests/ZoneGates.spec).
-- Kinds: Keycard (key item opens it for that player), Code (4 digits from notes, per player),
-- Power (fuse + main switch at the substation, opens for everyone), Bridge (control room lever, opens for everyone).
-- NOTE: this module is in ReplicatedStorage, so a cheater can read `code`. Move it to ServerStorage before launch.
return {
	INTERACT_RANGE = 14, -- studs; server re-checks (prompt range is 10, the rest is latency slack)
	RATE_SECONDS = 0.5, -- min time between two accepted interactions per player
	CODE_MAX_ATTEMPTS = 5, -- wrong codes before a lockout
	CODE_LOCKOUT_SECONDS = 15,
	PUSHBACK_MARGIN = 20, -- studs inside the allowed zone's outer edge where a trespasser is put back
	PROMPT_RANGE = 10, -- ProximityPrompt MaxActivationDistance for every gate prompt (server range check is INTERACT_RANGE)

	GATES = {
		{
			id = "DowntownSuburbs",
			name = "Police Checkpoint",
			from = "Downtown",
			to = "Suburbs",
			kind = "Keycard",
			scope = "Player",
			key = "PoliceKeycard",
			halfSize = 300, -- outer edge of the `from` zone (ZoneMap)
			promptRange = 10,
			spot = "PoliceStation", -- named spot in Downtown; the keycard is a fixed pickup here (also in the Downtown loot `keys` list)
			keyPickup = { x = 120, z = -90, label = "Police Keycard (station evidence locker)" },
			barrier = { x = 0, z = -300, sx = 26, sz = 3 },
			control = { x = 14, z = -292, label = "Checkpoint reader" },
			hint = "The checkpoint reader wants a police keycard. Try the police station.",
		},
		{
			id = "SuburbsIndustrial",
			name = "Suburb Lockdown Gate",
			from = "Suburbs",
			to = "Industrial",
			kind = "Code",
			scope = "Player",
			halfSize = 700,
			promptRange = 10,
			codeLength = 4,
			-- Placeholder only: ZoneGateService.start() replaces it with a fresh random 4-digit code on every server start.
			randomCode = true,
			code = "7413",
			-- One note per digit position, scattered in Suburbs houses.
			notes = {
				{ id = "CodeNote_1", position = 1, x = -250, z = 400, text = "Scrawled on a fridge: the FIRST digit is %s." },
				{ id = "CodeNote_2", position = 2, x = 380, z = 220, text = "A child's drawing says the SECOND digit is %s." },
				{ id = "CodeNote_3", position = 3, x = -420, z = -350, text = "A torn memo: THIRD digit %s." },
				{ id = "CodeNote_4", position = 4, x = 150, z = 560, text = "Last page of a diary: the FOURTH digit is %s." },
			},
			barrier = { x = 0, z = 700, sx = 26, sz = 3 },
			control = { x = 14, z = 692, label = "Gate keypad" },
			hint = "A 4-digit keypad. Residents wrote the digits on notes around the suburbs.",
		},
		{
			id = "IndustrialWastes",
			name = "Industrial Blast Door",
			from = "Industrial",
			to = "Wastes",
			kind = "Power",
			scope = "World",
			halfSize = 1100,
			promptRange = 10,
			spot = "GridSubstation", -- Industrial; separate from the Tesla breaker puzzle at (-1000, -300)
			key = "SubstationFuse",
			fuseCount = 3, -- Part_Fuse pickups to collect and insert before the main switch works
			fuses = {
				{ x = 900, z = 300, label = "Fuse (foreman's locker)" },
				{ x = 600, z = 850, label = "Fuse (rail yard shed)" },
				{ x = 300, z = -900, label = "Fuse (loading dock)" },
			},
			keyPickup = { x = 900, z = 300, label = "Substation Fuse (foreman's locker)" }, -- first fuse spot (single-fuse service path)
			-- The panel at the substation takes the fuse; the main switch then powers the door for everyone.
			control = { x = 850, z = -850, label = "Substation main switch" },
			barrier = { x = 0, z = 1100, sx = 26, sz = 3 },
			hint = "The blast door is dead. A substation east of the old rail yard has a main switch, but its fuse is missing.",
		},
		{
			id = "WastesDeadZone",
			name = "Collapsed Bridge",
			from = "Wastes",
			to = "DeadZone",
			kind = "Bridge",
			scope = "World",
			halfSize = 1500,
			promptRange = 10,
			spot = "BridgeControlRoom", -- Wastes
			requiresGate = "IndustrialWastes", -- dependency: the lever has no power until gate 3 is open
			leverHoldSeconds = 5, -- hold the lever this long to lower the bridge
			lever = { x = 400, z = -1300, label = "Bridge control lever" },
			key = "ControlRoomKey",
			keyPickup = { x = -400, z = -1250, label = "Control Room Key (dead engineer)" },
			-- The control room lever lowers the bridge deck across the gap.
			control = { x = 400, z = -1300, label = "Bridge control lever" },
			barrier = { x = 0, z = -1500, sx = 26, sz = 20 },
			hint = "The bridge is raised. Somewhere in the wastes is a control room with the lever.",
		},
	},
}
