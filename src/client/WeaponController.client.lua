-- Client weapon input, local raycast, muzzle flash, sounds, hit marker. Roblox-only; untested outside Studio.
-- The client only REPORTS shots; the server decides ammo, hits and damage.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Debris = game:GetService("Debris")

local Weapons = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Weapons")
local WeaponConfig = require(Weapons:WaitForChild("WeaponConfig"))
local WeaponState = require(Weapons:WaitForChild("WeaponState"))

local FireRemote = ReplicatedStorage:WaitForChild("Fire")
local ReloadRemote = ReplicatedStorage:WaitForChild("Reload")
local HitConfirmRemote = ReplicatedStorage:WaitForChild("HitConfirm")

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera

local current -- { tool, weaponId, config, state }
local firing = false

-- Hit marker GUI
local gui = Instance.new("ScreenGui")
gui.Name = "WeaponHud"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.Parent = player:WaitForChild("PlayerGui")

local marker = Instance.new("TextLabel")
marker.AnchorPoint = Vector2.new(0.5, 0.5)
marker.Position = UDim2.fromScale(0.5, 0.5)
marker.Size = UDim2.fromOffset(40, 40)
marker.BackgroundTransparency = 1
marker.Text = "X"
marker.Font = Enum.Font.GothamBold
marker.TextSize = 32
marker.TextColor3 = Color3.new(1, 1, 1)
marker.TextTransparency = 1
marker.Parent = gui

local ammoLabel = Instance.new("TextLabel")
ammoLabel.AnchorPoint = Vector2.new(1, 1)
ammoLabel.Position = UDim2.new(1, -20, 1, -20)
ammoLabel.Size = UDim2.fromOffset(160, 40)
ammoLabel.BackgroundTransparency = 1
ammoLabel.TextColor3 = Color3.new(1, 1, 1)
ammoLabel.TextSize = 28
ammoLabel.Font = Enum.Font.GothamBold
ammoLabel.Text = ""
ammoLabel.Parent = gui

local function refreshAmmo()
	if not current then ammoLabel.Text = "" return end
	local st = current.state
	ammoLabel.Text = current.config.class == "melee" and "" or (st.reloading and "Reloading..." or (st.ammo .. " / " .. st.reserve))
end

local function playSound(id, parent)
	if not id or not parent then return end
	local s = Instance.new("Sound")
	s.SoundId = id
	s.Parent = parent
	s:Play()
	Debris:AddItem(s, 3)
end

local function showHitMarker(headshot, killed)
	marker.TextColor3 = (killed and Color3.fromRGB(255, 60, 60)) or (headshot and Color3.fromRGB(255, 200, 0)) or Color3.new(1, 1, 1)
	marker.TextTransparency = 0
	task.delay(0.12, function() marker.TextTransparency = 1 end)
end

local function muzzleFlash(tool)
	local handle = tool:FindFirstChild("Handle")
	local muzzle = (handle and handle:FindFirstChild("Muzzle")) or tool:FindFirstChild("Muzzle", true)
	if not muzzle or not muzzle:IsA("Attachment") then return end
	local light = muzzle:FindFirstChildOfClass("PointLight")
	if not light then
		light = Instance.new("PointLight")
		light.Color = Color3.fromRGB(255, 200, 100)
		light.Range = 10
		light.Enabled = false
		light.Parent = muzzle
	end
	light.Enabled = true
	local emitter = muzzle:FindFirstChildOfClass("ParticleEmitter")
	if emitter then emitter:Emit(8) end
	task.delay(0.05, function() light.Enabled = false end)
end

local function equip(tool)
	local id = tool:GetAttribute("WeaponId")
	local config = id and WeaponConfig.weapons[id]
	if not config then return end
	-- Local prediction only (cooldown/ammo UI); server is authoritative.
	current = { tool = tool, weaponId = id, config = config, state = WeaponState.new(config, config.magSize * 3) }
	refreshAmmo()
end

local function unequip(tool)
	if current and current.tool == tool then current = nil firing = false refreshAmmo() end
end

local function tryFire()
	if not current then return end
	local st = current.state
	local now = os.clock()
	if not st:fire(now) then return end
	local cfg = current.config

	local origin = camera.CFrame.Position
	local direction = camera.CFrame.LookVector
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { player.Character }
	local res = workspace:Raycast(origin, direction * cfg.range, params)

	local targetChar
	if res and res.Instance then
		local model = res.Instance:FindFirstAncestorOfClass("Model")
		if model and model:FindFirstChildOfClass("Humanoid") then targetChar = model end
	end

	muzzleFlash(current.tool)
	playSound(cfg.sounds and cfg.sounds.fire, current.tool:FindFirstChild("Handle"))
	refreshAmmo()
	FireRemote:FireServer(current.weaponId, direction, targetChar)
end

local function tryReload()
	if not current then return end
	if current.state:startReload(os.clock()) then
		playSound(current.config.sounds and current.config.sounds.reload, current.tool:FindFirstChild("Handle"))
		ReloadRemote:FireServer(current.weaponId)
		refreshAmmo()
	end
end

local function watchCharacter(character)
	character.ChildAdded:Connect(function(c) if c:IsA("Tool") then equip(c) end end)
	character.ChildRemoved:Connect(function(c) if c:IsA("Tool") then unequip(c) end end)
end
if player.Character then watchCharacter(player.Character) end
player.CharacterAdded:Connect(watchCharacter)

UserInputService.InputBegan:Connect(function(input, processed)
	if processed then return end
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		firing = true
		task.spawn(function()
			while firing and current do
				tryFire()
				task.wait(1 / current.config.fireRate)
			end
		end)
	elseif input.KeyCode == Enum.KeyCode.R then
		tryReload()
	end
end)
UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 then firing = false end
end)

-- Server is authoritative for ammo: sync local prediction.
ReloadRemote.OnClientEvent:Connect(function(weaponId, ammo, reserve, reloading)
	if current and current.weaponId == weaponId then
		local st = current.state
		st.ammo, st.reserve = ammo, reserve
		if not reloading then st:cancelReload() end
		refreshAmmo()
	end
end)

HitConfirmRemote.OnClientEvent:Connect(function(info)
	showHitMarker(info.headshot, info.killed)
	local cfg = WeaponConfig.weapons[info.weaponId]
	playSound(cfg and cfg.sounds and cfg.sounds.hit, gui)
end)
