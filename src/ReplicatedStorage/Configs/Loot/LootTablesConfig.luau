--!strict
-- Loot container and monster-drop data. Plain data only; rules live in Shared/LootTables.
-- Every item id reuses an existing one: weapon ids (Configs/Weapons), ammo ids (AmmoTypes), Medkit/Bandage (HealthConfig),
-- Armour (HealthService.addArmour amount), key ids (VehicleSpawnConfig.KEYS / SuperWeaponSources.KEYS, player attribute Key_<id>),
-- crafting parts (SuperWeaponSources.PARTS, player attribute Part_<name>).
-- Zones run Downtown..DeadZone. The Gate has NO entry on purpose: it rolls nothing.
-- Weapon tiers: Downtown only Common/Uncommon, DeadZone only Epic/Legendary, Super is never rolled (validated).
export type Range = { min: number, max: number }
export type ZoneLoot = {
	containersPerRegion: { [string]: number },
	categories: { [string]: number },
	weaponTiers: { [string]: number },
	ammo: { [string]: number },
	keys: { string },
	parts: { string },
	armour: Range,
	ammoQty: Range,
}

local Config = {
	CATEGORIES = { "weapon", "ammo", "medkit", "bandage", "armour", "key", "part" } :: { string },

	-- respawnSeconds: time after a container is opened before it refills. items: how many entries one opening rolls.
	-- categoryBias multiplies a zone's category weights for that kind (missing = 1).
	CONTAINER_KINDS = {
		Crate = { respawnSeconds = 300, items = { min = 1, max = 3 }, categoryBias = { ammo = 1.5 } },
		Locker = { respawnSeconds = 420, items = { min = 1, max = 3 }, categoryBias = { armour = 2.5, bandage = 1.5 } },
		Car = { respawnSeconds = 600, items = { min = 1, max = 2 }, categoryBias = { key = 3, part = 2, weapon = 0.5 } },
		Body = { respawnSeconds = 240, items = { min = 1, max = 2 }, categoryBias = { ammo = 2, medkit = 0.5 } },
	},

	-- Map 2: Downtown/Suburbs have many planned loot spots (Shared/LootSpots). To keep the refill income (and so how fast a
	-- player gears up) near the old level, a planned spot's respawn time (pickup and container) is multiplied by this.
	-- The first sweep still finds far more loot than before (that is the point); the sustained income is capped by
	-- BalanceTargetsConfig.LOOT_MAX_SUPPLY_GROWTH. Zones without planned spots keep the old times.
	PLANNED_RESPAWN_MULT = { Downtown = 3, Suburbs = 1.25 } :: { [string]: number },

	-- Ground pickups (LootService / LootRules).
	PICKUPS = {
		RESPAWN_SECONDS = 120, -- a taken pickup is replaced by a fresh roll after this long
		PER_REGION = 4, -- pickups spawned inside each <Zone>Region_<n> part at start
		DROP_LIFETIME_SECONDS = 120, -- a monster-dropped pickup disappears after this long
		-- Legacy per-zone counts (unused by LootService). Gate has none (it is the final fight).
		PER_ZONE = { Downtown = 24, Suburbs = 24, Industrial = 20, Wastes = 20, DeadZone = 16 } :: { [string]: number },
		-- Relative weapon tier weights for ground pickups (WeaponTiers.rollTier). Deliberately separate from the
		-- container weights in ZONES: pickups can be Rare in Downtown, and Uncommon or Rare in the Dead Zone.
		TIER_WEIGHTS = {
			Downtown = { Common = 70, Uncommon = 25, Rare = 5, Epic = 0, Legendary = 0 },
			Suburbs = { Common = 40, Uncommon = 35, Rare = 20, Epic = 5, Legendary = 0 },
			Industrial = { Common = 20, Uncommon = 30, Rare = 30, Epic = 17, Legendary = 3 },
			Wastes = { Common = 8, Uncommon = 20, Rare = 32, Epic = 28, Legendary = 12 },
			DeadZone = { Common = 0, Uncommon = 5, Rare = 30, Epic = 40, Legendary = 25 },
		} :: { [string]: { [string]: number } },
	},

	-- Monster drops: a monster's own roster loot (MonsterRoster.rollLoot) always rolls; on top of it
	-- extra items come from its zone table. level is clamped to 1..MAX_LEVEL.
	MONSTER_DROP = {
		MAX_LEVEL = 10,
		EXTRA_ITEMS_PER_2_LEVELS = 1, -- extra zone-table items = floor((level - 1) / 2) * this
		QTY_BONUS_PER_LEVEL = 0.1, -- roster qty is multiplied by 1 + this * (level - 1)
		TIER_BIAS_PER_LEVEL = 0.35, -- tier weight x (1 + this * (level - 1) * (tierIndex - 1)); zero weights stay zero
		-- hp thresholds for levelForHp: level = number of thresholds <= hp (plus 1)
		HP_LEVELS = { 100, 200, 400, 1000, 2500, 5000, 8000 },
	},

	-- Weapon ids that may appear in containers. Tier comes from the weapon config. Super weapons are not listed.
	WEAPON_IDS = {
		"Bat", "Knife", "Pistol", "Revolver", "SMG", "Shotgun", "Rifle", "Sniper", "LMG", "GrenadeLauncher", "Flamethrower",
	} :: { string },

	ZONES = {
		Downtown = {
			containersPerRegion = { Crate = 3, Locker = 2, Car = 2, Body = 1 },
			categories = { weapon = 18, ammo = 30, medkit = 4, bandage = 24, armour = 4, key = 4, part = 0 },
			weaponTiers = { Common = 75, Uncommon = 25 },
			ammo = { PistolAmmo = 70, Shells = 30 },
			keys = { "DowntownGarageKey", "PoliceKeycard" },
			parts = {},
			armour = { min = 5, max = 15 },
			ammoQty = { min = 6, max = 16 },
		},
		Suburbs = {
			containersPerRegion = { Crate = 3, Locker = 2, Car = 2, Body = 2 },
			categories = { weapon = 20, ammo = 28, medkit = 8, bandage = 18, armour = 8, key = 5, part = 3 },
			weaponTiers = { Common = 40, Uncommon = 35, Rare = 20, Epic = 5 },
			ammo = { PistolAmmo = 45, Shells = 30, RifleAmmo = 25 },
			keys = { "SuburbsHouseKey" },
			parts = { "FocusLens" },
			armour = { min = 10, max = 25 },
			ammoQty = { min = 8, max = 20 },
		},
		Industrial = {
			containersPerRegion = { Crate = 3, Locker = 2, Car = 2, Body = 2 },
			categories = { weapon = 20, ammo = 24, medkit = 12, bandage = 12, armour = 12, key = 6, part = 6 },
			weaponTiers = { Common = 20, Uncommon = 30, Rare = 30, Epic = 17, Legendary = 3 },
			ammo = { RifleAmmo = 40, Shells = 25, SniperAmmo = 20, PistolAmmo = 15 },
			keys = { "FactoryGarageKey", "FoundryKeycard" },
			parts = { "CoolantCell" },
			armour = { min = 15, max = 35 },
			ammoQty = { min = 10, max = 24 },
		},
		Wastes = {
			containersPerRegion = { Crate = 2, Locker = 1, Car = 3, Body = 3 },
			categories = { weapon = 22, ammo = 22, medkit = 16, bandage = 6, armour = 14, key = 6, part = 8 },
			weaponTiers = { Common = 8, Uncommon = 20, Rare = 32, Epic = 28, Legendary = 12 },
			ammo = { RifleAmmo = 35, SniperAmmo = 25, Shells = 15, Grenades = 15, Fuel = 10 },
			keys = { "WastesDepotKey", "WastesKeycard" },
			parts = { "PlasmaCore", "CoolantCell" },
			armour = { min = 20, max = 45 },
			ammoQty = { min = 12, max = 28 },
		},
		DeadZone = {
			containersPerRegion = { Crate = 2, Locker = 1, Car = 2, Body = 3 },
			categories = { weapon = 26, ammo = 20, medkit = 20, bandage = 2, armour = 18, key = 6, part = 8 },
			weaponTiers = { Epic = 60, Legendary = 40 },
			ammo = { RifleAmmo = 25, SniperAmmo = 20, Grenades = 25, Fuel = 15, HeavyAmmo = 15 },
			keys = { "DeadZoneBunkerKey" },
			parts = { "PlasmaCore", "CoolantCell", "FocusLens" },
			armour = { min = 30, max = 60 },
			ammoQty = { min = 14, max = 32 },
		},
	} :: { [string]: ZoneLoot },
}

return Config
