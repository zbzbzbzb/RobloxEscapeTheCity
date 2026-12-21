--!strict
-- World vehicle spawning data only (no behaviour). Validated by Shared/VehicleSpawnRules.validate.
-- Coordinates are world x/z in studs and must lie inside the zone's square ring (max(|x|,|z|) between its inner and outer half size).
-- Kinds are the ids in BikeConfig (Bicycle, Motorbike) and CarConfig (Car, ArmouredTruck).
-- A locked vehicle gets RequiredKey = one of the zone's keyIds; the player needs the attribute Key_<id> (same pattern as SuperWeaponService).
-- The Gate has no entry on purpose: no vehicles spawn there.
local L = require(script.Parent.Parent.Parent.Shared.MapLayout)

local VehicleSpawnConfig = {
	MAX_VEHICLES_PER_SERVER = 24, -- bikes + cars + trucks together, counted live
	ABANDON_SECONDS = 120, -- empty this long AND no player within ABANDON_MIN_PLAYER_DIST: despawned
	ABANDON_MIN_PLAYER_DIST = 100, -- studs
	RESPAWN_CHECK_INTERVAL = 15, -- seconds between sweeps that despawn abandoned vehicles and refill free slots
	RESPAWN_DELAY = 30, -- seconds a freed slot stays empty before it can be refilled
	FUEL_START_FRACTION = { min = 0.25, max = 0.6 }, -- a freshly spawned vehicle's tank (fraction of tankSize)

	-- Rough value of each kind; the spec asserts the weighted average rises with every ring.
	KIND_TIER = { Bicycle = 1, Car = 2, Motorbike = 3, ArmouredTruck = 4 },

	-- Zone order = centre to edge.
	ZONE_ORDER = { "Downtown", "Suburbs", "Industrial", "Wastes", "DeadZone" },

	ZONES = {
		Downtown = {
			weights = { Bicycle = 70, Car = 30 },
			lockedFraction = 0.1,
			keyIds = { "DowntownGarageKey" },
			slots = { { x = L.coord("Downtown", -1, 0.33), z = L.coord("Downtown", 1, 0.4) }, { x = L.coord("Downtown", 1, 0.5), z = L.coord("Downtown", -1, 0.6) }, { x = L.coord("Downtown", -1, 0.67), z = L.coord("Downtown", -1, 0.5) }, { x = L.coord("Downtown", 1, 0.2), z = L.coord("Downtown", 1, 0.73) } },
			fuel = { amount = 30, spots = { { x = L.coord("Downtown", -1, 0.2), z = L.coord("Downtown", 1, 0.3) }, { x = L.coord("Downtown", 1, 0.4), z = L.coord("Downtown", -1, 0.2) } } },
		},
		Suburbs = {
			weights = { Bicycle = 30, Car = 60, Motorbike = 10 },
			lockedFraction = 0.3,
			keyIds = { "SuburbsHouseKey" },
			slots = { { x = L.coord("Suburbs", -1, 0.13), z = L.coord("Suburbs", 1, 0.25) }, { x = L.coord("Suburbs", 1, 0.38), z = L.coord("Suburbs", -1, 0.12) }, { x = L.coord("Suburbs", -1, 0.5), z = L.coord("Suburbs", -1, 0.38) }, { x = L.coord("Suburbs", 1, 0.63), z = L.coord("Suburbs", 1, 0.75) } },
			fuel = { amount = 35, spots = { { x = L.coord("Suburbs", -1, 0.25), z = L.coord("Suburbs", 1, 0.13) }, { x = L.coord("Suburbs", 1, 0.25), z = L.coord("Suburbs", 1, 0.38) }, { x = L.coord("Suburbs", -1, 0.38), z = L.coord("Suburbs", -1, 0.13) } } },
		},
		Industrial = {
			weights = { Car = 40, Motorbike = 25, ArmouredTruck = 35 },
			lockedFraction = 0.5,
			keyIds = { "FactoryGarageKey" },
			slots = { { x = L.coord("Industrial", -1, 0.25), z = L.coord("Industrial", 1, 0.38) }, { x = L.coord("Industrial", 1, 0.5), z = L.coord("Industrial", -1, 0.25) }, { x = L.coord("Industrial", -1, 0.63), z = L.coord("Industrial", -1, 0.44) }, { x = L.coord("Industrial", 1, 0.44), z = L.coord("Industrial", 1, 0.75) } },
			fuel = { amount = 40, spots = { { x = L.coord("Industrial", -1, 0.13), z = L.coord("Industrial", 1, 0.25) }, { x = L.coord("Industrial", 1, 0.38), z = L.coord("Industrial", 1, 0.62) }, { x = L.coord("Industrial", -1, 0.5), z = L.coord("Industrial", -1, 0.12) } } },
		},
		Wastes = {
			weights = { Car = 20, Motorbike = 40, ArmouredTruck = 40 },
			lockedFraction = 0.7,
			keyIds = { "WastesDepotKey" },
			slots = { { x = L.coord("Wastes", -1, 0.38), z = L.coord("Wastes", 1, 0.3) }, { x = L.coord("Wastes", 1, 0.25), z = L.coord("Wastes", -1, 0.63) }, { x = L.coord("Wastes", -1, 0.5), z = L.coord("Wastes", -1, 0.25) }, { x = L.coord("Wastes", 1, 0.46), z = L.coord("Wastes", 1, 0.75) } },
			fuel = { amount = 50, spots = { { x = L.coord("Wastes", -1, 0.25), z = L.coord("Wastes", 1, 0.38) }, { x = L.coord("Wastes", 1, 0.5), z = L.coord("Wastes", 1, 0.25) }, { x = L.coord("Wastes", -1, 0.63), z = L.coord("Wastes", -1, 0.13) } } },
		},
		DeadZone = {
			weights = { Motorbike = 40, ArmouredTruck = 60 },
			lockedFraction = 0.85,
			keyIds = { "DeadZoneBunkerKey" },
			slots = { { x = L.coord("DeadZone", -1, 0.33), z = L.coord("DeadZone", 1, 0.5) }, { x = L.coord("DeadZone", 1, 0.5), z = L.coord("DeadZone", -1, 0.33) }, { x = L.coord("DeadZone", -1, 0.5), z = L.coord("DeadZone", -1, 0.12) } },
			fuel = { amount = 60, spots = { { x = L.coord("DeadZone", -1, 0.27), z = L.coord("DeadZone", 1, 0.33) }, { x = L.coord("DeadZone", 1, 0.33), z = L.coord("DeadZone", 1, 0.5) } } },
		},
	},

	-- Key definitions. Attribute on the player = "Key_" .. id. `copies` of the `spots` are chosen at random per server start,
	-- so the hunt differs between servers. Spots are inside houses / garages (placeName is what MapBuilder-style blockouts are called).
	KEYS = {
		DowntownGarageKey = {
			zone = "Downtown",
			displayName = "Downtown Garage Key",
			copies = 1,
			spots = {
				{ place = "Garage", x = L.coord("Downtown", -1, 0.3), z = L.coord("Downtown", 1, 0.6) },
				{ place = "House", x = L.coord("Downtown", 1, 0.43), z = L.coord("Downtown", -1, 0.8) },
				{ place = "Garage", x = L.coord("Downtown", -1, 0.6), z = L.coord("Downtown", -1, 0.7) },
			},
		},
		SuburbsHouseKey = {
			zone = "Suburbs",
			displayName = "Suburbs House Key",
			copies = 1,
			spots = {
				{ place = "House", x = L.coord("Suburbs", -1, 0.12), z = L.coord("Suburbs", 1, 0.17) },
				{ place = "House", x = L.coord("Suburbs", 1, 0.43), z = L.coord("Suburbs", -1, 0.85) },
				{ place = "Garage", x = L.coord("Suburbs", -1, 0.55), z = L.coord("Suburbs", -1, 0.3) },
				{ place = "House", x = L.coord("Suburbs", 1, 0.69), z = L.coord("Suburbs", 1, 0.67) },
			},
		},
		FactoryGarageKey = {
			zone = "Industrial",
			displayName = "Factory Garage Key",
			copies = 1,
			spots = {
				{ place = "Garage", x = L.coord("Industrial", -1, 0.2), z = L.coord("Industrial", 1, 0.46) },
				{ place = "Garage", x = L.coord("Industrial", 1, 0.55), z = L.coord("Industrial", -1, 0.17) },
				{ place = "House", x = L.coord("Industrial", -1, 0.57), z = L.coord("Industrial", -1, 0.52) },
			},
		},
		WastesDepotKey = {
			zone = "Wastes",
			displayName = "Wastes Depot Key",
			copies = 1,
			spots = {
				{ place = "Garage", x = L.coord("Wastes", -1, 0.33), z = L.coord("Wastes", 1, 0.58) },
				{ place = "House", x = L.coord("Wastes", 1, 0.2), z = L.coord("Wastes", -1, 0.54) },
				{ place = "House", x = L.coord("Wastes", -1, 0.65), z = L.coord("Wastes", -1, 0.33) },
			},
		},
		DeadZoneBunkerKey = {
			zone = "DeadZone",
			displayName = "Dead Zone Bunker Key",
			copies = 1,
			spots = {
				{ place = "Garage", x = L.coord("DeadZone", -1, 0.4), z = L.coord("DeadZone", 1, 0.4) },
				{ place = "House", x = L.coord("DeadZone", 1, 0.4), z = L.coord("DeadZone", -1, 0.4) },
				{ place = "Garage", x = L.coord("DeadZone", -1, 0.47), z = L.coord("DeadZone", -1, 0.22) },
			},
		},
	},

	-- Jerry can pickups (see ZONES[zone].fuel for amount and spots). Amount is in the same units as a tank (Car 100, Truck 160).
	FUEL_PICKUP = { id = "JerryCan", displayName = "Jerry Can", respawnSeconds = 300 },
}

return VehicleSpawnConfig
