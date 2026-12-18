--!strict
-- Shows short messages from SuperWeaponService (keys found, hatch locked, weapon obtained). Display only.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage:WaitForChild("Remotes"))
local WeaponTiers = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("WeaponTiers"))

local SHOW_SECONDS = 4

local gui = Instance.new("ScreenGui")
gui.Name = "SuperWeaponHud"
gui.ResetOnSpawn = false
gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")

local label = Instance.new("TextLabel")
label.AnchorPoint = Vector2.new(0.5, 0)
label.Position = UDim2.new(0.5, 0, 0.12, 0)
label.Size = UDim2.fromOffset(520, 36)
label.BackgroundTransparency = 1
label.TextColor3 = WeaponTiers.colorOf("Super") :: Color3
label.TextStrokeTransparency = 0.3
label.Font = Enum.Font.GothamBold
label.TextSize = 22
label.Text = ""
label.Parent = gui

local shown = 0
Remotes.SuperWeaponNotice.OnClientEvent:Connect(function(text: any)
	if type(text) ~= "string" then
		return
	end
	shown += 1
	local mine = shown
	label.Text = string.sub(text, 1, 120)
	task.delay(SHOW_SECONDS, function()
		if shown == mine then
			label.Text = ""
		end
	end)
end)
