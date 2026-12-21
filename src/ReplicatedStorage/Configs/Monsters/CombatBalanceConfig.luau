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

	-- Weapon ammoType that counts as "energy" for energyOnly monsters.
	ENERGY_AMMO = "EnergyCells",

	-- Vehicle ram: raw damage = speed (studs/s) * RAM_DAMAGE_PER_SPEED, 0 below RAM_MIN_SPEED.
	RAM_MIN_SPEED = 25,
	RAM_DAMAGE_PER_SPEED = 4,

	-- A hit is a "back hit" when the attacker is more than this many degrees off the monster's facing (total cone behind it = 2 * (180 - this)).
	BACK_HIT_MIN_ANGLE = 120,

	-- Extra weapon ids that hurt energyOnly monsters even without EnergyCells ammo (UV light).
	UV_WEAPON_IDS = { Daybreaker = true },

	-- Gun damage falls off linearly from FALLOFF_START * range to range, where FALLOFF_MIN of the damage is left (melee: none).
	FALLOFF_START = 0.5,
	FALLOFF_MIN = 0.5,
	SPLASH_EDGE = 0.5, -- fraction of damage left at the edge of an explosion (full at the centre)
	STARTING_RESERVE_MAGS = 3, -- spare magazines a player gets with a weapon

	-- Resistance is clamped to this value (0-1).
	MAX_RESISTANCE = 0.95,

	-- Monster profiles keyed by monster id (<Zone>_<Monster>).
	-- armourClass is a key of ARMOUR_CLASSES.
	MONSTERS = {
		Downtown_Shambler = { zone = "Downtown", hp = 60, resistance = 0, armourClass = "None" },
		Suburbs_Runner = { zone = "Suburbs", hp = 110, resistance = 0.05, armourClass = "Light" },
		Suburbs_Crawler = { zone = "Suburbs", hp = 130, resistance = 0, armourClass = "Light" }, -- ambush, hides under cars
		Industrial_Spitter = { zone = "Industrial", hp = 110, resistance = 0.05, armourClass = "Light" }, -- ranged acid
		Industrial_Brute = { zone = "Industrial", hp = 220, resistance = 0.15, armourClass = "Light" }, -- tanky via HP; Light so Common guns still hurt
		Wastes_Ghoul = { zone = "Wastes", hp = 300, resistance = 0.15, armourClass = "Medium" }, -- weaker day type
		Wastes_Stalker = { zone = "Wastes", hp = 480, resistance = 0.25, armourClass = "Heavy" }, -- goes invisible, ambushes
		Wastes_Howler = { zone = "Wastes", hp = 260, resistance = 0.1, armourClass = "Medium" }, -- calls more monsters
		Wastes_MutantHound = { zone = "Wastes", hp = 230, resistance = 0.1, armourClass = "Medium" }, -- chases vehicles
		Wastes_Wraith = { zone = "Wastes", hp = 600, resistance = 0.3, armourClass = "Heavy" }, -- dusk/night-only variant
		Wastes_Broodmother = { zone = "Wastes", hp = 2500, resistance = 0.3, armourClass = "Heavy" }, -- boss, drops the Daybreaker
		-- Dead Zone elites. Optional profile fields (read by MonsterDamage):
		--   backMultiplier: x damage when hit from behind. ramMultiplier: x damage from a vehicle ram (a ram ignores the armour penalty).
		--   plateHp: armour-plate pool. Front hits and rams drain it first; back hits bypass it (weak spot). See Shared/EliteRules.
		--   energyOnly: takes 0 damage unless the weapon's ammoType is "EnergyCells".
		DeadZone_Juggernaut = { zone = "DeadZone", hp = 9000, resistance = 0, armourClass = "Elite", backMultiplier = 2.5, ramMultiplier = 3, plateHp = 3000 },
		DeadZone_Wraith = { zone = "DeadZone", hp = 2400, resistance = 0.2, armourClass = "Elite", energyOnly = true },
		DeadZone_HiveMother = { zone = "DeadZone", hp = 3000, resistance = 0.3, armourClass = "Elite", backMultiplier = 1.5 },
		DeadZone_Hiveling = { zone = "DeadZone", hp = 45, resistance = 0, armourClass = "Light" }, -- minion; only the Hive Mother spawns it
		Gate_Warden = { zone = "Gate", hp = 20000, resistance = 0.6, armourClass = "Elite" },
	},
}
