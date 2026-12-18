--!strict
-- SUPER weapon. Never rolled as loot; obtained through Configs/Weapons/SuperWeaponSources.luau.
return {
	id = "PlasmaCannon",
	name = "Plasma Cannon",
	class = "Plasma",
	tier = "Super",
	ammoType = "EnergyCells",
	damage = 450,
	fireRate = 0.7, -- shots (or swings) per second
	range = 250, -- studs
	magSize = 8,
	reloadTime = 4.0, -- seconds
	spread = 0.5, -- degrees, half-angle cone
	pellets = 1,
	automatic = false,
	headshotMultiplier = 1,
	splashRadius = 14, -- studs; damages each model once, never the shooter
	sounds = { fire = "rbxassetid://0", reload = "rbxassetid://0", hit = "rbxassetid://0" }, -- TODO[HUMAN]: real ids
}
