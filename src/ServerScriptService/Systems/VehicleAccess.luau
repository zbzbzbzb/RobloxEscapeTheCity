--!strict
-- Server-side key gate shared by VehicleService (bikes) and CarService (cars/trucks).
-- A model with the attribute RequiredKey = <id> may only be driven or ridden by a player with the attribute Key_<id>.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage.Remotes)
local Rules = require(ReplicatedStorage.Shared.VehicleSpawnRules)
local Spawns = require(ReplicatedStorage.Configs.Vehicles.VehicleSpawnConfig)

local VehicleAccess = {}

local function keyName(id: string): string
	local def = (Spawns.KEYS :: any)[id]
	return if def then def.displayName else id
end

-- True when the player may use the vehicle. When refused, sends a notice (unless `quiet`).
function VehicleAccess.allowed(player: Player, model: Model, quiet: boolean?): boolean
	local id = model:GetAttribute("RequiredKey")
	if type(id) ~= "string" or id == "" then
		return true
	end
	if Rules.hasKey(player:GetAttributes(), id) then
		return true
	end
	if not quiet then
		Remotes.SuperWeaponNotice:FireClient(player, ("Locked. You need the %s."):format(keyName(id)))
	end
	return false
end

-- Called when a seat gets an occupant (also covers walking into a Seat, which sits without the prompt).
-- Stands the occupant up again if their player lacks the key. Returns true when kept seated.
function VehicleAccess.checkOccupant(model: Model, occupant: Humanoid?): boolean
	if occupant == nil then
		return true
	end
	local character = occupant.Parent
	local player = if character then Players:GetPlayerFromCharacter(character) else nil
	if player and not VehicleAccess.allowed(player, model) then
		occupant.Sit = false
		return false
	end
	return true
end

return VehicleAccess
