--!strict
local AtmosphereConfig = require("../Atmosphere/AtmosphereConfig")
-- SUPER weapon. Never rolled as loot; obtained through Configs/Weapons/SuperWeaponSources.luau.
return {
	id = "Minigun",
	name = "Minigun",
	class = "Minigun",
	tier = "Super",
	ammoType = "HeavyAmmo",
	damage = 45,
	fireRate = 20, -- shots (or swings) per second
	range = 180, -- studs
	magSize = 300,
	reloadTime = 6.0, -- seconds
	spread = 4, -- degrees, half-angle cone
	pellets = 1,
	automatic = true,
	headshotMultiplier = 1.2,
	sounds = AtmosphereConfig.WEAPONS.Minigun, -- ids live in AtmosphereConfig
}
