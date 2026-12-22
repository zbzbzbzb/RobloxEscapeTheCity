--!strict
-- Pure start-kit rules: one pistol near DowntownSpawn for players with no gun, one unlocked car within a short walk.
-- The server feeds in what already exists (TutorialService's pistol and bike, cars) so nothing is duplicated.
local NavConfig = require("../Configs/Nav/NavConfig")
local NavRules = require("./NavRules")

local C = NavConfig.START

local StartKitRules = {}

local function clearOf(p: any, others: { any }?): boolean
	for _, o in others or {} do
		if type(o) == "table" and type(o.x) == "number" and NavRules.distance(p, o) < C.MIN_GAP then
			return false
		end
	end
	return true
end

local function pick(offsets: { any }, avoid: { any }): { x: number, z: number }?
	for _, o in offsets do
		local p = { x = C.SPAWN.x + o.x, z = C.SPAWN.z + o.z }
		if clearOf(p, avoid) then
			return p
		end
	end
	return nil
end

-- Does TutorialService's pistol already cover this player? Only while it exists, is near spawn, and the player is on FindWeapon.
function StartKitRules.tutorialCovers(player: any, tutorialPistol: any?): boolean
	if type(player) ~= "table" or player.tutorialStep ~= "FindWeapon" or type(tutorialPistol) ~= "table" then
		return false
	end
	return type(tutorialPistol.x) == "number" and NavRules.distance(C.SPAWN, tutorialPistol) <= C.TUTORIAL_PISTOL_COVER
end

-- players: { { hasGun, tutorialStep }, ... } ; tutorialPistol/startPistol: {x,z}? when alive ; tutorialBike: {x,z}?
-- Returns { needPistol: boolean, pos: {x,z}? }. One start pistol serves everyone uncovered (it respawns per round, not per head).
function StartKitRules.pistolPlan(players: { any }, tutorialPistol: any?, startPistol: any?, tutorialBike: any?): { needPistol: boolean, pos: any? }
	local need = false
	for _, p in players do
		if type(p) == "table" and p.hasGun ~= true and not StartKitRules.tutorialCovers(p, tutorialPistol) then
			need = true
		end
	end
	if not need or startPistol ~= nil then
		return { needPistol = false, pos = nil }
	end
	local pos = pick(C.PISTOL_OFFSETS, { tutorialPistol, tutorialBike })
	if pos == nil then
		return { needPistol = false, pos = nil }
	end
	return { needPistol = true, pos = pos }
end

-- One pistol PER player. players: { { id, hasGun, tutorialStep } }; alive: { [id] = {x,z} } start pistols still in the world;
-- grants: { [id] = number } pistols already spawned for that player this session (capped at MAX_GRANTS_PER_PLAYER).
-- Returns { { id, pos } } for the players that need a new one now. Each gets its own spot, clear of the others.
function StartKitRules.pistolPlans(players: { any }, alive: { [any]: any }, grants: { [any]: number }, tutorialPistol: any?, tutorialBike: any?): { any }
	local avoid: { any } = { tutorialPistol, tutorialBike }
	for _, a in alive do
		table.insert(avoid, a)
	end
	local out = {}
	for _, p in players do
		if type(p) == "table" and p.hasGun ~= true and alive[p.id] == nil and not StartKitRules.tutorialCovers(p, tutorialPistol)
			and (grants[p.id] or 0) < C.MAX_GRANTS_PER_PLAYER then
			local pos = pick(C.PISTOL_OFFSETS, avoid)
			if pos then
				table.insert(avoid, pos)
				table.insert(out, { id = p.id, pos = pos })
			end
		end
	end
	return out
end

-- cars: { { x, z, kind, unlocked } } existing vehicles. Any unlocked Car within CAR_MAX_WALK of spawn already counts.
function StartKitRules.carPlan(cars: { any }, tutorialBike: any?, tutorialPistol: any?, startPistol: any?): { needCar: boolean, pos: any? }
	for _, c in cars do
		if type(c) == "table" and c.kind == "Car" and c.unlocked == true and type(c.x) == "number"
			and NavRules.distance(C.SPAWN, c) <= C.CAR_MAX_WALK then
			return { needCar = false, pos = nil }
		end
	end
	local avoid: { any } = { tutorialBike, tutorialPistol, startPistol }
	for _, c in cars do
		table.insert(avoid, c)
	end
	local pos = pick(C.CAR_OFFSETS, avoid)
	if pos == nil or NavRules.distance(C.SPAWN, pos) > C.CAR_MAX_WALK then
		return { needCar = false, pos = nil }
	end
	return { needCar = true, pos = pos }
end

return StartKitRules
