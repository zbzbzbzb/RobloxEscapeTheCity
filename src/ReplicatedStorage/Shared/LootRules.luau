--!strict
-- Pure loot rules shared by LootService and the tests. No Roblox globals.
local LootRules = {
	PICKUP_RANGE = 14, -- studs; the ProximityPrompt MaxActivationDistance is 10, this adds latency slack
	RESPAWN_SECONDS = 120, -- a taken pickup is replaced by a fresh roll after this long
	PICKUPS_PER_REGION = 4, -- pickups spawned inside each <Zone>Region_<n> part at start
	-- Legacy per-zone counts (unused by LootService)
	-- Pickups per zone at server start. Gate has none (it is the final fight).
	PICKUPS_PER_ZONE = { Downtown = 24, Suburbs = 24, Industrial = 20, Wastes = 20, DeadZone = 16 } :: { [string]: number },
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
