--!strict
-- Assumptions for Shared/BalanceSim (the numbers-only balance check). Plain data only.
-- These are NOT game tuning values: nothing in the game reads them. They describe the imagined player so the
-- sim can turn monster / weapon / spawn tuning into time-to-kill, damage per second and survival time.
return {
	PHASES = { "day", "dusk", "night" } :: { string },
	ZONE_ORDER = { "Downtown", "Suburbs", "Industrial", "Wastes", "DeadZone" } :: { string },

	-- Best weapon tier a player can realistically own on arrival in each zone.
	BEST_TIER = {
		Downtown = "Uncommon",
		Suburbs = "Rare",
		Industrial = "Epic",
		Wastes = "Legendary",
		DeadZone = "Super",
	} :: { [string]: string },

	-- Share of shots that hit, and share of a monster's attack time that lands on the player (the rest is dodged / missed).
	ACCURACY = 0.7,
	HIT_UPTIME = 0.5,
	-- Seconds a monster is a threat before it reaches the player, added to the time it takes to kill it.
	APPROACH_SECONDS = 6,
	-- Armour pickups a player has put on by the time they are in a zone (each worth the zone's average armour roll).
	ARMOUR_PICKUPS_CARRIED = 2,

	-- Loot: "higher tier" means this tier or above.
	HIGHER_TIER = "Rare",

	-- Warden fight.
	WARDEN = {
		ZONE = "DeadZone", -- the armour a fighter brings (arena is inside the Dead Zone)
		TARGET_SECONDS = { [1] = 150, [4] = 150 } :: { [number]: number }, -- target time to kill with super weapons
		MAX_SHOTS = 20000, -- simulation stops here; counts as "cannot kill"
		SUMMON_LEVEL = 15, -- monster level of Warden summons
	},
}
