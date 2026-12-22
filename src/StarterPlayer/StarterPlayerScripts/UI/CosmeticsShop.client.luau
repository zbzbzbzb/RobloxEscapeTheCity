--!strict
-- Simple cosmetics shop. Display and input only: the server checks ownership, price, product id and rate for every request.
-- Every price is shown on the row before any purchase; no timers, no countdowns, no random items. Toggle with the "Shop" button.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage:WaitForChild("Remotes"))
local CosmeticsConfig = require(ReplicatedStorage:WaitForChild("Configs").Economy.CosmeticsConfig)
local CosmeticVisuals = require(ReplicatedStorage:WaitForChild("Shared").CosmeticVisuals)

local player = Players.LocalPlayer
local gui = Instance.new("ScreenGui")
gui.Name = "CosmeticsShop"
gui.ResetOnSpawn = false
gui.Parent = player:WaitForChild("PlayerGui")

local toggle = Instance.new("TextButton")
toggle.Size = UDim2.fromOffset(90, 44)
toggle.Position = UDim2.new(1, -100, 0, 60)
toggle.Text = "Shop"
toggle.TextScaled = true
toggle.Parent = gui

local frame = Instance.new("Frame")
frame.AnchorPoint = Vector2.new(0.5, 0.5)
frame.Position = UDim2.fromScale(0.5, 0.5)
frame.Size = UDim2.fromScale(0.6, 0.75)
frame.BackgroundColor3 = Color3.fromRGB(25, 25, 30)
frame.Visible = false
frame.Parent = gui

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, 0, 0, 36)
title.BackgroundTransparency = 1
title.TextColor3 = Color3.new(1, 1, 1)
title.TextScaled = true
title.Text = "Cosmetics - looks only, no gameplay advantage"
title.Parent = frame

local notice = Instance.new("TextLabel")
notice.Size = UDim2.new(1, 0, 0, 24)
notice.Position = UDim2.fromOffset(0, 36)
notice.BackgroundTransparency = 1
notice.TextColor3 = Color3.fromRGB(255, 220, 120)
notice.TextScaled = true
notice.Text = ""
notice.Parent = frame

local list = Instance.new("ScrollingFrame")
list.Position = UDim2.fromOffset(0, 62)
list.Size = UDim2.new(1, 0, 1, -62)
list.BackgroundTransparency = 1
list.AutomaticCanvasSize = Enum.AutomaticSize.Y
list.CanvasSize = UDim2.new()
list.Parent = frame
local layout = Instance.new("UIListLayout")
layout.Padding = UDim.new(0, 4)
layout.Parent = list

local function owned(): { [string]: boolean }
	local set: { [string]: boolean } = {}
	local attr = player:GetAttribute("Cosmetics")
	if type(attr) == "string" then
		for id in string.gmatch(attr, "[^,]+") do
			set[id] = true
		end
	end
	return set
end

local function button(parent: Instance, text: string, x: number, w: number, onTap: () -> ())
	local b = Instance.new("TextButton")
	b.Position = UDim2.new(x, 0, 0, 0)
	b.Size = UDim2.new(w, -4, 1, 0)
	b.BackgroundColor3 = Color3.fromRGB(60, 60, 75)
	b.TextColor3 = Color3.new(1, 1, 1)
	b.TextScaled = true
	b.Text = text
	b.Parent = parent
	b.Activated:Connect(onTap)
end

local function rebuild()
	for _, c in list:GetChildren() do
		if c:IsA("Frame") then
			c:Destroy()
		end
	end
	local have = owned()
	for _, item in CosmeticsConfig.ITEMS do
		local row = Instance.new("Frame")
		row.Size = UDim2.new(1, -8, 0, 44) -- 44 px tap target
		row.BackgroundColor3 = Color3.fromRGB(45, 45, 55)
		row.Parent = list
		local slot = CosmeticVisuals.slotOf(item) or ""
		local label = Instance.new("TextLabel")
		label.Size = UDim2.new(0.4, 0, 1, 0)
		label.BackgroundTransparency = 1
		label.TextColor3 = Color3.new(1, 1, 1)
		label.TextScaled = true
		label.TextXAlignment = Enum.TextXAlignment.Left
		label.Text = item.label
		label.Parent = row
		local actions = Instance.new("Frame")
		actions.Position = UDim2.fromScale(0.4, 0)
		actions.Size = UDim2.fromScale(0.6, 1)
		actions.BackgroundTransparency = 1
		actions.Parent = row
		if have[item.id] then
			local on = player:GetAttribute(CosmeticVisuals.attributeFor(slot)) == item.id
			button(actions, if on then "Unequip" else "Equip", 0, 1, function()
				if on then
					Remotes.CosmeticUnequip:FireServer(slot)
				else
					Remotes.CosmeticEquip:FireServer(item.id)
				end
			end)
		else
			local robuxText = if item.productId ~= 0 then `{item.robuxPrice} Robux` else `{item.robuxPrice} Robux (not on sale yet)`
			if item.scrapPrice then
				button(actions, robuxText, 0, 0.5, function()
					Remotes.CosmeticBuyRobux:FireServer(item.id)
				end)
				button(actions, `{item.scrapPrice} Scrap`, 0.5, 0.5, function()
					Remotes.CosmeticBuyScrap:FireServer(item.id)
				end)
			else
				button(actions, robuxText, 0, 1, function()
					Remotes.CosmeticBuyRobux:FireServer(item.id)
				end)
			end
		end
	end
end

toggle.Activated:Connect(function()
	frame.Visible = not frame.Visible
	if frame.Visible then
		rebuild()
	end
end)
Remotes.CosmeticNotice.OnClientEvent:Connect(function(text)
	notice.Text = tostring(text)
end)
player:GetAttributeChangedSignal("Cosmetics"):Connect(function()
	if frame.Visible then
		rebuild()
	end
end)
for _, item in CosmeticsConfig.ITEMS do
	local slot = CosmeticVisuals.slotOf(item)
	if slot then
		player:GetAttributeChangedSignal(CosmeticVisuals.attributeFor(slot)):Connect(function()
			if frame.Visible then
				rebuild()
			end
		end)
	end
end
