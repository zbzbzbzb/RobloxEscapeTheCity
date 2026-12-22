--!strict
-- Zone HUD: zone-name banner on entering, danger pill, compass with exit marker.
-- Read-only. Listens to Remotes.ZoneChanged and the Workspace DayPhase attribute. All rules are in Shared/HudRules.
-- Health/armour (HealthHud), ammo (InventoryHud), night countdown (DayNightHud) and boss bar (BossHud) are NOT here.
-- Layout: top-right stack = clock (DayNightHud, y 8), danger pill (y 46), compass (y 78), nav rows (y 126, 3 x 18 px).
-- Nav icons (goal / vehicle / safehouse) ride on the compass strip; the rows below show label + distance. Data = NavUpdate. Banner sits at 30% height,
-- below the phase banner (20%) and above the boss win text (40%).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local Workspace = game:GetService("Workspace")

local Remotes = require(ReplicatedStorage:WaitForChild("Remotes"))
local HudRules = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("HudRules"))
local NavView = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("NavView"))

local player = Players.LocalPlayer

-- The default player list sits top-right where this stack lives.
pcall(function()
	StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, false)
end)

local gui = Instance.new("ScreenGui")
gui.Name = "ZoneHud"
gui.ResetOnSpawn = false
gui.Parent = player:WaitForChild("PlayerGui")

local function rgb(c: { number }): Color3
	return Color3.fromRGB(c[1], c[2], c[3])
end

-- ===== zone banner =====
local bannerTitle = Instance.new("TextLabel")
bannerTitle.Name = "ZoneBanner"
bannerTitle.AnchorPoint = Vector2.new(0.5, 0)
bannerTitle.Position = UDim2.fromScale(0.5, 0.3)
bannerTitle.Size = UDim2.fromOffset(520, 48)
bannerTitle.BackgroundTransparency = 1
bannerTitle.Font = Enum.Font.GothamBlack
bannerTitle.TextSize = 40
bannerTitle.TextTransparency = 1
bannerTitle.TextStrokeTransparency = 1
bannerTitle.Parent = gui

local bannerSub = Instance.new("TextLabel")
bannerSub.Name = "ZoneSubtitle"
bannerSub.AnchorPoint = Vector2.new(0.5, 0)
bannerSub.Position = UDim2.new(0.5, 0, 0.3, 48)
bannerSub.Size = UDim2.fromOffset(520, 24)
bannerSub.BackgroundTransparency = 1
bannerSub.Font = Enum.Font.GothamBold
bannerSub.TextSize = 20
bannerSub.TextColor3 = Color3.new(1, 1, 1)
bannerSub.TextTransparency = 1
bannerSub.TextStrokeTransparency = 1
bannerSub.Parent = gui

local bannerToken = 0
local function showBanner(zone: string, old: string?)
	local b = HudRules.zoneBanner(zone, old)
	if not b then
		return
	end
	bannerToken += 1
	local token = bannerToken
	bannerTitle.Text = b.title
	bannerTitle.TextColor3 = rgb(b.color)
	bannerSub.Text = b.subtitle
	bannerTitle.TextTransparency, bannerTitle.TextStrokeTransparency = 0, 0.3
	bannerSub.TextTransparency, bannerSub.TextStrokeTransparency = 0, 0.3
	task.delay(3.5, function()
		if token ~= bannerToken then
			return
		end
		bannerTitle.TextTransparency, bannerTitle.TextStrokeTransparency = 1, 1
		bannerSub.TextTransparency, bannerSub.TextStrokeTransparency = 1, 1
	end)
end

-- ===== danger pill =====
local pill = Instance.new("TextLabel")
pill.Name = "DangerPill"
pill.AnchorPoint = Vector2.new(1, 0)
pill.Position = UDim2.new(1, -8, 0, 46)
pill.Size = UDim2.fromOffset(280, 26)
pill.BackgroundColor3 = Color3.new(0, 0, 0)
pill.BackgroundTransparency = 0.45
pill.Font = Enum.Font.GothamBold
pill.TextSize = 16
pill.TextColor3 = Color3.new(1, 1, 1)
pill.Text = ""
pill.Parent = gui
local pillCorner = Instance.new("UICorner")
pillCorner.CornerRadius = UDim.new(0.5, 0)
pillCorner.Parent = pill

local currentZone: string? = nil
local function refreshDanger()
	local phase = Workspace:GetAttribute("DayPhase")
	local d = HudRules.dangerLevel(currentZone, phase)
	if d.level == 0 then
		pill.Visible = false
		return
	end
	pill.Visible = true
	pill.Text = ("%s - Danger: %s (%d/5)"):format(
		if currentZone then (HudRules.zoneBanner(currentZone, nil) :: any).title else "",
		d.label,
		d.level
	)
	pill.TextColor3 = rgb(d.color)
end

-- ===== compass =====
local compass = Instance.new("Frame")
compass.Name = "Compass"
compass.AnchorPoint = Vector2.new(1, 0)
compass.Position = UDim2.new(1, -8, 0, 78)
compass.Size = UDim2.fromOffset(280, 44)
compass.BackgroundColor3 = Color3.new(0, 0, 0)
compass.BackgroundTransparency = 0.45
compass.BorderSizePixel = 0
compass.ClipsDescendants = true
compass.Parent = gui

