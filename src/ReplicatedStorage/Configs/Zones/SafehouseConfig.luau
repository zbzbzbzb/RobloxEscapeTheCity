--!strict
-- One safehouse per zone. Plain data; every decision lives in Shared/SafehouseRules (pure).
-- Each safehouse IS the existing Map.Checkpoints/Checkpoint_<Zone> marker (MapBuilder: x = mid-ring, z = MapLayout.SAFEHOUSE_Z (Dead Zone: west side)), so there is
-- one respawn system only (HealthService). Positions are world x/z in studs.
-- Trader: barter only (there is no currency yet). `give` is what the player receives, `cost` what is taken.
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
			trader = { name = "Doc", offers = {
				{ give = { id = "Bandage", qty = 2 }, cost = { id = "PistolAmmo", qty = 30 } },
			} },
		},
		{
			name = "Suburbs",
			zone = "Suburbs",
			checkpoint = "Checkpoint_Suburbs",
			x = L.safehouse("Suburbs").x,
			z = L.safehouse("Suburbs").z,
			radius = 40,
			trader = { name = "Quartermaster", offers = {
				{ give = { id = "Medkit", qty = 1 }, cost = { id = "Bandage", qty = 3 } },
				{ give = { id = "RifleAmmo", qty = 30 }, cost = { id = "PistolAmmo", qty = 60 } },
			} },
		},
		{
			name = "Industrial",
			zone = "Industrial",
			checkpoint = "Checkpoint_Industrial",
			x = L.safehouse("Industrial").x,
			z = L.safehouse("Industrial").z,
			radius = 40,
			trader = { name = "Foreman", offers = {
				{ give = { id = "Shells", qty = 16 }, cost = { id = "RifleAmmo", qty = 40 } },
				{ give = { id = "Medkit", qty = 1 }, cost = { id = "Bandage", qty = 3 } },
			} },
		},
		{
			name = "Wastes",
			zone = "Wastes",
			checkpoint = "Checkpoint_Wastes",
			x = L.safehouse("Wastes").x,
			z = L.safehouse("Wastes").z,
			radius = 40,
			trader = { name = "Scavenger", offers = {
				{ give = { id = "Medkit", qty = 1 }, cost = { id = "Shells", qty = 16 } },
				{ give = { id = "SniperAmmo", qty = 10 }, cost = { id = "RifleAmmo", qty = 50 } },
			} },
		},
		{
			name = "DeadZone",
			zone = "DeadZone",
			checkpoint = "Checkpoint_DeadZone",
			x = L.safehouse("DeadZone").x,
			z = L.safehouse("DeadZone").z,
			radius = 40,
			trader = nil, -- the last safehouse is stash only
		},
	},
} :: any
