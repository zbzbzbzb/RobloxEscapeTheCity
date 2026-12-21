--!strict
-- Party join: invite / accept / leave. Rules live in Shared/PartyRules (pure); this file does the Roblox side.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage.Remotes)
local PartyRules = require(ReplicatedStorage.Shared.PartyRules)
local RemoteGuard = require(script.Parent.RemoteGuard)
local GuardRules = require(ReplicatedStorage.Shared.RemoteGuardRules)

local PartyService = {}

local state = PartyRules.new()
local started = false
local lastJoin: { [number]: number } = {}

local function info(p: Player)
	local hum = p.Character and p.Character:FindFirstChildOfClass("Humanoid")
	return { alive = hum ~= nil and hum.Health > 0, downed = p:GetAttribute("Downed") == true }
end

local function memberIds(player: Player): { number }
	local party = PartyRules.partyOf(state, player.UserId)
	return if party then table.clone(party.members) else {}
end

local function broadcast(ids: { number })
	for _, id in ids do
		local p = Players:GetPlayerByUserId(id)
		if p then
			local party = PartyRules.partyOf(state, id)
			Remotes.PartyUpdate:FireClient(p, if party then party.members else {}, if party then party.leader else 0)
			p:SetAttribute("PartyId", if party then party.id else nil)
		end
	end
end

function PartyService.sameParty(a: Player, b: Player): boolean
	return PartyRules.sameParty(state, a.UserId, b.UserId)
end

local function notice(p: Player, reason: string)
	Remotes.PartyUpdate:FireClient(p, nil, nil, reason)
end

local function leave(player: Player)
	local before = memberIds(player)
	local ok = PartyRules.leave(state, player.UserId, os.clock())
	if ok then
		table.insert(before, player.UserId)
		broadcast(before)
	end
end

function PartyService.start()
	if started then
		return
	end
	started = true
	RemoteGuard.connect(Remotes.PartyInvite, { RemoteGuard.isPlayer }, function(player: Player, target: any)
		if typeof(target) ~= "Instance" or not target:IsA("Player") or target.Parent ~= Players then
			return
		end
		local ok, reason = PartyRules.invite(state, player.UserId, target.UserId, os.clock())
		if not ok then
			notice(player, reason or "failed")
			return
		end
		Remotes.PartyUpdate:FireClient(target, nil, nil, "invited", player.UserId)
		broadcast({ player.UserId })
	end)
	RemoteGuard.connect(Remotes.PartyRespond, { GuardRules.isBool }, function(player: Player, accept: any)
		if type(accept) ~= "boolean" then
			return
		end
		if not accept then
			PartyRules.decline(state, player.UserId)
			return
		end
		local ok, reason = PartyRules.accept(state, player.UserId, os.clock())
		if not ok then
			notice(player, reason or "failed")
			return
		end
		broadcast(memberIds(player))
	end)
	RemoteGuard.connect(Remotes.PartyLeave, {}, leave)
	-- Teleport next to a living, not-downed teammate in this server (cooldown in PartyRules).
	RemoteGuard.connect(Remotes.PartyJoin, { RemoteGuard.isPlayer }, function(player: Player, target: any)
		if typeof(target) ~= "Instance" or not target:IsA("Player") or target.Parent ~= Players then
			return
		end
		local now = os.clock()
		local ok, reason = PartyRules.canJoinTeammate(state, player.UserId, target.UserId, now, lastJoin[player.UserId], info(player), info(target))
		if not ok then
			notice(player, reason or "failed")
			return
		end
		local mine = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local theirs = target.Character and target.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not mine or not theirs then
			notice(player, "target_unavailable")
			return
		end
		lastJoin[player.UserId] = now
		local char = player.Character :: Model
		char:PivotTo(theirs.CFrame * CFrame.new(3, 0, 0))
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		leave(player)
		state.invites[player.UserId] = nil
		lastJoin[player.UserId] = nil
	end)
end

return PartyService
