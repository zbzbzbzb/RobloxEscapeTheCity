--!strict
-- Inventory HUD: tier-coloured hotbar, backpack panel (Tab or on-screen button), single ammo counter.
-- Display only: every action is a request (EquipSlot / DropSlot) and the server decides. State comes from
-- InventoryChanged. All sizes are Scale; the only pixel values are UISizeConstraint minimums (44 px tap targets).
-- Layout on touch: hotbar bottom-centre (between the thumbstick on the left and jump button on the right),
-- backpack button on the right edge mid-screen. Nothing needs hover or a keyboard.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")

local Remotes = require(ReplicatedStorage:WaitForChild("Remotes"))
local InventoryRules = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("InventoryRules"))
local WeaponConfigs = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("WeaponConfigs"))
local WeaponTiers = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("WeaponTiers"))
local AmmoTypes = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("AmmoTypes"))

local player = Players.LocalPlayer
local isTouch = UserInputService.TouchEnabled
local MIN_TAP = 44 -- px, minimum tap target

-- Disable the default Backpack (the server may not be ready for it right after join, so retry).
task.spawn(function()
	for _ = 1, 10 do
		if pcall(StarterGui.SetCoreGuiEnabled, StarterGui, Enum.CoreGuiType.Backpack, false) then
			return
		end
		task.wait(0.5)
	end
end)

local HOTBAR_N = InventoryRules.CONFIG.HOTBAR_SLOTS
local BACKPACK_MAX = InventoryRules.CONFIG.BACKPACK_SLOTS + 4 -- built once; slots beyond snap.backpackSlots stay hidden (Bigger Backpack = +4)
local EMPTY = Color3.fromRGB(35, 35, 40)

type Snapshot = { hotbar: { any }, backpack: { any }, equipped: string?, hotbarSlots: number, backpackSlots: number }
local snap: Snapshot? = nil
local panelOpen = false

local gui = Instance.new("ScreenGui")
gui.Name = "InventoryHud"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = false
gui.Parent = player:WaitForChild("PlayerGui")

local function minSize(parent: GuiObject, px: number)
	local c = Instance.new("UISizeConstraint")
	c.MinSize = Vector2.new(px, px)
	c.Parent = parent
end

local function label(parent: Instance, text: string, size: UDim2, pos: UDim2, anchor: Vector2?): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Size = size
	l.Position = pos
	l.AnchorPoint = anchor or Vector2.zero
	l.Text = text
	l.TextScaled = true
	l.Font = Enum.Font.GothamBold
	l.TextColor3 = Color3.new(1, 1, 1)
	l.TextStrokeTransparency = 0.5
	l.Parent = parent
	return l
end

local function button(parent: Instance, text: string, size: UDim2, pos: UDim2, anchor: Vector2?): TextButton
	local b = Instance.new("TextButton")
	b.Size = size
	b.Position = pos
	b.AnchorPoint = anchor or Vector2.zero
	b.Text = text
	b.TextScaled = true
	b.Font = Enum.Font.GothamBold
	b.TextColor3 = Color3.new(1, 1, 1)
	b.BackgroundColor3 = Color3.fromRGB(50, 50, 58)
	b.BackgroundTransparency = 0.15
	b.BorderSizePixel = 0
	b.AutoButtonColor = true
	b.Parent = parent
	return b
end

-- ===== ammo counter (the only one; WeaponController publishes Hud* attributes) =====
local ammoFrame = Instance.new("Frame")
ammoFrame.Name = "AmmoCounter"
ammoFrame.AnchorPoint = Vector2.new(0.5, 1)
ammoFrame.Position = UDim2.fromScale(0.5, if isTouch then 0.78 else 0.8)
ammoFrame.Size = UDim2.fromScale(0.22, 0.09)
ammoFrame.BackgroundTransparency = 1
ammoFrame.Parent = gui
local ammoRatio = Instance.new("UIAspectRatioConstraint")
ammoRatio.AspectRatio = 3.4
ammoRatio.Parent = ammoFrame
local weaponName = label(ammoFrame, "", UDim2.fromScale(1, 0.34), UDim2.fromScale(0, 0))
local ammoText = label(ammoFrame, "", UDim2.fromScale(0.62, 0.66), UDim2.fromScale(0, 0.34))
ammoText.TextXAlignment = Enum.TextXAlignment.Left
local carriedText = label(ammoFrame, "", UDim2.fromScale(0.38, 0.66), UDim2.fromScale(0.62, 0.34))
carriedText.TextColor3 = Color3.fromRGB(200, 200, 200)
carriedText.TextXAlignment = Enum.TextXAlignment.Right

