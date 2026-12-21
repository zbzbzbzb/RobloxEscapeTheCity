--!strict
-- How players obtain super weapons: hidden bunkers (keycard), a switch puzzle, a boss drop and crafting.
-- Everything is built in code from Configs/Weapons/SuperWeaponSources under workspace.Map.SuperWeapons.
-- Decisions live in Shared/SuperWeaponUnlock (pure); this service owns the Instances and player state.
-- Per-player state is kept as Player attributes: Key_<Name> (true), Part_<Name> (count), Super_<WeaponId> (true).
-- It is not saved yet (DataStore task); on rejoin the player starts again.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Remotes = require(ReplicatedStorage.Remotes)
local Sources = require(ReplicatedStorage.Configs.Weapons.SuperWeaponSources)
local Balance = require(ReplicatedStorage.Configs.Monsters.CombatBalanceConfig)
local SuperWeaponUnlock = require(ReplicatedStorage.Shared.SuperWeaponUnlock)
local WeaponConfigs = require(ReplicatedStorage.Shared.WeaponConfigs)
local InventoryService = require(script.Parent.InventoryService)
local SaveService = require(script.Parent.SaveService)
local SaveRules = require(ReplicatedStorage.Shared.SaveRules)

local started = false
local root: Folder? = nil
local taken: { [Player]: { [string]: boolean } } = {} -- one-time pickups already collected, per player
local puzzleProgress: { [Player]: { [string]: number } } = {}
local bossDamage: { [Model]: { [number]: number } } = {} -- boss -> userId -> damage dealt

local SuperWeaponService = {}

local function notice(player: Player, text: string)
	Remotes.SuperWeaponNotice:FireClient(player, text)
end

local function groundY(x: number, z: number): number
	local result = Workspace:Raycast(Vector3.new(x, 300, z), Vector3.new(0, -600, 0))
	return if result then result.Position.Y else 0
end

local function makePart(name: string, size: Vector3, x: number, z: number, lift: number, color: Color3, parent: Instance): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.Position = Vector3.new(x, groundY(x, z) + lift + size.Y / 2, z)
	part.Color = color
	part.Anchored = true
	part.Material = Enum.Material.Metal
	part.Parent = parent
	return part
end

local function addLabel(part: BasePart, text: string)
	local gui = Instance.new("BillboardGui")
	gui.Name = "Label"
	gui.Size = UDim2.fromOffset(220, 40)
	gui.StudsOffset = Vector3.new(0, 3, 0)
	gui.MaxDistance = 40
	gui.Parent = part
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = text
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextStrokeTransparency = 0.3
	label.TextScaled = true
	label.Font = Enum.Font.GothamBold
	label.Parent = gui
end

local function addPrompt(part: BasePart, action: string, object: string, onTriggered: (Player) -> ())
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = action
	prompt.ObjectText = object
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.Parent = part
	prompt.Triggered:Connect(onTriggered)
end

local function isAlive(character: Model?): boolean
	if not character then
		return false
	end
	local hum = character:FindFirstChildOfClass("Humanoid")
	return hum ~= nil and hum.Health > 0 and character:FindFirstChild("HumanoidRootPart") ~= nil
end

local function ownsWeapon(player: Player, weaponId: string): boolean
	local backpack = player:FindFirstChildOfClass("Backpack")
	local character = player.Character
	for _, holder in { backpack, character } do
		if holder then
			for _, child in holder:GetChildren() do
				if child:IsA("Tool") and child:GetAttribute("WeaponId") == weaponId then
					return true
				end
			end
		end
	end
	return false
end

local function distanceTo(player: Player, part: BasePart): number
	local character = player.Character
	local hrp = if character then character:FindFirstChild("HumanoidRootPart") else nil
	return if hrp and hrp:IsA("BasePart") then (hrp.Position - part.Position).Magnitude else math.huge
end

-- Server-side gate for every prompt: alive, not downed, within range, does not already own `weaponId` (if given).
local function canUse(player: Player, part: BasePart, weaponId: string?): boolean
	local ok = SuperWeaponUnlock.canClaim(
		distanceTo(player, part),
		Sources.INTERACT_RANGE,
		isAlive(player.Character),
		player:GetAttribute("Downed"),
		weaponId ~= nil and ownsWeapon(player, weaponId)
	)
	return ok
end

-- Gives the Tool. Returns false if the weapon is unknown or the player is already holding it.
function SuperWeaponService.grant(player: Player, weaponId: string): boolean
	local config = WeaponConfigs.get(weaponId)
	local backpack = player:FindFirstChildOfClass("Backpack")
	if not config or config.tier ~= "Super" or not backpack or ownsWeapon(player, weaponId) then
		return false
	end
	-- Goes through the inventory (slot limit). A full hotbar swaps with the held weapon; the old one drops as a pickup.
	local status = InventoryService.addWeapon(player, weaponId, true)
	if status ~= "added" and status ~= "swapped" then
		return false
	end
	player:SetAttribute("Super_" .. weaponId, true)
	SaveService.markDirty(player)
	notice(player, ("You found the %s!"):format(config.name))
	return true
