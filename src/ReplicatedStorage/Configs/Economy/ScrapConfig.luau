--!strict
-- Every Scrap number lives here: monster drops, zone multipliers, container ranges, the cap and the trader catalogues.
-- Plain data, no behaviour (see Shared/ScrapRules). Prices are FIXED and shown before purchase; nothing here is random
-- except the amount in a drop/container range, and Scrap is never sold for Robux.
-- Repair kits: the code has no repair/durability concept, so "RepairKit" is a NEW inventory item (InventoryConfig stack 5).
-- ArmourPlate is a new inventory item too: using it calls HealthService.addArmour(ARMOUR_PLATE_AMOUNT).
return {
	MAX_SCRAP = 99999, -- cap on a balance (SaveRules clamps to it, drops and refunds stop at it)
	TRADE_RATE_SECONDS = 0.4, -- min time between two TraderBuy requests per player
	ARMOUR_PLATE_AMOUNT = 25, -- armour points one ArmourPlate gives
	MAX_OWNED_REPAIR_KITS = 5, -- same as the inventory stack size

	-- Zone multipliers, strictly rising outward (checked by ScrapRules.validate).
	ZONE_ORDER = { "Downtown", "Suburbs", "Industrial", "Wastes", "DeadZone" },
	ZONE_MULT = { Downtown = 1, Suburbs = 1.25, Industrial = 1.6, Wastes = 2, DeadZone = 2.5 },

	WARDEN_ZONE = "DeadZone", -- the Gate Warden pays as if killed in this zone (the Gate has no multiplier of its own)

	-- Base drop per monster tier, before the zone multiplier. Elite and boss pay more.
	TIER_BASE = { weak = 4, normal = 8, tough = 16, elite = 80, boss = 240 },
	-- Tier of each CombatBalanceConfig monster id (by hp/role). Unknown ids use DEFAULT_TIER.
	DEFAULT_TIER = "normal",
	MONSTER_TIER = {
		Downtown_Shambler = "weak",
		Suburbs_Runner = "normal",
		Suburbs_Crawler = "normal",
		Industrial_Spitter = "normal",
		Industrial_Brute = "tough",
		Wastes_Ghoul = "tough",
		Wastes_Stalker = "tough",
		Wastes_Howler = "tough",
		Wastes_MutantHound = "tough",
		Wastes_Wraith = "tough",
		Wastes_Broodmother = "boss",
		DeadZone_Juggernaut = "elite",
		DeadZone_Wraith = "elite",
		DeadZone_HiveMother = "elite",
		DeadZone_Hiveling = "weak",
		Gate_Warden = "boss",
	} :: { [string]: string },
	-- A flagged elite/boss (isElite / isBoss) is paid at least this tier even if its id is not listed.
	ELITE_TIER = "elite",
	BOSS_TIER = "boss",

	-- Scrap found in a loot container: inclusive integer range, then x zone multiplier.
	CONTAINER_RANGE = {
		Crate = { min = 3, max = 8 },
		Locker = { min = 4, max = 10 },
		Car = { min = 2, max = 6 },
		Body = { min = 1, max = 5 },
	} :: { [string]: { min: number, max: number } },

	-- Kinds a catalogue entry may have; `weapon` entries may only be these tiers.
	KINDS = { "ammo", "medkit", "armour", "weapon", "repair", "cosmetic" },
	MAX_WEAPON_TIER = "Uncommon",
	MAX_PRICE = 5000,

	-- Cosmetic ids (new; saved in the profile as an owned set). Cosmetics are one-time purchases.
	COSMETICS = { HatBeanie = "Beanie", ScarfRed = "Red scarf", GogglesAmber = "Amber goggles", PatchSkull = "Skull patch", GlowBand = "Glow band" },

	-- Trader catalogue per safehouse: { id, kind, itemId, qty, price } (+ tier for weapons).
	CATALOGUE = {
		Downtown = {
			{ id = "Downtown_ammo", kind = "ammo", itemId = "PistolAmmo", qty = 30, price = 8 },
			{ id = "Downtown_medkit", kind = "medkit", itemId = "Medkit", qty = 1, price = 30 },
			{ id = "Downtown_armour", kind = "armour", itemId = "ArmourPlate", qty = 1, price = 40 },
			{ id = "Downtown_weapon", kind = "weapon", itemId = "Pistol", tier = "Common", qty = 1, price = 90 },
			{ id = "Downtown_repair", kind = "repair", itemId = "RepairKit", qty = 1, price = 25 },
			{ id = "Downtown_cosmetic", kind = "cosmetic", itemId = "HatBeanie", qty = 1, price = 120 },
		},
		Suburbs = {
			{ id = "Suburbs_ammo", kind = "ammo", itemId = "PistolAmmo", qty = 30, price = 10 },
			{ id = "Suburbs_medkit", kind = "medkit", itemId = "Medkit", qty = 1, price = 35 },
			{ id = "Suburbs_armour", kind = "armour", itemId = "ArmourPlate", qty = 1, price = 45 },
			{ id = "Suburbs_weapon", kind = "weapon", itemId = "Shotgun", tier = "Uncommon", qty = 1, price = 220 },
			{ id = "Suburbs_repair", kind = "repair", itemId = "RepairKit", qty = 1, price = 30 },
			{ id = "Suburbs_cosmetic", kind = "cosmetic", itemId = "ScarfRed", qty = 1, price = 140 },
		},
		Industrial = {
			{ id = "Industrial_ammo", kind = "ammo", itemId = "Shells", qty = 12, price = 12 },
			{ id = "Industrial_medkit", kind = "medkit", itemId = "Medkit", qty = 1, price = 40 },
			{ id = "Industrial_armour", kind = "armour", itemId = "ArmourPlate", qty = 1, price = 50 },
			{ id = "Industrial_weapon", kind = "weapon", itemId = "SMG", tier = "Uncommon", qty = 1, price = 260 },
			{ id = "Industrial_repair", kind = "repair", itemId = "RepairKit", qty = 1, price = 35 },
			{ id = "Industrial_cosmetic", kind = "cosmetic", itemId = "GogglesAmber", qty = 1, price = 160 },
		},
		Wastes = {
			{ id = "Wastes_ammo", kind = "ammo", itemId = "RifleAmmo", qty = 30, price = 14 },
			{ id = "Wastes_medkit", kind = "medkit", itemId = "Medkit", qty = 1, price = 45 },
			{ id = "Wastes_armour", kind = "armour", itemId = "ArmourPlate", qty = 1, price = 55 },
			{ id = "Wastes_weapon", kind = "weapon", itemId = "Revolver", tier = "Uncommon", qty = 1, price = 240 },
			{ id = "Wastes_repair", kind = "repair", itemId = "RepairKit", qty = 1, price = 40 },
			{ id = "Wastes_cosmetic", kind = "cosmetic", itemId = "PatchSkull", qty = 1, price = 180 },
		},
		DeadZone = {
			{ id = "DeadZone_ammo", kind = "ammo", itemId = "RifleAmmo", qty = 30, price = 16 },
			{ id = "DeadZone_medkit", kind = "medkit", itemId = "Medkit", qty = 1, price = 50 },
			{ id = "DeadZone_armour", kind = "armour", itemId = "ArmourPlate", qty = 1, price = 60 },
			{ id = "DeadZone_weapon", kind = "weapon", itemId = "Bat", tier = "Common", qty = 1, price = 60 },
			{ id = "DeadZone_repair", kind = "repair", itemId = "RepairKit", qty = 1, price = 45 },
			{ id = "DeadZone_cosmetic", kind = "cosmetic", itemId = "GlowBand", qty = 1, price = 200 },
		},
	} :: { [string]: { any } },
}
