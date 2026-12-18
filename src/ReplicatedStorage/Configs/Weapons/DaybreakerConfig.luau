--!strict
-- SUPER weapon. Never rolled as loot; obtained through Configs/Weapons/SuperWeaponSources.luau.
return {
	id = "Daybreaker",
	name = "Daybreaker",
	class = "Beam",
	tier = "Super",
	ammoType = "EnergyCells",
	damage = 60,
	fireRate = 12, -- shots (or swings) per second
	range = 90, -- studs
	magSize = 150,
	reloadTime = 4.0, -- seconds
	spread = 0.5, -- degrees, half-angle cone
	pellets = 1,
	automatic = true,
	headshotMultiplier = 1,
	nightMultiplier = 2.5, -- extra damage to monsters tagged NightMonster
	sounds = { fire = "rbxassetid://0", reload = "rbxassetid://0", hit = "rbxassetid://0" }, -- TODO[HUMAN]: real ids
}