end

local function keysOf(player: Player): { [string]: boolean }
	local keys: { [string]: boolean } = {}
	for name in Sources.KEYS do
		keys[name] = player:GetAttribute("Key_" .. name) == true
	end
	return keys
end

local function partsOf(player: Player): { [string]: number }
	local parts: { [string]: number } = {}
	for name in Sources.PARTS do
		local n = player:GetAttribute("Part_" .. name)
		parts[name] = if type(n) == "number" then n else 0
	end
	return parts
end

-- One-time-per-player pickup for keycards and crafting parts (the part stays for other players).
local function buildPickup(parent: Instance, token: string, label: string, x: number, z: number, color: Color3, onTake: (Player) -> boolean?)
	local part = makePart("Pickup_" .. token, Vector3.new(1.5, 1.5, 1.5), x, z, 1, color, parent)
	part.Material = Enum.Material.Neon
	part.CanCollide = false
	addLabel(part, label)
	addPrompt(part, "Take", label, function(player)
		local mine = taken[player]
		if not mine then
			mine = {}
			taken[player] = mine
		end
		local ok = SuperWeaponUnlock.canClaim(
			distanceTo(player, part),
			Sources.INTERACT_RANGE,
			isAlive(player.Character),
			player:GetAttribute("Downed"),
			mine[token] == true
		)
		if not ok then
			return
		end
		if onTake(player) == false then
			return -- could not be given (e.g. backpack full): stays takeable
		end
		mine[token] = true
		notice(player, ("Picked up: %s"):format(label))
	end)
end

local function buildBunker(parent: Instance, weaponId: string, src: any)
	-- Looks like a manhole cover: no label, no marker. The hint text is the only clue.
	local hatch = makePart("ManholeCover", Vector3.new(6, 0.6, 6), src.x, src.z, 0, Color3.fromRGB(70, 70, 70), parent)
	hatch:SetAttribute("WeaponId", weaponId)
	addPrompt(hatch, "Open hatch", "Sealed hatch", function(player)
		if not canUse(player, hatch, weaponId) then
			return
		end
		local ok, missing = SuperWeaponUnlock.hasKeys(keysOf(player), src.requiresKeys)
		if not ok then
			notice(player, ("The hatch is locked. You need the %s."):format(tostring(missing)))
			return
		end
		SuperWeaponService.grant(player, weaponId)
	end)
end

