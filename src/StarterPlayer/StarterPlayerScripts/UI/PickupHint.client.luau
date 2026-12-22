--!strict
-- "Press E to take" / "Tap to take" / gamepad glyph hint, shown when a loot prompt comes into reach. Rules: Shared/NavView +
-- Shared/HintRules (stops after 4 showings, or after the first pickup, per input type). The server is told through
-- Remotes.HintShown (RemoteGuard-limited) so the count survives respawns; its flags in NavUpdate stop the hint here too.
-- Sits just above the hotbar/ammo area, bottom-centre, so it overlaps no corner panel on a phone.
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Remotes = require(ReplicatedStorage:WaitForChild("Remotes"))
local Shared = ReplicatedStorage:WaitForChild("Shared")
local HintRules = require(Shared:WaitForChild("HintRules"))
local NavView = require(Shared:WaitForChild("NavView"))

local player = Players.LocalPlayer
local state: any = HintRules.newState()
local inputType = "Keyboard"

local function refreshInput()
	local t = NavView.inputTypeOf(UserInputService:GetLastInputType().Name)
	if t then
		inputType = t
	end
end
refreshInput()
UserInputService.LastInputTypeChanged:Connect(refreshInput)

local gui = Instance.new("ScreenGui")
gui.Name = "PickupHint"
gui.ResetOnSpawn = false
gui.Parent = player:WaitForChild("PlayerGui")

local frame = Instance.new("Frame")
frame.Name = "Hint"
frame.AnchorPoint = Vector2.new(0.5, 1)
frame.Position = UDim2.fromScale(0.5, 0.66) -- above ammo (0.78-0.8) and hotbar (0.98)
frame.Size = UDim2.fromOffset(220, 34)
frame.BackgroundColor3 = Color3.new(0, 0, 0)
frame.BackgroundTransparency = 0.4
frame.Visible = false
frame.Parent = gui
local corner = Instance.new("UICorner")
corner.Parent = frame
local glyph = Instance.new("ImageLabel")
glyph.Size = UDim2.fromOffset(28, 28)
glyph.Position = UDim2.fromOffset(4, 3)
glyph.BackgroundTransparency = 1
glyph.Visible = false
glyph.Parent = frame
local label = Instance.new("TextLabel")
label.Size = UDim2.fromScale(1, 1)
label.BackgroundTransparency = 1
label.Font = Enum.Font.GothamBold
label.TextSize = 18
label.TextColor3 = Color3.new(1, 1, 1)
label.Parent = frame

local token = 0
local function show(text: string)
	token += 1
	local mine = token
	label.Text = text
	glyph.Visible = false
	label.Position = UDim2.fromOffset(0, 0)
	if inputType == "Gamepad" then
		local ok, img = pcall(function()
			return UserInputService:GetImageForKeyCode(Enum.KeyCode.ButtonX)
		end)
		if ok and img ~= "" then
			glyph.Image = img
			glyph.Visible = true
			label.Position = UDim2.fromOffset(16, 0)
			label.Text = "to take"
		end
	end
	frame.Visible = true
	task.delay(3, function()
		if mine == token then
			frame.Visible = false
		end
	end)
end

ProximityPromptService.PromptShown:Connect(function(prompt: ProximityPrompt)
	local ns, text, tell = NavView.onPromptShown(state, inputType, prompt.ActionText)
	state = ns
	if text then
		show(text)
	end
	if tell then
		Remotes.HintShown:FireServer(inputType, false)
	end
end)
ProximityPromptService.PromptHidden:Connect(function()
	token += 1
	frame.Visible = false
end)
ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt)
	if prompt.ActionText == "Take" or prompt.ActionText == "Swap" then
		state = HintRules.recordPickup(state, inputType)
		frame.Visible = false
		Remotes.HintShown:FireServer(inputType, true)
	end
end)
Remotes.NavUpdate.OnClientEvent:Connect(function(snap: any)
	if type(snap) == "table" then
		state = NavView.applyServerHints(state, snap.hints)
	end
end)
