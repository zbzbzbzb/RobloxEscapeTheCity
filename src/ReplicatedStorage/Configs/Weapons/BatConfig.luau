--!strict
local AtmosphereConfig = require("../Atmosphere/AtmosphereConfig")
return {
	id = "Bat",
	name = "Baseball Bat",
	class = "Melee",
	tier = "Common",
	ammoType = "None",
	damage = 30,
	fireRate = 1.5, -- shots (or swings) per second
	range = 7, -- studs
	magSize = 0,
	reloadTime = 0, -- seconds
	spread = 20, -- degrees, half-angle cone
	pellets = 1,
	automatic = false, -- one shot per click
	headshotMultiplier = 1.25,
	sounds = AtmosphereConfig.WEAPONS.Bat, -- ids live in AtmosphereConfig
}
