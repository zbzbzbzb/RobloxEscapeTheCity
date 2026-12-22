--!strict
-- Game Pass ownership. Only the server asks MarketplaceService (UserOwnsGamePassAsync in a pcall with retries);
-- results are cached per player and cleared when the player's save session is released / they leave. Clients never
-- report ownership: the only client remote, PromptGamePassPurchase, just opens the purchase prompt for a known key.
-- Passes change nothing but convenience (see Shared/GamePassRules); passId 0 is a placeholder and is ignored.
-- Effects are read by other services through owns() and the PassesChanged signal; attributes Pass_<key> mirror the cache.
local Players = game:GetService("Players")
local MarketplaceService = game:GetService("MarketplaceService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage.Remotes)
local Rules = require(ReplicatedStorage.Shared.GamePassRules)
local GuardRules = require(ReplicatedStorage.Shared.RemoteGuardRules)
local RemoteGuard = require(script.Parent.RemoteGuard)
local SaveService = require(script.Parent.SaveService)

local GamePassService = {}

local RETRIES = 3
local RETRY_DELAY = 2
local VIP_TAG_NAME = "VipNameTag"

local passes = Rules.CONFIG.PASSES
local cache: { [Player]: { [string]: boolean } } = {}
local loaded: { [Player]: boolean } = {}
local pending: { [Player]: number } = {} -- ownership checks still running
local changedEvent = Instance.new("BindableEvent")
local started = false

-- Fires (player, key, owned) whenever a cached pass value changes.
GamePassService.PassesChanged = changedEvent.Event

local function passByKey(key: string)
	for _, p in passes do
		if p.key == key then
			return p
		end
	end
	return nil
end

local function passById(id: any)
	if type(id) ~= "number" or id <= 0 or id ~= id then
		return nil
	end
	for _, p in passes do
		if p.passId == id then
			return p
		end
	end
	return nil
end

local function applyVipTag(player: Player, on: boolean)
	local character = player.Character
	local head = character and character:FindFirstChild("Head")
	if not head then
		return
	end
	local existing = head:FindFirstChild(VIP_TAG_NAME)
	if not on then
		if existing then
			existing:Destroy()
		end
		return
	end
	if existing then
		return
	end
	local gui = Instance.new("BillboardGui")
	gui.Name = VIP_TAG_NAME
	gui.Size = UDim2.fromOffset(80, 20)
	gui.StudsOffset = Vector3.new(0, 2.6, 0)
	gui.AlwaysOnTop = false
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = "[VIP]"
	label.TextScaled = true
	label.Parent = gui
	gui.Parent = head
end

local function set(player: Player, key: string, owned: boolean)
	local perPlayer = cache[player]
	if not perPlayer then
		return
	end
	local was = perPlayer[key] == true
	perPlayer[key] = owned
	player:SetAttribute("Pass_" .. key, owned)
	if key == "VIP" then
		applyVipTag(player, owned)
	end
	if was ~= owned then
		changedEvent:Fire(player, key, owned)
	end
end

-- UserOwnsGamePassAsync in a pcall, retried. Returns nil when every attempt failed (unknown, so cache is not changed).
local function check(player: Player, passId: number): boolean?
	for attempt = 1, RETRIES do
		local ok, result = pcall(function()
			return MarketplaceService:UserOwnsGamePassAsync(player.UserId, passId)
		end)
		if ok then
			return result == true
		end
		if attempt < RETRIES then
			task.wait(RETRY_DELAY * attempt)
		end
	end
	warn(("[GamePass] ownership check failed for %s, pass %d"):format(player.Name, passId))
	return nil
end

local function refresh(player: Player, p: any)
	if p.passId <= 0 then
		return
	end
	pending[player] = (pending[player] or 0) + 1
	local owned = check(player, p.passId)
	pending[player] = math.max(0, (pending[player] or 1) - 1)
	if owned ~= nil and player.Parent == Players then
		set(player, p.key, owned)
	end
end

local function onPlayerAdded(player: Player)
	if cache[player] then
		return
	end
	local perPlayer: { [string]: boolean } = {}
	cache[player] = perPlayer
	for _, p in passes do
		perPlayer[p.key] = false
		player:SetAttribute("Pass_" .. p.key, false)
	end
	for _, p in passes do
		task.spawn(function()
			refresh(player, p)
		end)
	end
	-- The VIP tag lives on the character, so it is re-applied each spawn.
	player.CharacterAdded:Connect(function(character)
		character:WaitForChild("Head", 10)
		if cache[player] and cache[player].VIP then
			applyVipTag(player, true)
		end
	end)
	loaded[player] = true
end

local function release(player: Player)
	cache[player] = nil
	loaded[player] = nil
	pending[player] = nil
end

-- Yields until the first ownership checks finished (or `timeout` seconds). Used before a save record is read.
function GamePassService.waitReady(player: Player, timeout: number)
	local deadline = os.clock() + timeout
	while player.Parent == Players and os.clock() < deadline and (not loaded[player] or (pending[player] or 0) > 0) do
		task.wait(0.1)
	end
end

-- How many stash entries a save record may keep for this player (owners: the larger size; see SaveRules.stashLimit).
function GamePassService.stashLimit(player: Player): number
	GamePassService.waitReady(player, 15)
	return Rules.stashSlots(GamePassService.ownedSet(player))
end

function GamePassService.owns(player: Player, key: string): boolean
	local perPlayer = cache[player]
	return perPlayer ~= nil and perPlayer[key] == true
end

-- A copy of the cache, in the shape GamePassRules functions take.
function GamePassService.ownedSet(player: Player): { [string]: boolean }
	local out = {}
	local perPlayer = cache[player]
	if perPlayer then
		for k, v in perPlayer do
			if v then
				out[k] = true
			end
		end
	end
	return out
end

-- Purchase result from Roblox. `purchased` is only a hint: ownership is re-checked on the server before it counts.
local function onPurchaseFinished(player: Player, passId: number, purchased: boolean)
	local p = passById(passId)
	if not p or not purchased or not cache[player] then
		return
	end
	task.spawn(function()
		refresh(player, p)
	end)
end

local function onPromptRequest(player: Player, key: string)
	local p = passByKey(key)
	if not p or p.passId <= 0 or GamePassService.owns(player, key) then
		return
	end
	MarketplaceService:PromptGamePassPurchase(player, p.passId)
end

function GamePassService.start()
	if started then
		return
	end
	started = true
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(onPurchaseFinished)
	RemoteGuard.connect(Remotes.PromptGamePassPurchase, { GuardRules.isString(32) }, onPromptRequest)
	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(release)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end
	SaveService.setStashLimitProvider(GamePassService.stashLimit)
	-- Release hook: no profile data, only clears the cache once the player's save session is finished.
	SaveService.registerHook("GamePasses", function() end, function() end, release)
end

return GamePassService
