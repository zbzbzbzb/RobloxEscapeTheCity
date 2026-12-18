-- Maps weapon class -> ammo type. Pure Lua 5.1, no Roblox globals.
local AmmoTypes = {}

AmmoTypes.byClass = {
	pistol = "pistol_ammo",
	rifle = "rifle_ammo",
	shotgun = "shells",
	melee = "none", -- melee uses no ammo
}

function AmmoTypes.forClass(class)
	return AmmoTypes.byClass[class]
end

function AmmoTypes.usesAmmo(class)
	local a = AmmoTypes.byClass[class]
	return a ~= nil and a ~= "none"
end

return AmmoTypes
