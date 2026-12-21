--!strict
-- ALL audio asset ids and atmosphere tuning live here (nothing else in the repo holds a sound id).
-- Every id is a PLACEHOLDER (rbxassetid://0 is silent): TODO[HUMAN] upload/choose real audio and paste the ids.
-- Code skips placeholder ids, so the game runs silent but error-free until then.
-- Colours are {r,g,b} 0-255 arrays so the pure rules stay Roblox-free.
local P = "rbxassetid://0"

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
	-- fogScale multiplies FogStart/FogEnd (smaller = thicker). tint/saturation/brightness go to a client ColorCorrectionEffect.
	ZONES = {
		Downtown = { fogColor = { 192, 205, 220 }, fogWeight = 0, fogScale = 1, tint = { 255, 255, 255 }, saturation = 0, brightness = 0 },
		Suburbs = { fogColor = { 190, 190, 175 }, fogWeight = 0.3, fogScale = 0.9, tint = { 255, 250, 240 }, saturation = -0.05, brightness = 0 },
		Industrial = { fogColor = { 150, 150, 140 }, fogWeight = 0.5, fogScale = 0.75, tint = { 235, 235, 225 }, saturation = -0.15, brightness = -0.02 },
		Wastes = { fogColor = { 90, 110, 90 }, fogWeight = 0.6, fogScale = 0.55, tint = { 225, 235, 220 }, saturation = -0.2, brightness = -0.04 },
		DeadZone = { fogColor = { 150, 20, 15 }, fogWeight = 0.9, fogScale = 0.35, tint = { 255, 170, 160 }, saturation = -0.1, brightness = -0.1 },
		Gate = { fogColor = { 120, 40, 30 }, fogWeight = 0.7, fogScale = 0.5, tint = { 255, 200, 190 }, saturation = -0.1, brightness = -0.05 },
	} :: { [string]: { fogColor: { number }, fogWeight: number, fogScale: number, tint: { number }, saturation: number, brightness: number } },
	ZONE_BLEND_SECONDS = 3,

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
