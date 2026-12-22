--!strict
-- Enterable buildings: room layouts as plain data. Every decision lives in Shared/InteriorPlan (which buildings) and
-- Shared/InteriorBuilder (the one builder that turns a template into parts); MapBuilder only instantiates the parts.
--
-- Local frame of a building: u runs along the road-facing wall (left to right as seen from the road), v runs from the
-- front wall (v = 0, the doorway) to the back wall. Layouts are fractions of the inside, so one template fits any size
-- from its minWidth x minDepth up. All sizes are studs; colours are { r, g, b }; materials are Enum.Material names.
return {
	ZONES = { "Downtown", "Suburbs" }, -- zones with enterable buildings (the rest of the city stays solid)
	FRACTION = 1 / 3, -- about this share of each zone's buildings is enterable

	FLOOR = 0.2, -- floor slab thickness (a step the humanoid walks over)
	WALL = 1, -- wall thickness (walls sit inside the building footprint)
	ROOM_HEIGHT = 10, -- floor to ceiling
	CEILING = 1, -- ceiling slab thickness; the block above it (if any) is solid
	MIN_BUILDING_HEIGHT = 12, -- an enterable building is raised to at least ROOM_HEIGHT + CEILING + 1

	-- Players need about 3 x 5, the biggest Downtown/Suburbs monster (Brute) is 3.5 x 7.5 (MonsterAiConfig.PATH_AGENT is radius 2, height 5).
	DOOR = { width = 6, height = 9 },
	INNER_DOOR = { width = 6, height = 9 },
	WINDOW = { width = 4, bottom = 3.5, top = 7.5, transparency = 0.55 },

	-- Dim warm lamp, one per room, tagged "StreetLight" so DayNightService switches it on at dusk and night only.
	LAMP = { brightness = 0.55, range = 13, color = { 255, 205, 140 } },

	-- Share of the enterable buildings of each type per zone (the police station and key buildings come first).
	MIX = {
		Downtown = { shop = 40, clinic = 20, garage = 25, house = 15 },
		Suburbs = { house = 55, garage = 20, shop = 15, clinic = 10 },
	},
	POLICE = { zone = "Downtown" }, -- exactly one police station, in this zone

	STYLE = {
		floor = { color = { 92, 84, 76 }, material = "WoodPlanks" },
		partition = { color = { 168, 160, 148 }, material = "Concrete" },
		ceiling = { color = { 120, 116, 110 }, material = "Concrete" },
		glass = { color = { 150, 190, 210 }, material = "Glass" },
		lamp = { color = { 255, 214, 160 }, material = "Neon" },
	},

	-- Furniture: footprint { w along the wall, d out from it }, parts as boxes in furniture space
	-- { a = along the wall (centre 0), b = out from the wall (0..d), y = height of the box centre, size = { along, up, out } }.
	-- surface = height of the top that loot or a key may rest on.
	FURNITURE = {
		Shelf = {
			footprint = { 4, 1.5 }, surface = 2.7,
			parts = {
				{ a = 0, b = 0.2, y = 3, size = { 4, 6, 0.4 }, color = { 110, 84, 58 }, material = "Wood" },
				{ a = 0, b = 0.75, y = 2.5, size = { 4, 0.4, 1.5 }, color = { 130, 100, 70 }, material = "Wood" },
				{ a = 0, b = 0.75, y = 5.8, size = { 4, 0.4, 1.5 }, color = { 130, 100, 70 }, material = "Wood" },
			},
		},
		MedShelf = {
			footprint = { 4, 1.5 }, surface = 2.7,
			parts = {
				{ a = 0, b = 0.2, y = 3, size = { 4, 6, 0.4 }, color = { 205, 214, 214 }, material = "SmoothPlastic" },
				{ a = 0, b = 0.75, y = 2.5, size = { 4, 0.4, 1.5 }, color = { 232, 236, 236 }, material = "SmoothPlastic" },
				{ a = 0, b = 0.75, y = 5.8, size = { 4, 0.4, 1.5 }, color = { 232, 236, 236 }, material = "SmoothPlastic" },
			},
		},
		Counter = {
			footprint = { 6, 2.5 }, surface = 3.5,
			parts = {
				{ a = 0, b = 1.25, y = 1.6, size = { 6, 3.2, 2.2 }, color = { 96, 70, 52 }, material = "Wood" },
				{ a = 0, b = 1.25, y = 3.35, size = { 6, 0.3, 2.5 }, color = { 190, 180, 165 }, material = "Marble" },
			},
		},
		Desk = {
			footprint = { 5, 2.5 }, surface = 3,
			parts = {
				{ a = 0, b = 1.25, y = 1.4, size = { 4.6, 2.8, 2.1 }, color = { 80, 84, 92 }, material = "Metal" },
				{ a = 0, b = 1.25, y = 2.9, size = { 5, 0.2, 2.5 }, color = { 60, 64, 72 }, material = "Metal" },
			},
		},
		Table = {
			footprint = { 4, 2.5 }, surface = 2.8,
			parts = {
				{ a = 0, b = 1.25, y = 1.3, size = { 2.6, 2.6, 1.6 }, color = { 112, 82, 58 }, material = "Wood" },
				{ a = 0, b = 1.25, y = 2.7, size = { 4, 0.2, 2.5 }, color = { 140, 104, 72 }, material = "Wood" },
			},
		},
		Workbench = {
			footprint = { 6, 2.5 }, surface = 3.05,
			parts = {
				{ a = -2.6, b = 1.25, y = 1.4, size = { 0.8, 2.8, 2.2 }, color = { 70, 74, 80 }, material = "Metal" },
				{ a = 2.6, b = 1.25, y = 1.4, size = { 0.8, 2.8, 2.2 }, color = { 70, 74, 80 }, material = "Metal" },
				{ a = 0, b = 1.25, y = 2.9, size = { 6, 0.3, 2.5 }, color = { 120, 96, 66 }, material = "WoodPlanks" },
			},
		},
		Bed = {
			footprint = { 6, 3 }, surface = 1.6,
			parts = {
				{ a = 0, b = 1.5, y = 0.6, size = { 6, 1.2, 3 }, color = { 90, 70, 56 }, material = "Wood" },
				{ a = 0, b = 1.5, y = 1.4, size = { 5.6, 0.4, 2.6 }, color = { 190, 196, 205 }, material = "Fabric" },
			},
		},
		Cot = {
			footprint = { 6, 3 }, surface = 1.85,
			parts = {
				{ a = 0, b = 1.5, y = 0.8, size = { 6, 1.6, 3 }, color = { 210, 214, 216 }, material = "Metal" },
				{ a = 0, b = 1.5, y = 1.7, size = { 5.6, 0.3, 2.6 }, color = { 226, 232, 236 }, material = "Fabric" },
			},
		},
		Couch = {
			footprint = { 6, 2.5 }, surface = 2.2,
			parts = {
				{ a = 0, b = 1.25, y = 1.1, size = { 6, 2.2, 2.5 }, color = { 92, 60, 60 }, material = "Fabric" },
				{ a = 0, b = 0.3, y = 2.4, size = { 6, 1.8, 0.6 }, color = { 80, 52, 52 }, material = "Fabric" },
			},
		},
		Locker = {
			footprint = { 3, 2 }, surface = 6.6,
			parts = {
				{ a = 0, b = 1, y = 3.3, size = { 3, 6.6, 2 }, color = { 70, 90, 110 }, material = "Metal" },
			},
		},
		Toolbox = {
			footprint = { 2.5, 1.8 }, surface = 2,
			parts = {
				{ a = 0, b = 0.9, y = 1, size = { 2.5, 2, 1.8 }, color = { 170, 50, 40 }, material = "Metal" },
			},
		},
		Bench = {
			footprint = { 6, 1.6 }, surface = 1.8,
			parts = {
				{ a = 0, b = 0.8, y = 0.9, size = { 6, 1.8, 1.6 }, color = { 100, 96, 90 }, material = "Wood" },
			},
		},
	},

	-- Themed loot placed on furniture and floor. A theme is rolled when a player searches the container (server side).
	-- Items reuse existing ids: Medkit/Bandage (HealthConfig), PistolAmmo/Shells (AmmoTypes), RepairKit (ScrapConfig, "tools").
	THEMES = {
		shop = { label = "Shop stock", rolls = { min = 1, max = 2 }, items = {
			{ category = "bandage", item = "Bandage", qty = { 1, 2 }, weight = 30 },
			{ category = "ammo", item = "PistolAmmo", qty = { 8, 16 }, weight = 30 },
			{ category = "ammo", item = "Shells", qty = { 3, 6 }, weight = 20 },
			{ category = "medkit", item = "Medkit", qty = { 1, 1 }, weight = 10 },
		} },
		house = { label = "Household stash", rolls = { min = 1, max = 2 }, items = {
			{ category = "bandage", item = "Bandage", qty = { 1, 2 }, weight = 40 },
			{ category = "ammo", item = "PistolAmmo", qty = { 6, 12 }, weight = 30 },
			{ category = "medkit", item = "Medkit", qty = { 1, 1 }, weight = 10 },
		} },
		medical = { label = "Medical supplies", rolls = { min = 2, max = 3 }, items = {
			{ category = "medkit", item = "Medkit", qty = { 1, 1 }, weight = 40 },
			{ category = "bandage", item = "Bandage", qty = { 2, 4 }, weight = 60 },
		} },
		tools = { label = "Garage tools", rolls = { min = 1, max = 2 }, items = {
			{ category = "part", item = "RepairKit", qty = { 1, 1 }, weight = 70 },
			{ category = "bandage", item = "Bandage", qty = { 1, 1 }, weight = 20 },
			{ category = "ammo", item = "Shells", qty = { 2, 4 }, weight = 10 },
		} },
		police = { label = "Police stores", rolls = { min = 2, max = 3 }, items = {
			{ category = "ammo", item = "PistolAmmo", qty = { 15, 30 }, weight = 40 },
			{ category = "ammo", item = "Shells", qty = { 6, 12 }, weight = 25 },
			{ category = "armour", item = "Armour", qty = { 15, 30 }, weight = 35 },
		} },
	},

	-- Which loot themes each building type may hold (the spec checks every template against this).
	TYPE_THEMES = {
		shop = { shop = true },
		house = { house = true },
		garage = { tools = true },
		clinic = { medical = true },
		police = { police = true },
	},

	-- Templates, best (largest) first per type: the first variant whose minWidth/minDepth (inside size) fits is used.
	-- rooms: fractions { u0, u1, v0, v1 }. partitions: axis "u" = a wall at u = at * width running front to back,
	-- axis "v" = a wall at v = at * depth running left to right; doors at a fraction of the wall's length.
	-- entrance: the front doorway is centred in the named room. windows: wall -> centres as fractions of that wall.
	-- furniture: { kind, room, wall = "back"|"front"|"left"|"right"|"centre", along = 0..1, loot = theme?, key = true? }.
	-- floorLoot: { room, fu, fv, theme }. A key = true piece is where the key (or the keycard) lies.
	TEMPLATES = {
		shop = {
			{
				id = "shop_two", minWidth = 15, minDepth = 10,
				rooms = { { id = "sales", u = { 0, 0.5 }, v = { 0, 1 } }, { id = "stock", u = { 0.5, 1 }, v = { 0, 1 } } },
				partitions = { { axis = "u", at = 0.5, doors = { { at = 0.35 } } } },
				entrance = { room = "sales" },
				windows = { left = { 0.5 }, back = { 0.25, 0.75 }, right = { 0.5 } },
				furniture = {
					{ kind = "Bench", room = "sales", wall = "left", along = 1 },
					{ kind = "Shelf", room = "sales", wall = "back", along = 1, loot = "shop" },
					{ kind = "Shelf", room = "stock", wall = "back", along = 0.5, loot = "shop" },
					{ kind = "Shelf", room = "stock", wall = "right", along = 0.3 },
				},
				floorLoot = { { room = "stock", fu = 0.4, fv = 0.55, theme = "shop" } },
			},
			{
				id = "shop_one", minWidth = 10, minDepth = 10,
				rooms = { { id = "sales", u = { 0, 1 }, v = { 0, 1 } } },
				partitions = {},
				entrance = { room = "sales" },
				windows = { left = { 0.5 }, back = { 0.5 }, right = { 0.5 } },
				furniture = {
					{ kind = "Counter", room = "sales", wall = "left", along = 1 },
					{ kind = "Shelf", room = "sales", wall = "right", along = 0.5, loot = "shop" },
					{ kind = "Shelf", room = "sales", wall = "back", along = 1, loot = "shop" },
				},
				floorLoot = {},
			},
		},
		house = {
			{
				id = "house_two", minWidth = 15, minDepth = 10,
				rooms = { { id = "living", u = { 0, 0.5 }, v = { 0, 1 } }, { id = "bedroom", u = { 0.5, 1 }, v = { 0, 1 } } },
				partitions = { { axis = "u", at = 0.5, doors = { { at = 0.35 } } } },
				entrance = { room = "living" },
				windows = { left = { 0.5 }, back = { 0.25, 0.75 }, right = { 0.5 } },
				furniture = {
					{ kind = "Couch", room = "living", wall = "left", along = 1 },
					{ kind = "Table", room = "living", wall = "back", along = 1, loot = "house", key = true },
					{ kind = "Bed", room = "bedroom", wall = "back", along = 1, loot = "house" },
				},
				floorLoot = {},
			},
			{
				id = "house_one", minWidth = 10, minDepth = 10,
				rooms = { { id = "main", u = { 0, 1 }, v = { 0, 1 } } },
				partitions = {},
				entrance = { room = "main" },
				windows = { left = { 0.5 }, back = { 0.5 }, right = { 0.5 } },
				furniture = {
					{ kind = "Bed", room = "main", wall = "left", along = 1 },
					{ kind = "Table", room = "main", wall = "back", along = 0.55, loot = "house", key = true },
					{ kind = "Couch", room = "main", wall = "right", along = 1 },
				},
				floorLoot = {},
			},
		},
		garage = {
			{
				id = "garage_two", minWidth = 15, minDepth = 10,
				rooms = { { id = "bay", u = { 0, 0.6 }, v = { 0, 1 } }, { id = "office", u = { 0.6, 1 }, v = { 0, 1 } } },
				partitions = { { axis = "u", at = 0.6, doors = { { at = 0.35 } } } },
				entrance = { room = "bay" },
				windows = { left = { 0.5 }, back = { 0.3 }, right = { 0.5 } },
				furniture = {
					{ kind = "Workbench", room = "bay", wall = "left", along = 1, loot = "tools" },
					{ kind = "Shelf", room = "bay", wall = "back", along = 1 },
					{ kind = "Desk", room = "office", wall = "back", along = 0.5, loot = "tools", key = true },
				},
				floorLoot = { { room = "bay", fu = 0.6, fv = 0.6, theme = "tools" } },
			},
			{
				id = "garage_one", minWidth = 10, minDepth = 10,
				rooms = { { id = "bay", u = { 0, 1 }, v = { 0, 1 } } },
				partitions = {},
				entrance = { room = "bay" },
				windows = { left = { 0.5 }, back = { 0.5 }, right = { 0.5 } },
				furniture = {
					{ kind = "Workbench", room = "bay", wall = "back", along = 0.5, loot = "tools", key = true },
					{ kind = "Shelf", room = "bay", wall = "left", along = 0.5 },
					{ kind = "Toolbox", room = "bay", wall = "right", along = 0.5, loot = "tools" },
				},
				floorLoot = {},
			},
		},
		clinic = {
			{
				id = "clinic_two", minWidth = 15, minDepth = 10,
				rooms = { { id = "waiting", u = { 0, 0.45 }, v = { 0, 1 } }, { id = "ward", u = { 0.45, 1 }, v = { 0, 1 } } },
				partitions = { { axis = "u", at = 0.45, doors = { { at = 0.35 } } } },
				entrance = { room = "waiting" },
				windows = { left = { 0.5 }, back = { 0.25, 0.75 }, right = { 0.5 } },
				furniture = {
					{ kind = "Bench", room = "waiting", wall = "left", along = 1 },
					{ kind = "MedShelf", room = "waiting", wall = "back", along = 1, loot = "medical" },
					{ kind = "Cot", room = "ward", wall = "right", along = 0.3 },
					{ kind = "MedShelf", room = "ward", wall = "back", along = 0.5, loot = "medical" },
				},
				floorLoot = {},
			},
			{
				id = "clinic_one", minWidth = 10, minDepth = 10,
				rooms = { { id = "ward", u = { 0, 1 }, v = { 0, 1 } } },
				partitions = {},
				entrance = { room = "ward" },
				windows = { left = { 0.5 }, back = { 0.5 }, right = { 0.5 } },
				furniture = {
					{ kind = "Cot", room = "ward", wall = "left", along = 1 },
					{ kind = "MedShelf", room = "ward", wall = "back", along = 1, loot = "medical" },
					{ kind = "MedShelf", room = "ward", wall = "right", along = 0.5, loot = "medical" },
				},
				floorLoot = {},
			},
		},
		police = {
			{
				id = "police_two", minWidth = 15, minDepth = 10,
				rooms = { { id = "lobby", u = { 0, 0.5 }, v = { 0, 1 } }, { id = "evidence", u = { 0.5, 1 }, v = { 0, 1 } } },
				partitions = { { axis = "u", at = 0.5, doors = { { at = 0.35 } } } },
				entrance = { room = "lobby" },
				windows = { left = { 0.5 }, back = { 0.25, 0.75 }, right = { 0.5 } },
				furniture = {
					{ kind = "Bench", room = "lobby", wall = "left", along = 1 },
					{ kind = "Shelf", room = "lobby", wall = "back", along = 1 },
					{ kind = "Locker", room = "evidence", wall = "back", along = 0, loot = "police", key = true },
					{ kind = "Locker", room = "evidence", wall = "back", along = 1, loot = "police" },
					{ kind = "Desk", room = "evidence", wall = "right", along = 0.4, loot = "police" },
				},
				floorLoot = {},
			},
			{
				id = "police_one", minWidth = 10, minDepth = 10,
				rooms = { { id = "lobby", u = { 0, 1 }, v = { 0, 1 } } },
				partitions = {},
				entrance = { room = "lobby" },
				windows = { left = { 0.5 }, back = { 0.5 }, right = { 0.5 } },
				furniture = {
					{ kind = "Counter", room = "lobby", wall = "left", along = 1 },
					{ kind = "Locker", room = "lobby", wall = "back", along = 0.5, loot = "police", key = true },
					{ kind = "Locker", room = "lobby", wall = "back", along = 1, loot = "police" },
				},
				floorLoot = {},
			},
		},
	},
}
