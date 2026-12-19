--!strict
local AtmosphereConfig = require("../Atmosphere/AtmosphereConfig")
return {
	id = "Shotgun",
	name = "Pump Shotgun",
	class = "Shotgun",
	tier = "Uncommon",
	ammoType = "Shells",
	damage = 9,
	fireRate = 1.2, -- shots (or swings) per second
	range = 60, -- studs
	magSize = 6,
	reloadTime = 2.8, -- seconds
	spread = 7, -- degrees, half-angle cone
	pellets = 8,
	automatic = false, -- one shot per click
	headshotMultiplier = 1.5,
	sounds = AtmosphereConfig.WEAPONS.Shotgun, -- ids live in AtmosphereConfig
}
