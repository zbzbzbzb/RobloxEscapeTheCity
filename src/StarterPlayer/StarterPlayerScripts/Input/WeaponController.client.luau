--!strict
-- Sound ids come from Configs/Weapons and are PLACEHOLDERS (rbxassetid://0, silent) until HUMAN replaces them.
-- Client weapon input, muzzle flash, sounds and hit markers. The client only REPORTS shots;
-- the server decides ammo, hits and damage. Local WeaponState is prediction for the HUD only.
local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local ContextActionService = game:GetService("ContextActionService")

local Remotes = require(ReplicatedStorage:WaitForChild("Remotes"))
local WeaponConfigs = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("WeaponConfigs"))
local WeaponState = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("WeaponState"))

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera

type Current = { tool: Tool, config: any, state: WeaponState.State }
local current: Current? = nil
local firing = false

local gui = Instance.new("ScreenGui")
gui.Name = "WeaponHud"
gui.ResetOnSpawn = false
gui.Parent = player:WaitForChild("PlayerGui")

local marker = Instance.new("TextLabel")
marker.AnchorPoint = Vector2.new(0.5, 0.5)
marker.Position = UDim2.fromScale(0.5, 0.5)
marker.Size = UDim2.fromOffset(40, 40)
marker.BackgroundTransparency = 1
marker.Text = "X"
marker.Font = Enum.Font.GothamBold
marker.TextSize = 32
marker.TextTransparency = 1
marker.Parent = gui

-- The ammo counter and weapon name are drawn by UI/InventoryHud (single counter). This script only
-- publishes the local prediction as client-side player attributes for the HUD to read.
local function refreshAmmo()
	local c = current
	if not c then
		player:SetAttribute("HudWeaponId", nil)
		return
	end
	player:SetAttribute("HudWeaponId", c.config.id)
	player:SetAttribute("HudMag", if c.config.class == "Melee" then nil else c.state.ammo)
	player:SetAttribute("HudReserve", c.state.reserve)
	player:SetAttribute("HudReloading", c.state.reloading == true)
end

local function playSound(id: string?, parent: Instance?)
	if not id or not parent then
		return
	end
	local s = Instance.new("Sound")
	s.SoundId = id
	s.Parent = parent
	s:Play()
	Debris:AddItem(s, 3)
end

local function showHitMarker(headshot: boolean, killed: boolean)
	marker.TextColor3 = if killed
		then Color3.fromRGB(255, 60, 60)
		elseif headshot then Color3.fromRGB(255, 200, 0)
		else Color3.new(1, 1, 1)
	marker.TextTransparency = 0
	task.delay(0.12, function()
		marker.TextTransparency = 1
	end)
end

local function muzzleFlash(tool: Tool)
	local muzzle = tool:FindFirstChild("Muzzle", true)
	if not muzzle or not muzzle:IsA("Attachment") then
		return
	end
	local light = muzzle:FindFirstChildOfClass("PointLight")
	if not light then
		light = Instance.new("PointLight")
		light.Color = Color3.fromRGB(255, 200, 100)
		light.Range = 10
		light.Enabled = false
		light.Parent = muzzle
	end
	local l = light :: PointLight
	l.Enabled = true
	local emitter = muzzle:FindFirstChildOfClass("ParticleEmitter")
	if emitter then
		emitter:Emit(8)
	end
	task.delay(0.05, function()
		l.Enabled = false
	end)
end

local function equip(tool: Tool)
	local config = WeaponConfigs.get(tool:GetAttribute("WeaponId"))
	if config then
		current = { tool = tool, config = config, state = WeaponState.new(config, 0) } -- reserve 0 until the server's AmmoChanged on equip
		refreshAmmo()
	end
end

local function unequip(tool: Tool)
	if current and current.tool == tool then
		current = nil
		firing = false
		refreshAmmo()
	end
end

