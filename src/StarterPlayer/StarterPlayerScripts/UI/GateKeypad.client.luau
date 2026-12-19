--!strict
-- 4-digit keypad for the Suburbs gate. Display and input only: the server re-checks everything (type, range, rate, lockout).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage:WaitForChild("Remotes"))

local gui = Instance.new("ScreenGui")
gui.Name = "GateKeypad"
gui.ResetOnSpawn = false
gui.Enabled = false
gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")

local frame = Instance.new("Frame")
frame.AnchorPoint = Vector2.new(0.5, 0.5)
frame.Position = UDim2.fromScale(0.5, 0.5)
frame.Size = UDim2.fromScale(0.3, 0.3)
frame.BackgroundColor3 = Color3.fromRGB(25, 25, 30)
frame.Parent = gui
local ratio = Instance.new("UIAspectRatioConstraint")
ratio.AspectRatio = 1.4
ratio.Parent = frame
local limit = Instance.new("UISizeConstraint")
limit.MinSize = Vector2.new(260, 186)
limit.Parent = frame

local title = Instance.new("TextLabel")
title.Size = UDim2.fromScale(1, 0.2)
title.BackgroundTransparency = 1
title.Text = "Enter the 4-digit code"
title.TextColor3 = Color3.new(1, 1, 1)
title.TextScaled = true
title.Font = Enum.Font.GothamBold
title.Parent = frame

local box = Instance.new("TextBox")
box.Position = UDim2.fromScale(0.1, 0.25)
box.Size = UDim2.fromScale(0.8, 0.28)
box.Text = ""
box.PlaceholderText = "0000"
box.ClearTextOnFocus = false
box.TextScaled = true
box.Font = Enum.Font.Code
box.Parent = frame

local function button(text: string, x: number): TextButton
	local b = Instance.new("TextButton")
	b.Position = UDim2.fromScale(x, 0.62)
	b.Size = UDim2.fromScale(0.4, 0.25)
	b.Text = text
	b.TextScaled = true
	b.Font = Enum.Font.GothamBold
	b.Parent = frame
	local min = Instance.new("UISizeConstraint") -- >= 44 px tap target
	min.MinSize = Vector2.new(44, 44)
	min.Parent = b
	return b
end
local submit = button("Submit", 0.08)
local close = button("Close", 0.52)

local currentGate: string? = nil

box:GetPropertyChangedSignal("Text"):Connect(function()
	local digits = string.gsub(box.Text, "%D", "")
	digits = string.sub(digits, 1, 4)
	if digits ~= box.Text then
		box.Text = digits
	end
end)

submit.Activated:Connect(function()
	if currentGate and #box.Text == 4 then
		Remotes.SubmitGateCode:FireServer(currentGate, box.Text)
		box.Text = ""
		gui.Enabled = false
	end
end)
close.Activated:Connect(function()
	gui.Enabled = false
end)

Remotes.OpenGateKeypad.OnClientEvent:Connect(function(gateId: any)
	if type(gateId) ~= "string" then
		return
	end
	currentGate = gateId
	box.Text = ""
	gui.Enabled = true
end)
