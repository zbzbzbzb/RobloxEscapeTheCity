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

	-- Dusk (and dawn, mirrored) base look, between DAY_LIGHTING and NIGHT_LIGHTING: low warm light.
	DUSK_LIGHTING = {
		Ambient = { 80, 70, 80 },
		OutdoorAmbient = { 95, 80, 90 },
		Brightness = 1.4,
		FogColor = { 150, 110, 100 },
		FogStart = 150,
		FogEnd = 1500,
	} :: LightingValues,

	NIGHT_LIGHTING = {
		Ambient = { 34, 38, 60 },
		OutdoorAmbient = { 40, 46, 70 },
		Brightness = 0.5,
		FogColor = { 8, 10, 20 },
		FogStart = 40,
		FogEnd = 500,
	} :: LightingValues,

	-- Lighting.ExposureCompensation per phase (night lifted a touch so it stays readable).
	EXPOSURE = { day = 0, dusk = 0.1, night = 0.3, dawn = 0.1 } :: { [string]: number },

	DAY_DENSITY = 0.25, -- Atmosphere.Density
	NIGHT_DENSITY = 0.5,

	-- Night is scary but never unplayable: these floors apply to every phase and every zone
	-- (monsters, loot and the road must stay readable). Checked by tests/Atmosphere.spec.luau.
	MIN_NIGHT_BRIGHTNESS = 0.3, -- Lighting.Brightness
	MIN_NIGHT_AMBIENT = 25, -- average of the Ambient and OutdoorAmbient channels (0-255)
	MIN_NIGHT_OUTDOOR_AMBIENT = 30, -- OutdoorAmbient channel average floor at night (0-255)
	MIN_FOG_END = 150, -- studs; FogEnd after the zone fog scale
	MIN_CC_BRIGHTNESS = -0.15, -- ColorCorrection.Brightness

	-- Allowed {min, max} for every value that reaches a Roblox property.
	RANGES = {
		Brightness = { 0, 5 },
		Channel = { 0, 255 },
		FogStart = { 0, 2000 },
		FogEnd = { 50, 5000 },
		Density = { 0, 1 },
		Offset = { 0, 1 },
		Glare = { 0, 10 },
		Haze = { 0, 10 },
		BloomIntensity = { 0, 2 },
		BloomSize = { 0, 56 },
		BloomThreshold = { 0, 4 },
		SunRaysIntensity = { 0, 1 },
		SunRaysSpread = { 0, 1 },
		Saturation = { -1, 1 },
		Contrast = { -1, 1 },
		CcBrightness = { -0.3, 0.3 },
		Exposure = { -1, 1 }, -- Lighting.ExposureCompensation
	} :: { [string]: { number } },

	-- Look of each phase (Atmosphere, Bloom, SunRays, ColorCorrection contrast). Zones add to it (AtmosphereConfig.ZONES).
	-- Night: no sun rays, a little more bloom so lamps and muzzle flashes glow; dusk/dawn are warm and hazy.
	PHASE_FX = {
		day = {
			contrast = 0.05,
			atmosphere = { offset = 0.1, haze = 1.0, glare = 0.2, color = { 199, 214, 230 }, decay = { 106, 112, 125 } },
			bloom = { intensity = 0.3, size = 24, threshold = 1.2 },
			sunRays = { intensity = 0.08, spread = 0.7 },
		},
		dusk = {
			contrast = 0.08,
			atmosphere = { offset = 0.25, haze = 1.8, glare = 0.6, color = { 230, 150, 110 }, decay = { 140, 80, 60 } },
			bloom = { intensity = 0.5, size = 28, threshold = 1.0 },
			sunRays = { intensity = 0.18, spread = 0.9 },
		},
		night = {
			contrast = 0.1,
			atmosphere = { offset = 0.1, haze = 0.8, glare = 0, color = { 30, 38, 70 }, decay = { 20, 22, 40 } },
			bloom = { intensity = 0.6, size = 22, threshold = 0.9 },
			sunRays = { intensity = 0, spread = 0.5 },
		},
		dawn = {
			contrast = 0.05,
			atmosphere = { offset = 0.2, haze = 1.5, glare = 0.4, color = { 220, 180, 170 }, decay = { 120, 100, 100 } },
			bloom = { intensity = 0.4, size = 26, threshold = 1.1 },
			sunRays = { intensity = 0.14, spread = 0.8 },
		},
	} :: { [string]: any },

	DANGER_ZONES_AT_NIGHT = { Downtown = true, Suburbs = true, Industrial = true } :: { [string]: boolean },
}

return Config
