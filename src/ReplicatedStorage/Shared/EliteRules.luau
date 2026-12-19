--!strict
-- Dead Zone elite rules. Pure: no Instances. Every number comes from CombatBalanceConfig / MonsterRosterConfig.
--  (a) Juggernaut plates: a plate-HP pool absorbs front hits and rams; back hits bypass it and take backMultiplier.
--  (b) Wraith: 0 damage unless ammoType == EnergyCells or the weapon is UV (Daybreaker). Blinks behind a player, clamped.
--  (c) Hive Mother: brood spawning (cooldown + live cap) and a time-to-kill estimate.

local Balance = require(script.Parent.Parent.Configs.Monsters.CombatBalanceConfig)
local RosterCfg = require(script.Parent.Parent.Configs.Monsters.MonsterRosterConfig)
local MonsterDamage = require(script.Parent.MonsterDamage)
local MonsterRoster = require(script.Parent.MonsterRoster)

local EliteRules = {}

local function isNum(v: any): boolean
	return type(v) == "number" and v == v
end

-- ===== (a) plates =====

-- Starting plate pool for a profile (0 when it has no plates).
function EliteRules.plateHpOf(profile: any): number
	if type(profile) == "table" and isNum(profile.plateHp) and profile.plateHp > 0 then
		return profile.plateHp
	end
	return 0
end

-- Splits `dealt` (already scaled by MonsterDamage.apply) between plates and hp. plates = remaining pool (>= 0).
-- Back hits bypass plates. Front hits and rams drain plates first; overflow carries over to hp.
-- Returns hpDamage, newPlates. Never negative, total never exceeds dealt.
function EliteRules.splitPlates(dealt: number, plates: number, hit: any?): (number, number)
	if not isNum(dealt) or dealt <= 0 then
		return 0, math.max(0, if isNum(plates) then plates else 0)
	end
	local pool = if isNum(plates) then math.max(0, plates) else 0
	if type(hit) == "table" and hit.back == true and hit.ram ~= true then
		return dealt, pool
	end
	if pool >= dealt then
		return 0, pool - dealt
	end
	return dealt - pool, 0
end

-- Full NPC damage path: armour/energy scaling then plates. state = { plates: number }, mutated.
-- Returns hpDamage (what the Humanoid should lose).
function EliteRules.damage(rawDamage: number, weaponConfig: any, profile: any, state: any, hit: any?): number
	local dealt = MonsterDamage.apply(rawDamage, weaponConfig, profile, hit)
	if dealt <= 0 or EliteRules.plateHpOf(profile) <= 0 or type(state) ~= "table" then
		return dealt
	end
	local hp, plates = EliteRules.splitPlates(dealt, state.plates, hit)
	state.plates = plates
	return hp
end

-- ===== (b) Wraith =====

-- True when the weapon can hurt an energyOnly monster (EnergyCells ammo or UV weapon id).
function EliteRules.hurtsWraith(weaponConfig: any): boolean
	if type(weaponConfig) ~= "table" then
		return false
	end
	return weaponConfig.ammoType == Balance.ENERGY_AMMO or (Balance.UV_WEAPON_IDS :: { [string]: boolean })[weaponConfig.id] == true
end

-- Wraith blink. Wraps MonsterRoster.teleportPlan and clamps the landing point to teleportMaxDistance of the Wraith,
-- so the jump is never longer than the configured range. Returns {x,y,z} or nil.
function EliteRules.blink(id: string, state: any, selfPos: any, targetPos: any, now: number): any?
	local spot = MonsterRoster.teleportPlan(id, state, selfPos, targetPos, now)
	if not spot then
		return nil
	end
	local sp = (RosterCfg :: any)[id].special
	local dx, dz = spot.x - selfPos.x, spot.z - selfPos.z
	local d = math.sqrt(dx * dx + dz * dz)
	if d > sp.teleportMaxDistance and d > 0 then
		local k = sp.teleportMaxDistance / d
		return { x = selfPos.x + dx * k, y = spot.y, z = selfPos.z + dz * k }
	end
	return spot
end

-- ===== (c) Hive Mother =====

-- Hivelings the mother may spawn now (cooldown, live cap and spawner caps). See MonsterRoster.hiveSpawn.
function EliteRules.hiveSpawn(id: string, state: any, counts: any, now: number): number
	return MonsterRoster.hiveSpawn(id, state, counts, now)
end

-- ===== time to kill =====

-- Seconds of continuous fire from ONE shooter to kill monster `id` with `weaponConfig`, including plates, reloads and
-- (for the Hive Mother) the time spent clearing hivelings it keeps spawning. opts = { back: boolean? } (all shots hit).
-- Returns math.huge if the weapon does nothing. Estimate only: assumes every shot hits, no movement.
function EliteRules.timeToKill(id: string, weaponConfig: any, opts: any?): number
	local profile: any = (Balance.MONSTERS :: any)[id]
	if profile == nil or type(weaponConfig) ~= "table" then
		return math.huge
	end
	local hit = { back = type(opts) == "table" and opts.back == true }
	local pellets = weaponConfig.pellets or 1
	local raw = weaponConfig.damage * pellets
	local perShot = MonsterDamage.apply(raw, weaponConfig, profile, hit)
	if perShot <= 0 or not isNum(weaponConfig.fireRate) or weaponConfig.fireRate <= 0 then
		return math.huge
	end
	local pool = profile.hp + (if hit.back then 0 else EliteRules.plateHpOf(profile))
	local shots = math.ceil(pool / perShot)
	local mag = math.max(1, weaponConfig.magSize or shots)
	local reloads = math.max(0, math.ceil(shots / mag) - 1)
	local t = shots / weaponConfig.fireRate + reloads * (weaponConfig.reloadTime or 0)

	local sp = (RosterCfg :: any)[id].special
	if sp and sp.spawnCount and sp.spawnCooldown then
		-- Each brood costs the shooter time to clear; iterate because the added time allows more broods.
		local minion: any = (Balance.MONSTERS :: any)[sp.minionId]
		local perMinionShots = 1
		if minion then
			local m = MonsterDamage.apply(raw, weaponConfig, minion, nil)
			perMinionShots = if m > 0 then math.ceil(minion.hp / m) else 1
		end
		local base, total = t, t
		for _ = 1, 20 do
			local broods = math.floor(total / sp.spawnCooldown) + 1
			local spawned = broods * sp.spawnCount
			local nextTotal = base + spawned * perMinionShots / weaponConfig.fireRate
			if math.abs(nextTotal - total) < 1e-6 then
				break
			end
			total = nextTotal
		end
		t = total
	end
	return t
end

return EliteRules
