--!strict
-- Concentric square ring: covers max(|x|,|z|) in [inner, outer) studs.
return {
	name = "DeadZone",
	order = 5,
	innerHalfSize = 750,
	outerHalfSize = 900,
	buildings = { count = 19, min = 14, max = 24 },
	buildingStyle = { width = { 16, 32 }, depth = { 16, 28 }, height = { 8, 24 }, setback = 10, gap = 30, garden = false },
	color = Color3.fromRGB(120,50,50),
}
