--!strict
-- Pure helpers for MonsterRosterConfig: validation, loot rolls, time-to-kill. No Roblox globals.
local Roster = require(script.Parent.Parent.Configs.Monsters.MonsterRosterConfig)
local Balance = require(script.Parent.Parent.Configs.Monsters.CombatBalanceConfig)
local AiCfg = require(script.Parent.Parent.Configs.Monsters.MonsterAiConfig)
local SpawnCfg = require(script.Parent.Parent.Configs.Monsters.SpawnConfig)
local AmmoTypes = require(script.Parent.AmmoTypes)
local MonsterDamage = require(script.Parent.MonsterDamage)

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
	for _, id in MonsterRoster.IDS do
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
