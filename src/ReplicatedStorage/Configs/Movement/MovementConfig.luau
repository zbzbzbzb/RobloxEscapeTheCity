--!strict
-- Tunable walk, sprint, crouch and stamina values. Plain data, no behaviour.
local Config = {
	WALK_SPEED = 16,
	SPRINT_SPEED = 24,
	CROUCH_SPEED = 8,
	CROUCH_HIP_HEIGHT_MULT = 0.6, -- HipHeight multiplier while crouched (visual lowering)

	STAMINA_MAX = 100,
	STAMINA_DRAIN_PER_SEC = 20, -- while sprinting and moving
	STAMINA_REGEN_PER_SEC = 15,
	STAMINA_REGEN_DELAY = 1.5, -- seconds after sprinting stops before regen starts
	STAMINA_MIN_TO_SPRINT = 15, -- stamina needed to start a sprint
}

return Config
