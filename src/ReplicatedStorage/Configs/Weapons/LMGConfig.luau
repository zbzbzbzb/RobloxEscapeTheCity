--!strict
local AtmosphereConfig = require("../Atmosphere/AtmosphereConfig")
return {
	id = "LMG",
	name = "Light Machine Gun",
	class = "LMG",
	tier = "Epic",
	ammoType = "RifleAmmo",
	damage = 22,
	fireRate = 11, -- shots (or swings) per second
	range = 280, -- studs
	magSize = 100,
	reloadTime = 5.0, -- seconds
	spread = 3.5, -- degrees, half-angle cone
	pellets = 1,
	automatic = true,
	headshotMultiplier = 1.5,
	sounds = AtmosphereConfig.WEAPONS.LMG, -- ids live in AtmosphereConfig
}
