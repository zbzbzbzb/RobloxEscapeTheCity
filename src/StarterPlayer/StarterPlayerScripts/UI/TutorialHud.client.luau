--!strict
-- Tutorial checklist (top-left under the zone stack) with the controls that matter for the current step.
-- Display only: Remotes.TutorialUpdate from TutorialService carries the step, hint and relevant action ids.
-- Skip sends Remotes.RequestSkipTutorial; the server decides. Positions use Scale; sizes keep >= 44 px tap targets.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage:WaitForChild("Remotes"))
local Config = require(ReplicatedStorage:WaitForChild("Configs"):WaitForChild("Tutorial"):WaitForChild("TutorialConfig"))
local ControlTooltips = require(script.Parent:WaitForChild("ControlTooltips"))

local gui = Instance.new("ScreenGui")
gui.Name = "TutorialHud"
gui.ResetOnSpawn = false
gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")

local panel = Instance.new("Frame")
panel.Name = "Panel"
panel.Position = UDim2.fromScale(0.01, 0.2)
panel.Size = UDim2.fromScale(0.27, 0.34)
panel.BackgroundColor3 = Color3.fromRGB(15, 15, 20)
panel.BackgroundTransparency = 0.3
panel.Visible = false
panel.Parent = gui
local limit = Instance.new("UISizeConstraint")
limit.MinSize = Vector2.new(240, 150)
limit.MaxSize = Vector2.new(420, 300)
limit.Parent = panel

local list = Instance.new("UIListLayout")
list.Padding = UDim.new(0, 2)
list.SortOrder = Enum.SortOrder.LayoutOrder
list.Parent = panel
local pad = Instance.new("UIPadding")
pad.PaddingLeft = UDim.new(0, 8)
pad.PaddingTop = UDim.new(0, 6)
pad.PaddingRight = UDim.new(0, 8)
pad.Parent = panel

local function makeLabel(name: string, order: number, height: number, size: number, font: Enum.Font, color: Color3): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = name
	l.LayoutOrder = order
	l.Size = UDim2.new(1, 0, 0, height)
	l.BackgroundTransparency = 1
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.TextYAlignment = Enum.TextYAlignment.Top
	l.TextWrapped = true
	l.TextSize = size
	l.Font = font
	l.TextColor3 = color
	l.Parent = panel
	return l
end

local title = makeLabel("Title", 1, 26, 22, Enum.Font.GothamBold, Color3.fromRGB(255, 220, 90))
local hint = makeLabel("Hint", 2, 52, 16, Enum.Font.Gotham, Color3.fromRGB(230, 230, 230))
local tips = Instance.new("Frame")
tips.Name = "Tips"
tips.LayoutOrder = 3
tips.Size = UDim2.new(1, 0, 0, 100)
tips.BackgroundTransparency = 1
tips.Parent = panel
local tipsList = Instance.new("UIListLayout")
tipsList.SortOrder = Enum.SortOrder.LayoutOrder
tipsList.Parent = tips

local skip = Instance.new("TextButton")
skip.Name = "Skip"
skip.LayoutOrder = 4
skip.Size = UDim2.new(0.6, 0, 0, 44)
skip.BackgroundColor3 = Color3.fromRGB(70, 70, 80)
skip.TextColor3 = Color3.new(1, 1, 1)
skip.Font = Enum.Font.GothamBold
skip.TextSize = 16
skip.Text = Config.TITLE.BUTTON_SKIP
skip.Visible = Config.SKIP_ALLOWED
skip.Parent = panel
skip.Activated:Connect(function()
	Remotes.RequestSkipTutorial:FireServer()
end)

local banner = Instance.new("TextLabel")
banner.Name = "DoneBanner"
banner.AnchorPoint = Vector2.new(0.5, 0)
banner.Position = UDim2.fromScale(0.5, 0.2)
banner.Size = UDim2.fromScale(0.5, 0.08)
banner.BackgroundColor3 = Color3.fromRGB(30, 90, 40)
banner.BackgroundTransparency = 0.25
banner.TextColor3 = Color3.new(1, 1, 1)
banner.Font = Enum.Font.GothamBold
banner.TextScaled = true
banner.Visible = false
banner.Parent = gui

local last: any = nil
local shownDone = false

