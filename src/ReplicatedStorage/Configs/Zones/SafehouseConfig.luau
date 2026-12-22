--!strict
-- One safehouse per zone. Plain data; every decision lives in Shared/SafehouseRules (pure).
-- Each safehouse IS the existing Map.Checkpoints/Checkpoint_<Zone> marker (MapBuilder: x = mid-ring, z = MapLayout.SAFEHOUSE_Z (Dead Zone: west side)), so there is
-- one respawn system only (HealthService). Positions are world x/z in studs.
-- Trader: every safehouse has one. Stock and prices (Scrap) live in Configs/Economy/ScrapConfig.CATALOGUE[house.name].
local L = require(script.Parent.Parent.Parent.Shared.MapLayout)

return {
	UNLOCK_RADIUS = 18, -- studs: getting this close to the marker unlocks the safehouse
	INTERACT_RANGE = 22, -- studs: server re-check for stash / trader requests
	RATE_SECONDS = 0.4, -- min time between two accepted stash/trader requests per player
	STASH_SLOTS = 16, -- per player, shared by all safehouses
	SPAWN_MARGIN = 6, -- extra studs around `radius` where monsters may not spawn (so they do not appear on the edge)

	HOUSES = {
		{
			name = "Downtown",
			zone = "Downtown",
			checkpoint = "Checkpoint_Downtown",
			x = L.safehouse("Downtown").x,
			z = L.safehouse("Downtown").z,
			radius = 40, -- monsters cannot spawn, enter or attack inside this
			trader = { name = "Doc" },
		},
		{
			name = "Suburbs",
			zone = "Suburbs",
			checkpoint = "Checkpoint_Suburbs",
			x = L.safehouse("Suburbs").x,
			z = L.safehouse("Suburbs").z,
			radius = 40,
			trader = { name = "Quartermaster" },
		},
		{
			name = "Industrial",
			zone = "Industrial",
			checkpoint = "Checkpoint_Industrial",
			x = L.safehouse("Industrial").x,
			z = L.safehouse("Industrial").z,
			radius = 40,
			trader = { name = "Foreman" },
		},
		{
			name = "Wastes",
			zone = "Wastes",
			checkpoint = "Checkpoint_Wastes",
			x = L.safehouse("Wastes").x,
			z = L.safehouse("Wastes").z,
			radius = 40,
			trader = { name = "Scavenger" },
		},
		{
			name = "DeadZone",
			zone = "DeadZone",
			checkpoint = "Checkpoint_DeadZone",
			x = L.safehouse("DeadZone").x,
			z = L.safehouse("DeadZone").z,
			radius = 40,
			trader = { name = "Last Light" }, -- every safehouse has a Scrap trader
		},
	},
} :: any