local function refreshAmmo()
	local id = player:GetAttribute("HudWeaponId")
	local config = if type(id) == "string" then WeaponConfigs.get(id) else nil
	if not config then
		weaponName.Text, ammoText.Text, carriedText.Text = "", "", ""
		return
	end
	weaponName.Text = ("%s [%s]"):format(config.name, config.tier)
	weaponName.TextColor3 = WeaponTiers.colorOf(config.tier) :: Color3
	local mag = player:GetAttribute("HudMag")
	if type(mag) ~= "number" then -- melee: no ammo
		ammoText.Text, carriedText.Text = "", ""
		return
	end
	local reserve = player:GetAttribute("HudReserve")
	ammoText.Text = if player:GetAttribute("HudReloading") == true
		then "Reloading..."
		else InventoryRules.ammoLabel(mag, if type(reserve) == "number" then reserve else 0)
	local ammoId = AmmoTypes.forClass(config.class)
	local carried = if ammoId then player:GetAttribute("Ammo_" .. ammoId) else nil
	carriedText.Text = if type(carried) == "number" then ("Carried %d"):format(carried) else ""
end

-- ===== hotbar =====
local hotbar = Instance.new("Frame")
hotbar.Name = "Hotbar"
hotbar.AnchorPoint = Vector2.new(0.5, 1)
hotbar.Position = UDim2.fromScale(0.5, 0.98)
hotbar.Size = UDim2.fromScale(0.36, 0.12)
hotbar.BackgroundTransparency = 1
hotbar.Parent = gui
local hotbarRatio = Instance.new("UIAspectRatioConstraint")
hotbarRatio.AspectRatio = HOTBAR_N -- square slots
hotbarRatio.AspectType = Enum.AspectType.FitWithinMaxSize
hotbarRatio.Parent = hotbar
local hotbarLayout = Instance.new("UIListLayout")
hotbarLayout.FillDirection = Enum.FillDirection.Horizontal
hotbarLayout.Padding = UDim.new(0.02, 0)
hotbarLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
hotbarLayout.Parent = hotbar

type HotSlot = { frame: TextButton, stroke: UIStroke, name: TextLabel, drop: TextButton }
local hotSlots: { HotSlot } = {}

local function dropRequest(area: string, slot: number)
	Remotes.DropSlot:FireServer(area, slot)
end

for i = 1, HOTBAR_N do
	local f = Instance.new("TextButton")
	f.Name = "Slot" .. i
	f.Text = ""
	f.AutoButtonColor = false
	f.Size = UDim2.fromScale(0.96 / HOTBAR_N, 1)
	f.BackgroundColor3 = EMPTY
	f.BackgroundTransparency = 0.25
	f.BorderSizePixel = 0
	f.LayoutOrder = i
	f.Parent = hotbar
	minSize(f, MIN_TAP)
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 2
	stroke.Color = Color3.fromRGB(90, 90, 100)
	stroke.Parent = f
	label(f, tostring(i), UDim2.fromScale(0.3, 0.3), UDim2.fromScale(0.04, 0.02)).TextXAlignment = Enum.TextXAlignment.Left
	local n = label(f, "", UDim2.fromScale(0.94, 0.4), UDim2.fromScale(0.03, 0.4))
	local d = button(f, "Drop", UDim2.fromScale(0.94, 0.26), UDim2.fromScale(0.03, 0.72))
	d.BackgroundColor3 = Color3.fromRGB(120, 40, 40)
	d.Visible = false
	d.ZIndex = 3
	f.Activated:Connect(function()
		Remotes.EquipSlot:FireServer(i)
	end)
	d.Activated:Connect(function()
		dropRequest("hotbar", i)
	end)
	hotSlots[i] = { frame = f, stroke = stroke, name = n, drop = d }
