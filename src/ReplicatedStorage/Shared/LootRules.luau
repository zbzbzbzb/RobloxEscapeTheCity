--!strict
-- Pure loot rules shared by LootService and the tests. No Roblox globals.
local Cfg = require(script.Parent.Parent.Configs.Loot.LootTablesConfig)
local LootRules = {
	PICKUP_RANGE = 14, -- studs; the ProximityPrompt MaxActivationDistance is 10, this adds latency slack
	-- Counts and timers live in Configs/Loot/LootTablesConfig.PICKUPS.
	DROP_LIFETIME_SECONDS = Cfg.PICKUPS.DROP_LIFETIME_SECONDS,
	RESPAWN_SECONDS = Cfg.PICKUPS.RESPAWN_SECONDS,
	PICKUPS_PER_REGION = Cfg.PICKUPS.PER_REGION,
	PICKUPS_PER_ZONE = Cfg.PICKUPS.PER_ZONE,
}

-- Server-side check run when a ProximityPrompt fires. Returns (true, "") or (false, reason).
function LootRules.canPickUp(distance: any, alive: any, claimed: any, hasConfig: any): (boolean, string)
	if type(distance) ~= "number" or distance ~= distance then
		return false, "bad distance"
	end
	if alive ~= true then
		return false, "not alive"
	end
	if claimed == true then
		return false, "already taken"
	end
	if hasConfig ~= true then
		return false, "unknown weapon"
	end
	if distance > LootRules.PICKUP_RANGE then
		return false, "too far"
	end
	return true, ""
end

return LootRules
