--!strict
local AtmosphereConfig = require("../Atmosphere/AtmosphereConfig")
-- SUPER weapon. Never rolled as loot; obtained through Configs/Weapons/SuperWeaponSources.luau.
return {
	id = "TeslaRifle",
	name = "Tesla Rifle",
	class = "Tesla",
	tier = "Super",
	ammoType = "EnergyCells",
	damage = 120,
	fireRate = 4, -- shots (or swings) per second
	range = 120, -- studs
	magSize = 40,
	reloadTime = 3.0, -- seconds
	spread = 1.5, -- degrees, half-angle cone
	pellets = 1,
	automatic = true,
	headshotMultiplier = 1,
	chain = { maxJumps = 4, range = 25, falloff = 0.7 }, -- arcs to nearby monsters, x0.7 per jump
	sounds = AtmosphereConfig.WEAPONS.TeslaRifle, -- ids live in AtmosphereConfig
}
