--!strict
-- Client helper (ModuleScript, no UI of its own): which control scheme is active and how to draw a tooltip list.
-- Texts come from Configs/Tutorial/TutorialConfig through Shared/TutorialRules, so they stay in one place.
-- TitleScreen (Controls page) and TutorialHud (step hints) both use it.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local TutorialRules = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("TutorialRules"))

local ControlTooltips = {}

local SCHEME_NAMES: { [string]: string } = { KeyboardMouse = "Keyboard and mouse", Touch = "Touch", Gamepad = "Gamepad" }

function ControlTooltips.currentScheme(): string
	return TutorialRules.schemeFor(
		UserInputService.TouchEnabled,
		UserInputService.KeyboardEnabled,
		UserInputService.GamepadEnabled,
		UserInputService:GetLastInputType().Name
	)
end

function ControlTooltips.schemeName(scheme: string): string
	return SCHEME_NAMES[scheme] or scheme
end

-- Calls `callback(scheme)` whenever the player switches device. Returns the connection.
function ControlTooltips.onSchemeChanged(callback: (string) -> ()): RBXScriptConnection
	local last = ControlTooltips.currentScheme()
	return UserInputService.LastInputTypeChanged:Connect(function()
		local now = ControlTooltips.currentScheme()
		if now ~= last then
			last = now
			callback(now)
		end
	end)
end

-- Fills `parent` with one "Label  -  key" row per action. `only` limits and orders by action id when given.
function ControlTooltips.render(parent: GuiObject, scheme: string, only: { string }?)
	for _, child in parent:GetChildren() do
		if child:IsA("TextLabel") then
			child:Destroy()
		end
	end
	local list = TutorialRules.tooltipList(scheme)
	local shown = list
	if only and #only > 0 then
		shown = {}
		for _, id in only do
			for _, row in list do
				if row.id == id then
					table.insert(shown, row)
				end
			end
		end
	end
	for i, row in shown do
		local label = Instance.new("TextLabel")
		label.Name = "Tip_" .. row.id
		label.LayoutOrder = i
		label.Size = UDim2.new(1, 0, 0, 24)
		label.BackgroundTransparency = 1
		label.TextXAlignment = Enum.TextXAlignment.Left
		label.TextColor3 = Color3.fromRGB(235, 235, 235)
		label.Font = Enum.Font.Gotham
		label.TextSize = 18
		label.Text = ("%s:  %s"):format(row.label, row.text)
		label.Parent = parent
	end
end

return ControlTooltips
