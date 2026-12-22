--!strict
-- Tutorial and control-tooltip data. Plain data, no behaviour. Logic lives in Shared/TutorialRules (pure).
-- `binds` lists the Enum.KeyCode / Enum.UserInputType names the existing controllers really bind
-- (WeaponController, HealthHud, InventoryHud, BikeController); tests/Tutorial.spec checks them.
local L = require(script.Parent.Parent.Parent.Shared.MapLayout)
local Vehicles = require(script.Parent.Parent.Vehicles.VehicleSpawnConfig)

return {
	STEPS = {
		{
			id = "FindWeapon",
			title = "Find a weapon",
			hint = "Search the crates and shelves around Downtown and pick up a weapon.",
			marker = { x = L.coord("Downtown", 1, 0.33), z = L.coord("Downtown", 1, 0.37) }, -- just beside DowntownSpawn (MapLayout.spawn)
		},
		{
			id = "SurviveNight",
			title = "Survive the night",
			hint = "Night falls soon and weak monsters come out. Stay alive until dawn.",
		},
		{
			id = "FindBike",
			title = "Find a bike",
			hint = "A bicycle is parked at the marked spot in Downtown. Sit on it to ride out.",
			marker = { x = Vehicles.ZONES.Downtown.slots[1].x, z = Vehicles.ZONES.Downtown.slots[1].z }, -- nearest Downtown bike slot (VehicleSpawnConfig); TutorialService spawns a bicycle here
		},
	},
	DONE_TITLE = "You are ready",
	DONE_HINT = "Push outwards to the Suburbs. Every ring is more dangerous.",
	POLL_SECONDS = 1, -- server check interval for pickups, phase and seat
	HINT_SECONDS = 8, -- how long the "done" banner stays
	SKIP_ALLOWED = true,

	TITLE = {
		GAME_NAME = "Escape the City",
		TAGLINE = "Fight your way out. Survive the night.",
		BUTTON_PLAY = "Play",
		BUTTON_TUTORIAL = "Tutorial",
		BUTTON_REPLAY = "Replay Tutorial",
		BUTTON_CONTROLS = "Controls",
		BUTTON_SKIP = "Skip tutorial",
		BUTTON_BACK = "Back",
	},

	SCHEMES = { "KeyboardMouse", "Touch", "Gamepad" },

	-- Order = display order. Every action has all three schemes.
	ACTIONS = {
		{ id = "Move", label = "Move" },
		{ id = "Look", label = "Look" },
		{ id = "Fire", label = "Fire" },
		{ id = "Reload", label = "Reload" },
		{ id = "EquipSlot", label = "Equip weapon" },
		{ id = "Bandage", label = "Use bandage" },
		{ id = "Medkit", label = "Use medkit" },
		{ id = "Inventory", label = "Open bag" },
		{ id = "Sprint", label = "Sprint" },
		{ id = "Crouch", label = "Crouch" },
		{ id = "Interact", label = "Pick up / open" },
		{ id = "DriveBike", label = "Ride bike" },
		{ id = "ExitVehicle", label = "Get off bike" },
	},

	TOOLTIPS = {
		Move = {
			KeyboardMouse = { text = "W A S D", binds = {} }, -- Roblox default controls
			Touch = { text = "Left thumbstick", binds = {} },
			Gamepad = { text = "Left stick", binds = {} },
		},
		Look = {
			KeyboardMouse = { text = "Mouse", binds = {} },
			Touch = { text = "Drag the right side of the screen", binds = {} },
			Gamepad = { text = "Right stick", binds = {} },
		},
		Fire = {
			KeyboardMouse = { text = "Left mouse button", binds = { "MouseButton1" } },
			Touch = { text = "Tap the screen", binds = { "Touch" } },
			Gamepad = { text = "Right trigger (R2)", binds = { "ButtonR2" } },
		},
		Reload = {
			KeyboardMouse = { text = "R", binds = { "R" } },
			Touch = { text = "Reload button", binds = { "ReloadWeapon" } },
			Gamepad = { text = "Left bumper (L1)", binds = { "ButtonL1" } },
		},
		EquipSlot = {
			KeyboardMouse = { text = "1 - 3 or click a slot", binds = { "One", "Two", "Three" } },
			Touch = { text = "Tap a hotbar slot", binds = {} },
			Gamepad = { text = "D-pad left / right", binds = { "DPadLeft", "DPadRight" } },
		},
		Bandage = {
			KeyboardMouse = { text = "4", binds = { "Four" } },
			Touch = { text = "Bandage button", binds = { "UseBandage" } },
			Gamepad = { text = "D-pad down", binds = { "DPadDown" } },
		},
		Medkit = {
			KeyboardMouse = { text = "5", binds = { "Five" } },
			Touch = { text = "Medkit button", binds = { "UseMedkit" } },
			Gamepad = { text = "D-pad up", binds = { "DPadUp" } },
		},
		Inventory = {
			KeyboardMouse = { text = "Tab", binds = { "Tab" } },
			Touch = { text = "Bag button", binds = {} },
			Gamepad = { text = "Y", binds = { "ButtonY" } },
		},
		Sprint = { -- MovementController: hold (ContextActionService "Sprint")
			KeyboardMouse = { text = "Hold Left Shift", binds = { "LeftShift" } },
			Touch = { text = "Sprint button (hold)", binds = { "Sprint" } },
			Gamepad = { text = "Hold left stick click (L3)", binds = { "ButtonL3" } },
		},
		Crouch = { -- MovementController: toggle (ContextActionService "Crouch")
			KeyboardMouse = { text = "C (toggle)", binds = { "C" } },
			Touch = { text = "Crouch button (toggle)", binds = { "Crouch" } },
			Gamepad = { text = "Right stick click (R3, toggle)", binds = { "ButtonR3" } },
		},
		Interact = {
			KeyboardMouse = { text = "E", binds = {} }, -- ProximityPrompt defaults
			Touch = { text = "Tap the prompt", binds = {} },
			Gamepad = { text = "X", binds = {} },
		},
		DriveBike = { -- VehicleSeat uses Roblox's default movement controls
			KeyboardMouse = { text = "W A S D", binds = {} },
			Touch = { text = "Left thumbstick", binds = {} },
			Gamepad = { text = "Left stick", binds = {} },
		},
		ExitVehicle = {
			KeyboardMouse = { text = "F", binds = { "F" } },
			Touch = { text = "Exit button", binds = {} },
			Gamepad = { text = "B", binds = { "ButtonB" } },
		},
	},
} :: any
