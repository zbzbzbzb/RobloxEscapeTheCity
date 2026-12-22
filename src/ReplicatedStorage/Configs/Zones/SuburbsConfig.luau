--!strict
-- Concentric square ring: covers max(|x|,|z|) in [inner, outer) studs.
return {
	name = "Suburbs",
	order = 2,
	innerHalfSize = 150,
	outerHalfSize = 350,
	buildings = { count = 55, min = 50, max = 60 },
	-- Small houses set back behind a garden (setback is the garden depth, measured from the road edge).
	buildingStyle = { width = { 12, 18 }, depth = { 12, 16 }, height = { 7, 11 }, setback = 14, gap = 8, garden = true },
	sideStreets = {
		width = 16,
		streets = {
			{ axis = "x", at = -283, from = -350, to = -150 },
			{ axis = "x", at = -90, from = -350, to = -150 },
			{ axis = "x", at = 90, from = -350, to = -150 },
			{ axis = "x", at = 170, from = -350, to = -150 },
			{ axis = "x", at = -283, from = 150, to = 350 },
			{ axis = "x", at = -90, from = 150, to = 350 },
			{ axis = "x", at = 90, from = 150, to = 350 },
			{ axis = "x", at = 170, from = 150, to = 350 },
			{ axis = "z", at = -100, from = -350, to = -150 },
			{ axis = "z", at = 100, from = -350, to = -150 },
			{ axis = "z", at = -100, from = 150, to = 350 },
			{ axis = "z", at = 100, from = 150, to = 350 },
		},
	},
	color = Color3.fromRGB(120,180,110),
}
