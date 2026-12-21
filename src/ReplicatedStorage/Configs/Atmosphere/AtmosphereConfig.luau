--!strict
-- ALL audio asset ids and atmosphere tuning live here (nothing else in the repo holds a sound id).
-- Every id is a PLACEHOLDER (rbxassetid://0 is silent): TODO[HUMAN] upload/choose real audio and paste the ids.
-- Code skips placeholder ids, so the game runs silent but error-free until then.
-- Colours are {r,g,b} 0-255 arrays so the pure rules stay Roblox-free.
local P = "rbxassetid://0"
type RGB = { number }

local Config = {
	PLACEHOLDER = P,

	-- Music per zone. day/night tracks; `volume` 0-1. Crossfade length in seconds.
	MUSIC_FADE_SECONDS = 4,
	MUSIC = {
		Downtown = { day = P, night = P, volume = 0.35 },
		Suburbs = { day = P, night = P, volume = 0.4 },
		Industrial = { day = P, night = P, volume = 0.45 },
		Wastes = { day = P, night = P, volume = 0.5 },
		DeadZone = { day = P, night = P, volume = 0.6 },
		Gate = { day = P, night = P, volume = 0.6 },
	} :: { [string]: { day: string, night: string, volume: number } },

	-- Looping ambience (a bed under the music). "city" = traffic/birds/distant voices, "wind" = empty land.
	AMBIENCE_FADE_SECONDS = 3,
	AMBIENCE = {
		cityDay = { id = P, volume = 0.5 },
		nightBed = { id = P, volume = 0.45 },
		windWastes = { id = P, volume = 0.5 },
		deadHum = { id = P, volume = 0.55 },
	} :: { [string]: { id: string, volume: number } },

	-- Random distant howls: only at night, or all the time in the zones listed in ALWAYS_HOWL.
	HOWL_IDS = { P, P, P } :: { string },
	HOWL_VOLUME = 0.6,
	HOWL_MIN_SECONDS = 25,
	HOWL_MAX_SECONDS = 70,
	HOWL_DISTANCE = 60, -- studs from the camera the howl is placed at
	ALWAYS_HOWL = { Wastes = true, DeadZone = true } :: { [string]: boolean },

	-- Per-zone fog/colour. fogColor replaces the day/night fog colour with weight fogWeight (0-1);
	-- fogScale multiplies FogStart/FogEnd (smaller = thicker). tint/saturation/brightness/contrast go to a client ColorCorrectionEffect.
	-- ambientTint multiplies Ambient/OutdoorAmbient; hazeAdd/densityAdd add to Atmosphere.Haze/Density; atmoColor (weight atmoWeight)
	-- tints Atmosphere.Color; bloomScale/sunRaysScale scale Bloom/SunRays intensity. Phase looks live in DayNightConfig.PHASE_FX.
	-- phases = per-zone day/dusk/night overrides of the fields above (dawn uses dusk). Night overrides must keep fogScale*NIGHT FogEnd >= MIN_FOG_END.
	ZONES = {
		Downtown = { fogColor = { 192, 205, 220 }, fogWeight = 0, fogScale = 1, tint = { 255, 255, 255 }, saturation = 0, brightness = 0,
			ambientTint = { 255, 255, 255 }, hazeAdd = 0, densityAdd = 0, contrast = 0, bloomScale = 1, sunRaysScale = 1, atmoColor = { 199, 214, 230 }, atmoWeight = 0,
			phases = { day = {}, dusk = { hazeAdd = 0.3 }, night = { fogScale = 1, ambientTint = { 255, 255, 255 } } } },
		-- Quiet and misty: grey, soft, thick low haze, muted glow.
		Suburbs = { fogColor = { 185, 190, 195 }, fogWeight = 0.45, fogScale = 0.8, tint = { 245, 248, 250 }, saturation = -0.08, brightness = 0,
			ambientTint = { 235, 240, 245 }, hazeAdd = 1.2, densityAdd = 0.12, contrast = -0.03, bloomScale = 0.7, sunRaysScale = 0.5, atmoColor = { 185, 192, 200 }, atmoWeight = 0.5,
			phases = { day = { hazeAdd = 1.0 }, dusk = { hazeAdd = 1.6, fogScale = 0.7, atmoColor = { 190, 175, 185 } }, night = { hazeAdd = 1.8, densityAdd = 0.15, fogScale = 0.75, fogColor = { 60, 70, 90 }, atmoColor = { 70, 80, 105 }, ambientTint = { 230, 240, 255 } } } },
		-- Hazy and orange: smog, warm light, strong glow.
		Industrial = { fogColor = { 175, 125, 75 }, fogWeight = 0.55, fogScale = 0.7, tint = { 255, 225, 185 }, saturation = -0.12, brightness = -0.02,
			ambientTint = { 255, 225, 190 }, hazeAdd = 2.2, densityAdd = 0.2, contrast = 0.02, bloomScale = 1.2, sunRaysScale = 1.2, atmoColor = { 200, 130, 70 }, atmoWeight = 0.6,
			phases = { day = { hazeAdd = 2.0 }, dusk = { hazeAdd = 2.8, atmoColor = { 220, 120, 60 }, bloomScale = 1.4 }, night = { hazeAdd = 2.4, fogScale = 0.7, fogColor = { 90, 55, 30 }, atmoColor = { 110, 65, 35 }, ambientTint = { 255, 215, 175 }, bloomScale = 1.5 } } },
		-- Cold: blue-grey, drained colour, dry air.
		Wastes = { fogColor = { 105, 125, 150 }, fogWeight = 0.6, fogScale = 0.55, tint = { 205, 225, 255 }, saturation = -0.25, brightness = -0.04,
			ambientTint = { 200, 220, 255 }, hazeAdd = 0.8, densityAdd = 0.08, contrast = 0.05, bloomScale = 0.6, sunRaysScale = 0.6, atmoColor = { 120, 140, 170 }, atmoWeight = 0.6,
			phases = { day = { hazeAdd = 0.6 }, dusk = { atmoColor = { 120, 130, 165 }, hazeAdd = 1.0 }, night = { fogScale = 0.6, fogColor = { 45, 60, 85 }, atmoColor = { 60, 75, 110 }, ambientTint = { 190, 215, 255 }, saturation = -0.3 } } },
		-- Dark and red: thick red fog, dim light, harsh contrast.
		DeadZone = { fogColor = { 150, 20, 15 }, fogWeight = 0.9, fogScale = 0.4, tint = { 255, 150, 140 }, saturation = -0.1, brightness = -0.08,
			ambientTint = { 255, 140, 130 }, hazeAdd = 1.0, densityAdd = 0.2, contrast = 0.12, bloomScale = 1.4, sunRaysScale = 0.3, atmoColor = { 140, 25, 20 }, atmoWeight = 0.8,
			phases = { day = { fogScale = 0.45 }, dusk = { fogColor = { 120, 20, 15 }, atmoColor = { 120, 25, 20 } }, night = { fogScale = 0.5, fogColor = { 80, 12, 10 }, atmoColor = { 90, 18, 15 }, ambientTint = { 255, 150, 140 }, hazeAdd = 1.2, brightness = -0.05 } } },
		Gate = { fogColor = { 120, 40, 30 }, fogWeight = 0.7, fogScale = 0.5, tint = { 255, 200, 190 }, saturation = -0.1, brightness = -0.05,
			ambientTint = { 255, 190, 180 }, hazeAdd = 1.0, densityAdd = 0.15, contrast = 0.08, bloomScale = 1.2, sunRaysScale = 0.5, atmoColor = { 130, 45, 35 }, atmoWeight = 0.6,
			phases = { day = {}, dusk = { hazeAdd = 1.2 }, night = { fogScale = 0.55, fogColor = { 80, 28, 22 }, ambientTint = { 255, 195, 185 } } } },
	} :: { [string]: { fogColor: RGB, fogWeight: number, fogScale: number, tint: RGB, saturation: number, brightness: number,
		ambientTint: RGB, hazeAdd: number, densityAdd: number, contrast: number, bloomScale: number, sunRaysScale: number, atmoColor: RGB, atmoWeight: number, phases: { [string]: { [string]: any } }? } },
	ZONE_BLEND_SECONDS = 3,
	NIGHT_ZONE_COLOR_DIM = 0.55, -- zone fog/atmosphere colour is scaled to this at full night (1 = no dimming)
	BLEND_SETTLED_EPSILON = 0.05, -- the controller stops writing properties once the blend is this close to its target

	-- Monster sounds. idle/aggro/attack/hurt/death are one-shots; loop is the looping 3D growl attached when spawned;
	-- warn is a stinger the CLIENT plays once when it comes within warnRadius studs.
	MONSTER_LOOP_MAX_DISTANCE = 90,
	WARN_COOLDOWN = 12, -- seconds before the same monster may warn again
	WARN_VOLUME = 0.8,
	MONSTERS = {
		Downtown_Shambler = { idle = "rbxassetid://0", aggro = "rbxassetid://0", attack = "rbxassetid://0", hurt = "rbxassetid://0", death = "rbxassetid://0", loop = "rbxassetid://0", warn = "rbxassetid://0", warnRadius = 40 },
		Suburbs_Runner = { idle = "rbxassetid://0", aggro = "rbxassetid://0", attack = "rbxassetid://0", hurt = "rbxassetid://0", death = "rbxassetid://0", loop = "rbxassetid://0", warn = "rbxassetid://0", warnRadius = 60 },
		Suburbs_Crawler = { idle = "rbxassetid://0", aggro = "rbxassetid://0", attack = "rbxassetid://0", hurt = "rbxassetid://0", death = "rbxassetid://0", loop = "rbxassetid://0", warn = "rbxassetid://0", warnRadius = 25 },
		Industrial_Brute = { idle = "rbxassetid://0", aggro = "rbxassetid://0", attack = "rbxassetid://0", hurt = "rbxassetid://0", death = "rbxassetid://0", loop = "rbxassetid://0", warn = "rbxassetid://0", warnRadius = 60 },
		Industrial_Spitter = { idle = "rbxassetid://0", aggro = "rbxassetid://0", attack = "rbxassetid://0", hurt = "rbxassetid://0", death = "rbxassetid://0", loop = "rbxassetid://0", warn = "rbxassetid://0", warnRadius = 70 },
		Wastes_Ghoul = { idle = "rbxassetid://0", aggro = "rbxassetid://0", attack = "rbxassetid://0", hurt = "rbxassetid://0", death = "rbxassetid://0", loop = "rbxassetid://0", warn = "rbxassetid://0", warnRadius = 60 },
		Wastes_Stalker = { idle = "rbxassetid://0", aggro = "rbxassetid://0", attack = "rbxassetid://0", hurt = "rbxassetid://0", death = "rbxassetid://0", loop = "rbxassetid://0", warn = "rbxassetid://0", warnRadius = 50 },
		Wastes_Howler = { idle = "rbxassetid://0", aggro = "rbxassetid://0", attack = "rbxassetid://0", hurt = "rbxassetid://0", death = "rbxassetid://0", loop = "rbxassetid://0", warn = "rbxassetid://0", warnRadius = 90 },
		Wastes_MutantHound = { idle = "rbxassetid://0", aggro = "rbxassetid://0", attack = "rbxassetid://0", hurt = "rbxassetid://0", death = "rbxassetid://0", loop = "rbxassetid://0", warn = "rbxassetid://0", warnRadius = 80 },
		Wastes_Wraith = { idle = "rbxassetid://0", aggro = "rbxassetid://0", attack = "rbxassetid://0", hurt = "rbxassetid://0", death = "rbxassetid://0", loop = "rbxassetid://0", warn = "rbxassetid://0", warnRadius = 60 },
		DeadZone_Juggernaut = { idle = "rbxassetid://0", aggro = "rbxassetid://0", attack = "rbxassetid://0", hurt = "rbxassetid://0", death = "rbxassetid://0", loop = "rbxassetid://0", warn = "rbxassetid://0", warnRadius = 90 },
		DeadZone_Wraith = { idle = "rbxassetid://0", aggro = "rbxassetid://0", attack = "rbxassetid://0", hurt = "rbxassetid://0", death = "rbxassetid://0", loop = "rbxassetid://0", warn = "rbxassetid://0", warnRadius = 70 },
		DeadZone_HiveMother = { idle = "rbxassetid://0", aggro = "rbxassetid://0", attack = "rbxassetid://0", hurt = "rbxassetid://0", death = "rbxassetid://0", loop = "rbxassetid://0", warn = "rbxassetid://0", warnRadius = 110 },
		DeadZone_Hiveling = { idle = "rbxassetid://0", aggro = "rbxassetid://0", attack = "rbxassetid://0", hurt = "rbxassetid://0", death = "rbxassetid://0", loop = "rbxassetid://0", warn = "rbxassetid://0", warnRadius = 40 },
	} :: { [string]: { [string]: any } },
	MONSTER_FALLBACK = { idle = P, aggro = P, attack = P, hurt = P, death = P, loop = P, warn = P, warnRadius = 50 },

	-- Vehicle engine loops (3D, attached on spawn; client sets pitch from speed).
	VEHICLE_LOOP_MAX_DISTANCE = 120,
	VEHICLES = {
		Bicycle = { engine = P, horn = P, crash = P, volume = 0.2, minPitch = 0.8, maxPitch = 1.3 },
		Motorbike = { engine = P, horn = P, crash = P, volume = 0.6, minPitch = 0.7, maxPitch = 1.8 },
		Car = { engine = P, horn = P, crash = P, volume = 0.6, minPitch = 0.6, maxPitch = 1.6 },
		ArmouredTruck = { engine = P, horn = P, crash = P, volume = 0.8, minPitch = 0.5, maxPitch = 1.3 },
	} :: { [string]: { engine: string, horn: string, crash: string, volume: number, minPitch: number, maxPitch: number } },

	-- Weapon sounds, keyed by weapon id. Every Configs/Weapons/<Name>Config uses its entry here.
	WEAPONS = {
		Bat = { fire = "rbxassetid://0", reload = "rbxassetid://0", hit = "rbxassetid://0" },
		Daybreaker = { fire = "rbxassetid://0", reload = "rbxassetid://0", hit = "rbxassetid://0" },
		Flamethrower = { fire = "rbxassetid://0", reload = "rbxassetid://0", hit = "rbxassetid://0" },
		GrenadeLauncher = { fire = "rbxassetid://0", reload = "rbxassetid://0", hit = "rbxassetid://0" },
		Knife = { fire = "rbxassetid://0", reload = "rbxassetid://0", hit = "rbxassetid://0" },
		LMG = { fire = "rbxassetid://0", reload = "rbxassetid://0", hit = "rbxassetid://0" },
		Minigun = { fire = "rbxassetid://0", reload = "rbxassetid://0", hit = "rbxassetid://0" },
		Pistol = { fire = "rbxassetid://0", reload = "rbxassetid://0", hit = "rbxassetid://0" },
		PlasmaCannon = { fire = "rbxassetid://0", reload = "rbxassetid://0", hit = "rbxassetid://0" },
		Railgun = { fire = "rbxassetid://0", reload = "rbxassetid://0", hit = "rbxassetid://0" },
		Revolver = { fire = "rbxassetid://0", reload = "rbxassetid://0", hit = "rbxassetid://0" },
		Rifle = { fire = "rbxassetid://0", reload = "rbxassetid://0", hit = "rbxassetid://0" },
		SMG = { fire = "rbxassetid://0", reload = "rbxassetid://0", hit = "rbxassetid://0" },
		Shotgun = { fire = "rbxassetid://0", reload = "rbxassetid://0", hit = "rbxassetid://0" },
		Sniper = { fire = "rbxassetid://0", reload = "rbxassetid://0", hit = "rbxassetid://0" },
		TeslaRifle = { fire = "rbxassetid://0", reload = "rbxassetid://0", hit = "rbxassetid://0" },
	} :: { [string]: { fire: string, reload: string, hit: string } },
}

return Config
