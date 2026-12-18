-- Data-driven weapon table. Pure Lua 5.1, no Roblox globals.
-- fireRate: rounds/sec, range: studs/units, spread: degrees (half-angle cone),
-- reloadTime: seconds. Melee: magSize 0, reloadTime 0, fireRate = swings/sec.
local function req(name)
	if script and script.Parent then
		return require(script.Parent[name])
	end
	return require("Weapons." .. name)
end
local AmmoTypes = req("AmmoTypes")

local WeaponConfig = {}

WeaponConfig.weapons = {
	pistol = {
		sounds = { fire = "rbxassetid://00000000", reload = "rbxassetid://00000010", hit = "rbxassetid://00000020" },
		name = "Pistol", class = "pistol", tier = 1, ammoType = "pistol_ammo",
		damage = 18, fireRate = 4, range = 120, magSize = 12, reloadTime = 1.4,
		spread = 1.5, headshotMultiplier = 2,
	},
	rifle = {
		sounds = { fire = "rbxassetid://00000001", reload = "rbxassetid://00000011", hit = "rbxassetid://00000021" },
		name = "Assault Rifle", class = "rifle", tier = 3, ammoType = "rifle_ammo",
		damage = 24, fireRate = 9, range = 300, magSize = 30, reloadTime = 2.2,
		spread = 2.5, headshotMultiplier = 1.75,
	},
	shotgun = {
		sounds = { fire = "rbxassetid://00000002", reload = "rbxassetid://00000012", hit = "rbxassetid://00000022" },
		name = "Pump Shotgun", class = "shotgun", tier = 2, ammoType = "shells",
		damage = 9, fireRate = 1.2, range = 60, magSize = 6, reloadTime = 2.8,
		spread = 7, pellets = 8, headshotMultiplier = 1.5,
	},
	bat = {
		sounds = { fire = "rbxassetid://00000003", reload = "rbxassetid://00000013", hit = "rbxassetid://00000023" },
		name = "Baseball Bat", class = "melee", tier = 1, ammoType = "none",
		damage = 30, fireRate = 1.5, range = 7, magSize = 0, reloadTime = 0,
		spread = 20, headshotMultiplier = 1.25,
	},
}

local REQUIRED_NUMBERS = { "damage", "fireRate", "range", "magSize", "reloadTime", "spread", "tier" }
local CLASSES = { pistol = true, rifle = true, shotgun = true, melee = true }

-- Returns true, or false + reason string.
function WeaponConfig.validate(config)
	if type(config) ~= "table" then
		return false, "config is not a table"
	end
	for _, k in ipairs(REQUIRED_NUMBERS) do
		if type(config[k]) ~= "number" then
			return false, "missing or non-numeric field: " .. k
		end
	end
	if not CLASSES[config.class] then
		return false, "invalid class"
	end
	if config.damage <= 0 then return false, "damage must be > 0" end
	if config.fireRate <= 0 then return false, "fireRate must be > 0" end
	if config.range <= 0 then return false, "range must be > 0" end
	if config.spread < 0 or config.spread >= 90 then return false, "spread must be in [0,90)" end
	if config.magSize < 0 or config.reloadTime < 0 then return false, "magSize/reloadTime must be >= 0" end
	if config.tier < 1 or config.tier % 1 ~= 0 then return false, "tier must be a positive integer" end
	if config.class ~= "melee" and (config.magSize < 1 or config.reloadTime <= 0) then
		return false, "guns need magSize >= 1 and reloadTime > 0"
	end
	if type(config.ammoType) ~= "string" or config.ammoType ~= AmmoTypes.forClass(config.class) then
		return false, "ammoType does not match class"
	end
	if config.pellets ~= nil and (type(config.pellets) ~= "number" or config.pellets < 1 or config.pellets % 1 ~= 0) then
		return false, "pellets must be a positive integer"
	end
	if config.headshotMultiplier ~= nil and (type(config.headshotMultiplier) ~= "number" or config.headshotMultiplier < 1) then
		return false, "headshotMultiplier must be >= 1"
	end
	return true
end

function WeaponConfig.get(id)
	return WeaponConfig.weapons[id]
end

function WeaponConfig.validateAll()
	for id, cfg in pairs(WeaponConfig.weapons) do
		local ok, why = WeaponConfig.validate(cfg)
		if not ok then
			return false, id .. ": " .. why
		end
	end
	return true
end

return WeaponConfig
