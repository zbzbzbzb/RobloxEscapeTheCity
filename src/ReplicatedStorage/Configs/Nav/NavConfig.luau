--!strict
-- Data for the map-4 navigation helpers: markers, start kit and pickup hints. Plain data; logic lives in
-- Shared/NavRules, Shared/StartKitRules and Shared/HintRules (all pure).
local L = require(script.Parent.Parent.Parent.Shared.MapLayout)

local spawn = L.spawn()

return {
	GOAL = {
		KEY_ID = "PoliceKeycard", -- ZoneGatesConfig keycard id; the player attribute is Key_<id>
		FIND_KEYCARD = { kind = "FindKeycard", label = "Find the keycard" },
	},

	START = {
		PISTOL = "Pistol",
		-- Offsets from DowntownSpawn (studs). Tried in order; the first one clear of other start items wins.
		PISTOL_OFFSETS = { { x = 10, z = 6 }, { x = -10, z = 6 }, { x = 10, z = -10 }, { x = -10, z = -10 }, { x = 18, z = 0 }, { x = -18, z = 0 } },
		MAX_GRANTS_PER_PLAYER = 2, -- start pistols spawned per player per session (stops pistol farming)
		CAR_MAX_WALK = 60, -- the start car must be at most this far from DowntownSpawn
		CAR_OFFSETS = { { x = 30, z = -20 }, { x = -30, z = -20 }, { x = 0, z = -40 }, { x = 35, z = 25 } },
		MIN_GAP = 12, -- a new start item keeps this far from the tutorial pistol/bike and from existing cars
		TUTORIAL_PISTOL_COVER = 80, -- a live tutorial pistol this close to spawn covers a player on the FindWeapon step
		SPAWN = spawn,
	},

	HINTS = {
		MAX_SHOWN = 4, -- times the hint is shown per player per input type
		INPUT_TYPES = { "Keyboard", "Touch", "Gamepad" },
		TEXT = { Keyboard = "Press E to take", Touch = "Tap to take", Gamepad = "Press X to take" }, -- Gamepad = ButtonX
		RANGE = 12, -- studs: near loot
	},
}
