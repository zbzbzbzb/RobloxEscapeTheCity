--!strict
-- Ammo types per weapon class and the tier list. Plain data plus one lookup; no Roblox globals.
local AmmoTypes = {
	-- Order matches NAMING.md (lowest to highest).
	TIERS = { "Common", "Uncommon", "Rare", "Epic", "Legendary", "Super" },
	-- Ammo type per weapon class. Melee uses none.
	AMMO_BY_CLASS = {
		Pistol = "PistolAmmo",
		Rifle = "RifleAmmo",
		Shotgun = "Shells",
		SMG = "PistolAmmo",
		Sniper = "SniperAmmo",
		LMG = "RifleAmmo",
		Launcher = "Grenades",
		Flamethrower = "Fuel",
		Melee = "None",
		-- Super weapon classes
		Railgun = "RailSlugs",
		Plasma = "EnergyCells",
		Tesla = "EnergyCells",
		Beam = "EnergyCells",
		Minigun = "HeavyAmmo",
	},
}

function AmmoTypes.forClass(class: any): string?
	if type(class) ~= "string" then
		return nil
	end
	return AmmoTypes.AMMO_BY_CLASS[class]
end

return AmmoTypes
