--!strict
-- Concentric square ring: covers max(|x|,|z|) in [inner, outer) studs.
return {
	name = "Wastes",
	order = 4,
	innerHalfSize = 550,
	outerHalfSize = 750,
	buildings = { count = 24, min = 18, max = 30 },
	buildingStyle = { width = { 16, 36 }, depth = { 16, 30 }, height = { 8, 28 }, setback = 10, gap = 24, garden = false },
	color = Color3.fromRGB(90,110,60),
}
