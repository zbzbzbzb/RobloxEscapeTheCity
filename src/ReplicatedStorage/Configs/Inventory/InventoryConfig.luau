--!strict
-- Slot limits and stack sizes. Plain data, no behaviour. Read by Shared/InventoryRules.
-- Ids reuse existing ones: ammo ids from Shared/AmmoTypes, Bandage/Medkit from Configs/Health/HealthConfig,
-- crafting part names from Configs/Weapons/SuperWeaponSources.
return {
	HOTBAR_SLOTS = 4, -- weapons only, one weapon per slot
	BACKPACK_SLOTS = 8, -- every non-weapon item; each slot holds one item id, stacked up to its max
	DEFAULT_STACK = 1, -- any id not listed below
	STACK_SIZES = {
		-- ammo
		PistolAmmo = 120,
		RifleAmmo = 120,
		Shells = 40,
		SniperAmmo = 30,
		Grenades = 12,
		Fuel = 100,
		RailSlugs = 10,
		EnergyCells = 60,
		HeavyAmmo = 200,
		-- healing
		Bandage = 5,
		Medkit = 3,
		-- crafting parts
		FocusLens = 3,
		CoolantCell = 3,
		PlasmaCore = 3,
		-- Scrap trader items (Configs/Economy/ScrapConfig)
		RepairKit = 5,
		ArmourPlate = 3,
	} :: { [string]: number },
} :: any
