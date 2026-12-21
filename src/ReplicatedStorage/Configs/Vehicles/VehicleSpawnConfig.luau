--!strict
-- World vehicle spawning data only (no behaviour). Validated by Shared/VehicleSpawnRules.validate.
-- Coordinates are world x/z in studs and must lie inside the zone's square ring (max(|x|,|z|) between its inner and outer half size).
-- Kinds are the ids in BikeConfig (Bicycle, Motorbike) and CarConfig (Car, ArmouredTruck).
-- A locked vehicle gets RequiredKey = one of the zone's keyIds; the player needs the attribute Key_<id> (same pattern as SuperWeaponService).
-- The Gate has no entry on purpose: no vehicles spawn there.
local VehicleSpawnConfig = {
	MAX_VEHICLES_PER_SERVER = 24, -- bikes + cars + trucks together, counted live
	ABANDON_SECONDS = 120, -- empty this long AND no player within ABANDON_MIN_PLAYER_DIST: despawned
	ABANDON_MIN_PLAYER_DIST = 150, -- studs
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
			slots = { { x = -100, z = 120 }, { x = 150, z = -120 }, { x = -200, z = -150 }, { x = 60, z = 220 } },
			fuel = { amount = 30, spots = { { x = -60, z = 90 }, { x = 120, z = -60 } } },
		},
		Suburbs = {
			weights = { Bicycle = 30, Car = 60, Motorbike = 10 },
			lockedFraction = 0.3,
			keyIds = { "SuburbsHouseKey" },
			slots = { { x = -350, z = 400 }, { x = 450, z = -300 }, { x = -500, z = -450 }, { x = 200, z = 600 } },
			fuel = { amount = 35, spots = { { x = -400, z = 350 }, { x = 400, z = 450 }, { x = -450, z = -350 } } },
		},
		Industrial = {
			weights = { Car = 40, Motorbike = 25, ArmouredTruck = 35 },
			lockedFraction = 0.5,
			keyIds = { "FactoryGarageKey" },
			slots = { { x = -800, z = 850 }, { x = 900, z = -800 }, { x = -950, z = -300 }, { x = 300, z = 1000 } },
			fuel = { amount = 40, spots = { { x = -750, z = 800 }, { x = 850, z = 900 }, { x = -900, z = -700 } } },
		},
		Wastes = {
			weights = { Car = 20, Motorbike = 40, ArmouredTruck = 40 },
			lockedFraction = 0.7,
			keyIds = { "WastesDepotKey" },
			slots = { { x = -1250, z = 1300 }, { x = 1200, z = -1350 }, { x = -1300, z = -1200 }, { x = 500, z = 1400 } },
			fuel = { amount = 50, spots = { { x = -1200, z = 1250 }, { x = 1300, z = 1200 }, { x = -1350, z = -1150 } } },
		},
		DeadZone = {
			weights = { Motorbike = 40, ArmouredTruck = 60 },
			lockedFraction = 0.85,
			keyIds = { "DeadZoneBunkerKey" },
			slots = { { x = -1600, z = 1650 }, { x = 1650, z = -1600 }, { x = -1650, z = -1500 } },
			fuel = { amount = 60, spots = { { x = -1580, z = 1600 }, { x = 1600, z = 1650 } } },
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
				{ place = "Garage", x = -90, z = 140 },
				{ place = "House", x = 130, z = -100 },
				{ place = "Garage", x = -180, z = -170 },
			},
		},
		SuburbsHouseKey = {
			zone = "Suburbs",
			displayName = "Suburbs House Key",
			copies = 1,
			spots = {
				{ place = "House", x = -330, z = 380 },
				{ place = "House", x = 470, z = -280 },
				{ place = "Garage", x = -520, z = -430 },
				{ place = "House", x = 220, z = 580 },
			},
		},
		FactoryGarageKey = {
			zone = "Industrial",
			displayName = "Factory Garage Key",
			copies = 1,
			spots = {
				{ place = "Garage", x = -780, z = 870 },
				{ place = "Garage", x = 920, z = -780 },
				{ place = "House", x = -930, z = -320 },
			},
		},
		WastesDepotKey = {
			zone = "Wastes",
			displayName = "Wastes Depot Key",
			copies = 1,
			spots = {
				{ place = "Garage", x = -1230, z = 1320 },
				{ place = "House", x = 1180, z = -1330 },
				{ place = "House", x = -1280, z = -1220 },
			},
		},
		DeadZoneBunkerKey = {
			zone = "DeadZone",
			displayName = "Dead Zone Bunker Key",
			copies = 1,
			spots = {
				{ place = "Garage", x = -1620, z = 1630 },
				{ place = "House", x = 1630, z = -1620 },
				{ place = "Garage", x = -1640, z = -1520 },
			},
		},
	},

	-- Jerry can pickups (see ZONES[zone].fuel for amount and spots). Amount is in the same units as a tank (Car 100, Truck 160).
	FUEL_PICKUP = { id = "JerryCan", displayName = "Jerry Can", respawnSeconds = 300 },
}

return VehicleSpawnConfig
