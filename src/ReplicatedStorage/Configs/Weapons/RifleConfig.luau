--!strict
local AtmosphereConfig = require("../Atmosphere/AtmosphereConfig")
return {
	id = "Rifle",
	name = "Assault Rifle",
	class = "Rifle",
	tier = "Rare",
	ammoType = "RifleAmmo",
	damage = 24,
	fireRate = 9, -- shots (or swings) per second
	range = 300, -- studs
	magSize = 30,
	reloadTime = 2.2, -- seconds
	spread = 2.5, -- degrees, half-angle cone
	pellets = 1,
	automatic = true, -- hold mouse 1 to keep firing
	headshotMultiplier = 1.75,
	sounds = AtmosphereConfig.WEAPONS.Rifle, -- ids live in AtmosphereConfig
}