local function buildPuzzle(parent: Instance, weaponId: string, src: any)
	local folder = Instance.new("Folder")
	folder.Name = "Puzzle_" .. weaponId
	folder.Parent = parent
	local note = makePart("ClueNote", Vector3.new(6, 4, 0.4), src.x, src.z, 2, Color3.fromRGB(200, 190, 150), folder)
	addLabel(note, src.clue)
	for i, name in ipairs(src.switches) do
		local angle = (i - 1) * math.pi / 2
		local sx, sz = src.x + math.cos(angle) * 12, src.z + math.sin(angle) * 12
		local lever = makePart(name, Vector3.new(2, 4, 2), sx, sz, 0, Color3.fromRGB(180, 60, 40), folder)
		addLabel(lever, name)
		addPrompt(lever, "Pull", name, function(player)
			if not canUse(player, lever, weaponId) then
				return
			end
			local mine = puzzleProgress[player]
			if not mine then
				mine = {}
				puzzleProgress[player] = mine
			end
			local progress, result = SuperWeaponUnlock.advancePuzzle(mine[weaponId] or 0, src.solution, name)
			mine[weaponId] = progress
			if result == "solved" then
				SuperWeaponService.grant(player, weaponId)
			elseif result == "reset" then
				notice(player, "The breakers trip. Start again.")
			else
				notice(player, ("Breaker %d of %d is holding."):format(progress, #src.solution))
			end
		end)
	end
end

local function buildWorkbench(parent: Instance, weaponId: string, src: any)
	local bench = makePart("Workbench", Vector3.new(8, 3, 4), src.x, src.z, 0, Color3.fromRGB(90, 70, 40), parent)
	addLabel(bench, src.name)
	addPrompt(bench, "Craft", src.name, function(player)
		if not canUse(player, bench, weaponId) then
			return
		end
		local parts = partsOf(player)
		local ok, missing = SuperWeaponUnlock.canCraft(parts, src.recipe)
		if not ok then
			notice(player, ("Missing part: %s"):format(tostring(missing)))
			return
		end
		local left = SuperWeaponUnlock.craft(parts, src.recipe)
		if left and SuperWeaponService.grant(player, weaponId) then
			for name, n in left do
				local have = InventoryService.countOf(player, name)
				if n < have then
					InventoryService.consume(player, name, have - n)
				end
			end
		end
	end)
end

-- Drops the boss reward for everyone who did enough damage (co-op: no loot stealing).
local function onBossDied(model: Model, weaponId: string)
	local damage = bossDamage[model] or {}
	bossDamage[model] = nil
	for _, userId in SuperWeaponUnlock.bossDropRecipients(damage, Sources.BOSS_MIN_SHARE) do
		local player = Players:GetPlayerByUserId(userId :: number)
		if player then
			SuperWeaponService.grant(player, weaponId)
		end
	end
end

local function watchBoss(model: Model, weaponId: string)
	local hum = model:FindFirstChildOfClass("Humanoid")
	if not hum then
		return
	end
	hum.Died:Once(function()
		onBossDied(model, weaponId)
	end)
end

-- Placeholder boss so the drop can be tested before the monster spawner exists.
local function buildBoss(parent: Instance, weaponId: string, src: any)
	local profile = (Balance.MONSTERS :: { [string]: any })[src.boss]
	if not profile then
		warn("[SuperWeaponService] unknown boss " .. tostring(src.boss))
		return
	end
	local function spawnBoss()
		local model = Instance.new("Model")
		model.Name = src.boss
		local hrp = makePart("HumanoidRootPart", Vector3.new(8, 12, 6), src.x, src.z, 0, Color3.fromRGB(90, 20, 20), model)
		hrp.Anchored = true
		local head = makePart("Head", Vector3.new(5, 3, 5), src.x, src.z, 12, Color3.fromRGB(120, 30, 30), model)
		head.Anchored = true
		local hum = Instance.new("Humanoid")
		hum.MaxHealth = profile.hp
		hum.Health = profile.hp
		hum.Parent = model
		model.PrimaryPart = hrp
		model:SetAttribute("MonsterId", src.boss)
		model:SetAttribute("NightMonster", false)
		model.Parent = parent
		CollectionService:AddTag(model, "SuperBoss")
		watchBoss(model, weaponId)
		hum.Died:Once(function()
			task.delay(Sources.BOSS_RESPAWN_SECONDS, function()
				model:Destroy()
				if started then
					spawnBoss()
				end
			end)
		end)
	end
	spawnBoss()
end

-- False in vertical-slice mode, where Main never starts this service. WeaponService checks this before every call.
function SuperWeaponService.isStarted(): boolean
	return started
end

-- Called by WeaponService after it applies damage to a model, so bosses know who earned the drop.
function SuperWeaponService.recordDamage(model: Model, player: Player, amount: number)
	if not CollectionService:HasTag(model, "SuperBoss") or amount ~= amount or amount <= 0 then
		return
	end
	local perBoss = bossDamage[model]
	if not perBoss then
		perBoss = {}
		bossDamage[model] = perBoss
	end
	perBoss[player.UserId] = (perBoss[player.UserId] or 0) + amount
end

-- Safe to call more than once. Call after MapBuilder.build().
-- Save hooks: ownership is the Super_<id> attribute. On load the owned weapons are handed back out once the inventory is
-- ready; a weapon that finds no free hotbar slot stays owned (attribute kept, saved again) and is not lost.
local function applySave(player: Player, profile: any)
	for _, id in profile.superWeapons do
		player:SetAttribute("Super_" .. id, true)
	end
	task.spawn(function()
		for _ = 1, 60 do
			if player.Parent ~= Players then
				return
			end
			if player.Character and InventoryService.getState(player) and player:FindFirstChildOfClass("Backpack") then
				break
			end
			task.wait(0.5)
		end
		for _, id in profile.superWeapons do
			if player.Parent == Players then
				SuperWeaponService.grant(player, id)
			end
		end
	end)
end

local function exportSave(player: Player, profile: any)
	local owned: { string } = {}
	for id in SaveRules.validSuperWeapons() do
		if player:GetAttribute("Super_" .. id) == true then
			table.insert(owned, id)
		end
	end
	table.sort(owned)
	profile.superWeapons = owned
end

function SuperWeaponService.start()
	if started then
		return
	end
	started = true
	SaveService.registerHook("superWeapons", applySave, exportSave)
	local map = Workspace:FindFirstChild("Map") or Workspace
	local folder = Instance.new("Folder")
	folder.Name = "SuperWeapons"
	folder.Parent = map
	root = folder

	for weaponId, src in Sources.SOURCES do
		if src.type == "Bunker" then
			buildBunker(folder, weaponId, src)
		elseif src.type == "Puzzle" then
			buildPuzzle(folder, weaponId, src)
		elseif src.type == "BossDrop" then
			buildBoss(folder, weaponId, src)
		elseif src.type == "Crafting" then
			buildWorkbench(folder, weaponId, src)
		end
	end
	for name, spot in Sources.KEYS do
		buildPickup(folder, "Key_" .. name, name, spot.x, spot.z, Color3.fromRGB(255, 214, 0), function(player)
			player:SetAttribute("Key_" .. name, true)
			return true
		end)
	end
	for name, spots in Sources.PARTS do
		for i, spot in ipairs(spots) do
			buildPickup(folder, ("Part_%s_%d"):format(name, i), name, spot.x, spot.z, Color3.fromRGB(0, 229, 255), function(player)
				if InventoryService.addItem(player, name, 1) < 1 then
					notice(player, "Backpack full")
					return false
				end
				return true
			end)
		end
	end
	Players.PlayerRemoving:Connect(function(player)
		taken[player] = nil
		puzzleProgress[player] = nil
	end)
end

return SuperWeaponService
