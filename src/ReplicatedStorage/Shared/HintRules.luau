--!strict
-- Pure pickup-hint rules. State per player: { shown = {Keyboard=n,...}, picked = {Keyboard=bool,...} }.
-- A hint for an input type stops after MAX_SHOWN showings or after the first pickup made with that input type.
local NavConfig = require("../Configs/Nav/NavConfig")

local H = NavConfig.HINTS

local HintRules = {}

function HintRules.newState(): any
	local s = { shown = {}, picked = {} }
	for _, t in H.INPUT_TYPES do
		s.shown[t] = 0
		s.picked[t] = false
	end
	return s
end

local function known(inputType: any): boolean
	return type(inputType) == "string" and H.TEXT[inputType] ~= nil
end

function HintRules.shouldShow(state: any, inputType: string): boolean
	if type(state) ~= "table" or not known(inputType) then
		return false
	end
	return state.picked[inputType] ~= true and (state.shown[inputType] or 0) < H.MAX_SHOWN
end

function HintRules.text(inputType: string): string?
	return H.TEXT[inputType]
end

-- Returns a NEW state with one more showing counted.
function HintRules.recordShown(state: any, inputType: string): any
	local s = HintRules.copy(state)
	if known(inputType) then
		s.shown[inputType] = (s.shown[inputType] or 0) + 1
	end
	return s
end

function HintRules.recordPickup(state: any, inputType: string): any
	local s = HintRules.copy(state)
	if known(inputType) then
		s.picked[inputType] = true
	end
	return s
end

function HintRules.copy(state: any): any
	local s = HintRules.newState()
	if type(state) == "table" then
		for _, t in H.INPUT_TYPES do
			s.shown[t] = (state.shown and state.shown[t]) or 0
			s.picked[t] = (state.picked and state.picked[t]) == true
		end
	end
	return s
end

return HintRules
