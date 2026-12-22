--!strict
-- Server-authoritative inventory. Per-player state lives in Shared/InventoryRules (hotbar = weapons, backpack = items).
-- This is the ONLY place that parents a weapon Tool into a player's Backpack, so the slot limit cannot be bypassed:
--   LootService / SuperWeaponService call addWeapon / addItem; a Tool that shows up in a Backpack without a hotbar slot
--   is destroyed (see watchBackpack).
-- Mirrors the backpack into player attributes the other systems already read:
--   Bandage/Medkit -> Item_<Name>, ammo ids -> Ammo_<Id>, crafting parts -> Part_<Name>.
--   If another script writes one of these attributes, the change is reconciled: a lower value consumes the difference
--   from the backpack, a higher value is reverted (only addItem can add).
-- Client -> server remotes (type-checked, rate-limited): EquipSlot(slot), MoveSlot(area, from, to), DropSlot(area, slot, qty?).
-- Server -> client: InventoryChanged(snapshot).
-- LootService registers two hooks (configure) so this module never requires it: makeTool and spawnDrop.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage.Remotes)
local AmmoTypes = require(ReplicatedStorage.Shared.AmmoTypes)
local HealthConfig = require(ReplicatedStorage.Configs.Health.HealthConfig)
local InventoryRules = require(ReplicatedStorage.Shared.InventoryRules)
local WeaponConfigs = require(ReplicatedStorage.Shared.WeaponConfigs)
local SuperWeaponSources = require(ReplicatedStorage.Configs.Weapons.SuperWeaponSources)
local RemoteGuard = require(script.Parent.RemoteGuard)
local GuardRules = require(ReplicatedStorage.Shared.RemoteGuardRules)
local GamePassRules = require(ReplicatedStorage.Shared.GamePassRules)

local MIN_REQUEST_INTERVAL = 0.15 -- seconds between requests per player per remote
local DROP_FORWARD = 4 -- studs in front of the player

export type Hooks = {
	makeTool: (weaponId: string) -> Tool?,
	spawnDrop: (drop: { category: string, item: string, qty: number }, position: Vector3) -> (),
}

local states: { [Player]: InventoryRules.State } = {}
local lastRequest: { [Player]: { [string]: number } } = {}
local mirroring: { [Player]: boolean } = {}
local hooks: Hooks? = nil
local started = false

local InventoryService = {}

-- Per-player inventory config: the base config with the backpack size of the Bigger Backpack pass. The pass is read from the
-- Pass_BiggerBackpack attribute, which only GamePassService (server) sets after UserOwnsGamePassAsync. Without the pass the size
-- falls back to 8, but never below the highest slot that still holds an item: losing the pass never deletes anything, it only
-- stops new items from going into slots beyond the base size (see canDepositSlot / backpackFree).
local configs: { [Player]: { [string]: any } } = {}
local function configOf(player: Player): any
	local state = states[player]
	local owned = if player:GetAttribute("Pass_BiggerBackpack") == true then { BiggerBackpack = true } else {}
	local passSlots = GamePassRules.backpackSlots(owned)
	local slots = GamePassRules.visibleSlots(passSlots, if state then state.backpack else nil)
	local c = configs[player]
	if not c then
		c = {}
		for k, v in InventoryRules.CONFIG do
			c[k] = v
		end
		configs[player] = c
	end
	c.BACKPACK_SLOTS = slots
	c.PASS_BACKPACK_SLOTS = passSlots
	return c
end

-- Config for NEW items (add/canAdd): only the slots inside the owned size, so a lapsed pass blocks new deposits.
local addConfigs: { [Player]: { [string]: any } } = {}
local function addConfigOf(player: Player): any
	local full = configOf(player)
	local c = addConfigs[player]
	if not c then
		c = {}
		addConfigs[player] = c
	end
	for k, v in full do
		c[k] = v
	end
	c.BACKPACK_SLOTS = full.PASS_BACKPACK_SLOTS
	return c
end

function InventoryService.addConfigOf(player: Player): any
	return addConfigOf(player)
end

function InventoryService.configOf(player: Player): any
	return configOf(player)
end

-- ===== attribute mirror =====
local function attributeKeyOf(id: string): string?
	if HealthConfig.HEALING_ITEMS[id] ~= nil then
		return "Item_" .. id
	elseif SuperWeaponSources.PARTS[id] ~= nil then
		return "Part_" .. id
	end
	for _, ammo in AmmoTypes.AMMO_BY_CLASS do
		if ammo == id then
			return "Ammo_" .. id
		end
	end
	return nil
