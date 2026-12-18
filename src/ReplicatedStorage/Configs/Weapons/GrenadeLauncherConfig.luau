--!strict
return {
	id = "GrenadeLauncher",
	name = "Grenade Launcher",
	class = "Launcher",
	tier = "Legendary",
	ammoType = "Grenades",
	damage = 90,
	fireRate = 0.8, -- shots (or swings) per second
	range = 200, -- studs
	magSize = 6,
	reloadTime = 3.0, -- seconds
	spread = 1, -- degrees, half-angle cone
	pellets = 1,
	automatic = false,
	headshotMultiplier = 1,
	splashRadius = 12, -- studs; damages each model once, never the shooter
	sounds = { fire = "rbxassetid://0", reload = "rbxassetid://0", hit = "rbxassetid://0" }, -- TODO[HUMAN]: real ids
}
