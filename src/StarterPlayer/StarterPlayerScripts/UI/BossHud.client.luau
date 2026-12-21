--!strict
-- Boss health bar for The Warden (display only). Reads Remotes.BossState (server -> clients) and Remotes.GameWon.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage:WaitForChild("Remotes"))

local PHASE_TEXT = { "Phase 1: armoured (Super weapons only)", "Phase 2: summoning elites", "Phase 3: ENRAGED" }
local PHASE_COLOR = { Color3.fromRGB(200, 170, 60), Color3.fromRGB(220, 120, 40), Color3.fromRGB(230, 30, 30) }

local gui = Instance.new("ScreenGui")
gui.Name = "BossHud"
gui.ResetOnSpawn = false
gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")

local frame = Instance.new("Frame")
frame.AnchorPoint = Vector2.new(0.5, 0)
frame.Position = UDim2.new(0.5, 0, 0.03, 0)
frame.Size = UDim2.fromOffset(640, 74)
frame.BackgroundTransparency = 1
frame.Visible = false
frame.Parent = gui

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, 0, 0, 24)
title.BackgroundTransparency = 1
title.TextColor3 = Color3.new(1, 1, 1)
title.TextStrokeTransparency = 0.3
title.Font = Enum.Font.GothamBold
title.TextSize = 22
title.Parent = frame

local function bar(y: number, h: number, color: Color3): (Frame, TextLabel)
	local back = Instance.new("Frame")
	back.Position = UDim2.fromOffset(0, y)
	back.Size = UDim2.new(1, 0, 0, h)
	back.BackgroundColor3 = Color3.fromRGB(25, 25, 25)
	back.BorderSizePixel = 0
	back.Parent = frame
	local fill = Instance.new("Frame")
	fill.Size = UDim2.fromScale(1, 1)
	fill.BackgroundColor3 = color
	fill.BorderSizePixel = 0
	fill.Parent = back
	local text = Instance.new("TextLabel")
	text.Size = UDim2.fromScale(1, 1)
	text.BackgroundTransparency = 1
	text.TextColor3 = Color3.new(1, 1, 1)
	text.Font = Enum.Font.Gotham
	text.TextSize = h - 4
	text.ZIndex = 2
	text.Parent = back
	return fill, text
end

local hpFill, hpText = bar(26, 26, Color3.fromRGB(190, 30, 30))
local plateFill, plateText = bar(54, 14, Color3.fromRGB(120, 170, 220))
local phaseLabel = Instance.new("TextLabel")
phaseLabel.AnchorPoint = Vector2.new(0.5, 0)
phaseLabel.Position = UDim2.new(0.5, 0, 0, 72)
phaseLabel.Size = UDim2.fromOffset(640, 18)
phaseLabel.BackgroundTransparency = 1
phaseLabel.Font = Enum.Font.GothamBold
phaseLabel.TextSize = 16
phaseLabel.Parent = frame

local banner = Instance.new("TextLabel")
banner.AnchorPoint = Vector2.new(0.5, 0.5)
banner.Position = UDim2.fromScale(0.5, 0.4)
banner.Size = UDim2.fromOffset(700, 80)
banner.BackgroundTransparency = 1
banner.Font = Enum.Font.GothamBlack
banner.TextSize = 54
banner.TextColor3 = Color3.fromRGB(255, 220, 80)
banner.TextStrokeTransparency = 0.2
banner.Visible = false
banner.Parent = gui

Remotes.BossState.OnClientEvent:Connect(function(s: any)
	if type(s) ~= "table" or s.active ~= true or s.shown == false then
		frame.Visible = false
		return
	end
	local maxHp = if type(s.maxHp) == "number" and s.maxHp > 0 then s.maxHp else 1
	local hp = math.clamp(if type(s.hp) == "number" then s.hp else 0, 0, maxHp)
	local maxPlates = if type(s.maxPlates) == "number" and s.maxPlates > 0 then s.maxPlates else 1
	local plates = math.clamp(if type(s.plates) == "number" then s.plates else 0, 0, maxPlates)
	local phase = math.clamp(if type(s.phase) == "number" then math.floor(s.phase) else 1, 1, 3)
	frame.Visible = true
	title.Text = tostring(s.name or "The Warden")
	hpFill.Size = UDim2.fromScale(hp / maxHp, 1)
	hpFill.BackgroundColor3 = if phase == 3 then Color3.fromRGB(255, 60, 20) else Color3.fromRGB(190, 30, 30)
	title.TextColor3 = if phase == 3 then Color3.fromRGB(255, 90, 60) else Color3.new(1, 1, 1)
	hpText.Text = ("%d / %d"):format(math.ceil(hp), maxHp)
	plateFill.Size = UDim2.fromScale(plates / maxPlates, 1)
	plateFill.Parent.Visible = plates > 0
	plateText.Text = if plates > 0 then "ARMOUR PLATES" else ""
	phaseLabel.Text = PHASE_TEXT[phase]
	phaseLabel.TextColor3 = PHASE_COLOR[phase]
end)

local winScreen = Instance.new("Frame")
winScreen.Size = UDim2.fromScale(1, 1)
winScreen.BackgroundColor3 = Color3.new(0, 0, 0)
winScreen.BackgroundTransparency = 0.35
winScreen.Visible = false
winScreen.ZIndex = 10
winScreen.Parent = gui
local winEmblem = Instance.new("ImageLabel") -- placeholder asset
winEmblem.Image = "rbxassetid://0"
winEmblem.AnchorPoint = Vector2.new(0.5, 0.5)
winEmblem.Position = UDim2.fromScale(0.5, 0.25)
winEmblem.Size = UDim2.fromOffset(120, 120)
winEmblem.BackgroundTransparency = 1
winEmblem.ZIndex = 11
winEmblem.Parent = winScreen
local winTitle = Instance.new("TextLabel")
winTitle.AnchorPoint = Vector2.new(0.5, 0.5)
winTitle.Position = UDim2.fromScale(0.5, 0.5)
winTitle.Size = UDim2.fromOffset(900, 90)
winTitle.BackgroundTransparency = 1
winTitle.Font = Enum.Font.GothamBlack
winTitle.TextSize = 60
winTitle.TextColor3 = Color3.fromRGB(255, 220, 80)
winTitle.TextStrokeTransparency = 0.2
winTitle.ZIndex = 11
winTitle.Parent = winScreen
local winSub = Instance.new("TextLabel")
winSub.AnchorPoint = Vector2.new(0.5, 0.5)
winSub.Position = UDim2.fromScale(0.5, 0.6)
winSub.Size = UDim2.fromOffset(900, 40)
winSub.BackgroundTransparency = 1
winSub.Font = Enum.Font.Gotham
winSub.TextSize = 26
winSub.TextColor3 = Color3.new(1, 1, 1)
winSub.ZIndex = 11
winSub.Parent = winScreen

local winToken = 0
Remotes.GameWon.OnClientEvent:Connect(function(reason: any)
	frame.Visible = false
	winToken += 1
	local my = winToken
	if reason == "Escaped" then
		winTitle.Text = "You escaped the city!"
		winSub.Text = "The Gate is behind you. Freedom."
		winScreen.Visible = true
		task.delay(15, function()
			if my == winToken then
				winScreen.Visible = false
			end
		end)
	else
		-- Warden down, this player has not passed the gate yet: short banner
		banner.Text = "THE WARDEN HAS FALLEN - THE GATE IS OPEN"
		banner.Visible = true
		task.delay(8, function()
			if my == winToken then
				banner.Visible = false
			end
		end)
	end
end)
