--!strict
-- Safehouses = the existing Map.Checkpoints/Checkpoint_<Zone> markers (built by MapBuilder, respawn handled by HealthService).
-- This service: unlocks a safehouse when a living player gets within UNLOCK_RADIUS (sets the player attributes
-- SafehouseUnlocked and LastCheckpoint), builds a stash chest and (where configured) a trader next to each marker, and
-- validates every stash/trader request. Monster rules (no spawn, no entry, no attack) live in SafehouseRules and are applied by
-- MonsterSpawnerService and MonsterAiService. Unlocks, last checkpoint and stash are saved through SaveService hooks (README "Saving progress").
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Remotes = require(ReplicatedStorage.Remotes)
local Config = require(ReplicatedStorage.Configs.Zones.SafehouseConfig)
local SafehouseRules = require(ReplicatedStorage.Shared.SafehouseRules)
local InventoryRules = require(ReplicatedStorage.Shared.InventoryRules)
local InventoryService = require(script.Parent.InventoryService)
local SaveService = require(script.Parent.SaveService)
local ScrapService = require(script.Parent.ScrapService)
local HealthService = require(script.Parent.HealthService)
local ScrapConfig = require(ReplicatedStorage.Configs.Economy.ScrapConfig)
local ScrapRules = require(ReplicatedStorage.Shared.ScrapRules)
local HealthConfig = require(ReplicatedStorage.Configs.Health.HealthConfig)
local RemoteGuard = require(script.Parent.RemoteGuard)
local GuardRules = require(ReplicatedStorage.Shared.RemoteGuardRules)
local GamePassRules = require(ReplicatedStorage.Shared.GamePassRules)

local SafehouseService = {}

local started = false
local stashes: { [Player]: SafehouseRules.Stash } = {}
local lastRequest: { [Player]: number } = {}
local POLL_SECONDS = 0.5

local function notice(player: Player, text: string)
	Remotes.SafehouseNotice:FireClient(player, text)
end

local function rootOf(player: Player): BasePart?
	local ch = player.Character
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
	if hum and hum.Health > 0 and hrp and hrp:IsA("BasePart") then
		return hrp
	end
	return nil
end

local function unlockedOf(player: Player): { string }
	return SafehouseRules.parse(player:GetAttribute("SafehouseUnlocked"))
end

-- Stash size per player. Visible size = the Bigger Stash size (attribute Pass_BiggerStash, set only by GamePassService after a
-- server-side ownership check) but never below the highest slot that holds something, so losing the pass never deletes or hides
-- items. New deposits use the pass size only (addConfig), so a lapsed pass only blocks new deposits.
local function passStashSlots(player: Player): number
	local owned = if player:GetAttribute("Pass_BiggerStash") == true then { BiggerStash = true } else {}
	return GamePassRules.stashSlots(owned)
end

local function stashConfig(player: Player, forNewDeposit: boolean): any
	local slots = passStashSlots(player)
	if not forNewDeposit then
		slots = GamePassRules.visibleSlots(slots, stashes[player])
	end
	local c = {}
	for k, v in Config do
		c[k] = v
	end
	c.STASH_SLOTS = slots
	return c
end

local function snapshot(player: Player, house: any): any
	local stash = stashes[player] or {}
	local slots = {}
	for i = 1, stashConfig(player, false).STASH_SLOTS do
		local e = stash[i]
		slots[i] = if e then { id = e.id, qty = e.qty } else false
	end
	-- Fixed catalogue from ScrapConfig, shown before purchase. The client only ever sees these numbers; it names an index back.
	local offers = {}
	for i, e in ScrapConfig.CATALOGUE[house and house.name or ""] or {} do
		local cosmetic = e.kind == "cosmetic"
		offers[i] = {
			kind = e.kind,
			itemId = e.itemId,
			label = if cosmetic then ScrapConfig.COSMETICS[e.itemId] else e.itemId,
			qty = e.qty,
			price = e.price,
			owned = cosmetic and ScrapService.owns(player, e.itemId),
		}
	end
	-- Fast travel list (display only; PassPerksService re-checks everything): unlocked safehouses other than this one.
	local travel = {}
	if house and player:GetAttribute("Pass_FastTravel") == true then
		local unlocked = unlockedOf(player)
		for _, h in Config.HOUSES do
			if GamePassRules.canFastTravel(house.name, h.name, unlocked) then
				table.insert(travel, h.name)
			end
		end
	end
	return {
		travel = travel,
		house = house and house.name or "",
		trader = house and house.trader and house.trader.name or "",
		stash = slots,
		offers = offers,
		scrap = ScrapService.balanceOf(player),
	}
end

-- One validated entry point for all three player requests. Returns the safehouse or nil (with the player told why).
local function gate(player: Player): any?
	local now = os.clock()
	if not SafehouseRules.rateOk(lastRequest[player], now) then
		return nil
	end
	lastRequest[player] = now
	local hrp = rootOf(player)
	if not hrp or player:GetAttribute("Downed") == true then
		return nil
	end
	local house, why = SafehouseRules.canUse(unlockedOf(player), hrp.Position.X, hrp.Position.Z)
	if not house then
		if why == "locked" then
			notice(player, "This safehouse is not unlocked yet.")
		end
		return nil
	end
	return house
