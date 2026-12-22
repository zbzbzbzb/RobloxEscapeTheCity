--!strict
-- Day/night HUD. Read-only: derives countdowns from Workspace attributes
-- (DayPhase, NightStartsAt, DayStartsAt) and workspace:GetServerTimeNow(). Never sets the clock.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Remotes = require(ReplicatedStorage:WaitForChild("Remotes"))
local Config = require(ReplicatedStorage:WaitForChild("Configs"):WaitForChild("Atmosphere"):WaitForChild("DayNightConfig"))

local gui = Instance.new("ScreenGui")
gui.Name = "DayNightHud"
gui.ResetOnSpawn = false
gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")

local label = Instance.new("TextLabel")
label.Size = UDim2.fromOffset(340, 32)
label.AnchorPoint = Vector2.new(1, 0) -- top-right: top-centre belongs to BossHud
label.Position = UDim2.new(1, -8, 0, 8)
label.BackgroundColor3 = Color3.new(0, 0, 0)
label.BackgroundTransparency = 0.45
label.TextColor3 = Color3.new(1, 1, 1)
label.Font = Enum.Font.GothamBold
label.TextSize = 18
label.Text = ""
label.Parent = gui

local banner = Instance.new("TextLabel")
banner.Size = UDim2.fromOffset(400, 50)
banner.Position = UDim2.new(0.5, -200, 0.2, 0)
banner.BackgroundTransparency = 1
banner.TextColor3 = Color3.new(1, 1, 1)
banner.TextStrokeTransparency = 0.3
banner.Font = Enum.Font.GothamBlack
banner.TextSize = 36
banner.TextTransparency = 1
banner.TextStrokeTransparency = 1
banner.Text = ""
banner.Parent = gui

local BANNERS: { [string]: string } = {
	dusk = "Dusk falls...",
	night = "Night: survive!",
	dawn = "Dawn breaks",
	day = "Day",
}

local bannerToken = 0
local function showBanner(phase: string)
	local text = BANNERS[phase]
	if not text then
		return
	end
	bannerToken += 1
	local token = bannerToken
	banner.Text = text
	banner.TextTransparency = 0
	banner.TextStrokeTransparency = 0.3
	task.delay(3, function()
		if token ~= bannerToken then
			return
		end
		banner.TextTransparency = 1
		banner.TextStrokeTransparency = 1
	end)
end

local function fmt(seconds: number): string
	local s = math.max(0, math.ceil(seconds))
	return string.format("%d:%02d", s // 60, s % 60)
end

local function refresh()
	local phase = Workspace:GetAttribute("DayPhase")
	local nightAt = Workspace:GetAttribute("NightStartsAt")
	if type(phase) ~= "string" or type(nightAt) ~= "number" then
		label.Text = ""
		return
	end
	local dayAt = Workspace:GetAttribute("DayStartsAt")
	local now = Workspace:GetServerTimeNow()
	if phase == "night" then
		if type(dayAt) == "number" then
			label.Text = "Night: survive! Day in " .. fmt(dayAt - now)
		else
			-- fallback: DayStartsAt missing
			label.Text = "Night: survive! Dawn in " .. fmt(nightAt + Config.NIGHT_SECONDS - now)
		end
	elseif phase == "dawn" then
		if type(dayAt) == "number" then
			label.Text = "Dawn - day in " .. fmt(dayAt - now)
		else
			label.Text = "Dawn - night in " .. fmt(nightAt - now)
		end
	elseif phase == "dusk" then
		label.Text = "Dusk - night in " .. fmt(nightAt - now)
	else
		label.Text = "Day - night in " .. fmt(nightAt - now)
	end
end

Remotes.PhaseChanged.OnClientEvent:Connect(showBanner)
RunService.RenderStepped:Connect(refresh)
