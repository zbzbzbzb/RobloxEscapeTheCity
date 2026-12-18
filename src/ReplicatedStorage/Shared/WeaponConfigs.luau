--!strict
-- Loads every module in Configs/Weapons, validates it, and indexes it by config.id.
-- Roblox-only (reads ReplicatedStorage). Safe on server and client.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local WeaponConfigCheck = require(script.Parent.WeaponConfigCheck)
local AmmoTypes = require(script.Parent.AmmoTypes)

local WeaponConfigs = {}

function WeaponConfigs.validate(config: any): (boolean, string)
	return WeaponConfigCheck.validate(config, AmmoTypes)
end

local byId: { [string]: any } = {}

for _, module in ReplicatedStorage:WaitForChild("Configs"):WaitForChild("Weapons"):GetChildren() do
	-- Only <Name>Config modules are weapons; SuperWeaponSources (data about where to find them) is skipped.
	if module:IsA("ModuleScript") and string.sub(module.Name, -6) == "Config" then
		local config = (require(module) :: any)
		local ok, why = WeaponConfigs.validate(config)
		if ok then
			byId[config.id] = config
		else
			warn(("[WeaponConfigs] %s rejected: %s"):format(module.Name, why))
		end
	end
end

function WeaponConfigs.get(id: any): any?
	if type(id) ~= "string" then
		return nil
	end
	return byId[id]
end

function WeaponConfigs.all(): { [string]: any }
	return byId
end

return WeaponConfigs