end

local function onDeposit(player: Player, slot: any, qty: any)
	local house = gate(player)
	local state = InventoryService.getState(player)
	if not house or not state or not SafehouseRules.isSlot(slot, InventoryService.configOf(player).BACKPACK_SLOTS) or not SafehouseRules.isCount(qty) then
		return
	end
	local entry = state.backpack[slot :: number]
	if not entry then
		return
	end
	local stash = stashes[player]
	if not stash then
		return
	end
	local want = math.min(qty :: number, entry.qty)
	local fits = SafehouseRules.stashRoom(stash, entry.id, want, stashConfig(player, true))
	if fits <= 0 then
		notice(player, "The stash is full.")
		return
	end
	local removed = InventoryService.consume(player, entry.id, fits)
	if removed > 0 then
		SafehouseRules.stashAdd(stash, entry.id, removed, stashConfig(player, true))
		SaveService.markDirty(player)
	end
	Remotes.StashChanged:FireClient(player, snapshot(player, house))
end

local function onWithdraw(player: Player, slot: any, qty: any)
	local house = gate(player)
	local stash = stashes[player]
	if not house or not stash or not SafehouseRules.isSlot(slot, stashConfig(player, false).STASH_SLOTS) or not SafehouseRules.isCount(qty) then
		return
	end
	local entry = stash[slot :: number]
	if not entry then
		return
	end
	local want = math.min(qty :: number, entry.qty)
	local added = InventoryService.addItem(player, entry.id, want)
	if added > 0 then
		SafehouseRules.stashTake(stash, slot, added, stashConfig(player, false))
		SaveService.markDirty(player)
	else
		notice(player, "Your backpack is full.")
	end
	Remotes.StashChanged:FireClient(player, snapshot(player, house))
end

