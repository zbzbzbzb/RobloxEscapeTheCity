--!strict
-- Bike HUD and exit input. Steering/throttle need no code here: the driver sits in a VehicleSeat, and Roblox's default
-- controls (WASD / arrows, gamepad left stick + triggers, touch thumbstick) write Throttle/Steer to it.
-- Exit: F (keyboard), ButtonB (gamepad), on-screen "Exit" button (touch). Jumping also leaves the seat (Roblox default).
-- The client only REQUESTS exit; the server decides. Display data comes from Remotes.VehicleState.
local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Remotes = require(ReplicatedStorage:WaitForChild("Remotes"))

local ACTION = "ExitVehicle"
local EXIT_COOLDOWN = 0.5

local gui = Instance.new("ScreenGui")
gui.Name = "BikeHud"
gui.ResetOnSpawn = false
gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")

local frame = Instance.new("Frame")
frame.AnchorPoint = Vector2.new(1, 1)
frame.Position = UDim2.new(1, -24, 1, -24)
frame.Size = UDim2.fromOffset(220, 100)
frame.BackgroundColor3 = Color3.fromRGB(20, 20, 20)
frame.BackgroundTransparency = 0.35
frame.Visible = false
frame.Parent = gui

local speedLabel = Instance.new("TextLabel")
speedLabel.Size = UDim2.new(1, 0, 0, 40)
speedLabel.BackgroundTransparency = 1
speedLabel.TextColor3 = Color3.new(1, 1, 1)
speedLabel.Font = Enum.Font.GothamBold
speedLabel.TextSize = 30
speedLabel.Parent = frame

local hpBack = Instance.new("Frame")
hpBack.Position = UDim2.fromOffset(10, 44)
hpBack.Size = UDim2.new(1, -20, 0, 12)
hpBack.BackgroundColor3 = Color3.fromRGB(40, 40, 40)
hpBack.BorderSizePixel = 0
hpBack.Parent = frame

local hpFill = Instance.new("Frame")
hpFill.Size = UDim2.fromScale(1, 1)
hpFill.BackgroundColor3 = Color3.fromRGB(90, 200, 90)
hpFill.BorderSizePixel = 0
hpFill.Parent = hpBack

-- Fuel bar (cars/trucks only, hidden for bikes and when fuel is switched off).
local fuelBack = Instance.new("Frame")
fuelBack.Name = "FuelBar"
fuelBack.Position = UDim2.fromOffset(10, 60)
fuelBack.Size = UDim2.new(1, -20, 0, 8)
fuelBack.BackgroundColor3 = Color3.fromRGB(40, 40, 40)
fuelBack.BorderSizePixel = 0
fuelBack.Visible = false
fuelBack.Parent = frame

local fuelFill = Instance.new("Frame")
fuelFill.Size = UDim2.fromScale(1, 1)
fuelFill.BackgroundColor3 = Color3.fromRGB(240, 170, 40)
fuelFill.BorderSizePixel = 0
fuelFill.Parent = fuelBack

local hint = Instance.new("TextLabel")
hint.Position = UDim2.fromOffset(0, 66)
hint.Size = UDim2.new(1, 0, 0, 30)
hint.BackgroundTransparency = 1
hint.TextColor3 = Color3.fromRGB(220, 220, 220)
hint.Font = Enum.Font.Gotham
hint.TextSize = 16
hint.Parent = frame

-- Touch exit button (shown only on touch devices while riding).
local exitButton = Instance.new("TextButton")
exitButton.Name = "ExitButton"
exitButton.AnchorPoint = Vector2.new(1, 1)
exitButton.Position = UDim2.new(1, -24, 1, -130)
exitButton.Size = UDim2.fromOffset(96, 96)
exitButton.BackgroundColor3 = Color3.fromRGB(180, 50, 50)
exitButton.TextColor3 = Color3.new(1, 1, 1)
exitButton.Font = Enum.Font.GothamBold
exitButton.TextSize = 22
exitButton.Text = "Exit"
exitButton.Visible = false
exitButton.Parent = gui
local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(1, 0)
corner.Parent = exitButton

local riding = false
local lastRequest = 0

local function requestExit()
	local now = os.clock()
	if not riding or now - lastRequest < EXIT_COOLDOWN then
		return
	end
	lastRequest = now
	Remotes.RequestExitVehicle:FireServer()
end

local function hintText(): string
	local last = UserInputService:GetLastInputType()
	if last == Enum.UserInputType.Touch then
		return "Thumbstick: ride  |  Exit button: get off"
	elseif last == Enum.UserInputType.Gamepad1 then
		return "Left stick: ride  |  B: get off"
	elseif last == Enum.UserInputType.Keyboard or last == Enum.UserInputType.MouseButton1 or last == Enum.UserInputType.MouseMovement then
		return "WASD: ride  |  F: get off"
	end
	if UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled then
		return "Thumbstick: ride  |  Exit button: get off"
	elseif UserInputService.GamepadEnabled and not UserInputService.KeyboardEnabled then
		return "Left stick: ride  |  B: get off"
	end
	return "WASD: ride  |  F: get off"
end

local function setRiding(on: boolean)
	riding = on
	frame.Visible = on
	exitButton.Visible = on and UserInputService.TouchEnabled
	if on then
		hint.Text = hintText()
		ContextActionService:BindAction(ACTION, function(_, state)
			if state == Enum.UserInputState.Begin then
				requestExit()
			end
			return Enum.ContextActionResult.Sink
		end, false, Enum.KeyCode.F, Enum.KeyCode.ButtonB)
	else
		ContextActionService:UnbindAction(ACTION)
	end
end

exitButton.Activated:Connect(requestExit)
UserInputService.LastInputTypeChanged:Connect(function()
	if riding then
		hint.Text = hintText()
	end
end)

Remotes.VehicleState.OnClientEvent:Connect(function(state: any)
	if type(state) ~= "table" or state.active ~= true then
		setRiding(false)
		return
	end
	if not riding then
		setRiding(true)
	end
	local maxHp = math.max(1, tonumber(state.maxHp) or 1)
	local frac = math.clamp((tonumber(state.hp) or 0) / maxHp, 0, 1)
	speedLabel.Text = ("%d  (%s)"):format(math.floor(tonumber(state.speed) or 0), tostring(state.seat))
	local showFuel = state.fuelEnabled == true
	fuelBack.Visible = showFuel
	if showFuel then
		local ff = math.clamp((tonumber(state.fuel) or 0) / math.max(1, tonumber(state.maxFuel) or 1), 0, 1)
		fuelFill.Size = UDim2.fromScale(ff, 1)
		fuelFill.BackgroundColor3 = if ff > 0.15 then Color3.fromRGB(240, 170, 40) else Color3.fromRGB(220, 50, 50)
	end
	hpFill.Size = UDim2.fromScale(frac, 1)
	hpFill.BackgroundColor3 = if frac > 0.5 then Color3.fromRGB(90, 200, 90) elseif frac > 0.25 then Color3.fromRGB(230, 180, 40) else Color3.fromRGB(220, 50, 50)
end)
