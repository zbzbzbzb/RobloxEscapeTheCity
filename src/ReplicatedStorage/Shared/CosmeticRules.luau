--!strict
-- Pure rules for M2 cosmetics (no Roblox services): config validation, "may we open a purchase prompt?" and equip checks.
-- Cosmetics never change gameplay. Super weapons never get skins.
local CosmeticRules = {}

-- Allowed Robux price range per category (inclusive).
CosmeticRules.ROBUX_RANGE = {
	WeaponSkin = { 49, 299 },
	VehicleKit = { 49, 249 },
	BikeColour = { 49, 249 },
	Outfit = { 99, 399 },
} :: { [string]: { number } }

-- The only Scrap prices allowed, by rule. Anything not matched here must have no Scrap price.
CosmeticRules.SCRAP_NEON = 300
CosmeticRules.SCRAP_BIKE_COLOUR = 250
CosmeticRules.SCRAP_RANGER = 600

function CosmeticRules.expectedScrapPrice(item: any): number?
	if item.category == "WeaponSkin" and string.sub(item.id, -5) == "_Neon" then
		return CosmeticRules.SCRAP_NEON
	elseif item.category == "BikeColour" then
		return CosmeticRules.SCRAP_BIKE_COLOUR
	elseif item.id == "Outfit_Ranger" then
		return CosmeticRules.SCRAP_RANGER
	end
	return nil
end

-- config = CosmeticsConfig; ctx = { superWeapons: { string }, vehicles: { string }? }. Returns a list of problems (empty = ok).
function CosmeticRules.validate(config: any, ctx: any): { string }
	local errs: { string } = {}
	local supers: { [string]: boolean } = {}
	for _, id in ctx.superWeapons or {} do
		supers[id] = true
	end
	local vehicles: { [string]: boolean }? = nil
	if ctx.vehicles then
		local set: { [string]: boolean } = {}
		for _, id in ctx.vehicles do
			set[id] = true
		end
		vehicles = set
	end
	local seen: { [string]: boolean } = {}
	for _, it in config.ITEMS do
		local id = it.id
		if type(id) ~= "string" or id == "" then
			table.insert(errs, "item without id")
			continue
		end
		if seen[id] then
			table.insert(errs, "duplicate id " .. id)
		end
		seen[id] = true
		local range = CosmeticRules.ROBUX_RANGE[it.category]
		if not range then
			table.insert(errs, id .. ": unknown category " .. tostring(it.category))
		elseif type(it.robuxPrice) ~= "number" or it.robuxPrice ~= math.floor(it.robuxPrice) or it.robuxPrice < range[1] or it.robuxPrice > range[2] then
			table.insert(errs, id .. ": robuxPrice outside " .. range[1] .. "-" .. range[2])
		end
		if it.scrapPrice ~= CosmeticRules.expectedScrapPrice(it) then
			table.insert(errs, id .. ": wrong scrapPrice " .. tostring(it.scrapPrice))
		end
		if type(it.productId) ~= "number" or it.productId ~= it.productId or it.productId < 0 or it.productId ~= math.floor(it.productId) then
			table.insert(errs, id .. ": productId must be a whole number >= 0")
		end
		if it.category == "WeaponSkin" then
			if type(it.target) ~= "string" or supers[it.target] then
				table.insert(errs, id .. ": skin for a super or missing weapon")
			end
		elseif it.category == "VehicleKit" or it.category == "BikeColour" then
			if type(it.target) ~= "string" or (vehicles and not vehicles[it.target]) then
				table.insert(errs, id .. ": unknown vehicle " .. tostring(it.target))
			end
		end
		if supers[id] or (it.target and supers[it.target]) then
			table.insert(errs, id .. ": targets a super weapon")
		end
	end
	-- Productids that are set (non-zero) must be unique, or one purchase would match two items.
	local pids: { [number]: string } = {}
	for _, it in config.ITEMS do
		if type(it.productId) == "number" and it.productId ~= 0 then
			if pids[it.productId] then
				table.insert(errs, "productId shared by " .. pids[it.productId] .. " and " .. it.id)
			end
			pids[it.productId] = it.id
		end
	end
	return errs
end

-- Whether a Robux prompt may open: a real product id (not the 0 placeholder) and not owned yet.
-- owned = set { [id] = true }. Returns (ok, reason).
function CosmeticRules.canPrompt(item: any, owned: { [string]: boolean }): (boolean, string)
	if type(item) ~= "table" then
		return false, "unknown item"
	end
	if type(item.productId) ~= "number" or item.productId <= 0 then
		return false, "not for sale yet"
	end
	if owned[item.id] then
		return false, "already owned"
	end
	return true, "ok"
end

-- The only path to a Robux prompt: calls prompt(productId) only when canPrompt allows. Returns (opened, reason).
function CosmeticRules.requestPrompt(item: any, owned: { [string]: boolean }, prompt: (number) -> ()): (boolean, string)
	local ok, why = CosmeticRules.canPrompt(item, owned)
	if not ok then
		return false, why
	end
	prompt(item.productId)
	return true, "prompted"
end

-- Equip check. ctx = { weaponId: string?, vehicleId: string? } names what the player wants to equip it on.
-- Returns (ok, reasonOrSlot): on success the second value is the slot key ("Weapon:Pistol", "Vehicle:Car", "Outfit").
function CosmeticRules.canEquip(item: any, owned: { [string]: boolean }, ctx: any?): (boolean, string)
	if type(item) ~= "table" then
		return false, "unknown item"
	end
	if not owned[item.id] then
		return false, "not owned"
	end
	local c: any = ctx or {}
	if item.category == "WeaponSkin" then
		if c.weaponId ~= item.target then
			return false, "wrong weapon"
		end
		return true, "Weapon:" .. item.target
	elseif item.category == "VehicleKit" or item.category == "BikeColour" then
		if c.vehicleId ~= item.target then
			return false, "wrong vehicle"
		end
		return true, "Vehicle:" .. item.target
	elseif item.category == "Outfit" then
		return true, "Outfit"
	end
	return false, "unknown category"
end

return CosmeticRules