-- TraderBuy(entryIndex): the client names a catalogue index only. Price, item and qty are re-read from ScrapConfig here.
local function onBuy(player: Player, index: any)
	local house = gate(player)
	if not house then
		return
	end
	local list = ScrapConfig.CATALOGUE[house.name]
	local entry = if list and SafehouseRules.isSlot(index, #list) then list[index :: number] else nil
	local state = InventoryService.getState(player)
	if not entry or not state then
		return
	end
	local function canFit(itemId: string, qty: number): boolean
		if entry.kind == "armour" then
			return (player:GetAttribute("Armour") or 0) < HealthConfig.MAX_ARMOUR
		elseif entry.kind == "weapon" then
			return (InventoryRules.canAdd(state, "weapon", itemId, 1, InventoryService.addConfigOf(player)))
		elseif entry.kind == "repair" and InventoryService.countOf(player, itemId) + qty > ScrapConfig.MAX_OWNED_REPAIR_KITS then
			return false
		end
		return (InventoryRules.canAdd(state, "item", itemId, qty, InventoryService.addConfigOf(player)))
	end
	local balance = ScrapService.balanceOf(player)
	local newBalance, grant = ScrapRules.applyBuy(balance, entry, { cosmetics = ScrapService.ownedSet(player), canFit = canFit })
	if not newBalance then
		local why = grant
		if why == "no room" then
			why = if entry.kind == "armour" then "Your armour is already full." elseif entry.kind == "weapon" then "No free weapon slot (or you already own it)." else "No room for that."
		end
		notice(player, "Refused: " .. tostring(why))
		return
	end
	if not ScrapService.spend(player, entry.price) then
		notice(player, "Refused: not enough Scrap")
		return
	end
	local given = false
	if entry.kind == "cosmetic" then
		given = ScrapService.grantCosmetic(player, entry.itemId)
	elseif entry.kind == "armour" then
		HealthService.addArmour(player, ScrapConfig.ARMOUR_PLATE_AMOUNT)
		given = true
	elseif entry.kind == "weapon" then
		given = InventoryService.addWeapon(player, entry.itemId, false) == "added"
	else
		given = InventoryService.addItem(player, entry.itemId, entry.qty) >= entry.qty
	end
	if not given then
		ScrapService.add(player, entry.price) -- should not happen after canFit; never keep the Scrap without the item
		notice(player, "Refused: could not deliver the item, Scrap returned.")
	else
		notice(player, ("Bought %s for %d Scrap."):format(entry.itemId, entry.price))
	end
	Remotes.StashChanged:FireClient(player, snapshot(player, house))
end

local function unlockCheck(player: Player)
	local hrp = rootOf(player)
	if not hrp then
		return
	end
	local house = SafehouseRules.reached(hrp.Position.X, hrp.Position.Z)
	if not house then
		return
	end
	local list, isNew = SafehouseRules.unlock(unlockedOf(player), house.name)
	if isNew then
		player:SetAttribute("SafehouseUnlocked", SafehouseRules.serialize(list))
		SaveService.markDirty(player)
		notice(player, house.name .. " safehouse unlocked. You will respawn here.")
	end
	if player:GetAttribute("LastCheckpoint") ~= house.checkpoint then
		player:SetAttribute("LastCheckpoint", house.checkpoint)
		SaveService.markDirty(player)
	end
end

local function open(player: Player, house: any)
	if gate(player) then
		Remotes.OpenSafehouse:FireClient(player, snapshot(player, house))
	end
end

local function buildProp(folder: Instance, house: any, name: string, offsetX: number, color: Color3, action: string, onTrigger: (Player) -> ())
	local part = Instance.new("Part")
	part.Name = name .. "_" .. house.name
	part.Anchored = true
	part.Size = Vector3.new(4, 4, 4)
	part.Position = Vector3.new(house.x + offsetX, 2.5, house.z + 8)
	part.Color = color
	part.Parent = folder
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = action
	prompt.ObjectText = if name == "Trader" and house.trader then house.trader.name else "Stash"
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.Parent = part
	prompt.Triggered:Connect(onTrigger)
end

local function build()
	local map = Workspace:FindFirstChild("Map")
	if not map then
		return
	end
	local folder = map:FindFirstChild("Safehouses")
	if folder then
		return
	end
	folder = Instance.new("Folder")
	folder.Name = "Safehouses"
	folder.Parent = map
	for _, house in Config.HOUSES do
		buildProp(folder, house, "Stash", -6, Color3.fromRGB(120, 90, 50), "Open stash", function(p)
			open(p, house)
		end)
		do -- every safehouse has a trader
			buildProp(folder, house, "Trader", 6, Color3.fromRGB(70, 110, 200), "Trade", function(p)
				open(p, house)
			end)
		end
	end
end

-- Save hooks. The stash is saved as a compact list and refilled into slots 1..n; unlocks merge with anything unlocked
-- before the load finished, so nothing earned in that gap is lost.
local function applySave(player: Player, profile: any)
	local merged = unlockedOf(player)
	for _, name in profile.safehouses do
		merged = SafehouseRules.unlock(merged, name)
	end
	if #merged > 0 then
		player:SetAttribute("SafehouseUnlocked", SafehouseRules.serialize(merged))
	end
	local house = SafehouseRules.houseByName(profile.lastCheckpoint)
	if house and player:GetAttribute("LastCheckpoint") == nil and SafehouseRules.isUnlocked(merged, house.name) then
		player:SetAttribute("LastCheckpoint", house.checkpoint)
	end
	-- Loading never drops entries: the in-memory stash may hold up to the largest size (the record was already limited by
	-- ownership in SaveRules.sanitize). The visible size afterwards follows the pass, never below the highest used slot.
	local before = stashes[player] or SafehouseRules.newStash()
	local stash = SafehouseRules.newStash()
	local full = { STASH_SLOTS = GamePassRules.stashSlots({ BiggerStash = true }) }
	for _, e in profile.stash do
		SafehouseRules.stashAdd(stash, e.id, e.qty, full)
	end
	for i = 1, full.STASH_SLOTS do
		local e = before[i]
		if e then
			SafehouseRules.stashAdd(stash, e.id, e.qty, full)
		end
	end
	stashes[player] = stash
end

local function exportSave(player: Player, profile: any)
	profile.safehouses = unlockedOf(player)
	local house = SafehouseRules.houseByName(player:GetAttribute("LastCheckpoint"))
	profile.lastCheckpoint = if house then house.name else profile.lastCheckpoint
	local stash = stashes[player]
	if not stash then
		-- No live stash: keep whatever the loaded profile holds rather than writing an empty one.
		return
	end
	local list: { any } = {}
	for i = 1, GamePassRules.stashSlots({ BiggerStash = true }) do
		local e = stash[i]
		if e then
			table.insert(list, { id = e.id, qty = e.qty })
		end
	end
	profile.stash = list
end

-- Safe to call more than once.
function SafehouseService.start()
	if started then
		return
	end
	started = true
	build()

	SaveService.registerHook("safehouse", applySave, exportSave, function(p)
		-- Runs after the final save, so the stash is still there when it is exported.
		stashes[p] = nil
	end)

	local function onPlayer(player: Player)
		stashes[player] = stashes[player] or SafehouseRules.newStash()
	end
	for _, p in Players:GetPlayers() do
		onPlayer(p)
	end
	Players.PlayerAdded:Connect(onPlayer)
	Players.PlayerRemoving:Connect(function(p)
		lastRequest[p] = nil
	end)

	-- Prices and stock come from the safehouse config; the client names a slot or an offer index only.
	-- gate() in each handler is the server-side distance check (the player must stand inside an unlocked safehouse).
	RemoteGuard.connect(Remotes.StashDeposit, { GuardRules.isInt(1, 200), GuardRules.isInt(1, 9999) }, onDeposit)
	RemoteGuard.connect(Remotes.StashWithdraw, { GuardRules.isInt(1, 200), GuardRules.isInt(1, 9999) }, onWithdraw)
	RemoteGuard.connect(Remotes.TraderBuy, { GuardRules.isInt(1, 50) }, onBuy)

	task.spawn(function()
		while true do
			task.wait(POLL_SECONDS)
			for _, p in Players:GetPlayers() do
				unlockCheck(p)
			end
		end
	end)
end

return SafehouseService
