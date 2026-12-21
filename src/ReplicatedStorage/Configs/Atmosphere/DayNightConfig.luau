--!strict
-- Tunable day/night values. Colours are {r,g,b} 0-255 arrays so the maths stays Roblox-free.
export type RGB = { number }
export type LightingValues = {
	Ambient: RGB,
	OutdoorAmbient: RGB,
	Brightness: number,
	FogColor: RGB,
	FogStart: number,
	FogEnd: number,
}

local Config = {
	DAY_SECONDS = 300, -- full daylight
	NIGHT_SECONDS = 480, -- full night
	DUSK_SECONDS = 30, -- short transition day -> night
	DAWN_SECONDS = 30, -- short transition night -> day

	-- ClockTime (hours). Night runs past 24 and is wrapped with modulo 24 (19 -> 29 == 5).
	CLOCK = {
		day = { from = 7, to = 17 },
		dusk = { from = 17, to = 19 },
		night = { from = 19, to = 29 },
		dawn = { from = 5, to = 7 },
	},

	DAY_LIGHTING = {
		Ambient = { 120, 120, 120 },
		OutdoorAmbient = { 140, 140, 140 },
		Brightness = 2.5,
		FogColor = { 192, 205, 220 },
		FogStart = 400,
		FogEnd = 3000,
	} :: LightingValues,

	NIGHT_LIGHTING = {
		Ambient = { 15, 18, 35 },
		OutdoorAmbient = { 20, 24, 45 },
		Brightness = 0.4,
		FogColor = { 8, 10, 20 },
		FogStart = 20,
		FogEnd = 450,
	} :: LightingValues,

	DAY_DENSITY = 0.25, -- Atmosphere.Density
	NIGHT_DENSITY = 0.5,

	DANGER_ZONES_AT_NIGHT = { Downtown = true, Suburbs = true, Industrial = true } :: { [string]: boolean },
}

return Config
