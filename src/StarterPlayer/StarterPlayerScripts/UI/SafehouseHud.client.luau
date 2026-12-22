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
local scrap = 0
local lastNotice = ""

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
	row(("Scrap: %d"):format(scrap))
	if lastNotice ~= "" then
		row(lastNotice) -- the server's reason when a purchase is refused (or the receipt)
	end
	if lastSnap.trader ~= "" then
		row("Trader: " .. lastSnap.trader .. " (fixed prices, paid in Scrap)")
		for i, o in lastSnap.offers do
			-- Name, quantity and price are all visible before the tap; the server re-reads the price from config.
			local label = if o.owned then ("%s - owned"):format(o.label) else ("%s x%d - %d Scrap"):format(o.label, o.qty, o.price)
			row(label, if o.owned then nil else function()
				Remotes.TraderBuy:FireServer(i)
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
end

Remotes.InventoryChanged.OnClientEvent:Connect(function(s: any)
	backpack = s.backpack
	if gui.Enabled then
		render()
	end
end)
Remotes.OpenSafehouse.OnClientEvent:Connect(function(snap: any)
	lastSnap = snap
	scrap = snap.scrap or scrap
	lastNotice = ""
	gui.Enabled = true
	render()
end)
Remotes.StashChanged.OnClientEvent:Connect(function(snap: any)
	lastSnap = snap
	scrap = snap.scrap or scrap
	if gui.Enabled then
		render()
	end
end)

Remotes.ScrapChanged.OnClientEvent:Connect(function(balance: any)
	if type(balance) == "number" then
		scrap = balance
		if gui.Enabled then
			render()
		end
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
	lastNotice = text
	if gui.Enabled then
		render()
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
