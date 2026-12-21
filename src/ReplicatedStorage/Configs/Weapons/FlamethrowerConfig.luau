--!strict
local AtmosphereConfig = require("../Atmosphere/AtmosphereConfig")
return {
	id = "Flamethrower",
	name = "Flamethrower",
	class = "Flamethrower",
	tier = "Legendary",
	ammoType = "Fuel",
	damage = 8,
	fireRate = 10, -- shots (or swings) per second
	range = 30, -- studs
	magSize = 100,
	reloadTime = 4.0, -- seconds
	spread = 10, -- degrees, half-angle cone
	pellets = 5,
	automatic = true,
	headshotMultiplier = 1,
	splashRadius = 6, -- studs; damages each model once, never the shooter
	sounds = AtmosphereConfig.WEAPONS.Flamethrower, -- ids live in AtmosphereConfig
}
