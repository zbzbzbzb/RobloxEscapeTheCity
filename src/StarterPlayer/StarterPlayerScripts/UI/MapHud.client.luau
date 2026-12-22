--!strict
-- Map screen: M (keyboard), R1 (gamepad) or the "Map" button (always on screen, touch-sized) toggles it.
-- Draws zones and roads from the zone configs (ZoneMap) and the gate; discovered safehouses, goal, party and seen vehicles come from the
-- server's NavUpdate only, so nothing about unreached zones is drawn. Display only. Requests a fresh snapshot on open
-- through Remotes.RequestNavMap (RemoteGuard-limited on the server).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Remotes = require(ReplicatedStorage:WaitForChild("Remotes"))
local Shared = ReplicatedStorage:WaitForChild("Shared")
local ZoneMap = require(Shared:WaitForChild("ZoneMap"))
local HudRules = require(Shared:WaitForChild("HudRules"))
local NavView = require(Shared:WaitForChild("NavView"))

local player = Players.LocalPlayer
local HALF = ZoneMap.WALL_OUTER
local SIZE = 400 -- drawn at this size, then scaled to fit by UIScale

local gui = Instance.new("ScreenGui")
gui.Name = "MapHud"
gui.ResetOnSpawn = false
gui.DisplayOrder = 5
gui.Parent = player:WaitForChild("PlayerGui")

-- Open button: top-right, under the nav rows (y 126 + 54), clear of the clock / pill / compass stack.
local isTouch = UserInputService.TouchEnabled
local open = Instance.new("TextButton")
open.Name = "MapButton"
open.AnchorPoint = Vector2.new(1, 0)
open.Position = UDim2.new(1, -8, 0, 184)
open.Size = UDim2.fromOffset(if isTouch then 64 else 72, 44) -- >= 44 px tap target
open.BackgroundColor3 = Color3.fromRGB(20, 20, 26)
open.BackgroundTransparency = 0.35
open.Font = Enum.Font.GothamBold
open.TextSize = 16
open.TextColor3 = Color3.new(1, 1, 1)
open.Text = if isTouch then "Map" else "Map [M]"
open.Parent = gui

local panel = Instance.new("Frame")
panel.Name = "MapPanel"
panel.AnchorPoint = Vector2.new(0.5, 0.5)
panel.Position = UDim2.fromScale(0.5, 0.5)
panel.Size = UDim2.fromOffset(SIZE + 16, SIZE + 56)
panel.BackgroundColor3 = Color3.fromRGB(12, 12, 16)
panel.BackgroundTransparency = 0.1
panel.Visible = false
panel.Parent = gui
local fit = Instance.new("UIScale")
fit.Parent = panel

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, -60, 0, 32)
title.Position = UDim2.fromOffset(8, 4)
title.BackgroundTransparency = 1
title.Font = Enum.Font.GothamBold
title.TextSize = 18
title.TextXAlignment = Enum.TextXAlignment.Left
title.TextColor3 = Color3.new(1, 1, 1)
title.Text = "Map"
title.Parent = panel

local close = Instance.new("TextButton")
close.Name = "MapClose"
close.AnchorPoint = Vector2.new(1, 0)
close.Position = UDim2.new(1, -6, 0, 4)
close.Size = UDim2.fromOffset(44, 32)
close.BackgroundColor3 = Color3.fromRGB(70, 30, 30)
close.Font = Enum.Font.GothamBold
close.TextSize = 16
close.TextColor3 = Color3.new(1, 1, 1)
close.Text = "X"
close.Parent = panel

local canvas = Instance.new("Frame")
canvas.Name = "Canvas"
canvas.Position = UDim2.fromOffset(8, 44)
canvas.Size = UDim2.fromOffset(SIZE, SIZE)
canvas.BackgroundColor3 = Color3.fromRGB(30, 30, 30)
canvas.BorderSizePixel = 0
canvas.ClipsDescendants = true
canvas.Parent = panel

local function rect(parent: Instance, r: any, color: Color3, z: number): Frame
	local f = Instance.new("Frame")
	f.Position = UDim2.fromOffset(r.x, r.y)
	f.Size = UDim2.fromOffset(r.w, r.h)
	f.BackgroundColor3 = color
	f.BorderSizePixel = 0
	f.ZIndex = z
	f.Parent = parent
	return f
end

-- zones: biggest first so the inner ones sit on top (zone geometry is public map data, not a secret)
local configs = table.clone(ZoneMap.ZONE_CONFIGS)
table.sort(configs, function(a: any, b: any)
	return a.outerHalfSize > b.outerHalfSize
end)
for _, cfg in configs do
	local r = NavView.mapRect(0, 0, cfg.outerHalfSize * 2, cfg.outerHalfSize * 2, HALF, SIZE)
	local c: Color3 = cfg.color or Color3.fromRGB(90, 90, 90)
	local f = rect(canvas, r, c:Lerp(Color3.new(0, 0, 0), 0.55), 1)
	f.Name = "Zone_" .. cfg.name
