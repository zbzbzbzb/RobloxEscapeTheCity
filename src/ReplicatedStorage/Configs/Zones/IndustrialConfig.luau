--!strict
-- Concentric square ring: covers max(|x|,|z|) in [inner, outer) studs.
return {
	name = "Industrial",
	order = 3,
	innerHalfSize = 350,
	outerHalfSize = 550,
	buildings = { count = 38, min = 30, max = 46 },
	buildingStyle = { width = { 24, 46 }, depth = { 20, 36 }, height = { 12, 36 }, setback = 8, gap = 14, garden = false },
	color = Color3.fromRGB(150,150,130),
}
