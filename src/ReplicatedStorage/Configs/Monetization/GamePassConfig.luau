--!strict
-- One-time Game Passes. Plain data, no behaviour. Checked by Shared/GamePassRules.validate.
-- passId = 0 is a PLACEHOLDER: a human creates each pass in Creator Hub and pastes the real id here.
-- Prices are the starting Robux range (min..max); the final price is set in Creator Hub.
-- Allowed effects only: backpackSlots, scrapMultiplier, garage, fastTravel, stashSlots, vip, starterKit.
-- Never add damage, fire rate, penetration, a weapon above Uncommon, or a zone/gate unlock.
return {
	PASSES = {
		{
			key = "BiggerBackpack",
			passId = 0,
			priceRange = { min = 199, max = 399 },
			description = "+4 inventory slots.",
			effects = { backpackSlots = 4 },
		},
		{
			key = "DoubleScrap",
			passId = 0,
			priceRange = { min = 299, max = 599 },
			description = "2x Scrap. Speeds progress only; everything stays earnable.",
			effects = { scrapMultiplier = 2 },
		},
		{
			key = "Garage",
			passId = 0,
			priceRange = { min = 249, max = 499 },
			description = "Store one vehicle you have found at your safehouse and respawn it once per life.",
			effects = { garage = true },
		},
		{
			key = "FastTravel",
			passId = 0,
			priceRange = { min = 149, max = 299 },
			description = "Fast travel between safehouses you have already unlocked. Never opens new zones.",
			effects = { fastTravel = true },
		},
		{
			key = "BiggerStash",
			passId = 0,
			priceRange = { min = 99, max = 249 },
			description = "+8 safehouse stash slots.",
			effects = { stashSlots = 8 },
		},
		{
			key = "VIP",
			passId = 0,
			priceRange = { min = 299, max = 499 },
			description = "Name tag, VIP safehouse room, +10% Scrap and a cosmetic pack.",
			effects = { vip = { nameTag = true, room = true, cosmeticPack = true }, scrapMultiplier = 1.1 },
		},
		{
			key = "StarterKit",
			passId = 0,
			priceRange = { min = 149, max = 299 },
			description = "Spawn with a bat and an uncommon pistol. Only useful in Downtown/Suburbs.",
			effects = {
				starterKit = {
					{ id = "Bat", tier = "Common" },
					{ id = "Revolver", tier = "Uncommon" },
				},
			},
		},
	},
} :: any
