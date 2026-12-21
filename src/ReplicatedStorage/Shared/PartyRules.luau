--!strict
-- Pure party rules. No Instances. A state is { parties = {[partyId]=Party}, member = {[userId]=partyId},
-- invites = {[inviteeId]=Invite}, leftAt = {[userId]=time}, nextId = number }.
-- Party = { id, leader, members = {userId...} }; Invite = { from, partyId, expires }.
-- Every function returns (ok, reason?) and mutates the state only on success. Times are passed in (seconds).
local Cfg = require(script.Parent.Parent.Configs.Coop.CoopConfig).PARTY

local PartyRules = {}

function PartyRules.new(): any
	return { parties = {}, member = {}, invites = {}, leftAt = {}, nextId = 1 }
end

local function validId(id: any): boolean
	return type(id) == "number" and id == id and id > 0 and id < math.huge
end

local function coolingDown(state: any, userId: number, now: number): boolean
	local t = state.leftAt[userId]
	return t ~= nil and now < t + Cfg.JOIN_COOLDOWN
end

function PartyRules.partyOf(state: any, userId: number): any
	local id = state.member[userId]
	return if id then state.parties[id] else nil
end

-- `from` invites `to`. Creates a party for `from` if they have none.
function PartyRules.invite(state: any, from: any, to: any, now: number): (boolean, string?)
	if not validId(from) or not validId(to) then
		return false, "bad_player"
	end
	if from == to then
		return false, "self"
	end
	if coolingDown(state, from, now) then
		return false, "cooldown"
	end
	local party = PartyRules.partyOf(state, from)
	if party and party.leader ~= from then
		return false, "not_leader"
	end
	if state.member[to] then
		return false, "already_in_party"
	end
	if party and #party.members >= Cfg.MAX_SIZE then
		return false, "party_full"
	end
	local existing = state.invites[to]
	if existing and existing.expires > now then
		return false, "already_invited"
	end
	if not party then
		party = { id = state.nextId, leader = from, members = { from } }
		state.nextId += 1
		state.parties[party.id] = party
		state.member[from] = party.id
	end
	state.invites[to] = { from = from, partyId = party.id, expires = now + Cfg.INVITE_TIMEOUT }
	return true
end

function PartyRules.accept(state: any, userId: any, now: number): (boolean, string?)
	if not validId(userId) then
		return false, "bad_player"
	end
	local inv = state.invites[userId]
	if not inv then
		return false, "no_invite"
	end
	if inv.expires <= now then
		state.invites[userId] = nil
		return false, "expired"
	end
	if coolingDown(state, userId, now) then
		return false, "cooldown"
	end
	local party = state.parties[inv.partyId]
	if not party then
		state.invites[userId] = nil
		return false, "party_gone"
	end
	if state.member[userId] then
		return false, "already_in_party"
	end
	if #party.members >= Cfg.MAX_SIZE then
		return false, "party_full"
	end
	table.insert(party.members, userId)
	state.member[userId] = party.id
	state.invites[userId] = nil
	return true
end

function PartyRules.decline(state: any, userId: any): (boolean, string?)
	if state.invites[userId] == nil then
		return false, "no_invite"
	end
	state.invites[userId] = nil
	return true
end

-- Leaving (or disconnecting) starts the join cooldown. The leader leaving passes leadership on;
-- a party of one is disbanded.
function PartyRules.leave(state: any, userId: any, now: number): (boolean, string?)
	local party = PartyRules.partyOf(state, userId)
	if not party then
		return false, "not_in_party"
	end
	local idx = table.find(party.members, userId)
	if idx then
		table.remove(party.members, idx)
	end
	state.member[userId] = nil
	state.leftAt[userId] = now
	if #party.members <= 1 then
		for _, m in party.members do
			state.member[m] = nil
		end
		state.parties[party.id] = nil
		for to, inv in state.invites do
			if inv.partyId == party.id then
				state.invites[to] = nil
			end
		end
	elseif party.leader == userId then
		party.leader = party.members[1]
	end
	return true
end

function PartyRules.sameParty(state: any, a: any, b: any): boolean
	local pa = state.member[a]
	return pa ~= nil and pa == state.member[b]
end

-- Teleport to a teammate. `lastJoinAt` is this player's last successful teleport time (nil = never).
-- `self`/`target` = { alive = boolean, downed = boolean }. Returns (ok, reason?).
function PartyRules.canJoinTeammate(state: any, userId: any, targetId: any, now: number, lastJoinAt: number?, selfInfo: any, targetInfo: any): (boolean, string?)
	if not validId(userId) or not validId(targetId) or userId == targetId then
		return false, "bad_player"
	end
	if not PartyRules.sameParty(state, userId, targetId) then
		return false, "not_teammate"
	end
	if type(selfInfo) ~= "table" or not selfInfo.alive or selfInfo.downed then
		return false, "self_unavailable"
	end
	if type(targetInfo) ~= "table" or not targetInfo.alive or targetInfo.downed then
		return false, "target_unavailable"
	end
	if lastJoinAt ~= nil and now < lastJoinAt + Cfg.TELEPORT_COOLDOWN then
		return false, "cooldown"
	end
	return true
end

return PartyRules
