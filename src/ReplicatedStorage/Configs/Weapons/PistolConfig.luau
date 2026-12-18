--!strict
return {
	id = "Pistol",
	name = "Pistol",
	class = "Pistol",
	tier = "Common",
	ammoType = "PistolAmmo",
	damage = 18,
	fireRate = 4, -- shots (or swings) per second
	range = 120, -- studs
	magSize = 12,
	reloadTime = 1.4, -- seconds
	spread = 1.5, -- degrees, half-angle cone
	pellets = 1,
	automatic = false, -- one shot per click
	headshotMultiplier = 2,
	sounds = { fire = "rbxassetid://0", reload = "rbxassetid://0", hit = "rbxassetid://0" }, -- TODO[HUMAN]: real ids
}
