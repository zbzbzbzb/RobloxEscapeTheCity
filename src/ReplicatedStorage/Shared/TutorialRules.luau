--!strict
-- Pure tutorial rules: step progress and control tooltips. No Roblox services, no clock; TutorialService feeds events in.
-- State is a plain table: { step = 1..#STEPS+1, nightStarted = boolean, done = boolean, skipped = boolean }.
-- Events: { kind = "weapon" } | { kind = "phase", phase = string } | { kind = "died" } | { kind = "bike" }.
local TutorialConfig = require("../Configs/Tutorial/TutorialConfig")

export type State = { step: number, nightStarted: boolean, done: boolean, skipped: boolean }

local TutorialRules = {}
TutorialRules.CONFIG = TutorialConfig

-- The event kind that completes each step.
local STEP_EVENT: { [string]: string } = { FindWeapon = "weapon", SurviveNight = "night", FindBike = "bike" }

local function cfg(config: any): any
	return config or TutorialConfig
end

function TutorialRules.newState(alreadyDone: any): State
	if alreadyDone == true then
		return { step = #TutorialConfig.STEPS + 1, nightStarted = false, done = true, skipped = false }
	end
	return { step = 1, nightStarted = false, done = false, skipped = false }
end

function TutorialRules.stepCount(config: any?): number
	return #cfg(config).STEPS
end

function TutorialRules.currentStep(state: State, config: any?): any?
	return cfg(config).STEPS[state.step]
end

-- Returns a NEW state; the input is never changed. Events for steps that are not current are ignored.
function TutorialRules.apply(state: State, event: any, config: any?): State
	local c = cfg(config)
	local s: State = { step = state.step, nightStarted = state.nightStarted, done = state.done, skipped = state.skipped }
	if s.done or type(event) ~= "table" then
		return s
	end
	local step = c.STEPS[s.step]
	if not step then
		s.done = true
		return s
	end
	local need = STEP_EVENT[step.id]
	local function advance()
		s.step += 1
		s.nightStarted = false
		if s.step > #c.STEPS then
			s.done = true
		end
	end
	if need == "weapon" and event.kind == "weapon" then
		advance()
	elseif need == "bike" and event.kind == "bike" then
		advance()
	elseif need == "night" then
		if event.kind == "phase" and event.phase == "night" then
			s.nightStarted = true
		elseif event.kind == "phase" and (event.phase == "dawn" or event.phase == "day") and s.nightStarted then
			advance() -- a night was lived through to the morning
		elseif event.kind == "died" then
			s.nightStarted = false -- dying during the night means you must try the next one
		end
	end
	return s
end

-- Skipping completes the tutorial at once (and is saved like completion).
function TutorialRules.skip(state: State): State
	return { step = state.step, nightStarted = false, done = true, skipped = true }
end

-- What the HUD shows: { visible, title, hint, index, total }.
function TutorialRules.view(state: State, config: any?): any
	local c = cfg(config)
	local step = c.STEPS[state.step]
	if state.done or not step then
		return { visible = false, title = c.DONE_TITLE, hint = c.DONE_HINT, index = #c.STEPS, total = #c.STEPS, done = true }
	end
	local hint = step.hint
	if step.id == "SurviveNight" and state.nightStarted then
		hint = "It is night. Stay alive until dawn."
	end
	return { visible = true, title = step.title, hint = hint, index = state.step, total = #c.STEPS, done = false }
end

-- Tooltip scheme from the device flags and the last input type name ("Keyboard", "MouseButton1", "Touch", "Gamepad1"...).
function TutorialRules.schemeFor(touchEnabled: boolean, keyboardEnabled: boolean, gamepadEnabled: boolean, lastInput: string?): string
	if lastInput == "Touch" then
		return "Touch"
	elseif type(lastInput) == "string" and lastInput:sub(1, 7) == "Gamepad" then
		return "Gamepad"
	elseif lastInput == "Keyboard" or lastInput == "MouseButton1" or lastInput == "MouseMovement" or lastInput == "MouseButton2" then
		return "KeyboardMouse"
	end
	if touchEnabled and not keyboardEnabled then
		return "Touch"
	elseif gamepadEnabled and not keyboardEnabled then
		return "Gamepad"
	end
	return "KeyboardMouse"
end

-- Text for one action on one scheme; unknown action or scheme gives nil.
function TutorialRules.tooltip(actionId: string, scheme: string, config: any?): string?
	local t = cfg(config).TOOLTIPS[actionId]
	local e = if t then t[scheme] else nil
	return if e then e.text else nil
end

-- All tooltips for a scheme in display order: { { id, label, text } }.
function TutorialRules.tooltipList(scheme: string, config: any?): { { id: string, label: string, text: string } }
	local c = cfg(config)
	local out = {}
	for _, a in c.ACTIONS do
		local text = TutorialRules.tooltip(a.id, scheme, c)
		if text then
			table.insert(out, { id = a.id, label = a.label, text = text })
		end
	end
	return out
end

-- Which tooltip actions are relevant to a step (the HUD highlights these first).
local STEP_ACTIONS: { [string]: { string } } = {
	FindWeapon = { "Move", "Look", "Interact", "EquipSlot" },
	SurviveNight = { "Fire", "Reload", "Bandage", "Medkit" },
	FindBike = { "Move", "Interact", "ExitVehicle" },
}
function TutorialRules.actionsForStep(state: State, config: any?): { string }
	local step = cfg(config).STEPS[state.step]
	return if step and STEP_ACTIONS[step.id] then STEP_ACTIONS[step.id] else {}
end

-- Spec-level API --------------------------------------------------------------------------------------------------
-- Events: { kind = "weaponPickedUp" } | { kind = "phaseChanged", phase = string } | { kind = "died" }
--         | { kind = "bikeSeated" } | { kind = "skip" }. Returns a NEW state.
local EVENT_ALIAS: { [string]: string } = { weaponPickedUp = "weapon", phaseChanged = "phase", bikeSeated = "bike" }
function TutorialRules.nextStep(state: State, event: any, config: any?): State
	if type(event) ~= "table" then
		return TutorialRules.apply(state, event, config)
	end
	if event.kind == "skip" then
		return TutorialRules.skip(state)
	end
	local kind = EVENT_ALIAS[event.kind] or event.kind
	return TutorialRules.apply(state, { kind = kind, phase = event.phase }, config)
end

function TutorialRules.isComplete(state: State): boolean
	return state.done == true
end

-- Maps a UserInputType name (UserInputService.LastInputType.Name) to a tooltip kind.
function TutorialRules.inputKind(lastInputType: string?): string
	return TutorialRules.schemeFor(false, true, false, lastInputType)
end

-- context (optional): { stepOnly = state } limits the list to the actions relevant to that step.
function TutorialRules.tooltipsFor(kind: string, context: any?, config: any?): { { id: string, label: string, text: string } }
	local all = TutorialRules.tooltipList(kind, config)
	if type(context) ~= "table" or not context.state then
		return all
	end
	local want = {}
	for _, id in TutorialRules.actionsForStep(context.state, config) do
		want[id] = true
	end
	local out = {}
	for _, t in all do
		if want[t.id] then
			table.insert(out, t)
		end
	end
	return out
end

-- saveData: a SaveRules profile (or nil for a new player). False once completed or skipped.
function TutorialRules.shouldShowTutorial(saveData: any): boolean
	return not (type(saveData) == "table" and saveData.tutorialDone == true)
end

return TutorialRules
