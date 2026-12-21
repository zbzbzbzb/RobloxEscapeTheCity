--!nocheck
-- Pure co-op rules: CoopConfig, CoopScaling, PartyRules, VehicleSpawnRules.canRide, SpawnRules co-op counts.
local Cfg = require("../src/ReplicatedStorage/Configs/Coop/CoopConfig")
local S = require("../src/ReplicatedStorage/Shared/CoopScaling")
local P = require("../src/ReplicatedStorage/Shared/PartyRules")
local V = require("../src/ReplicatedStorage/Shared/VehicleSpawnRules")
local SR = require("../src/ReplicatedStorage/Shared/SpawnRules")
local SpawnCfg = require("../src/ReplicatedStorage/Configs/Monsters/SpawnConfig")

local passed, failed = 0, 0
local function test(name, fn)
	local ok, err = pcall(fn)
	if ok then passed += 1 print("PASS " .. name) else failed += 1 print("FAIL " .. name .. ": " .. tostring(err)) end
end
local function eq(a, b) if a ~= b then error(("expected %s, got %s"):format(tostring(b), tostring(a)), 2) end end
local function check(c, m) if not c then error(m or "check failed", 2) end end
local PC = Cfg.PARTY

test("MAX_PLAYERS is within 4-12", function() check(Cfg.MAX_PLAYERS >= 4 and Cfg.MAX_PLAYERS <= 12) end)

test("multipliers are exactly 1 at one player", function()
	eq(S.countMult(1), 1) eq(S.hpMult(1), 1) eq(S.batch(3, 1), 3) eq(S.hp(100, 1), 100)
	eq(S.serverCap(80, 1), 80) eq(S.playerCap(8, 1), 8)
end)

test("multipliers never decrease with more players", function()
	local c, h, b, sc, hp = 0, 0, 0, 0, 0
	for n = 1, Cfg.MAX_PLAYERS + 5 do
		check(S.countMult(n) >= c and S.hpMult(n) >= h and S.batch(3, n) >= b and S.serverCap(80, n) >= sc and S.hp(100, n) >= hp, "dropped at " .. n)
		c, h, b, sc, hp = S.countMult(n), S.hpMult(n), S.batch(3, n), S.serverCap(80, n), S.hp(100, n)
	end
	check(S.hpMult(2) > 1 and S.countMult(2) > 1, "grows")
end)

test("clamped at MAX_PLAYERS", function()
	eq(S.countMult(Cfg.MAX_PLAYERS + 50), S.countMult(Cfg.MAX_PLAYERS))
	eq(S.hpMult(1000), S.hpMult(Cfg.MAX_PLAYERS))
end)

test("bad input counts as one player", function()
	for _, bad in { 0, -3, 0 / 0, math.huge, -math.huge, "4", {}, true } do
		eq(S.countMult(bad), 1) eq(S.hpMult(bad), 1)
	end
	eq(S.countMult(nil), 1)
	eq(S.batch(-1, 3), 0) eq(S.batch(0 / 0, 3), 0)
	eq(S.clampPlayers(2.9), 2)
end)

test("server cap never passes the hard cap", function()
	for n = 1, Cfg.MAX_PLAYERS do check(S.serverCap(SpawnCfg.MAX_PER_SERVER, n) <= math.max(SpawnCfg.MAX_PER_SERVER, Cfg.HARD_MONSTER_CAP)) end
end)

test("spawnPlan: more players, bigger batch; unchanged without players", function()
	local function size(players)
		return #SR.spawnPlan("Wastes", "night", { perPlayer = 0, server = 0, players = players }, function() return 0.5 end)
	end
	local solo = #SR.spawnPlan("Wastes", "night", { perPlayer = 0, server = 0 }, function() return 0.5 end)
	eq(size(1), solo)
	check(size(8) > size(1), "batch grows")
end)