end

local function refreshHotbar()
	for i, s in hotSlots do
		local e = if snap then snap.hotbar[i] else false
		if e then
			local tierColor = WeaponTiers.colorOf(e.tier) :: Color3
			s.name.Text = e.name
			s.name.TextColor3 = tierColor
			s.frame.BackgroundColor3 = tierColor:Lerp(EMPTY, 0.7)
			local equipped = snap ~= nil and snap.equipped == e.id
			s.stroke.Color = if equipped then Color3.new(1, 1, 1) else tierColor
			s.stroke.Thickness = if equipped then 4 else 2
			s.drop.Visible = panelOpen
		else
			s.name.Text = ""
			s.frame.BackgroundColor3 = EMPTY
			s.stroke.Color = Color3.fromRGB(90, 90, 100)
			s.stroke.Thickness = 2
			s.drop.Visible = false
		end
	end
end

-- ===== backpack panel =====
local panel = Instance.new("Frame")
panel.Name = "BackpackPanel"
panel.AnchorPoint = Vector2.new(0.5, 0.5)
panel.Position = UDim2.fromScale(0.5, 0.42)
panel.Size = UDim2.fromScale(if isTouch then 0.5 else 0.38, if isTouch then 0.62 else 0.5)
panel.BackgroundColor3 = Color3.fromRGB(20, 20, 24)
panel.BackgroundTransparency = 0.1
panel.BorderSizePixel = 0
panel.Visible = false
panel.Parent = gui
label(panel, "Backpack", UDim2.fromScale(0.6, 0.1), UDim2.fromScale(0.03, 0.01)).TextXAlignment = Enum.TextXAlignment.Left
local closeBtn = button(panel, "X", UDim2.fromScale(0.1, 0.1), UDim2.fromScale(0.97, 0.01), Vector2.new(1, 0))
minSize(closeBtn, MIN_TAP)
local grid = Instance.new("Frame")
grid.Size = UDim2.fromScale(0.94, 0.84)
grid.Position = UDim2.fromScale(0.03, 0.14)
grid.BackgroundTransparency = 1
grid.Parent = panel
local gridLayout = Instance.new("UIGridLayout")
gridLayout.CellSize = UDim2.fromScale(0.235, 0.31)
gridLayout.CellPadding = UDim2.fromScale(0.02, 0.04)
gridLayout.SortOrder = Enum.SortOrder.LayoutOrder
gridLayout.Parent = grid

