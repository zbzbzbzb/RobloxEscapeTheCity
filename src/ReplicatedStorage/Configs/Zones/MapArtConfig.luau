--!strict
-- Look of the map, per zone. Read by ServerScriptService/Systems/MapBuilder via Shared/MapArtRules.
-- Only built-in Enum.Material values and plain RGB triples; no textures, no asset ids.
-- Every surface is { material = Enum.Material.X, color = { r, g, b } } (0-255). buildingWall is a list of
-- variants (material + base colour); MapBuilder picks one per building with a fixed seed and nudges the
-- brightness by +/- colorJitter (0-1 fraction). To keep SmoothPlastic on purpose, list it here and set
-- allowSmoothPlastic = true for that entry.
local M = Enum.Material

return {
	seed = 20240601, -- same seed => same map every time
	variationSeed = 20240601, -- alias of seed
	allowSmoothPlastic = {}, -- zone/surface names allowed to stay SmoothPlastic on purpose (none)
	zones = {
		Downtown = {
			ground = { material = M.Concrete, color = { 150, 150, 158 } },
			road = { material = M.Asphalt, color = { 48, 48, 54 } },
			pavement = { material = M.Concrete, color = { 175, 175, 180 } },
			buildingWall = {
				colorJitter = 0.12,
				variants = {
					{ material = M.Concrete, color = { 150, 150, 156 } },
					{ material = M.Brick, color = { 150, 80, 65 } },
					{ material = M.Concrete, color = { 110, 118, 130 } },
					{ material = M.Brick, color = { 120, 90, 78 } },
				},
			},
			roof = { material = M.Slate, color = { 70, 72, 78 } },
		},
		Suburbs = {
			ground = { material = M.Grass, color = { 95, 140, 70 } },
			road = { material = M.Asphalt, color = { 62, 62, 66 } },
			pavement = { material = M.Pavement, color = { 170, 168, 160 } },
			buildingWall = {
				colorJitter = 0.15,
				variants = {
					{ material = M.Brick, color = { 160, 95, 72 } },
					{ material = M.WoodPlanks, color = { 175, 140, 100 } },
					{ material = M.Wood, color = { 205, 190, 160 } },
					{ material = M.Brick, color = { 185, 160, 130 } },
				},
			},
			roof = { material = M.Slate, color = { 95, 60, 52 } },
		},
		Industrial = {
			ground = { material = M.Concrete, color = { 105, 105, 108 } },
			road = { material = M.Asphalt, color = { 40, 40, 44 } },
			pavement = { material = M.Concrete, color = { 130, 130, 130 } },
			buildingWall = {
				colorJitter = 0.1,
				variants = {
					{ material = M.CorrodedMetal, color = { 150, 85, 55 } },
					{ material = M.Concrete, color = { 120, 120, 120 } },
					{ material = M.Metal, color = { 110, 115, 120 } },
					{ material = M.CorrodedMetal, color = { 125, 100, 80 } },
				},
			},
			roof = { material = M.DiamondPlate, color = { 85, 88, 92 } },
		},
		Wastes = {
			ground = { material = M.Ground, color = { 105, 85, 60 } },
			road = { material = M.Mud, color = { 80, 62, 44 } },
			pavement = { material = M.Rock, color = { 110, 100, 90 } },
			buildingWall = {
				colorJitter = 0.15,
				variants = {
					{ material = M.Rock, color = { 105, 98, 88 } },
					{ material = M.WoodPlanks, color = { 110, 85, 60 } },
					{ material = M.Mud, color = { 90, 72, 52 } },
				},
			},
			roof = { material = M.Wood, color = { 80, 62, 45 } },
		},
		DeadZone = {
			ground = { material = M.CrackedLava, color = { 45, 38, 38 } },
			road = { material = M.Basalt, color = { 30, 30, 34 } },
			pavement = { material = M.Slate, color = { 55, 52, 55 } },
			buildingWall = {
				colorJitter = 0.08,
				variants = {
					{ material = M.Basalt, color = { 40, 40, 45 } },
					{ material = M.Slate, color = { 58, 52, 56 } },
					{ material = M.CrackedLava, color = { 55, 40, 38 } },
				},
			},
			roof = { material = M.Basalt, color = { 28, 28, 32 } },
		},
	},
	outerWall = { material = M.Concrete, color = { 85, 85, 92 } },
}
