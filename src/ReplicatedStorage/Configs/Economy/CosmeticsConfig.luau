--!strict
-- The one catalogue of M2 cosmetics (no gameplay effect). Plain data. Every item is a FIXED, one-time purchase:
-- no crates, no random rewards. productId = 0 is a placeholder until a person creates the Developer Product in
-- Creator Hub; an item with productId 0 can never be bought with Robux.
-- scrapPrice = nil means Robux only. The 5 older Scrap-only cosmetics stay in ScrapConfig.COSMETICS, unchanged.
-- Super weapons never get skins (they stay recognisable as earned): WEAPON_CLASSES lists only non-super weapons.
-- DEFERRED (feature does not exist yet, so no entries): sprint trails, flashlight colours, finishing-blow effects,
-- safehouse decorations, Gate celebration animation.
export type Item = {
	id: string,
	category: string, -- "WeaponSkin" | "VehicleKit" | "BikeColour" | "Outfit"
	label: string,
	robuxPrice: number,
	scrapPrice: number?,
	productId: number,
	target: string?, -- weapon id or vehicle id the item applies to (nil for outfits)
}

local SCRAP_NEON = 300
local SCRAP_BIKE_COLOUR = 250
local SCRAP_RANGER = 600

-- Non-super weapon ids (each is its own skin class), with the Robux price of [neon, camo, gold].
local WEAPON_CLASSES: { { id: string, prices: { number } } } = {
	{ id = "Bat", prices = { 49, 79, 149 } },
	{ id = "Knife", prices = { 49, 79, 149 } },
	{ id = "Pistol", prices = { 49, 99, 199 } },
	{ id = "Revolver", prices = { 49, 99, 199 } },
	{ id = "Rifle", prices = { 79, 129, 249 } },
	{ id = "Sniper", prices = { 79, 149, 299 } },
	{ id = "SMG", prices = { 79, 129, 249 } },
	{ id = "Shotgun", prices = { 79, 129, 249 } },
	{ id = "LMG", prices = { 99, 149, 299 } },
	{ id = "Flamethrower", prices = { 99, 149, 299 } },
	{ id = "GrenadeLauncher", prices = { 99, 149, 299 } },
}
local SKINS = { "Neon", "Camo", "Gold" }

local items: { Item } = {}
local function add(id: string, category: string, label: string, robux: number, scrap: number?, target: string?)
	table.insert(items, { id = id, category = category, label = label, robuxPrice = robux, scrapPrice = scrap, productId = 0, target = target })
end

for _, w in WEAPON_CLASSES do
	for i, skin in SKINS do
		add(`Skin_{w.id}_{skin}`, "WeaponSkin", `{skin} {w.id}`, w.prices[i], if i == 1 then SCRAP_NEON else nil, w.id)
	end
end

for _, bike in { "Bicycle", "Motorbike" } do
	for _, colour in { "Crimson", "Cobalt", "Lime" } do
		add(`Bike_{bike}_{colour}`, "BikeColour", `{colour} {bike}`, 49, SCRAP_BIKE_COLOUR, bike)
	end
end
add("Kit_Car_MatteBlack", "VehicleKit", "Matte black car paint", 99, nil, "Car")
add("Kit_Car_FlameDecal", "VehicleKit", "Flame decals (car)", 149, nil, "Car")
add("Kit_Car_ArmourLook", "VehicleKit", "Armour-plating look (car)", 249, nil, "Car")
add("Kit_Truck_Paint", "VehicleKit", "Desert truck paint", 99, nil, "ArmouredTruck")
add("Kit_Truck_Decal", "VehicleKit", "Hazard decals (truck)", 149, nil, "ArmouredTruck")

add("Outfit_Hazmat", "Outfit", "Hazmat suit", 199, nil, nil)
add("Outfit_Riot", "Outfit", "Riot gear", 399, nil, nil)
add("Outfit_Ranger", "Outfit", "Ranger", 249, SCRAP_RANGER, nil)

local byId: { [string]: Item } = {}
for _, it in items do
	byId[it.id] = it
end

return {
	CATEGORIES = { "WeaponSkin", "VehicleKit", "BikeColour", "Outfit" },
	WEAPON_CLASSES = WEAPON_CLASSES,
	ITEMS = items,
	BY_ID = byId,
}