type BagSlot = { frame: Frame, name: TextLabel, count: TextLabel, drop: TextButton }
local bagSlots: { BagSlot } = {}
for i = 1, BACKPACK_MAX do
	local f = Instance.new("Frame")
	f.Name = "Bag" .. i
	f.BackgroundColor3 = EMPTY
	f.BorderSizePixel = 0
	f.LayoutOrder = i
	f.Parent = grid
	local icon = label(f, "", UDim2.fromScale(0.9, 0.28), UDim2.fromScale(0.05, 0.03)) -- text icon (glyph of the item's first letter)
	icon.TextColor3 = Color3.fromRGB(255, 220, 120)
	local n = label(f, "", UDim2.fromScale(0.94, 0.22), UDim2.fromScale(0.03, 0.31))
	local c = label(f, "", UDim2.fromScale(0.94, 0.2), UDim2.fromScale(0.03, 0.53))
	c.TextColor3 = Color3.fromRGB(200, 200, 200)
	local d = button(f, "Drop", UDim2.fromScale(0.94, 0.25), UDim2.fromScale(0.03, 0.73))
	d.BackgroundColor3 = Color3.fromRGB(120, 40, 40)
	d.Visible = false
	minSize(d, 0)
	d.Activated:Connect(function()
		dropRequest("backpack", i)
	end)
	bagSlots[i] = { frame = f, name = n, count = c, drop = d }
	f:SetAttribute("Icon", "")
	icon.Name = "Icon"
end

local function refreshBackpack()
	local visible = if snap then snap.backpackSlots else InventoryRules.CONFIG.BACKPACK_SLOTS
	for i, s in bagSlots do
		s.frame.Visible = i <= visible
		local e = if snap then snap.backpack[i] else false
		local icon = s.frame:FindFirstChild("Icon") :: TextLabel
		if e then
			s.name.Text = e.id
			s.count.Text = ("x%d / %d"):format(e.qty, e.max)
			icon.Text = string.upper(string.sub(e.id, 1, 1))
			s.drop.Visible = true
		else
			s.name.Text, s.count.Text, icon.Text = "", "", ""
			s.drop.Visible = false
		end
	end
end

local function setPanel(open: boolean)
	panelOpen = open
	panel.Visible = open
	refreshHotbar()
end

closeBtn.Activated:Connect(function()
	setPanel(false)
end)

-- On-screen toggle: right edge mid-screen, clear of the jump button (bottom-right) and thumbstick (bottom-left).
local toggle = button(gui, "Bag", UDim2.fromScale(0.07, 0.07), UDim2.fromScale(0.985, 0.5), Vector2.new(1, 0.5))
toggle.Name = "BackpackToggle"
minSize(toggle, MIN_TAP)
local toggleRatio = Instance.new("UIAspectRatioConstraint")
toggleRatio.AspectRatio = 1
toggleRatio.Parent = toggle
toggle.Activated:Connect(function()
	setPanel(not panelOpen)
end)

-- ===== input (PC convenience; touch uses the buttons above) =====
local SLOT_KEYS = { Enum.KeyCode.One, Enum.KeyCode.Two, Enum.KeyCode.Three } -- 4 and 5 are bandage and medkit (HealthHud); slot 4 by click, tap or D-pad
UserInputService.InputBegan:Connect(function(input, processed)
	if processed then
		return
	end
	if input.KeyCode == Enum.KeyCode.Tab or input.KeyCode == Enum.KeyCode.ButtonY then
		setPanel(not panelOpen)
		return
	end
	if input.KeyCode == Enum.KeyCode.DPadLeft or input.KeyCode == Enum.KeyCode.DPadRight then
		-- Gamepad: cycle the hotbar (left = previous, right = next).
		local step = if input.KeyCode == Enum.KeyCode.DPadRight then 1 else -1
		local current = 0
		for i = 1, HOTBAR_N do
			local e = snap and snap.hotbar[i]
			if e and snap and e.id == snap.equipped then
				current = i
			end
		end
		for n = 1, HOTBAR_N do
			local i = (current - 1 + step * n) % HOTBAR_N + 1
			if snap and snap.hotbar[i] then
				Remotes.EquipSlot:FireServer(i)
				return
			end
		end
		return
	end
	for i = 1, math.min(HOTBAR_N, #SLOT_KEYS) do
		if input.KeyCode == SLOT_KEYS[i] then
			Remotes.EquipSlot:FireServer(i)
			return
		end
	end
end)

-- ===== wiring =====
Remotes.InventoryChanged.OnClientEvent:Connect(function(s: any)
	if type(s) ~= "table" or type(s.hotbar) ~= "table" or type(s.backpack) ~= "table" then
		return
	end
	snap = s :: Snapshot
	refreshHotbar()
	refreshBackpack()
	refreshAmmo() -- carried ammo attribute changes with the backpack
end)

for _, key in { "HudWeaponId", "HudMag", "HudReserve", "HudReloading" } do
	player:GetAttributeChangedSignal(key):Connect(refreshAmmo)
end
for _, ammoId in AmmoTypes.AMMO_BY_CLASS do
	player:GetAttributeChangedSignal("Ammo_" .. ammoId):Connect(refreshAmmo)
end
refreshHotbar()
refreshBackpack()
refreshAmmo()