local function refresh()
	local u = last
	if type(u) ~= "table" then
		return
	end
	if u.visible == true then
		panel.Visible = true
		title.Text = ("%d/%d  %s"):format(tonumber(u.index) or 1, tonumber(u.total) or 1, tostring(u.title))
		hint.Text = tostring(u.hint)
		local only = if type(u.actions) == "table" then u.actions else nil
		ControlTooltips.render(tips, ControlTooltips.currentScheme(), only)
	else
		panel.Visible = false
	end
end

Remotes.TutorialUpdate.OnClientEvent:Connect(function(update: any)
	if type(update) ~= "table" then
		return
	end
	local wasVisible = panel.Visible
	last = update
	refresh()
	if update.done == true and wasVisible and not shownDone then
		shownDone = true
		banner.Text = ("%s - %s"):format(tostring(update.title), tostring(update.hint))
		banner.Visible = true
		task.delay(Config.HINT_SECONDS, function()
			banner.Visible = false
		end)
	end
end)

ControlTooltips.onSchemeChanged(function()
	refresh()
end)

-- Waypoint: a local anchored part with a billboard and a beam from the character to the step marker.
-- The marker comes from TutorialConfig by the server's TutorialStep attribute; nothing here is trusted by the server.
local player = Players.LocalPlayer
local wpPart = Instance.new("Part")
wpPart.Name = "TutorialWaypoint"
wpPart.Anchored = true
wpPart.CanCollide = false
wpPart.CanQuery = false
wpPart.CanTouch = false
wpPart.Transparency = 1
wpPart.Size = Vector3.new(1, 1, 1)
local wpAttach = Instance.new("Attachment")
wpAttach.Parent = wpPart
local bb = Instance.new("BillboardGui")
bb.Size = UDim2.fromOffset(120, 44)
bb.AlwaysOnTop = true
bb.StudsOffset = Vector3.new(0, 4, 0)
bb.Parent = wpPart
local bbText = Instance.new("TextLabel")
bbText.Size = UDim2.fromScale(1, 1)
bbText.BackgroundTransparency = 1
bbText.TextColor3 = Color3.fromRGB(255, 220, 90)
bbText.TextStrokeTransparency = 0.4
bbText.Font = Enum.Font.GothamBold
bbText.TextScaled = true
bbText.Parent = bb
local beam = Instance.new("Beam")
beam.Width0 = 0.6
beam.Width1 = 0.6
beam.FaceCamera = true
beam.Color = ColorSequence.new(Color3.fromRGB(255, 220, 90))
beam.Transparency = NumberSequence.new(0.35)
beam.Attachment1 = wpAttach
local shownFor: string? = nil

local function markerFor(stepId: string): any?
	for _, step in Config.STEPS do
		if step.id == stepId then
			return step.marker
		end
	end
	return nil
end

local function groundY(x: number, z: number): number
	local hit = workspace:Raycast(Vector3.new(x, 500, z), Vector3.new(0, -1000, 0))
	return if hit then hit.Position.Y else 5
end

local function updateWaypoint()
	local id = player:GetAttribute("TutorialStep")
	local marker = if type(id) == "string" and id ~= "Done" and gui.Enabled and panel.Visible then markerFor(id) else nil
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not marker or not root or not root:IsA("BasePart") then
		wpPart.Parent = nil
		beam.Parent = nil
		shownFor = nil
		return
	end
	if shownFor ~= id then
		shownFor = id :: string
		wpPart.Position = Vector3.new(marker.x, groundY(marker.x, marker.z) + 2, marker.z)
		bbText.Text = tostring(last and last.title or id)
		wpPart.Parent = workspace
	end
	local rootAttach = root:FindFirstChild("TutorialBeamAttachment")
	if not rootAttach then
		rootAttach = Instance.new("Attachment")
		rootAttach.Name = "TutorialBeamAttachment"
		rootAttach.Parent = root
	end
	beam.Attachment0 = rootAttach :: Attachment
	beam.Parent = wpPart
	local dist = (root.Position - wpPart.Position).Magnitude
	bbText.Text = ("%s (%d m)"):format(tostring(last and last.title or id), math.floor(dist))
end

task.spawn(function()
	while true do
		updateWaypoint()
		task.wait(0.5)
	end
end)
