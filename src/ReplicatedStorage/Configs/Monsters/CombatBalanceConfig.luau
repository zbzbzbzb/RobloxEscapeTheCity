--!strict
-- Single source of truth for monster damage scaling. Plain data only.
-- Damage rule (applied by MonsterDamage): raw * (1 - resistance), then
-- * UNDER_PENETRATION_MULTIPLIER if weapon penetration < monster armour class.
return {
	-- Armour class a monster has; a weapon needs penetration >= this to hurt it fully.
	ARMOUR_CLASSES = {
		None = 0,
		Light = 1,
		Medium = 2,
		Heavy = 3,
		Elite = 6, -- only Super weapons reach this
	},

	-- Penetration per weapon tier (NAMING.md tiers).
	TIER_PENETRATION = {
		Common = 1,
		Uncommon = 2,
		Rare = 3,
		Epic = 4,
		Legendary = 5,
		Super = 6,
	},

	-- Damage multiplier when penetration < armour class (0.1 = 90% reduction).
	UNDER_PENETRATION_MULTIPLIER = 0.1,

	-- Resistance is clamped to this value (0-1).
	MAX_RESISTANCE = 0.95,

	-- Monster profiles keyed by monster id (<Zone>_<Monster>).
	-- armourClass is a key of ARMOUR_CLASSES.
	MONSTERS = {
		Downtown_Shambler = { zone = "Downtown", hp = 60, resistance = 0, armourClass = "None" },
		Suburbs_Runner = { zone = "Suburbs", hp = 65, resistance = 0.05, armourClass = "Light" },
		Suburbs_Crawler = { zone = "Suburbs", hp = 75, resistance = 0, armourClass = "Light" }, -- ambush, hides under cars
		Industrial_Spitter = { zone = "Industrial", hp = 110, resistance = 0.05, armourClass = "Light" }, -- ranged acid
		Industrial_Brute = { zone = "Industrial", hp = 220, resistance = 0.15, armourClass = "Light" }, -- tanky via HP; Light so Common guns still hurt
		Wastes_Ghoul = { zone = "Wastes", hp = 200, resistance = 0.15, armourClass = "Medium" }, -- weaker day type
		Wastes_Stalker = { zone = "Wastes", hp = 350, resistance = 0.25, armourClass = "Heavy" }, -- goes invisible, ambushes
		Wastes_Howler = { zone = "Wastes", hp = 180, resistance = 0.1, armourClass = "Medium" }, -- calls more monsters
		Wastes_MutantHound = { zone = "Wastes", hp = 150, resistance = 0.1, armourClass = "Medium" }, -- chases vehicles
		Wastes_Wraith = { zone = "Wastes", hp = 450, resistance = 0.3, armourClass = "Heavy" }, -- dusk/night-only variant
		Wastes_Broodmother = { zone = "Wastes", hp = 2500, resistance = 0.3, armourClass = "Heavy" }, -- boss, drops the Daybreaker
		DeadZone_Elite = { zone = "DeadZone", hp = 1200, resistance = 0.5, armourClass = "Elite" },
		Gate_Warden = { zone = "Gate", hp = 6000, resistance = 0.6, armourClass = "Elite" },
	},
}