end

-- every id that has a mirrored attribute
local function mirroredIds(): { string }
	local ids: { string } = {}
	for id in HealthConfig.HEALING_ITEMS do
		table.insert(ids, id)
	end
	for id in SuperWeaponSources.PARTS do
		table.insert(ids, id)
	end
	local seen: { [string]: boolean } = {}
	for _, ammo in AmmoTypes.AMMO_BY_CLASS do
		if ammo ~= "None" and not seen[ammo] then
			seen[ammo] = true
			table.insert(ids, ammo)
		end
	end
	return ids
end

local function mirror(player: Player, state: InventoryRules.State)
	mirroring[player] = true
	for _, id in mirroredIds() do
		local key = attributeKeyOf(id)
		if key then
			local n = InventoryRules.countOf(state, id)
			if player:GetAttribute(key) ~= n then
				player:SetAttribute(key, n)
			end
		end
	end
	mirroring[player] = false
end

-- ===== snapshot to client =====
local function heldWeaponId(player: Player): string?
	local character = player.Character
	local tool = if character then character:FindFirstChildOfClass("Tool") else nil
	local id = if tool then tool:GetAttribute("WeaponId") else nil
	return if type(id) == "string" then id else nil
end

local function snapshot(player: Player, state: InventoryRules.State)
	local cfg = configOf(player)
	local hotbar = {}
	for i = 1, cfg.HOTBAR_SLOTS do
		local id = state.hotbar[i]
		local weapon = if id then WeaponConfigs.get(id) else nil
		hotbar[i] = if id then { id = id, name = if weapon then weapon.name else id, tier = if weapon then weapon.tier else "Common" } else false
	end
	local backpack = {}
	for i = 1, cfg.BACKPACK_SLOTS do
		local e = state.backpack[i]
		backpack[i] = if e then { id = e.id, qty = e.qty, max = InventoryRules.stackMax(e.id) } else false
	end
	return { hotbar = hotbar, backpack = backpack, equipped = heldWeaponId(player), hotbarSlots = cfg.HOTBAR_SLOTS, backpackSlots = cfg.BACKPACK_SLOTS }
end

local function publish(player: Player)
	local state = states[player]
	if not state then
		return
	end
	mirror(player, state)
	player:SetAttribute("HotbarFull", InventoryRules.hotbarCount(state) >= InventoryRules.CONFIG.HOTBAR_SLOTS)
	Remotes.InventoryChanged:FireClient(player, snapshot(player, state))
end

-- ===== tools =====
local function findTool(player: Player, weaponId: string): Tool?
	for _, holder in { player:FindFirstChildOfClass("Backpack"), player.Character } do
		if holder then
			for _, child in holder:GetChildren() do
				if child:IsA("Tool") and child:GetAttribute("WeaponId") == weaponId then
					return child
				end
			end
		end
	end
	return nil
end

local function removeTool(player: Player, weaponId: string)
	local tool = findTool(player, weaponId)
	if tool then
		tool:Destroy()
	end
end

-- Creates a missing Tool for every hotbar weapon (after respawn the Backpack is empty again; loot is kept).
local function syncTools(player: Player)
	local state = states[player]
	local backpack = player:FindFirstChildOfClass("Backpack")
	if not state or not backpack or not hooks then
		return
	end
	for _, id in state.hotbar do
		if findTool(player, id) == nil then
			local tool = hooks.makeTool(id)
			if tool then
				tool.Parent = backpack
			end
		end
	end
end

-- A Tool with a WeaponId that is not in the hotbar did not come through addWeapon: remove it.
local function watchBackpack(player: Player, backpack: Backpack)
	backpack.ChildAdded:Connect(function(child)
		local id = child:GetAttribute("WeaponId")
		local state = states[player]
		if child:IsA("Tool") and state and not (type(id) == "string" and InventoryRules.hasWeapon(state, id)) then
			warn(("[InventoryService] removed Tool %s given outside the inventory"):format(child.Name))
			child:Destroy()
		end
	end)
end

-- ===== public API =====
function InventoryService.configure(h: Hooks)
	hooks = h
end

function InventoryService.getState(player: Player): InventoryRules.State?
	return states[player]
end

