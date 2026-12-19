--!strict
local AtmosphereConfig = require("../Atmosphere/AtmosphereConfig")
return {
	id = "Sniper",
	name = "Sniper Rifle",
	class = "Sniper",
	tier = "Rare",
	ammoType = "SniperAmmo",
	damage = 110,
	fireRate = 0.8, -- shots (or swings) per second
	range = 600, -- studs
	magSize = 5,
	reloadTime = 3.2, -- seconds
	spread = 0.2, -- degrees, half-angle cone
	pellets = 1,
	automatic = false,
	headshotMultiplier = 2.5,
	sounds = AtmosphereConfig.WEAPONS.Sniper, -- ids live in AtmosphereConfig
}
