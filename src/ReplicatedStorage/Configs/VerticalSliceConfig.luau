--!strict
-- Vertical-slice mode: Downtown + Suburbs only. Plain data; every decision lives in Shared/SliceRules (pure).
-- Set ENABLED = false to restore the full six-zone game (SliceRules then passes everything through unchanged).
-- All ids below must already exist in the real configs (checked by tests/VerticalSlice.spec).
return {
	ENABLED = true,

	ZONES = { "Downtown", "Suburbs" },

	-- Guns from the existing Common/Uncommon/Rare configs (Pistol Common, Shotgun + SMG Uncommon, Rifle Rare).
	GUNS = { "Pistol", "Shotgun", "SMG", "Rifle" },
	MELEE = { "Bat" }, -- Common melee, always allowed on top of the guns

	-- Night monsters from SpawnConfig / CombatBalanceConfig (Downtown and Suburbs rosters).
	MONSTERS = { "Downtown_Shambler", "Suburbs_Runner" },

	-- Ids of BikeConfig / CarConfig.
	VEHICLES = { "Bicycle", "Car" },

	-- Gate ids from ZoneGatesConfig that may be opened. DowntownSuburbs is the keycard puzzle; the rest stay sealed.
	OPEN_GATES = { "DowntownSuburbs" },

	END_OF_SLICE_MESSAGE = "You made it through the Suburbs. The Industrial District is sealed for now - more of the city is coming soon.",
}
