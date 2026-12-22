--!strict
-- Server side of the compass markers and map screen. Everything is computed here from server positions, so it works
-- when the target is not streamed in on the client. Each player gets only: nearest unlocked vehicle, safehouses they have
-- discovered, the current goal, party members and vehicles they have seen. Gate codes, code notes and
-- zones the player has not reached are never read here (NavSnapshot copies a fixed field list).
-- Remotes: NavUpdate (server -> client, throttled), RequestNavMap and HintShown (client -> server, via RemoteGuard).
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage.Remotes)
local NavConfig = require(ReplicatedStorage.Configs.Nav.NavConfig)
local SafehouseConfig = require(ReplicatedStorage.Configs.Zones.SafehouseConfig)
local GatesConfig = require(ReplicatedStorage.Configs.Zones.ZoneGatesConfig)
local NavSnapshot = require(ReplicatedStorage.Shared.NavSnapshot)
local HintRules = require(ReplicatedStorage.Shared.HintRules)
local SafehouseRules = require(ReplicatedStorage.Shared.SafehouseRules)
local InteriorPlan = require(ReplicatedStorage.Shared.InteriorPlan)
local RemoteGuard = require(script.Parent.RemoteGuard)
local GuardRules = require(ReplicatedStorage.Shared.RemoteGuardRules)
local ZoneGateService = require(script.Parent.ZoneGateService)
local PartyService = require(script.Parent.PartyService)

local NavService = {}

local started = false
local PUSH_SECONDS = 1
local SEEN_RANGE = 100
local MAX_SEEN = 24
local FIRST_ZONE = "Downtown"
local seen: { [Player]: { [Model]: string } } = {}
local hintState: { [Player]: any } = {}
local lastMap: { [Player]: number } = {}

local function rootOf(player: Player): BasePart?
	local c = player.Character
	local r = if c then c:FindFirstChild("HumanoidRootPart") else nil
	return if r and r:IsA("BasePart") then r else nil
end

local function vehicles(): { { model: Model, kind: string } }
	local list = {}
	for _, tag in { "Car", "Bike" } do
		for _, m in CollectionService:GetTagged(tag) do
			if m:IsA("Model") and m.Parent then
				table.insert(list, { model = m, kind = (m:GetAttribute("BikeKind") :: string?) or tag })
			end
		end
	end
	return list
end

local function keycardGate(): any
	for _, g in GatesConfig.GATES do
		if g.kind == "Keycard" then
			return g
		end
	end
	return nil
end

function NavService.snapshot(player: Player): any?
	local root = rootOf(player)
	if not root then
		return nil
	end
	local origin = { x = root.Position.X, z = root.Position.Z }
	local isOpen = function(id: string): boolean
		return ZoneGateService.isGateOpen(player, id)
	end
	local mine = seen[player]
	if not mine then
		mine = {}
		seen[player] = mine
	end
	local free, seenList, count = {}, {}, 0
	for _, v in vehicles() do
		local p = v.model:GetPivot().Position
		local id = v.model:GetFullName()
		if v.model:GetAttribute("RequiredKey") == nil then
			table.insert(free, { id = id, x = p.X, z = p.Z, kind = v.kind })
		end
		if mine[v.model] == nil and (p - root.Position).Magnitude <= SEEN_RANGE then
			mine[v.model] = v.kind
		end
	end
	for model, kind in mine do
		if model.Parent == nil then
			mine[model] = nil
		elseif count < MAX_SEEN then
			count += 1
			local p = model:GetPivot().Position
			table.insert(seenList, { id = tostring(count), x = p.X, z = p.Z, kind = kind })
		end
	end
	local houses = {}
	local discovered = SafehouseRules.parse(player:GetAttribute("SafehouseUnlocked"))
	for _, h in SafehouseConfig.HOUSES do
		if SafehouseRules.isUnlocked(discovered, h.name) then
			table.insert(houses, { id = h.name, x = h.x, z = h.z, name = h.name })
		end
	end
	local g = keycardGate()
	local keycard = nil
	if g then
		-- the keycard spot is shown only once the zone it lies in is reached
		if NavSnapshot.zoneUnlocked(g.from, FIRST_ZONE, GatesConfig.GATES, isOpen) then
			local indoor = if g.spot == "PoliceStation" then InteriorPlan.keycardSpot() else nil
			keycard = if indoor then { x = indoor.x, z = indoor.z } else { x = g.keyPickup.x, z = g.keyPickup.z }
		end
	end
	local party = {}
	for _, other in Players:GetPlayers() do
		local r = if other ~= player and PartyService.sameParty(player, other) then rootOf(other) else nil
		if r then
			table.insert(party, { id = tostring(other.UserId), name = other.DisplayName, x = r.Position.X, z = r.Position.Z })
		end
	end
	local st = hintState[player] or HintRules.newState()
	local hints = {}
	for _, t in NavConfig.HINTS.INPUT_TYPES do
		hints[t] = HintRules.shouldShow(st, t)
	end
	return NavSnapshot.build({
		origin = origin,
		vehicles = free,
		houses = houses,
		stage = {
			hasKeycard = g ~= nil and player:GetAttribute("Key_" .. NavConfig.GOAL.KEY_ID) == true,
			escaped = player:GetAttribute("Escaped") == true,
			done = g ~= nil and isOpen(g.id),
		},
		keycard = keycard,
		party = party,
		seen = seenList,
		hints = hints,
	})
end

local function push(player: Player)
	local snap = NavService.snapshot(player)
	if snap then
		Remotes.NavUpdate:FireClient(player, snap)
	end
end

function NavService.start()
	if started then
		return
	end
	started = true
	RemoteGuard.connect(Remotes.RequestNavMap, {}, function(player: Player)
		local now = os.clock()
		if now - (lastMap[player] or -10) >= 0.5 then
			lastMap[player] = now
			push(player)
		end
	end)
	-- inputType: "Keyboard" | "Touch" | "Gamepad"; picked: the player took something with that input
	RemoteGuard.connect(Remotes.HintShown, { GuardRules.isString(16), GuardRules.isBool }, function(player: Player, inputType: any, picked: any)
		local st = hintState[player] or HintRules.newState()
		hintState[player] = if picked == true then HintRules.recordPickup(st, inputType) else HintRules.recordShown(st, inputType)
	end)
	Players.PlayerRemoving:Connect(function(p)
		seen[p], hintState[p], lastMap[p] = nil, nil, nil
	end)
	task.spawn(function()
		while true do
			task.wait(PUSH_SECONDS)
			for _, p in Players:GetPlayers() do
				push(p)
			end
		end
	end)
end

return NavService
