--!strict
-- SUPER weapon. Never rolled as loot; obtained through Configs/Weapons/SuperWeaponSources.luau.
return {
	id = "Railgun",
	name = "Railgun",
	class = "Railgun",
	tier = "Super",
	ammoType = "RailSlugs",
	damage = 900,
	fireRate = 0.5, -- shots (or swings) per second
	range = 600, -- studs
	magSize = 4,
	reloadTime = 3.5, -- seconds
	spread = 0, -- degrees, half-angle cone
	pellets = 1,
	automatic = false,
	headshotMultiplier = 1.5,
	pierce = { maxTargets = 4, falloff = 0.75 }, -- passes through up to 4 monsters, x0.75 per extra one
	sounds = { fire = "rbxassetid://0", reload = "rbxassetid://0", hit = "rbxassetid://0" }, -- TODO[HUMAN]: real ids
}
