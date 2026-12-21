--!strict
-- Health/armour HUD. Read-only: reads Humanoid.Health and the Armour/Downed player attributes.
-- Keys 4 = Bandage, 5 = Medkit send UseHealingItem; the server decides whether it is allowed.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ContextActionService = game:GetService("ContextActionService")

local Config = require(ReplicatedStorage:WaitForChild("Configs"):WaitForChild("Health"):WaitForChild("HealthConfig"))
local Remotes = require(ReplicatedStorage:WaitForChild("Remotes"))

local player = Players.LocalPlayer

local gui = Instance.new("ScreenGui")
gui.Name = "HealthHud"
gui.ResetOnSpawn = false
gui.Parent = player:WaitForChild("PlayerGui")

local function makeBar(name: string, y: number, color: Color3): (Frame, TextLabel)
	local back = Instance.new("Frame")
	back.Name = name
	back.Size = UDim2.fromOffset(240, 18)
	back.Position = UDim2.new(0, 16, 1, y)
	back.BackgroundColor3 = Color3.fromRGB(20, 20, 20)
	back.BorderSizePixel = 0
	back.Parent = gui
	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.Size = UDim2.fromScale(1, 1)
	fill.BackgroundColor3 = color
	fill.BorderSizePixel = 0
	fill.Parent = back
	local text = Instance.new("TextLabel")
	text.Size = UDim2.fromScale(1, 1)
	text.BackgroundTransparency = 1
	text.TextColor3 = Color3.new(1, 1, 1)
	text.Font = Enum.Font.GothamBold
	text.TextSize = 13
	text.Parent = back
	return fill, text
end

local healthFill, healthText = makeBar("Health", -64, Color3.fromRGB(200, 50, 50))
local armourFill, armourText = makeBar("Armour", -42, Color3.fromRGB(70, 130, 220))

local status = Instance.new("TextLabel")
status.Size = UDim2.fromOffset(240, 20)
status.Position = UDim2.new(0, 16, 1, -88)
status.BackgroundTransparency = 1
status.TextColor3 = Color3.new(1, 1, 1)
status.TextXAlignment = Enum.TextXAlignment.Left
status.Font = Enum.Font.GothamBold
status.TextSize = 14
status.Text = ""
status.Parent = gui

local healingText: string? = nil
local healingEndsAt = 0

Remotes.HealingStarted.OnClientEvent:Connect(function(item: string, useTime: number)
	healingText = item
	healingEndsAt = os.clock() + useTime
end)
Remotes.HealingFinished.OnClientEvent:Connect(function()
	healingText = nil
end)
Remotes.HealingCancelled.OnClientEvent:Connect(function()
	healingText = nil
end)

local downedEndsAt = 0
Remotes.PlayerDowned.OnClientEvent:Connect(function(userId: number, downed: boolean)
	if userId == player.UserId then
		downedEndsAt = if downed then os.clock() + Config.DOWNED.BLEEDOUT_SECONDS else 0
	end
end)

local banner = Instance.new("TextLabel")
banner.Name = "DownedBanner"
banner.Size = UDim2.fromScale(0.5, 0.08)
banner.Position = UDim2.fromScale(0.25, 0.12)
banner.BackgroundColor3 = Color3.fromRGB(120, 0, 0)
banner.BackgroundTransparency = 0.3
banner.TextColor3 = Color3.new(1, 1, 1)
banner.Font = Enum.Font.GothamBold
banner.TextScaled = true
banner.Visible = false
banner.Parent = gui

local KEYS: { [Enum.KeyCode]: string } = {
	[Enum.KeyCode.Four] = "Bandage",
	[Enum.KeyCode.Five] = "Medkit",
}
UserInputService.InputBegan:Connect(function(input, processed)
	if processed then
		return
	end
	local item = KEYS[input.KeyCode]
	if item then
		Remotes.UseHealingItem:FireServer(item)
	end
end)

RunService.RenderStepped:Connect(function()
	local char = player.Character
	local humanoid = if char then char:FindFirstChildOfClass("Humanoid") else nil
	local health = if humanoid then math.max(humanoid.Health, 0) else 0
	local armourAttr = player:GetAttribute("Armour")
	local armour = if type(armourAttr) == "number" then armourAttr else 0
	healthFill.Size = UDim2.fromScale(math.clamp(health / Config.MAX_HEALTH, 0, 1), 1)
	armourFill.Size = UDim2.fromScale(math.clamp(armour / Config.MAX_ARMOUR, 0, 1), 1)
	healthText.Text = ("HP %d / %d"):format(math.ceil(health), Config.MAX_HEALTH)
	armourText.Text = ("Armour %d / %d"):format(math.ceil(armour), Config.MAX_ARMOUR)
	banner.Visible = false
	if player:GetAttribute("Downed") == true then
		status.Text = "DOWNED"
		banner.Visible = true
		banner.Text = ("DOWNED - bleeding out in %d s"):format(math.ceil(math.max(downedEndsAt - os.clock(), 0)))
	elseif healingText then
		status.Text = ("Using %s... %.1fs"):format(healingText, math.max(healingEndsAt - os.clock(), 0))
	else
		status.Text = ""
	end
end)

-- Gamepad and touch: D-pad down = Bandage, D-pad up = Medkit; touch gets on-screen buttons.
for action, spec in { UseBandage = { "Bandage", Enum.KeyCode.DPadDown }, UseMedkit = { "Medkit", Enum.KeyCode.DPadUp } } do
	ContextActionService:BindAction(action, function(_, state)
		if state == Enum.UserInputState.Begin then
			Remotes.UseHealingItem:FireServer(spec[1])
		end
		return Enum.ContextActionResult.Pass
	end, true, spec[2])
	ContextActionService:SetTitle(action, spec[1])
end
