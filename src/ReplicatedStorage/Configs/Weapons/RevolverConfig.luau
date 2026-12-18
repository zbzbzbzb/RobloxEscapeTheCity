--!strict
return {
	id = "Revolver",
	name = "Revolver",
	class = "Pistol",
	tier = "Uncommon",
	ammoType = "PistolAmmo",
	damage = 45,
	fireRate = 1.8, -- shots (or swings) per second
	range = 220, -- studs
	magSize = 6,
	reloadTime = 2.6, -- seconds
	spread = 1.2, -- degrees, half-angle cone
	pellets = 1,
	automatic = false,
	headshotMultiplier = 2.0,
	sounds = { fire = "rbxassetid://0", reload = "rbxassetid://0", hit = "rbxassetid://0" }, -- TODO[HUMAN]: real ids
}
