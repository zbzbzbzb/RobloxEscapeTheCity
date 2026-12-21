--!strict
-- Pure helpers for MonsterRosterConfig: validation, loot rolls, time-to-kill. No Roblox globals.
local Roster = require(script.Parent.Parent.Configs.Monsters.MonsterRosterConfig)
local Balance = require(script.Parent.Parent.Configs.Monsters.CombatBalanceConfig)
local AiCfg = require(script.Parent.Parent.Configs.Monsters.MonsterAiConfig)
local SpawnCfg = require(script.Parent.Parent.Configs.Monsters.SpawnConfig)
local AmmoTypes = require(script.Parent.AmmoTypes)
local MonsterDamage = require(script.Parent.MonsterDamage)
local SpawnRules = require(script.Parent.SpawnRules)

-- Static requires so this stays pure and bundle-able. Keep in sync with Configs/Weapons by hand (no spec checks the list; MonsterRoster.spec only checks loot ids against it).
local WEAPONS: { [string]: any } = {
	Bat = require(script.Parent.Parent.Configs.Weapons.BatConfig),
	Daybreaker = require(script.Parent.Parent.Configs.Weapons.DaybreakerConfig),
	Flamethrower = require(script.Parent.Parent.Configs.Weapons.FlamethrowerConfig),
	GrenadeLauncher = require(script.Parent.Parent.Configs.Weapons.GrenadeLauncherConfig),
	Knife = require(script.Parent.Parent.Configs.Weapons.KnifeConfig),
	LMG = require(script.Parent.Parent.Configs.Weapons.LMGConfig),
	Minigun = require(script.Parent.Parent.Configs.Weapons.MinigunConfig),
	Pistol = require(script.Parent.Parent.Configs.Weapons.PistolConfig),
	PlasmaCannon = require(script.Parent.Parent.Configs.Weapons.PlasmaCannonConfig),
	Railgun = require(script.Parent.Parent.Configs.Weapons.RailgunConfig),
	Revolver = require(script.Parent.Parent.Configs.Weapons.RevolverConfig),
	Rifle = require(script.Parent.Parent.Configs.Weapons.RifleConfig),
	SMG = require(script.Parent.Parent.Configs.Weapons.SMGConfig),
	Shotgun = require(script.Parent.Parent.Configs.Weapons.ShotgunConfig),
	Sniper = require(script.Parent.Parent.Configs.Weapons.SniperConfig),
	TeslaRifle = require(script.Parent.Parent.Configs.Weapons.TeslaRifleConfig),
}

local MonsterRoster = {}

MonsterRoster.IDS = { "Downtown_Shambler", "Suburbs_Runner", "Suburbs_Crawler", "Industrial_Brute", "Industrial_Spitter" }
MonsterRoster.WASTES_IDS = { "Wastes_Ghoul", "Wastes_Stalker", "Wastes_Howler", "Wastes_MutantHound", "Wastes_Wraith" }
MonsterRoster.DEADZONE_IDS = { "DeadZone_Juggernaut", "DeadZone_Wraith", "DeadZone_HiveMother", "DeadZone_Hiveling" }
MonsterRoster.REQUIRED_ANIMS = { "idle", "walk", "run", "attack", "death" }
MonsterRoster.REQUIRED_SOUNDS = { "idle", "aggro", "attack", "hurt", "death" }

-- Weapon config by id (Configs/Weapons/<Id>Config). Nil if there is none.
function MonsterRoster.weaponConfig(weaponId: any): any?
	if type(weaponId) ~= "string" then
		return nil
	end
	local cfg = WEAPONS[weaponId]
	if cfg ~= nil and cfg.id == weaponId then
		return cfg
	end
	return nil
end

local function ammoIdSet(): { [string]: boolean }
	local s = {}
	for _, ammo in AmmoTypes.AMMO_BY_CLASS :: { [string]: string } do
		if ammo ~= "None" then
			s[ammo] = true
		end
	end
	return s
end

function MonsterRoster.get(id: string): any?
	return (Roster :: any)[id]
end