end
for _, road in ZoneMap.getRoadSegments() do
	rect(canvas, NavView.mapRect(road.cx, road.cz, road.sx, road.sz, HALF, SIZE), Color3.fromRGB(150, 150, 150), 2).Name = road.name
end
-- the Gate in the +X wall
rect(canvas, NavView.mapRect(HudRules.GATE_X + 15, HudRules.GATE_Z, 30, ZoneMap.GATE_WIDTH, HALF, SIZE), Color3.fromRGB(255, 220, 80), 3).Name = "Gate"
local gateLabel = Instance.new("TextLabel")
gateLabel.BackgroundTransparency = 1
gateLabel.AnchorPoint = Vector2.new(1, 1)
gateLabel.Position = UDim2.fromOffset(SIZE - 2, SIZE / 2 - 8)
gateLabel.Size = UDim2.fromOffset(60, 14)
gateLabel.Font = Enum.Font.GothamBold
gateLabel.TextSize = 12
gateLabel.TextColor3 = Color3.fromRGB(255, 220, 80)
gateLabel.Text = "Gate"
gateLabel.ZIndex = 4
gateLabel.Parent = canvas

local dynamic = Instance.new("Folder")
dynamic.Name = "Dynamic"
dynamic.Parent = canvas

local STYLE = {
	safehouse = { "⌂", Color3.fromRGB(90, 160, 255) },
	goal = { "★", Color3.fromRGB(255, 220, 80) },
	vehicle = { "🚗", Color3.fromRGB(120, 200, 255) },
	party = { "●", Color3.fromRGB(90, 230, 120) },
	seen = { "🚗", Color3.fromRGB(190, 190, 190) },
}
local you = Instance.new("TextLabel")
you.Name = "You"
you.AnchorPoint = Vector2.new(0.5, 0.5)
you.Size = UDim2.fromOffset(18, 18)
you.BackgroundTransparency = 1
you.Font = Enum.Font.GothamBlack
you.TextSize = 16
you.TextColor3 = Color3.new(1, 1, 1)
you.Text = "▲"
you.ZIndex = 8
you.Parent = canvas

local navSnap: any = nil
local function redraw()
	dynamic:ClearAllChildren()
	for _, m in NavView.mapMarkers(navSnap) do
		local st = STYLE[m.kind]
		local x, y = NavView.mapPoint(m.x, m.z, HALF, SIZE)
		local l = Instance.new("TextLabel")
		l.AnchorPoint = Vector2.new(0.5, 0.5)
		l.Position = UDim2.fromOffset(x, y)
		l.Size = UDim2.fromOffset(18, 18)
		l.BackgroundTransparency = 1
		l.Font = Enum.Font.GothamBold
		l.TextSize = 16
		l.TextColor3 = st[2]
		l.Text = st[1]
		l.ZIndex = 6
		l.Parent = dynamic
		if m.kind == "party" or m.kind == "goal" then
			local n = Instance.new("TextLabel")
			n.AnchorPoint = Vector2.new(0.5, 0)
			n.Position = UDim2.new(0.5, 0, 1, 0)
			n.Size = UDim2.fromOffset(100, 12)
			n.BackgroundTransparency = 1
			n.Font = Enum.Font.Gotham
			n.TextSize = 11
			n.TextColor3 = st[2]
			n.TextStrokeTransparency = 0.4
			n.Text = m.label
			n.ZIndex = 6
			n.Parent = l
		end
	end
end
Remotes.NavUpdate.OnClientEvent:Connect(function(snap: any)
	if type(snap) == "table" then
		navSnap = snap
		if panel.Visible then
			redraw()
		end
	end
end)

local function resize()
	local cam = Workspace.CurrentCamera
	if cam then
		-- fit inside the viewport with a margin; never upscale
		fit.Scale = math.min(1, (cam.ViewportSize.Y - 16) / (SIZE + 56), (cam.ViewportSize.X - 16) / (SIZE + 16))
	end
end

local function setOpen(on: boolean)
	panel.Visible = on
	if on then
		resize()
		redraw()
		Remotes.RequestNavMap:FireServer()
	end
end

open.Activated:Connect(function()
	setOpen(not panel.Visible)
end)
close.Activated:Connect(function()
	setOpen(false)
end)
UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
	if processed then
		return
	end
	if input.KeyCode == Enum.KeyCode.M or input.KeyCode == Enum.KeyCode.ButtonR1 then
		setOpen(not panel.Visible)
	end
end)

RunService.RenderStepped:Connect(function()
	if not panel.Visible then
		return
	end
	local char = player.Character
	local root = if char then char:FindFirstChild("HumanoidRootPart") else nil
	if root and root:IsA("BasePart") then
		local x, y = NavView.mapPoint(root.Position.X, root.Position.Z, HALF, SIZE)
		you.Position = UDim2.fromOffset(x, y)
	end
end)