local function tryFire()
	local c = current
	if not c or not WeaponState.fire(c.state, os.clock()) then
		return
	end
	local origin = camera.CFrame.Position
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { player.Character :: Instance }
	local dir = camera.CFrame.LookVector * c.config.range
	local result = workspace:Raycast(origin, dir, params)
	local aimPoint = if result then result.Position else origin + dir
	local targetModel: Model? = nil
	if result then
		local model = result.Instance:FindFirstAncestorOfClass("Model")
		if model and model:FindFirstChildOfClass("Humanoid") then
			targetModel = model
		end
	end
	muzzleFlash(c.tool)
	playSound(c.config.sounds.fire, c.tool:FindFirstChild("Handle"))
	refreshAmmo()
	Remotes.RequestFireWeapon:FireServer(c.config.id, origin, aimPoint, targetModel)
end

local function tryReload()
	local c = current
	if c and WeaponState.startReload(c.state, os.clock()) then
		playSound(c.config.sounds.reload, c.tool:FindFirstChild("Handle"))
		Remotes.RequestReloadWeapon:FireServer(c.config.id)
		refreshAmmo()
	end
end

local function watchCharacter(character: Model)
	character.ChildAdded:Connect(function(child)
		if child:IsA("Tool") then
			equip(child)
		end
	end)
	character.ChildRemoved:Connect(function(child)
		if child:IsA("Tool") then
			unequip(child)
		end
	end)
end
if player.Character then
	watchCharacter(player.Character)
end
player.CharacterAdded:Connect(watchCharacter)

-- Fire: left mouse (PC), right trigger (gamepad), tap on the world (touch).
local function isFireInput(input: InputObject): boolean
	return input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch
		or input.KeyCode == Enum.KeyCode.ButtonR2
end

UserInputService.InputBegan:Connect(function(input, processed)
	if processed then
		return
	end
	if isFireInput(input) then
		local c = current
		if not c then
			return
		end
		if c.config.automatic == true then
			firing = true
			task.spawn(function()
				while firing and current == c do
					tryFire()
					task.wait(1 / c.config.fireRate)
				end
			end)
		else
			tryFire()
		end
	end
end)
-- Reload: R (keyboard), ButtonL1 (gamepad; ButtonX is the default prompt key), on-screen button (touch). Bound as an action so touch gets a button.
ContextActionService:BindAction("ReloadWeapon", function(_, state)
	if state == Enum.UserInputState.Begin then
		tryReload()
	end
	return Enum.ContextActionResult.Pass
end, true, Enum.KeyCode.R, Enum.KeyCode.ButtonL1)
ContextActionService:SetTitle("ReloadWeapon", "Reload")
UserInputService.InputEnded:Connect(function(input)
	if isFireInput(input) then
		firing = false
	end
end)

-- The server is authoritative for ammo: sync the local prediction.
Remotes.AmmoChanged.OnClientEvent:Connect(function(weaponId: string, ammo: number, reserve: number, reloading: boolean)
	local c = current
	if c and c.config.id == weaponId then
		c.state.ammo, c.state.reserve = ammo, reserve
		if not reloading then
			WeaponState.cancelReload(c.state)
		end
		refreshAmmo()
	end
end)

Remotes.DamageDealt.OnClientEvent:Connect(function(weaponId: string, _amount: number, headshot: boolean, killed: boolean)
	showHitMarker(headshot, killed)
	local config = WeaponConfigs.get(weaponId)
	if config then
		playSound(config.sounds.hit, gui)
	end
end)

-- Other players' shots: flash and sound on their equipped Tool.
Remotes.WeaponFired.OnClientEvent:Connect(function(shooter: Player, weaponId: string)
	local config = WeaponConfigs.get(weaponId)
	local tool = if shooter.Character then shooter.Character:FindFirstChildOfClass("Tool") else nil
	if config and tool then
		muzzleFlash(tool)
		playSound(config.sounds.fire, tool:FindFirstChild("Handle"))
	end
end)