-- Is `slot` a backpack slot a NEW item may go into? (inside the owned size; slots above it only keep what they hold)
function InventoryService.canDepositSlot(player: Player, slot: any): boolean
	return GamePassRules.canDepositSlot(slot, configOf(player).PASS_BACKPACK_SLOTS)
end

function InventoryService.hotbarFull(player: Player): boolean
	local state = states[player]
	return state ~= nil and InventoryRules.hotbarCount(state) >= InventoryRules.CONFIG.HOTBAR_SLOTS
end

local function drop(drop_: { category: string, item: string, qty: number }, position: Vector3)
	if hooks then
		hooks.spawnDrop(drop_, position)
	end
end

local function rootPosition(player: Player): Vector3?
	local character = player.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if root and root:IsA("BasePart") then
		return root.Position + root.CFrame.LookVector * DROP_FORWARD
	end
	return nil
end

-- Which hotbar slot a swap replaces: the held weapon's slot, else slot 1.
local function swapSlotFor(player: Player, state: InventoryRules.State): number
	local held = heldWeaponId(player)
	if held then
		for i = 1, InventoryRules.CONFIG.HOTBAR_SLOTS do
			if state.hotbar[i] == held then
				return i
			end
		end
	end
	return 1
end

-- Gives a weapon. opts.swap = true: a full hotbar swaps with the held weapon (the old one is dropped as a pickup).
-- Returns "added" | "swapped" | "full" (refused, nothing changed) | "duplicate" | "invalid".
function InventoryService.addWeapon(player: Player, weaponId: string, swap: boolean?): string
	local state = states[player]
	local config = WeaponConfigs.get(weaponId)
	local backpack = player:FindFirstChildOfClass("Backpack")
	if not state or not config or not backpack or not hooks then
		return "invalid"
	end
	local r = InventoryRules.add(state, "weapon", weaponId, 1, configOf(player), swapSlotFor(player, state))
	local status = r.status
	if status == "added" then
		-- fall through to give the Tool
	elseif status == "full" and swap == true and r.swapSlot then
		local ok, old = InventoryRules.swapIn(state, r.swapSlot, weaponId)
		if not ok then
			return "invalid"
		end
		if old then
			removeTool(player, old)
			drop({ category = "weapon", item = old, qty = 1 }, rootPosition(player) or Vector3.zero)
		end
		status = "swapped"
	elseif status == "full" then
		return "full"
	elseif r.reason == "duplicate" then
		return "duplicate"
	else
		return "invalid"
	end
	local tool = hooks.makeTool(weaponId)
	if tool then
		tool.Parent = backpack
	end
	publish(player)
	return if status == "swapped" then "swapped" else "added"
end

-- Adds backpack items (ammo, Bandage, Medkit, parts). Returns how many were added; the caller handles `qty - added`.
function InventoryService.addItem(player: Player, id: string, qty: number): number
	local state = states[player]
	if not state then
		return 0
	end
	local r = InventoryRules.add(state, "item", id, qty, addConfigOf(player))
	if r.added > 0 then
		publish(player)
	end
	return r.added
end

-- Removes up to qty of an item id. Returns how many were removed.
function InventoryService.consume(player: Player, id: string, qty: number): number
	local state = states[player]
	if not state then
		return 0
	end
	local n = InventoryRules.consume(state, id, qty, configOf(player))
	if n > 0 then
		publish(player)
	end
	return n
end

function InventoryService.countOf(player: Player, id: string): number
	local state = states[player]
	return if state then InventoryRules.countOf(state, id) else 0
end

-- ===== remotes =====
local function allowed(player: Player, remote: string): boolean
	local now = os.clock()
	local t = lastRequest[player]
	if not t then
		t = {}
		lastRequest[player] = t
	end
	local last = (t :: any)[remote]
	if last ~= nil and now - last < MIN_REQUEST_INTERVAL then
		return false
	end
	(t :: any)[remote] = now
	return true
end

local function isSlot(n: any, limit: number): boolean
	return type(n) == "number" and n == math.floor(n) and n >= 1 and n <= limit
end

local function isArea(a: any): boolean
	return a == "hotbar" or a == "backpack"
end

local function canAct(player: Player): boolean
	local character = player.Character
	local hum = if character then character:FindFirstChildOfClass("Humanoid") else nil
	return hum ~= nil and hum.Health > 0 and player:GetAttribute("Downed") ~= true
end