test("spawnPlan: caps rise with players", function()
	local full = SpawnCfg.MAX_PER_PLAYER
	eq(#SR.spawnPlan("Wastes", "night", { perPlayer = full, server = 0, players = 1 }, function() return 0.5 end), 0)
	check(#SR.spawnPlan("Wastes", "night", { perPlayer = full, server = 0, players = 8 }, function() return 0.5 end) > 0, "room")
end)

test("canRide: keyed driver and passenger ok, unlocked ok", function()
	local keyed = { Key_Red = true }
	eq(V.canRide(keyed, "Red", true, false), true)
	eq(V.canRide(keyed, "Red", false, false), true)
	eq(V.canRide({}, nil, true, false), true)
end)

test("canRide: passenger without key rides with a keyed party member", function()
	eq(V.canRide({}, "Red", false, true), true)
end)

test("canRide: solo player without the key is refused", function()
	eq(V.canRide({}, "Red", false, false), false)
	eq(V.canRide({}, "Red", true, false), false)
	eq(V.canRide({}, "Red", true, true), false) -- driver seat still needs the key
	eq(V.canRide({ Key_Blue = true }, "Red", false, false), false)
end)

test("party: invite, accept, members", function()
	local s = P.new()
	eq(P.invite(s, 1, 2, 0), true)
	eq(P.accept(s, 2, 1), true)
	eq(P.sameParty(s, 1, 2), true)
	eq(#P.partyOf(s, 1).members, 2)
end)

test("party: bad invites", function()
	local s = P.new()
	local ok, r = P.invite(s, 1, 1, 0) eq(ok, false) eq(r, "self")
	ok, r = P.invite(s, 0 / 0, 2, 0) eq(r, "bad_player")
	ok, r = P.accept(s, 2, 0) eq(r, "no_invite")
	P.invite(s, 1, 2, 0)
	ok, r = P.invite(s, 1, 2, 1) eq(r, "already_invited")
	ok, r = P.accept(s, 2, PC.INVITE_TIMEOUT + 1) eq(r, "expired")
end)

test("party: only the leader invites, no one in two parties", function()
	local s = P.new()
	P.invite(s, 1, 2, 0) P.accept(s, 2, 1)
	local ok, r = P.invite(s, 2, 3, 2) eq(r, "not_leader")
	P.invite(s, 3, 4, 2) P.accept(s, 4, 3)
	ok, r = P.invite(s, 1, 3, 4) eq(r, "already_in_party")
end)

test("party: size limit", function()
	local s = P.new()
	for id = 2, PC.MAX_SIZE do P.invite(s, 1, id, 0) eq(P.accept(s, id, 1), true) end
	eq(#P.partyOf(s, 1).members, PC.MAX_SIZE)
	local ok, r = P.invite(s, 1, 99, 2) eq(ok, false) eq(r, "party_full")
end)

test("party: size limit holds when invites were sent before it filled", function()
	local s = P.new()
	for id = 2, PC.MAX_SIZE + 1 do P.invite(s, 1, id, 0) end
	local last
	for id = 2, PC.MAX_SIZE + 1 do last = { P.accept(s, id, 1) } end
	eq(last[1], false) eq(last[2], "party_full")
	eq(#P.partyOf(s, 1).members, PC.MAX_SIZE)
end)

test("party: leave, leader handover, disband, cooldown", function()
	local s = P.new()
	P.invite(s, 1, 2, 0) P.accept(s, 2, 0) P.invite(s, 1, 3, 0) P.accept(s, 3, 0)
	eq(P.leave(s, 1, 10), true)
	eq(P.partyOf(s, 2).leader, 2)
	local ok, r = P.invite(s, 1, 4, 11) eq(r, "cooldown")
	ok, r = P.invite(s, 2, 1, 11) eq(ok, true) -- invitee is not the one cooling down
	ok, r = P.accept(s, 1, 12) eq(r, "cooldown")
	eq(P.accept(s, 1, 10 + PC.JOIN_COOLDOWN + 1), true)
	P.leave(s, 3, 50) P.leave(s, 1, 50)
	eq(P.partyOf(s, 2), nil) -- a party of one is disbanded
	ok, r = P.leave(s, 2, 60) eq(r, "not_in_party")
end)

test("party: decline", function()
	local s = P.new()
	P.invite(s, 1, 2, 0)
	eq(P.decline(s, 2), true)
	local ok, r = P.accept(s, 2, 1) eq(r, "no_invite")
end)

test("party: join teammate rules", function()
	local s = P.new()
	P.invite(s, 1, 2, 0) P.accept(s, 2, 1)
	local up = { alive = true, downed = false }
	eq(P.canJoinTeammate(s, 2, 1, 5, nil, up, up), true)
	local ok, r = P.canJoinTeammate(s, 2, 3, 5, nil, up, up) eq(r, "not_teammate")
	ok, r = P.canJoinTeammate(s, 2, 1, 5, nil, up, { alive = true, downed = true }) eq(r, "target_unavailable")
	ok, r = P.canJoinTeammate(s, 2, 1, 5, nil, up, { alive = false, downed = false }) eq(r, "target_unavailable")
	ok, r = P.canJoinTeammate(s, 2, 1, 5, nil, { alive = true, downed = true }, up) eq(r, "self_unavailable")
	ok, r = P.canJoinTeammate(s, 2, 1, 10, 5, up, up) eq(r, "cooldown")
	eq(P.canJoinTeammate(s, 2, 1, 5 + PC.TELEPORT_COOLDOWN, 5, up, up), true)
	ok, r = P.canJoinTeammate(s, 2, 2, 5, nil, up, up) eq(r, "bad_player")
	eq(PC.MAX_SIZE, Cfg.MAX_PLAYERS)
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then error("failures") end