-- Returns a list of problems; empty means valid.
function MonsterRoster.validate(): { string }
	local errs: { string } = {}
	local function bad(msg: string)
		errs[#errs + 1] = msg
	end
	local ammo = ammoIdSet()
	local all: { string } = table.clone(MonsterRoster.IDS)
	for _, id in MonsterRoster.WASTES_IDS do
		table.insert(all, id)
	end
	for _, id in MonsterRoster.DEADZONE_IDS do
		table.insert(all, id)
	end
	for _, id in all do
		local e: any = (Roster :: any)[id]
		if e == nil then
			bad(id .. ": missing from MonsterRosterConfig")
			continue
		end
		if (Balance.MONSTERS :: any)[id] == nil then bad(id .. ": missing from CombatBalanceConfig") end
		if (AiCfg.MONSTERS :: any)[id] == nil then bad(id .. ": missing from MonsterAiConfig") end
		local zone = (Balance.MONSTERS :: any)[id] and (Balance.MONSTERS :: any)[id].zone
		local inSpawn = false
		local z = (SpawnCfg.ZONES :: any)[zone]
		if z then
			for _, m in z.monsters do
				if m.id == id then inSpawn = true end
			end
		end
		if not inSpawn then bad(id .. ": missing from SpawnConfig") end

		if type(e.displayName) ~= "string" or e.displayName == "" then bad(id .. ": displayName") end
		local m = e.model
		if type(m) ~= "table" or type(m.template) ~= "string" or m.template == "" or type(m.size) ~= "table" or #m.size ~= 3 or type(m.color) ~= "table" or #m.color ~= 3 then
			bad(id .. ": model needs template, size{3}, color{3}")
		end
		for _, a in MonsterRoster.REQUIRED_ANIMS do
			if type(e.animations) ~= "table" or type(e.animations[a]) ~= "string" then bad(id .. ": animation " .. a) end
		end
		for _, s in MonsterRoster.REQUIRED_SOUNDS do
			if type(e.sounds) ~= "table" or type(e.sounds[s]) ~= "string" then bad(id .. ": sound " .. s) end
		end
		local sp = e.special
		if type(sp) ~= "table" then
			bad(id .. ": special")
			sp = {}
		end
		if id == "Suburbs_Crawler" then
			for _, k in { "hide", "emerge" } do
				if type(e.animations) ~= "table" or type(e.animations[k]) ~= "string" then bad(id .. ": animation " .. k) end
			end
			if type(sp.hideTag) ~= "string" or type(sp.ambushRadius) ~= "number" or sp.ambushRadius <= 0 then bad(id .. ": special hideTag/ambushRadius") end
		elseif id == "Industrial_Brute" then
			if type(sp.knockbackForce) ~= "number" or sp.knockbackForce <= 0 then bad(id .. ": special knockbackForce") end
			local ai: any = (AiCfg.MONSTERS :: any)[id]
			if ai and ai.knockback ~= sp.knockbackForce then bad(id .. ": knockbackForce differs from MonsterAiConfig.knockback") end
		elseif id == "Industrial_Spitter" then
			if type(e.animations) ~= "table" or type(e.animations.spit) ~= "string" then bad(id .. ": animation spit") end
			for _, k in { "projectileRange", "projectileSpeed", "acidDamage", "puddleDps", "puddleDuration", "puddleRadius" } do
				if type(sp[k]) ~= "number" or sp[k] <= 0 then bad(id .. ": special " .. k) end
			end
			local ai: any = (AiCfg.MONSTERS :: any)[id]
			if ai and type(sp.projectileRange) == "number" and sp.projectileRange < ai.attackRange then bad(id .. ": projectileRange < attackRange") end
		end

		local isWastes = string.sub(id, 1, 7) == "Wastes_"
		if isWastes then
			local nb = e.nightBuff
			if nb ~= nil and (type(nb) ~= "table" or type(nb.hp) ~= "number" or type(nb.damage) ~= "number" or type(nb.speed) ~= "number" or nb.hp <= 1 or nb.damage <= 1 or nb.speed <= 1) then
				bad(id .. ": nightBuff needs hp>1, damage>1, speed>1")
			end
			local prof: any = (Balance.MONSTERS :: any)[id]
			if prof and (Balance.ARMOUR_CLASSES :: any)[prof.armourClass] > (Balance.ARMOUR_CLASSES :: any).Heavy then bad(id .. ": armour above Heavy") end
			local hasGoodGun = false
			for _, l in (e.loot or {}) do
				local w = if l.kind == "weapon" then MonsterRoster.weaponConfig(l.item) else nil
				if w and (w.tier == "Rare" or w.tier == "Epic") then hasGoodGun = true end
			end
			if not hasGoodGun then bad(id .. ": loot needs a Rare or Epic weapon") end
		end
		if string.sub(id, 1, 9) == "DeadZone_" then
			local prof: any = (Balance.MONSTERS :: any)[id]
			local ai: any = (AiCfg.MONSTERS :: any)[id]
			if prof and prof.zone ~= "DeadZone" then bad(id .. ": balance zone must be DeadZone") end
			if id ~= "DeadZone_Hiveling" then
				if prof and prof.armourClass ~= "Elite" then bad(id .. ": must be armourClass Elite") end
				if prof and prof.hp < 1000 then bad(id .. ": elite hp too low") end
				local hasLegendary, hasEnergy = false, false
				for _, l in (e.loot or {}) do
					local w = if l.kind == "weapon" then MonsterRoster.weaponConfig(l.item) else nil
					if w and w.tier == "Legendary" then hasLegendary = true end
					if l.kind == "ammo" and l.item == Balance.ENERGY_AMMO then hasEnergy = true end
				end
				if not hasLegendary then bad(id .. ": loot needs a Legendary weapon") end
				if not hasEnergy then bad(id .. ": loot needs EnergyCells") end
			else
				local hm: any = (Balance.MONSTERS :: any).DeadZone_HiveMother
				if prof and hm and (prof.hp >= hm.hp or prof.armourClass == "Elite") then bad(id .. ": must be weaker than the Hive Mother") end
				for _, z in (SpawnCfg.ZONES :: any).DeadZone.monsters do
					if z.id == id and z.weight ~= 0 then bad(id .. ": spawn weight must be 0 (Hive Mother only)") end
				end
			end
			if id == "DeadZone_Juggernaut" then
				if not prof or type(prof.backMultiplier) ~= "number" or prof.backMultiplier <= 1 then bad(id .. ": backMultiplier > 1") end
				if not prof or type(prof.ramMultiplier) ~= "number" or prof.ramMultiplier <= 1 then bad(id .. ": ramMultiplier > 1") end
				if ai and ai.knockback ~= sp.knockbackForce then bad(id .. ": knockbackForce differs from MonsterAiConfig.knockback") end
			elseif id == "DeadZone_Wraith" then
				if not prof or prof.energyOnly ~= true then bad(id .. ": energyOnly") end
				for _, k in { "teleportCooldown", "teleportMinDistance", "teleportMaxDistance", "teleportBehind" } do
					if type(sp[k]) ~= "number" or sp[k] <= 0 then bad(id .. ": special " .. k) end
				end
				if type(sp.teleportMinDistance) == "number" and type(sp.teleportMaxDistance) == "number" and sp.teleportMinDistance >= sp.teleportMaxDistance then bad(id .. ": teleport min >= max") end
			elseif id == "DeadZone_HiveMother" then
				for _, k in { "spawnCount", "spawnCooldown", "maxLive", "spawnRadius" } do
					if type(sp[k]) ~= "number" or sp[k] <= 0 then bad(id .. ": special " .. k) end
				end
				if sp.minionId ~= "DeadZone_Hiveling" or (Roster :: any)[sp.minionId] == nil then bad(id .. ": minionId") end
			end
		end
		if id == "Wastes_Stalker" then
			for _, k in { "hiddenTransparency", "revealRadius", "revealDuration", "ambushMultiplier" } do
				if type(sp[k]) ~= "number" or sp[k] <= 0 then bad(id .. ": special " .. k) end
			end
			if type(sp.ambushMultiplier) == "number" and sp.ambushMultiplier <= 1 then bad(id .. ": ambushMultiplier must be > 1") end
		elseif id == "Wastes_Howler" then
			for _, k in { "callRadius", "callCount", "callCooldown", "maxCalled" } do
				if type(sp[k]) ~= "number" or sp[k] <= 0 then bad(id .. ": special " .. k) end
			end
			if type(sp.callIds) ~= "table" or #sp.callIds == 0 then
				bad(id .. ": special callIds")
			else
				for _, cid in sp.callIds do
					if (Balance.MONSTERS :: any)[cid] == nil or (Roster :: any)[cid] == nil then bad(id .. ": unknown callId " .. tostring(cid)) end
				end
			end
		elseif id == "Wastes_MutantHound" then
			local ai: any = (AiCfg.MONSTERS :: any)[id]
			if type(sp.vehicleChaseSpeed) ~= "number" or (ai and sp.vehicleChaseSpeed <= ai.chaseSpeed) then bad(id .. ": vehicleChaseSpeed must exceed chaseSpeed") end
			if type(sp.seatedPriority) ~= "number" or sp.seatedPriority <= 0 then bad(id .. ": special seatedPriority") end
		end

		if type(e.loot) ~= "table" or #e.loot == 0 then
			bad(id .. ": empty loot table")
		else
			for i, l in e.loot do
				local tag = ("%s: loot[%d]"):format(id, i)
				if l.kind == "weapon" then
					if MonsterRoster.weaponConfig(l.item) == nil then bad(tag .. " unknown weapon " .. tostring(l.item)) end
				elseif l.kind == "ammo" then
					if type(l.item) ~= "string" or not ammo[l.item] then bad(tag .. " unknown ammo " .. tostring(l.item)) end
				else
					bad(tag .. " kind")
				end
				if type(l.chance) ~= "number" or l.chance <= 0 or l.chance > 1 then bad(tag .. " chance") end
				if type(l.qtyMin) ~= "number" or type(l.qtyMax) ~= "number" or l.qtyMin < 1 or l.qtyMax < l.qtyMin then bad(tag .. " qty") end
			end
		end
	end
	return errs
end

-- rng: () -> number in [0,1) (default math.random). Returns a list of { kind, item, qty }.
function MonsterRoster.rollLoot(id: string, rng: (() -> number)?): { { kind: string, item: string, qty: number } }
	local out = {}
	local e: any = (Roster :: any)[id]
	if e == nil then
		return out
	end
	local r: () -> number = rng or math.random
	for _, l in e.loot do
		if r() < l.chance then
			local qty = l.qtyMin + math.floor(r() * (l.qtyMax - l.qtyMin + 1))
			out[#out + 1] = { kind = l.kind, item = l.item, qty = math.min(qty, l.qtyMax) }
		end
	end
	return out
end

-- Shots and seconds for one weapon to kill a full-HP monster. Body shots, all pellets hit, no reload.
-- Returns nil if an id is unknown or the weapon does no damage.
function MonsterRoster.timeToKill(monsterId: string, weaponId: string): { shots: number, seconds: number, damagePerShot: number }?
	local profile: any = (Balance.MONSTERS :: any)[monsterId]
	local w = MonsterRoster.weaponConfig(weaponId)
	if profile == nil or w == nil then
		return nil
	end
	local dmg = MonsterDamage.apply(w.damage * (w.pellets or 1), w, profile)
	if dmg <= 0 then
		return nil
	end
	local shots = math.ceil(profile.hp / dmg)
	local rate = if type(w.fireRate) == "number" and w.fireRate > 0 then w.fireRate else 1
	return { shots = shots, seconds = (shots - 1) / rate, damagePerShot = dmg }
end

-- ===== Wastes =====

-- Stats of a monster in a phase ("day" | "dusk" | "night" | "dawn"). The nightBuff applies in "night" only.
-- Returns { hp, damage, chaseSpeed, walkSpeed, buffed } or nil for unknown ids.
function MonsterRoster.phaseStats(id: string, phase: string): { hp: number, damage: number, chaseSpeed: number, walkSpeed: number, buffed: boolean }?
	local b: any = (Balance.MONSTERS :: any)[id]
	local a: any = (AiCfg.MONSTERS :: any)[id]
	if b == nil or a == nil then
		return nil
	end
	local e: any = (Roster :: any)[id]
	-- Only roster (Wastes) monsters get the Wastes night buff; every other zone and the boss stay unbuffed.
	local zone = if e ~= nil and b.zone == "Wastes" then "Wastes" else "NoNightBuff"
	local r = SpawnRules.phaseStats(zone, phase, { hp = b.hp, damage = a.attackDamage, speed = 1 }, e and e.nightBuff)
	return {
		hp = r.hp,
		damage = r.damage,
		chaseSpeed = a.chaseSpeed * r.speed,
		walkSpeed = a.walkSpeed * r.speed,
		buffed = r.buffed,
	}
end

-- ===== Dead Zone =====

-- Hive Mother: how many hivelings it may spawn now. state = { lastSpawnAt: number?, live: live minions of THIS mother }.
-- counts = { perPlayer, server }. Clamped by spawnCount, maxLive, the cooldown and the spawner caps. Never negative.
function MonsterRoster.hiveSpawn(id: string, state: any, counts: any, now: number): number
	local e: any = (Roster :: any)[id]
	local sp = e and e.special
	if not sp or not sp.spawnCount or type(state) ~= "table" or type(counts) ~= "table" then
		return 0
	end
	if state.lastSpawnAt ~= nil and now - state.lastSpawnAt < sp.spawnCooldown then
		return 0
	end
	local room = math.min(SpawnCfg.MAX_PER_PLAYER - counts.perPlayer, SpawnCfg.MAX_PER_SERVER - counts.server)
	local n = math.min(sp.spawnCount, sp.maxLive - (state.live or 0), room)
	return math.max(0, math.floor(n))
end

-- Wraith blink. state = { lastTeleportAt: number? }. target / self = {x,y,z}. Returns the landing point {x,y,z} or nil.
-- Blinks only when off cooldown and the target is between teleportMinDistance and teleportMaxDistance away.
-- Lands teleportBehind studs behind the target (on the far side from the Wraith).
function MonsterRoster.teleportPlan(id: string, state: any, selfPos: any, targetPos: any, now: number): any?
	local e: any = (Roster :: any)[id]
	local sp = e and e.special
	if not sp or not sp.teleportCooldown or type(state) ~= "table" then
		return nil
	end
	if state.lastTeleportAt ~= nil and now - state.lastTeleportAt < sp.teleportCooldown then
		return nil
	end
	local dx, dz = targetPos.x - selfPos.x, targetPos.z - selfPos.z
	local d = math.sqrt(dx * dx + dz * dz)
	if d <= sp.teleportMinDistance or d > sp.teleportMaxDistance then
		return nil
	end
	return { x = targetPos.x + dx / d * sp.teleportBehind, y = targetPos.y, z = targetPos.z + dz / d * sp.teleportBehind }
end

-- Fraction of raw weapon damage that reaches the monster (0-1), via MonsterDamage.
function MonsterRoster.damageFraction(monsterId: string, weaponId: string): number?
	local profile: any = (Balance.MONSTERS :: any)[monsterId]
	local w = MonsterRoster.weaponConfig(weaponId)
	if profile == nil or w == nil then
		return nil
	end
	local raw = w.damage * (w.pellets or 1)
	return MonsterDamage.apply(raw, w, profile) / raw
end

-- Stalker: hidden unless a player is within revealRadius or it is still inside a reveal window.
-- distance = nearest living player (nil/huge = none). revealedUntil = time the last reveal ends (or nil).
function MonsterRoster.stalkerHidden(id: string, distance: number?, now: number, revealedUntil: number?): boolean
	local e: any = (Roster :: any)[id]
	local sp = e and e.special
	if not sp or not sp.revealRadius then
		return false
	end
	if revealedUntil ~= nil and now < revealedUntil then
		return false
	end
	if distance ~= nil and distance <= sp.revealRadius then
		return false
	end
	return true
end

-- Time until which the Stalker stays visible after attacking or being hurt at `now`.
function MonsterRoster.revealUntil(id: string, now: number): number
	local e: any = (Roster :: any)[id]
	local d = e and e.special and e.special.revealDuration or 0
	return now + d
end

-- Damage multiplier for an attack: ambushMultiplier when the Stalker was still hidden at the moment it struck.
function MonsterRoster.ambushMultiplier(id: string, wasHidden: boolean): number
	local e: any = (Roster :: any)[id]
	local m = e and e.special and e.special.ambushMultiplier
	if wasHidden == true and type(m) == "number" then
		return m
	end
	return 1
end

-- Howler: how many monsters it may call now. state = { lastCallAt: number?, called: live called count }.
-- counts = { perPlayer, server } live monsters. Clamped by callCount, maxCalled, the cooldown and the spawner caps.
function MonsterRoster.howlerCall(id: string, state: any, counts: any, now: number): number
	local e: any = (Roster :: any)[id]
	local sp = e and e.special
	if not sp or not sp.callCount or type(state) ~= "table" or type(counts) ~= "table" then
		return 0
	end
	if state.lastCallAt ~= nil and now - state.lastCallAt < sp.callCooldown then
		return 0
	end
	local room = math.min(SpawnCfg.MAX_PER_PLAYER - counts.perPlayer, SpawnCfg.MAX_PER_SERVER - counts.server)
	local n = math.min(sp.callCount, sp.maxCalled - (state.called or 0), room)
	return math.max(0, math.floor(n))
end

-- Mutant Hound target choice. targets = list of { id, distance, seated }. Within sightRange a seated target
-- within seatedPriority wins (nearest seated); otherwise the nearest target. Returns the chosen entry or nil.
function MonsterRoster.houndPickTarget(id: string, targets: { any }): any?
	local e: any = (Roster :: any)[id]
	local ai: any = (AiCfg.MONSTERS :: any)[id]
	local sp = e and e.special
	local bestSeated, bestAny
	for _, t in targets do
		if bestAny == nil or t.distance < bestAny.distance then
			bestAny = t
		end
		if sp and ai and t.seated == true and t.distance <= math.min(sp.seatedPriority, ai.sightRange) then
			if bestSeated == nil or t.distance < bestSeated.distance then
				bestSeated = t
			end
		end
	end
	return bestSeated or bestAny
end

-- Hound chase speed: vehicleChaseSpeed when the target is seated, else chaseSpeed; both get the phase buff.
function MonsterRoster.houndChaseSpeed(id: string, targetSeated: boolean, phase: string): number?
	local st = MonsterRoster.phaseStats(id, phase)
	local e: any = (Roster :: any)[id]
	if st == nil or e == nil then
		return nil
	end
	local sp = e.special
	if targetSeated == true and sp.vehicleChaseSpeed then
		local ai: any = (AiCfg.MONSTERS :: any)[id]
		return sp.vehicleChaseSpeed * (st.chaseSpeed / ai.chaseSpeed)
	end
	return st.chaseSpeed
end

-- "melee" | "ranged": ranged when the roster has a projectile (Spitter).
function MonsterRoster.attackKind(id: string): string
	local e: any = (Roster :: any)[id]
	if e and e.special and e.special.projectileRange then
		return "ranged"
	end
	return "melee"
end

-- Horizontal knock-back velocity {x,y,z} away from the attacker; nil when the monster has none.
function MonsterRoster.knockbackVelocity(id: string, from: any, to: any, upward: number?): any?
	local e: any = (Roster :: any)[id]
	local force = e and e.special and e.special.knockbackForce
	if type(force) ~= "number" or force <= 0 then
		return nil
	end
	local dx, dz = to.x - from.x, to.z - from.z
	local len = math.sqrt(dx * dx + dz * dz)
	if len < 1e-6 then
		dx, dz, len = 0, 1, 1
	end
	return { x = dx / len * force, y = upward or 15, z = dz / len * force }
end

-- Where a ranged attack lands: nil if out of projectile range. Aim point is the target; flight time from speed.
function MonsterRoster.projectilePlan(id: string, from: any, to: any): { damage: number, flightTime: number, puddle: any }?
	local e: any = (Roster :: any)[id]
	local sp = e and e.special
	if not sp or not sp.projectileRange then
		return nil
	end
	local dx, dy, dz = to.x - from.x, to.y - from.y, to.z - from.z
	local d = math.sqrt(dx * dx + dy * dy + dz * dz)
	if d > sp.projectileRange then
		return nil
	end
	return {
		damage = sp.acidDamage,
		flightTime = d / sp.projectileSpeed,
		puddle = { dps = sp.puddleDps, duration = sp.puddleDuration, radius = sp.puddleRadius },
	}
end

-- Nearest cover point (list of {x,y,z}) within radius of pos, or nil. Used for Crawler spawn/idle spots.
function MonsterRoster.pickCover(pos: any, covers: { any }, radius: number): any?
	local best, bestD = nil, radius
	for _, c in covers do
		local dx, dz = c.x - pos.x, c.z - pos.z
		local d = math.sqrt(dx * dx + dz * dz)
		if d <= bestD then
			best, bestD = c, d
		end
	end
	return best
end

return MonsterRoster