local function onEquipSlot(player: Player, slot: any)
	local state = states[player]
	if not allowed(player, "EquipSlot") or not state or not isSlot(slot, InventoryRules.CONFIG.HOTBAR_SLOTS) or not canAct(player) then
		return
	end
	local id = state.hotbar[slot :: number]
	local character = player.Character
	local hum = if character then character:FindFirstChildOfClass("Humanoid") else nil
	if not id or not hum then
		return
	end
	if heldWeaponId(player) == id then
		hum:UnequipTools()
	else
		local tool = findTool(player, id)
		if tool then
			hum:EquipTool(tool)
		end
	end
	publish(player)
end

local function onMoveSlot(player: Player, area: any, from: any, to: any)
	local state = states[player]
	if not allowed(player, "MoveSlot") or not state or not isArea(area) then
		return
	end
	local limit = if area == "hotbar" then InventoryRules.CONFIG.HOTBAR_SLOTS else configOf(player).BACKPACK_SLOTS
	if not isSlot(from, limit) or not isSlot(to, limit) then
		return
	end
	if area == "backpack" and not InventoryService.canDepositSlot(player, to) then
		return -- slots above the owned size only keep what they already hold
	end
	if InventoryRules.move(state, area :: string, from :: number, to :: number, configOf(player)) then
		publish(player)
	end
end

local function onDropSlot(player: Player, area: any, slot: any, qty: any)
	local state = states[player]
	if not allowed(player, "DropSlot") or not state or not isArea(area) or not canAct(player) then
		return
	end
	local limit = if area == "hotbar" then InventoryRules.CONFIG.HOTBAR_SLOTS else configOf(player).BACKPACK_SLOTS
	if not isSlot(slot, limit) or (qty ~= nil and (type(qty) ~= "number" or qty ~= math.floor(qty) or qty < 1)) then
		return
	end
	local position = rootPosition(player)
	if not position then
		return
	end
	local removed = InventoryRules.drop(state, area :: string, slot :: number, qty, configOf(player))
	if not removed then
		return
	end
	if removed.kind == "weapon" then
		removeTool(player, removed.id)
		drop({ category = "weapon", item = removed.id, qty = 1 }, position)
	else
		local category = if removed.id == "Medkit" then "medkit" elseif removed.id == "Bandage" then "bandage" elseif SuperWeaponSources.PARTS[removed.id] ~= nil then "part" else "ammo"
		drop({ category = category, item = removed.id, qty = removed.qty }, position)
	end
	publish(player)
end

-- Reconcile outside writes to a mirrored attribute (see header).
local function watchAttributes(player: Player)
	for _, id in mirroredIds() do
		local key = attributeKeyOf(id)
		if key then
			player:GetAttributeChangedSignal(key):Connect(function()
				local state = states[player]
				if not state or mirroring[player] then
					return
				end
				local value = player:GetAttribute(key)
				local have = InventoryRules.countOf(state, id)
				local want = if type(value) == "number" then math.floor(value) else 0
				if want < have then
					InventoryRules.consume(state, id, have - want, configOf(player))
				end
				publish(player) -- also reverts a higher value
			end)
		end
	end
end

local function onPlayerAdded(player: Player)
	if states[player] then
		return
	end
	states[player] = InventoryRules.newState()
	watchAttributes(player)
	player:GetAttributeChangedSignal("Pass_BiggerBackpack"):Connect(function()
		publish(player)
	end)
	local function onCharacter()
		local backpack = player:WaitForChild("Backpack", 10)
		if backpack and backpack:IsA("Backpack") then
			watchBackpack(player, backpack)
			syncTools(player)
		end
		publish(player)
	end
	player.CharacterAdded:Connect(onCharacter)
	if player.Character then
		task.spawn(onCharacter)
	end
	publish(player)
end

-- Safe to call more than once.
function InventoryService.start()
	if started then
		return
	end
	started = true
	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(function(player)
		states[player] = nil
		lastRequest[player] = nil
		mirroring[player] = nil
		configs[player] = nil
		addConfigs[player] = nil
	end)
	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end
	RemoteGuard.connect(Remotes.EquipSlot, { GuardRules.isInt(1, 64) }, onEquipSlot)
	RemoteGuard.connect(Remotes.MoveSlot, { GuardRules.isString(16), GuardRules.isInt(1, 64), GuardRules.isInt(1, 64) }, onMoveSlot)
	RemoteGuard.connect(Remotes.DropSlot, { GuardRules.isString(16), GuardRules.isInt(1, 64), GuardRules.optional(GuardRules.isInt(1, 9999)) }, onDropSlot)
end

return InventoryService
