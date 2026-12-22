--!strict
-- Sprint (hold) and crouch (toggle). All decisions come from Shared/MovementRules; this script only binds input,
-- applies the result to the Humanoid and draws a stamina bar.
-- Keys: sprint = hold LeftShift / ButtonL3 / touch "Sprint" button; crouch = toggle C / ButtonR3 / touch "Crouch" button.
-- Player attributes written: MovementMode ("Walk" | "Sprint" | "Crouch") and Stamina (number).
-- WalkSpeed is never touched while the player attribute Downed is true (HealthService owns it) or while seated.
local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage:WaitForChild("Configs"):WaitForChild("Movement"):WaitForChild("MovementConfig"))
local Rules = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("MovementRules"))

local SPRINT_ACTION = "Sprint"
local CROUCH_ACTION = "Crouch"
local CROUCH_CAMERA_OFFSET = Vector3.new(0, -1, 0)
local CAMERA_LERP = 12

local player = Players.LocalPlayer

local wantSprint = false
local crouchToggled = false
local mode: Rules.Mode = "Walk"
local stamina: number = Config.STAMINA_MAX
local sinceSprint: number = math.huge
local baseHipHeight: number? = nil
local lastHumanoid: Humanoid? = nil

-- Stamina bar (only visible while not full)
local gui = Instance.new("ScreenGui")
gui.Name = "StaminaBar"
gui.ResetOnSpawn = false
gui.Parent = player:WaitForChild("PlayerGui")

local back = Instance.new("Frame")
back.AnchorPoint = Vector2.new(0.5, 1)
back.Position = UDim2.new(0.5, 0, 1, -90)
back.Size = UDim2.fromOffset(160, 8)
back.BackgroundColor3 = Color3.fromRGB(20, 20, 20)
back.BackgroundTransparency = 0.4
back.BorderSizePixel = 0
back.Visible = false
back.Parent = gui

local fill = Instance.new("Frame")
fill.Size = UDim2.fromScale(1, 1)
fill.BackgroundColor3 = Color3.fromRGB(240, 200, 60)
fill.BorderSizePixel = 0
fill.Parent = back

local function setMode(newMode: Rules.Mode)
	mode = newMode
	player:SetAttribute("MovementMode", newMode)
end

local function setStamina(value: number)
	stamina = value
	player:SetAttribute("Stamina", value)
	fill.Size = UDim2.fromScale(value / Config.STAMINA_MAX, 1)
	fill.BackgroundColor3 = if value < Config.STAMINA_MIN_TO_SPRINT then Color3.fromRGB(220, 70, 50) else Color3.fromRGB(240, 200, 60)
	back.Visible = value < Config.STAMINA_MAX
end

local function onSprint(_name: string, state: Enum.UserInputState, _input: InputObject)
	if state == Enum.UserInputState.Begin then
		wantSprint = true
	elseif state == Enum.UserInputState.End or state == Enum.UserInputState.Cancel then
		wantSprint = false
	end
	return Enum.ContextActionResult.Pass
end

local function onCrouch(_name: string, state: Enum.UserInputState, _input: InputObject)
	if state == Enum.UserInputState.Begin then
		crouchToggled = not crouchToggled
	end
	return Enum.ContextActionResult.Pass
end

ContextActionService:BindAction(SPRINT_ACTION, onSprint, true, Enum.KeyCode.LeftShift, Enum.KeyCode.ButtonL3)
ContextActionService:BindAction(CROUCH_ACTION, onCrouch, true, Enum.KeyCode.C, Enum.KeyCode.ButtonR3)
ContextActionService:SetTitle(SPRINT_ACTION, "Sprint")
ContextActionService:SetTitle(CROUCH_ACTION, "Crouch")
ContextActionService:SetPosition(SPRINT_ACTION, UDim2.new(1, -170, 1, -230))
ContextActionService:SetPosition(CROUCH_ACTION, UDim2.new(1, -90, 1, -230))

-- Put the humanoid back to normal (hip height and camera) without touching WalkSpeed.
local function restoreStance(humanoid: Humanoid?)
	if humanoid and humanoid.Parent then
		if baseHipHeight then
			humanoid.HipHeight = baseHipHeight
		end
		humanoid.CameraOffset = Vector3.zero
	end
end

local function resetState()
	restoreStance(lastHumanoid)
	wantSprint = false
	crouchToggled = false
	sinceSprint = math.huge
	baseHipHeight = nil
	lastHumanoid = nil
	setMode("Walk")
	setStamina(Config.STAMINA_MAX)
end

local function onCharacterAdded(character: Model)
	resetState()
	local humanoid = character:WaitForChild("Humanoid", 10) :: Humanoid?
	if humanoid then
		lastHumanoid = humanoid
		baseHipHeight = humanoid.HipHeight
	end
end

RunService.Heartbeat:Connect(function(dt: number)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 or humanoid ~= lastHumanoid or not baseHipHeight then
		return
	end

	local downed = player:GetAttribute("Downed") == true
	local seated = humanoid.Sit
	local moving = humanoid.MoveDirection.Magnitude > 0.1

	if downed then
		-- HealthService sets the crawl speed; just drop intent and keep stamina regenerating.
		wantSprint = false
		crouchToggled = false
	end

	local newMode: Rules.Mode = Rules.nextMode(mode, wantSprint, crouchToggled, stamina, moving)
	if downed or seated then
		newMode = "Walk"
	end
	if newMode ~= mode then
		setMode(newMode)
	end

	if mode == "Sprint" and moving then
		sinceSprint = 0
	else
		sinceSprint += dt
	end
	local newStamina = Rules.tickStamina(stamina, mode, moving, dt, sinceSprint)
	if newStamina ~= stamina then
		setStamina(newStamina)
	end

	if downed or seated then
		restoreStance(humanoid)
		return
	end

	humanoid.WalkSpeed = Rules.speedFor(mode, false)
	humanoid.HipHeight = if mode == "Crouch" then baseHipHeight * Config.CROUCH_HIP_HEIGHT_MULT else baseHipHeight
	local target = if mode == "Crouch" then CROUCH_CAMERA_OFFSET else Vector3.zero
	humanoid.CameraOffset = humanoid.CameraOffset:Lerp(target, math.min(1, dt * CAMERA_LERP))
end)

player.CharacterAdded:Connect(onCharacterAdded)
setMode("Walk")
setStamina(Config.STAMINA_MAX)
if player.Character then
	task.spawn(onCharacterAdded, player.Character)
end
