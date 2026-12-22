--!strict
-- Pure data: how each cosmetic looks (RGB + Material name). No Roblox types, so it is testable. Looks only, no gameplay effect.
local CosmeticVisuals = {}

export type Look = { r: number, g: number, b: number, material: string }

local SKIN: { [string]: Look } = {
	Neon = { r = 57, g = 255, b = 120, material = "Neon" },
	Camo = { r = 90, g = 110, b = 60, material = "Fabric" },
	Gold = { r = 230, g = 190, b = 60, material = "Metal" },
}
local BIKE: { [string]: Look } = {
	Crimson = { r = 190, g = 30, b = 40, material = "SmoothPlastic" },
	Cobalt = { r = 40, g = 80, b = 200, material = "SmoothPlastic" },
	Lime = { r = 140, g = 220, b = 40, material = "SmoothPlastic" },
}
local KIT: { [string]: Look } = {
	Kit_Car_MatteBlack = { r = 25, g = 25, b = 28, material = "Concrete" },
	Kit_Car_FlameDecal = { r = 235, g = 100, b = 20, material = "SmoothPlastic" },
	Kit_Car_ArmourLook = { r = 110, g = 115, b = 120, material = "DiamondPlate" },
	Kit_Truck_Paint = { r = 200, g = 170, b = 110, material = "Sand" },
	Kit_Truck_Decal = { r = 240, g = 200, b = 30, material = "SmoothPlastic" },
}
local OUTFIT: { [string]: Look } = {
	Outfit_Hazmat = { r = 235, g = 210, b = 40, material = "SmoothPlastic" },
	Outfit_Riot = { r = 40, g = 45, b = 60, material = "Metal" },
	Outfit_Ranger = { r = 70, g = 100, b = 60, material = "Fabric" },
}

-- item = a CosmeticsConfig item. Returns nil for an unknown item.
function CosmeticVisuals.lookFor(item: any): Look?
	if type(item) ~= "table" then
		return nil
	end
	if item.category == "WeaponSkin" then
		return SKIN[string.match(item.id, "_(%a+)$") or ""]
	elseif item.category == "BikeColour" then
		return BIKE[string.match(item.id, "_(%a+)$") or ""]
	elseif item.category == "VehicleKit" then
		return KIT[item.id]
	elseif item.category == "Outfit" then
		return OUTFIT[item.id]
	end
	return nil
end

-- Slot key of an item (the same keys CosmeticRules.canEquip returns).
function CosmeticVisuals.slotOf(item: any): string?
	if item.category == "WeaponSkin" then
		return "Weapon:" .. item.target
	elseif item.category == "VehicleKit" or item.category == "BikeColour" then
		return "Vehicle:" .. item.target
	elseif item.category == "Outfit" then
		return "Outfit"
	end
	return nil
end

-- Player attribute name that replicates a slot's equipped item id ("Weapon:Pistol" -> "Equip_Weapon_Pistol").
function CosmeticVisuals.attributeFor(slot: string): string
	return "Equip_" .. string.gsub(slot, ":", "_")
end

return CosmeticVisuals
