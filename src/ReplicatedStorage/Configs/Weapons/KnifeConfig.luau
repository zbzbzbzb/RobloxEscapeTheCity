--!strict
local AtmosphereConfig = require("../Atmosphere/AtmosphereConfig")
return {
	id = "Knife",
	name = "Combat Knife",
	class = "Melee",
	tier = "Common",
	ammoType = "None",
	damage = 22,
	fireRate = 2.5, -- shots (or swings) per second
	range = 5, -- studs
	magSize = 0,
	reloadTime = 0, -- seconds
	spread = 15, -- degrees, half-angle cone
	pellets = 1,
	automatic = false,
	headshotMultiplier = 1.5,
	sounds = AtmosphereConfig.WEAPONS.Knife, -- ids live in AtmosphereConfig
}
