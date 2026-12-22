--!strict
-- Safehouse HUD: unlock banner, stash panel and trader list. Display and input only: the server re-checks range, unlock state, rate and every argument.
-- Opens on OpenSafehouse (from the stash/trader prompt). Deposit: tap a backpack item. Take: tap a stash slot.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage:WaitForChild("Remotes"))

local gui = Instance.new("ScreenGui")
gui.Name = "SafehouseHud"
gui.ResetOnSpawn = false
gui.Enabled = false
gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")

local frame = Instance.new("Frame")
frame.AnchorPoint = Vector2.new(0.5, 0.5)
frame.Position = UDim2.fromScale(0.5, 0.5)
frame.Size = UDim2.fromScale(0.5, 0.7)
frame.BackgroundColor3 = Color3.fromRGB(25, 25, 30)
frame.Parent = gui
local limit = Instance.new("UISizeConstraint")
limit.MinSize = Vector2.new(300, 300)
limit.Parent = frame
local layout = Instance.new("UIListLayout")
layout.Padding = UDim.new(0, 4)
layout.Parent = frame

local backpack: { any } = {}
local lastSnap: any = nil

local function clear()
	for _, c in frame:GetChildren() do
		if c:IsA("TextButton") or c:IsA("TextLabel") then
			c:Destroy()
		end
	end
end

local function row(text: string, onTap: (() -> ())?)
	local b = Instance.new(if onTap then "TextButton" else "TextLabel") :: any
	b.Size = UDim2.new(1, 0, 0, 44) -- 44 px tap target
	b.BackgroundColor3 = Color3.fromRGB(45, 45, 55)
	b.TextColor3 = Color3.new(1, 1, 1)
	b.TextScaled = true
	b.Font = Enum.Font.Gotham
	b.Text = text
	b.Parent = frame
	if onTap then
		b.Activated:Connect(onTap)
	end
end

local function render()
	clear()
	if not lastSnap then
		return
	end
	row("Safehouse: " .. lastSnap.house .. " (tap to close)", function()
		gui.Enabled = false
	end)
	if lastSnap.travel and #lastSnap.travel > 0 then
		row("Fast travel (unlocked safehouses)")
		for _, zone in lastSnap.travel do
			row("Travel to " .. zone, function()
				gui.Enabled = false
				Remotes.FastTravel:FireServer(zone)
			end)
		end
	end
	row("Stash (tap to take)")
	for i, e in lastSnap.stash do
		if e then
			row(("%s x%d"):format(e.id, e.qty), function()
				Remotes.StashWithdraw:FireServer(i, e.qty)
			end)
		end
	end
	row("Backpack (tap to store)")
	for i, e in backpack do
		if e then
			row(("%s x%d"):format(e.id, e.qty), function()
				Remotes.StashDeposit:FireServer(i, e.qty)
			end)
		end
	end
	if lastSnap.trader ~= "" then
		row("Trader: " .. lastSnap.trader)
		for i, o in lastSnap.offers do
			row(("%d %s for %d %s"):format(o.give.qty, o.give.id, o.cost.qty, o.cost.id), function()
				Remotes.TraderTrade:FireServer(i)
			end)
		end
	end
end

Remotes.InventoryChanged.OnClientEvent:Connect(function(s: any)
	backpack = s.backpack
	if gui.Enabled then
		render()
	end
end)
Remotes.OpenSafehouse.OnClientEvent:Connect(function(snap: any)
	lastSnap = snap
	gui.Enabled = true
	render()
end)
Remotes.StashChanged.OnClientEvent:Connect(function(snap: any)
	lastSnap = snap
	if gui.Enabled then
		render()
	end
end)

-- Unlock banner (text comes from the server; display only).
local bannerGui = Instance.new("ScreenGui")
bannerGui.Name = "SafehouseBanner"
bannerGui.ResetOnSpawn = false
bannerGui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
local banner = Instance.new("TextLabel")
banner.AnchorPoint = Vector2.new(0.5, 0)
banner.Position = UDim2.fromScale(0.5, 0.08)
banner.Size = UDim2.fromOffset(420, 40)
banner.BackgroundColor3 = Color3.fromRGB(20, 20, 25)
banner.BackgroundTransparency = 0.3
banner.TextColor3 = Color3.fromRGB(255, 255, 255)
banner.TextScaled = true
banner.Visible = false
banner.Parent = bannerGui
local bannerToken = 0
Remotes.SafehouseNotice.OnClientEvent:Connect(function(text: any)
	if type(text) ~= "string" then
		return
	end
	bannerToken += 1
	local mine = bannerToken
	banner.Text = text
	banner.Visible = true
	task.delay(4, function()
		if mine == bannerToken then
			banner.Visible = false
		end
	end)
end)
