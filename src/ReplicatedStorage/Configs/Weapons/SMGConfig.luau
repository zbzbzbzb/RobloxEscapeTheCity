--!strict
local AtmosphereConfig = require("../Atmosphere/AtmosphereConfig")
return {
	id = "SMG",
	name = "SMG",
	class = "SMG",
	tier = "Uncommon",
	ammoType = "PistolAmmo",
	damage = 13,
	fireRate = 13, -- shots (or swings) per second
	range = 150, -- studs
	magSize = 32,
	reloadTime = 1.9, -- seconds
	spread = 4, -- degrees, half-angle cone
	pellets = 1,
	automatic = true,
	headshotMultiplier = 1.5,
	sounds = AtmosphereConfig.WEAPONS.SMG, -- ids live in AtmosphereConfig
}
