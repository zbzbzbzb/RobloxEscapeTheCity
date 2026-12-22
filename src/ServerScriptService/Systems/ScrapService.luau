--!strict
-- Server-only Scrap wallet. The balance lives here (never on the client); SaveService persists it through a hook, so the only
-- DataStore access is still SaveService's UpdateAsync. Every number comes from ScrapConfig, every rule from ScrapRules.
-- Other services call add / earn / spend / awardKill / noteBossDamage / payBoss; there is no remote that adds Scrap.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage.Remotes)
local ScrapConfig = require(ReplicatedStorage.Configs.Economy.ScrapConfig)
local CosmeticsConfig = require(ReplicatedStorage.Configs.Economy.CosmeticsConfig)
local ScrapRules = require(ReplicatedStorage.Shared.ScrapRules)
local GamePassRules = require(ReplicatedStorage.Shared.GamePassRules)
local GamePassService = require(script.Parent.GamePassService)
local SaveService = require(script.Parent.SaveService)

local ScrapService = {}

type Wallet = { balance: number, cosmetics: { [string]: boolean } }

local wallets: { [Player]: Wallet } = {}
local carries: { [Player]: number } = {} -- tenths of a Scrap left over from the pass multiplier
local paid: { [Model]: boolean } = setmetatable({}, { __mode = "k" }) :: any -- a corpse pays once
local bossDamage: { [Model]: { [number]: number } } = setmetatable({}, { __mode = "k" }) :: any -- boss -> userId -> damage
local started = false

local function walletOf(player: Player): Wallet
	local w = wallets[player]
	if not w then
		w = { balance = 0, cosmetics = {} }
		wallets[player] = w
	end
	return w
end

local function cosmeticList(w: Wallet): { string }
	local list: { string } = {}
	for id in w.cosmetics do
		table.insert(list, id)
	end
	table.sort(list)
	return list
end

local function publish(player: Player)
	local w = walletOf(player)
	player:SetAttribute("Scrap", w.balance)
	player:SetAttribute("Cosmetics", table.concat(cosmeticList(w), ","))
	Remotes.ScrapChanged:FireClient(player, w.balance)
end

function ScrapService.balanceOf(player: Player): number
	return walletOf(player).balance
end

function ScrapService.owns(player: Player, cosmeticId: string): boolean
	return walletOf(player).cosmetics[cosmeticId] == true
end

function ScrapService.ownedSet(player: Player): { [string]: boolean }
	return walletOf(player).cosmetics
end

-- Adds whole Scrap, capped at MAX_SCRAP. Returns the amount actually added.
function ScrapService.add(player: Player, amount: number): number
	if type(amount) ~= "number" or amount ~= amount or amount < 1 then
		return 0
	end
	local w = walletOf(player)
	local new = ScrapRules.clamp(w.balance + math.floor(amount))
	local added = new - w.balance
	if added > 0 then
		w.balance = new
		SaveService.markDirty(player)
		publish(player)
	end
	return added
end

-- Scrap earned by playing: the 2x Scrap and VIP multipliers apply here. Refunds use add() so they are never multiplied.
function ScrapService.earn(player: Player, amount: number): number
	local whole, carry = GamePassRules.earnScrap(amount, GamePassService.ownedSet(player), carries[player] or 0)
	carries[player] = carry
	return ScrapService.add(player, whole)
end

-- Takes Scrap. Refuses (false) rather than going below 0.
function ScrapService.spend(player: Player, amount: number): boolean
	if type(amount) ~= "number" or amount ~= amount or amount < 1 or amount ~= math.floor(amount) then
		return false
	end
	local w = walletOf(player)
	if w.balance < amount then
		return false
	end
	w.balance -= amount
	SaveService.markDirty(player)
	publish(player)
	return true
end

function ScrapService.grantCosmetic(player: Player, cosmeticId: string): boolean
	if ScrapConfig.COSMETICS[cosmeticId] == nil and CosmeticsConfig.BY_ID[cosmeticId] == nil then
		return false
	end
	local w = walletOf(player)
	if w.cosmetics[cosmeticId] then
		return false
	end
	w.cosmetics[cosmeticId] = true
	SaveService.markDirty(player)
	publish(player)
	return true
end

-- Atomic Scrap purchase of an M2 cosmetic: price comes from CosmeticsConfig, never from the caller.
-- Refused (false, reason) when unknown, not sold for Scrap, already owned or too poor; otherwise debit and grant together.
function ScrapService.buyCosmetic(player: Player, cosmeticId: string): (boolean, string)
	local item = CosmeticsConfig.BY_ID[cosmeticId]
	if not item then
		return false, "unknown item"
	end
	local price = item.scrapPrice
	if price == nil then
		return false, "not sold for Scrap"
	end
	local w = walletOf(player)
	if w.cosmetics[cosmeticId] then
		return false, "already owned"
	end
	if w.balance < price then
		return false, "not enough Scrap"
	end
	w.balance -= price
	w.cosmetics[cosmeticId] = true
	SaveService.markDirty(player)
	publish(player)
	return true, "ok"
end

local function isElite(model: Model): boolean
	return model:GetAttribute("Elite") == true
end

-- The killer gets the drop. Zone comes from the spawner's SpawnZone attribute. Pays each model once.
function ScrapService.awardKill(killer: Player, model: Model): number
	if paid[model] or not killer.Parent then
		return 0
	end
	local id = model:GetAttribute("MonsterId")
	if type(id) ~= "string" then
		return 0
	end
	paid[model] = true
	local zone = model:GetAttribute("SpawnZone")
	local amount = ScrapRules.dropFor(id, zone, isElite(model), false)
	return ScrapService.earn(killer, amount)
end

-- Boss credit follows damage dealt (WeaponService reports it, same idea as SuperWeaponService.recordDamage).
function ScrapService.noteBossDamage(model: Model, player: Player, amount: number)
	if type(amount) ~= "number" or amount ~= amount or amount <= 0 then
		return
	end
	local per = bossDamage[model]
	if not per then
		per = {}
		bossDamage[model] = per
	end
	per[player.UserId] = (per[player.UserId] or 0) + amount
end

-- Splits the boss drop between everyone who damaged it, by damage share.
function ScrapService.payBoss(model: Model)
	if paid[model] then
		return
	end
	paid[model] = true
	local id = model:GetAttribute("MonsterId")
	local total = ScrapRules.dropFor(if type(id) == "string" then id else "", ScrapConfig.WARDEN_ZONE, false, true)
	local shares = ScrapRules.splitShares(total, bossDamage[model] or {})
	bossDamage[model] = nil
	for userId, amount in shares do
		local player = Players:GetPlayerByUserId(userId)
		if player and amount > 0 then
			ScrapService.earn(player, amount)
		end
	end
end

function ScrapService.start()
	if started then
		return
	end
	started = true
	SaveService.registerHook("scrap", function(player, profile)
		-- Scrap earned before the load finished is kept: loaded + earlier.
		local w = walletOf(player)
		w.balance = ScrapRules.clamp(profile.scrap + w.balance)
		for _, id in profile.cosmetics do
			w.cosmetics[id] = true
		end
		publish(player)
	end, function(player, profile)
		local w = walletOf(player)
		profile.scrap = w.balance
		profile.cosmetics = cosmeticList(w)
	end, function(player)
		wallets[player] = nil
		carries[player] = nil
	end)
end

return ScrapService