local heading = Instance.new("TextLabel")
heading.Size = UDim2.new(1, 0, 0, 22)
heading.BackgroundTransparency = 1
heading.Font = Enum.Font.GothamBold
heading.TextSize = 16
heading.TextColor3 = Color3.new(1, 1, 1)
heading.Parent = compass

local exitLabel = Instance.new("TextLabel")
exitLabel.Size = UDim2.new(1, 0, 0, 20)
exitLabel.Position = UDim2.fromOffset(0, 22)
exitLabel.BackgroundTransparency = 1
exitLabel.Font = Enum.Font.Gotham
exitLabel.TextSize = 14
exitLabel.TextColor3 = Color3.fromRGB(255, 220, 80)
exitLabel.Parent = compass

-- exit marker: slides along the strip within +-90 degrees of the heading
local marker = Instance.new("TextLabel")
marker.Name = "ExitMarker"
marker.AnchorPoint = Vector2.new(0.5, 0)
marker.Size = UDim2.fromOffset(20, 22)
marker.BackgroundTransparency = 1
marker.Text = "▼"
marker.Font = Enum.Font.GothamBold
marker.TextSize = 16
marker.TextColor3 = Color3.fromRGB(255, 220, 80)
marker.Parent = compass

-- nav markers: server snapshot (NavUpdate) gives positions even for targets that are not streamed in
local ICON_COLORS = {
	goal = Color3.fromRGB(255, 220, 80),
	vehicle = Color3.fromRGB(120, 200, 255),
	safehouse = Color3.fromRGB(90, 160, 255),
}
local KINDS = { "goal", "vehicle", "safehouse" }
local navIcons: { [string]: TextLabel } = {}
local navRows: { [string]: TextLabel } = {}
local navFrame = Instance.new("Frame")
navFrame.Name = "NavRows"
navFrame.AnchorPoint = Vector2.new(1, 0)
navFrame.Position = UDim2.new(1, -8, 0, 126)
navFrame.Size = UDim2.fromOffset(280, 54)
navFrame.BackgroundTransparency = 1
navFrame.Parent = gui
local navList = Instance.new("UIListLayout")
navList.Parent = navFrame
for i, kind in KINDS do
	local icon = Instance.new("TextLabel")
	icon.Name = "NavIcon_" .. kind
	icon.AnchorPoint = Vector2.new(0.5, 0)
	icon.Size = UDim2.fromOffset(20, 18)
	icon.Position = UDim2.new(0.5, 0, 0, 24)
	icon.BackgroundTransparency = 1
	icon.Font = Enum.Font.GothamBold
	icon.TextSize = 14
	icon.Text = NavView.ICONS[kind]
	icon.TextColor3 = ICON_COLORS[kind]
	icon.Visible = false
	icon.ZIndex = 3
	icon.Parent = compass
	navIcons[kind] = icon
	local row = Instance.new("TextLabel")
	row.Name = "NavRow_" .. kind
	row.LayoutOrder = i
	row.Size = UDim2.new(1, 0, 0, 18)
	row.BackgroundColor3 = Color3.new(0, 0, 0)
	row.BackgroundTransparency = 0.55
	row.BorderSizePixel = 0
	row.Font = Enum.Font.GothamBold
	row.TextSize = 13
	row.TextColor3 = ICON_COLORS[kind]
	row.TextXAlignment = Enum.TextXAlignment.Right
	row.Text = ""
	row.Visible = false
	row.Parent = navFrame
	navRows[kind] = row
end
local navSnap: any = nil
Remotes.NavUpdate.OnClientEvent:Connect(function(snap: any)
	if type(snap) == "table" then
		navSnap = snap
	end
end)

RunService.RenderStepped:Connect(function()
	local cam = Workspace.CurrentCamera
	if not cam then
		return
	end
	local look = cam.CFrame.LookVector
	local h, card = HudRules.compassHeading(look.X, look.Z)
	heading.Text = ("%s  %d°"):format(card, h)
	local char = player.Character
	local root = if char then char:FindFirstChild("HumanoidRootPart") else nil
	if root and root:IsA("BasePart") then
		local hint = HudRules.exitHint(root.Position.X, root.Position.Z)
		exitLabel.Text = hint.text
		local rel = math.clamp(HudRules.relativeAngle(h, hint.bearing), -90, 90)
		marker.Position = UDim2.fromScale(0.5 + rel / 180 * 0.9, 0)
		local shown: { [string]: boolean } = {}
		for _, e in NavView.compassEntries(navSnap, root.Position.X, root.Position.Z, h) do
			local icon, row = navIcons[e.kind], navRows[e.kind]
			shown[e.kind] = true
			icon.Visible = true
			icon.Position = UDim2.new(e.fraction, 0, 0, 24)
			icon.TextTransparency = if e.offStrip then 0.5 else 0
			row.Visible = true
			row.Text = NavView.distanceText(e)
		end
		for _, kind in KINDS do
			if not shown[kind] then
				navIcons[kind].Visible = false
				navRows[kind].Visible = false
			end
		end
	end
end)

Remotes.ZoneChanged.OnClientEvent:Connect(function(zone: any, old: any)
	if type(zone) ~= "string" then
		return
	end
	currentZone = zone
	showBanner(zone, if type(old) == "string" then old else nil)
	refreshDanger()
end)
Workspace:GetAttributeChangedSignal("DayPhase"):Connect(refreshDanger)

-- Late join / respawn: pick up the zone the server already set.
local startZone = player:GetAttribute("Zone")
if type(startZone) == "string" then
	currentZone = startZone
end
refreshDanger()
