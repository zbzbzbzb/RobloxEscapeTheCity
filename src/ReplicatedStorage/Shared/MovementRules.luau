--!strict
-- Pure movement rules: speed per mode, mode transitions and stamina. No Roblox globals.
local Config = require(script.Parent.Parent.Configs.Movement.MovementConfig)
local HealthConfig = require(script.Parent.Parent.Configs.Health.HealthConfig)

local MovementRules = {}

export type Mode = "Walk" | "Sprint" | "Crouch"

function MovementRules.speedFor(mode: Mode, downed: boolean): number
	if downed then
		return HealthConfig.DOWNED.DOWNED_WALK_SPEED
	end
	if mode == "Crouch" then
		return Config.CROUCH_SPEED
	elseif mode == "Sprint" then
		return Config.SPRINT_SPEED
	end
	return Config.WALK_SPEED
end

-- Crouch wins over sprint (pressing crouch cancels sprint). Sprint needs movement and stamina:
-- STAMINA_MIN_TO_SPRINT to start, any stamina > 0 to keep going.
function MovementRules.nextMode(current: Mode, wantSprint: boolean, wantCrouch: boolean, stamina: number, moving: boolean): Mode
	if wantCrouch then
		return "Crouch"
	end
	if wantSprint and moving then
		local needed = if current == "Sprint" then 0 else Config.STAMINA_MIN_TO_SPRINT
		if stamina > 0 and stamina >= needed then
			return "Sprint"
		end
	end
	return "Walk"
end

-- sinceSprint: seconds since sprinting last happened (regen waits STAMINA_REGEN_DELAY).
function MovementRules.tickStamina(stamina: number, mode: Mode, moving: boolean, dt: number, sinceSprint: number): number
	local s = stamina
	if mode == "Sprint" and moving then
		s -= Config.STAMINA_DRAIN_PER_SEC * dt
	elseif sinceSprint >= Config.STAMINA_REGEN_DELAY then
		s += Config.STAMINA_REGEN_PER_SEC * dt
	end
	return math.clamp(s, 0, Config.STAMINA_MAX)
end

return MovementRules
