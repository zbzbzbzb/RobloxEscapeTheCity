--!strict
-- Concentric square ring: covers max(|x|,|z|) in [inner, outer) studs.
return {
	name = "Downtown",
	order = 1,
	innerHalfSize = 0,
	outerHalfSize = 150,
	buildings = { count = 35, min = 30, max = 40 },
	-- Tall, close together: a row on both sides of every street, 1 stud behind the pavement.
	buildingStyle = { width = { 14, 22 }, depth = { 14, 18 }, height = { 30, 80 }, setback = 6, gap = 2, garden = false },
	-- Side streets: radials = offsets from the centre line (a street each side of both arterials); loops = square ring streets.
	sideStreets = {
		width = 16,
		streets = {
			{ axis = "x", at = -72, from = -138, to = 138 },
			{ axis = "x", at = 100, from = -138, to = 138 },
			{ axis = "z", at = 77, from = -138, to = 138 },
			{ axis = "z", at = -75, from = -78, to = 55 },
		},
	},
	color = Color3.fromRGB(200,200,210),
}
