--!strict
-- Small party panel (bottom-left): invite prompt, member list with "Join" (teleport to teammate), Leave, and an
-- optional "Invite friends" button (SocialService:PromptGameInvite) so friends can join from another server.
-- Rules are enforced on the server (PartyService). Cross-server party teleports (reserved servers) are future work.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SocialService = game:GetService("SocialService")

local Remotes = require(ReplicatedStorage:WaitForChild("Remotes"))
local player = Players.LocalPlayer

local gui = Instance.new("ScreenGui")
gui.Name = "PartyHud"
gui.ResetOnSpawn = false
gui.Parent = player:WaitForChild("PlayerGui")

local panel = Instance.new("Frame")
panel.Size = UDim2.fromOffset(200, 0)
panel.AutomaticSize = Enum.AutomaticSize.Y
panel.AnchorPoint = Vector2.new(0, 1)
panel.Position = UDim2.new(0, 10, 1, -120)
panel.BackgroundColor3 = Color3.fromRGB(20, 20, 24)
panel.BackgroundTransparency = 0.3
panel.Parent = gui
local layout = Instance.new("UIListLayout")
layout.Padding = UDim.new(0, 4)
layout.Parent = panel

local function button(text: string, cb: () -> ()): TextButton
	local b = Instance.new("TextButton")
	b.Size = UDim2.new(1, 0, 0, 28)
	b.Font = Enum.Font.GothamBold
	b.TextSize = 14
	b.TextColor3 = Color3.new(1, 1, 1)
	b.BackgroundColor3 = Color3.fromRGB(50, 50, 60)
	b.Text = text
	b.Activated:Connect(cb)
	b.Parent = panel
	return b
end

local function label(text: string)
	local l = Instance.new("TextLabel")
	l.Size = UDim2.new(1, 0, 0, 22)
	l.BackgroundTransparency = 1
	l.Font = Enum.Font.Gotham
	l.TextSize = 14
	l.TextColor3 = Color3.new(1, 1, 1)
	l.Text = text
	l.Parent = panel
end

local members: { number } = {}
local inviteFrom: number? = nil
local message = ""

local function render()
	for _, c in panel:GetChildren() do
		if not c:IsA("UIListLayout") then
			c:Destroy()
		end
	end
	if message ~= "" then
		label(message)
	end
	if inviteFrom then
		local name = Players:GetNameFromUserIdAsync(inviteFrom)
		label("Invite from " .. name)
		button("Accept", function()
			Remotes.PartyRespond:FireServer(true)
			inviteFrom = nil
			render()
		end)
		button("Decline", function()
			Remotes.PartyRespond:FireServer(false)
			inviteFrom = nil
			render()
		end)
	end
	if #members > 0 then
		label("Party")
		for _, id in members do
			local other = Players:GetPlayerByUserId(id)
			if other and other ~= player then
				button("Join " .. other.DisplayName, function()
					Remotes.PartyJoin:FireServer(other)
				end)
			end
		end
		button("Leave party", function()
			Remotes.PartyLeave:FireServer()
		end)
	end
	button("Invite friends", function()
		local ok, can = pcall(function()
			return SocialService:CanSendGameInviteAsync(player)
		end)
		if ok and can then
			pcall(function()
				SocialService:PromptGameInvite(player)
			end)
		end
	end)
end

Remotes.PartyUpdate.OnClientEvent:Connect(function(list: any, _leader: any, reason: any, fromUserId: any)
	if reason == "invited" and type(fromUserId) == "number" then
		inviteFrom = fromUserId
		message = ""
	elseif type(reason) == "string" then
		message = reason:gsub("_", " ")
	elseif type(list) == "table" then
		members = list
		message = ""
	end
	render()
end)

render()
