--!strict
-- Title screen shown on join: Play, Controls (tooltips for the active device) and Skip tutorial.
-- It only covers the world with a menu; the server keeps running, so nothing is paused. Display and requests only.
local Players = game:GetService("Players")
local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage:WaitForChild("Remotes"))
local Config = require(ReplicatedStorage:WaitForChild("Configs"):WaitForChild("Tutorial"):WaitForChild("TutorialConfig"))
local ControlTooltips = require(script.Parent:WaitForChild("ControlTooltips"))

local T = Config.TITLE

local gui = Instance.new("ScreenGui")
gui.Name = "TitleScreen"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 100
local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
gui.Parent = playerGui

-- Hide every other HUD until Play is pressed; remember which were enabled so we restore only those.
local hidden: { [ScreenGui]: boolean } = {}
local hudHeld = true
local function holdGui(child: Instance)
	if child:IsA("ScreenGui") and child ~= gui and hudHeld and child.Enabled then
		hidden[child] = true
		child.Enabled = false
	end
end
for _, child in playerGui:GetChildren() do
	holdGui(child)
end
playerGui.ChildAdded:Connect(holdGui)
local function releaseHud()
	hudHeld = false
	for g in hidden do
		g.Enabled = true
	end
	table.clear(hidden)
	GuiService.SelectedObject = nil
end

local back = Instance.new("Frame")
back.Size = UDim2.fromScale(1, 1)
back.BackgroundColor3 = Color3.fromRGB(8, 8, 12)
back.BackgroundTransparency = 0.05
back.Parent = gui

local function label(parent: Instance, text: string, y: number, h: number, size: number, font: Enum.Font): TextLabel
	local l = Instance.new("TextLabel")
	l.AnchorPoint = Vector2.new(0.5, 0)
	l.Position = UDim2.fromScale(0.5, y)
	l.Size = UDim2.fromScale(0.8, h)
	l.BackgroundTransparency = 1
	l.TextColor3 = Color3.new(1, 1, 1)
	l.Font = font
	l.TextScaled = true
	l.Text = text
	l.Parent = parent
	local c = Instance.new("UITextSizeConstraint")
	c.MaxTextSize = size
	c.Parent = l
	return l
end

local function button(parent: Instance, text: string, y: number): TextButton
	local b = Instance.new("TextButton")
	b.AnchorPoint = Vector2.new(0.5, 0)
	b.Position = UDim2.fromScale(0.5, y)
	b.Size = UDim2.fromScale(0.3, 0.09)
	b.BackgroundColor3 = Color3.fromRGB(60, 60, 75)
	b.TextColor3 = Color3.new(1, 1, 1)
	b.Font = Enum.Font.GothamBold
	b.TextScaled = true
	b.Text = text
	b.Parent = parent
	local min = Instance.new("UISizeConstraint")
	min.MinSize = Vector2.new(160, 44) -- comfortable tap target
	min.Parent = b
	return b
end

local main = Instance.new("Frame")
main.Name = "Main"
main.Size = UDim2.fromScale(1, 1)
main.BackgroundTransparency = 1
main.Parent = back
label(main, T.GAME_NAME, 0.12, 0.2, 72, Enum.Font.GothamBlack)
label(main, T.TAGLINE, 0.34, 0.07, 28, Enum.Font.Gotham)
local play = button(main, T.BUTTON_PLAY, 0.5)
local tutorial = button(main, T.BUTTON_TUTORIAL or "Tutorial", 0.6)
local controls = button(main, T.BUTTON_CONTROLS, 0.7)
local skip = button(main, T.BUTTON_SKIP, 0.8)
skip.Visible = Config.SKIP_ALLOWED

local page = Instance.new("Frame")
page.Name = "ControlsPage"
page.Size = UDim2.fromScale(1, 1)
page.BackgroundTransparency = 1
page.Visible = false
page.Parent = back
local pageTitle = label(page, "Controls", 0.06, 0.1, 44, Enum.Font.GothamBold)
local list = Instance.new("Frame")
list.AnchorPoint = Vector2.new(0.5, 0)
list.Position = UDim2.fromScale(0.5, 0.2)
list.Size = UDim2.fromScale(0.6, 0.55)
list.BackgroundTransparency = 1
list.Parent = page
local layout = Instance.new("UIListLayout")
layout.SortOrder = Enum.SortOrder.LayoutOrder
layout.Parent = list
local backButton = button(page, T.BUTTON_BACK, 0.82)

local function refreshControls()
	local scheme = ControlTooltips.currentScheme()
	pageTitle.Text = "Controls: " .. ControlTooltips.schemeName(scheme)
	ControlTooltips.render(list, scheme, nil)
end
ControlTooltips.onSchemeChanged(refreshControls)

-- Gamepad: focus a button so the stick/D-pad and A work; refocus when a page changes.
local function focus(b: GuiObject)
	if UserInputService.GamepadEnabled or UserInputService:GetLastInputType().Name:find("Gamepad") then
		GuiService.SelectedObject = b
	end
end
for _, b in { play, tutorial, controls, skip, backButton } do
	b.Selectable = true
end
focus(play)

local tutorialDone = false
play.Activated:Connect(function()
	gui.Enabled = false
	releaseHud()
end)
-- Tutorial: start (or replay) shows the checklist. The server only re-sends its state here (TutorialStart);
-- it does not reset a finished tutorial, so Replay shows the controls and the last state again.
tutorial.Activated:Connect(function()
	Remotes.TutorialStart:FireServer()
	if tutorialDone then
		refreshControls()
		main.Visible = false
		page.Visible = true
		focus(backButton)
	else
		gui.Enabled = false
		releaseHud()
	end
end)
controls.Activated:Connect(function()
	refreshControls()
	main.Visible = false
	page.Visible = true
	focus(backButton)
end)
backButton.Activated:Connect(function()
	page.Visible = false
	main.Visible = true
	focus(play)
end)
skip.Activated:Connect(function()
	Remotes.RequestSkipTutorial:FireServer()
	gui.Enabled = false
	releaseHud()
end)

-- A returning player (tutorial already saved as done) does not need the Skip button.
Remotes.TutorialUpdate.OnClientEvent:Connect(function(update: any)
	if type(update) == "table" and update.done == true then
		tutorialDone = true
		skip.Visible = false
		tutorial.Text = T.BUTTON_REPLAY or "Replay Tutorial"
	end
end)
