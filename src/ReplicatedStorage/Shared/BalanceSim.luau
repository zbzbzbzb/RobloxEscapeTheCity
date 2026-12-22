--!strict
-- Numbers-only balance check. Pure: no Roblox APIs, no randomness, no Instances. NOT a play-through.
-- Uses the real config modules and rule helpers (SpawnRules, MonsterDamage, MonsterRoster.timeToKill, LootTables,
-- CoopScaling, Warden). Assumptions about the player live in Configs/Balance/BalanceSimConfig.
--
-- Model, per (zone, phase, weapon tier):
--   roster      monsters that can spawn in that phase (SpawnConfig weights); if none, the zone's night/all-phase roster is
--               used for ttk only and `noSpawns` is true.
--   ttk         seconds to kill a monster of average level with the tier's best weapon (reloads included, accuracy applied).
--   pressure    expected monsters spawned per second for one player (batch / interval, night multiplier, co-op).
--   concurrent  min(per-player cap, pressure * (ttk + approach time)).
--   dps         damage per second taken = concurrent * average monster damage per second * HIT_UPTIME.
--   survival    seconds until a player with MAX_HEALTH and the zone's armour dies = (hp + armour) / dps.
--   danger      = dps (damage per second taken).
local Sim = require(script.Parent.Parent.Configs.Balance.BalanceSimConfig)
local Balance = require(script.Parent.Parent.Configs.Monsters.CombatBalanceConfig)
local AiCfg = require(script.Parent.Parent.Configs.Monsters.MonsterAiConfig)
local SpawnCfg = require(script.Parent.Parent.Configs.Monsters.SpawnConfig)
local RosterCfg = require(script.Parent.Parent.Configs.Monsters.MonsterRosterConfig)
local WardenCfg = require(script.Parent.Parent.Configs.Monsters.WardenConfig)
local HealthConfig = require(script.Parent.Parent.Configs.Health.HealthConfig)
local LootConfig = require(script.Parent.Parent.Configs.Loot.LootTablesConfig)
local SuperWeaponSources = require(script.Parent.Parent.Configs.Weapons.SuperWeaponSources)
local MonsterDamage = require(script.Parent.MonsterDamage)
local MonsterRoster = require(script.Parent.MonsterRoster)
local SpawnRules = require(script.Parent.SpawnRules)
local CoopScaling = require(script.Parent.CoopScaling)
local LootTables = require(script.Parent.LootTables)
local WeaponTiers = require(script.Parent.WeaponTiers)
local Warden = require(script.Parent.Warden)

local INF = math.huge

export type MonsterLine = { id: string, share: number, level: number, hp: number, dps: number, ttk: number, weapon: string? }
export type Row = {
	zone: string, phase: string, tier: string, players: number,
	noSpawns: boolean, monsters: { MonsterLine },
	ttk: number, pressure: number, concurrent: number, dps: number,
	armour: number, effectiveHp: number, survival: number, danger: number,
}
export type LootOdds = { zone: string, level: number, perTier: { [string]: number }, atLeast: { [string]: number }, higherTier: number, super: number }

local BalanceSim = {}

-- ===== weapons =====

-- Every weapon id the game has: container weapons plus the super weapons.
function BalanceSim.weaponIds(): { string }
	local ids: { string } = {}
	local seen: { [string]: boolean } = {}
	local function add(id: string)
		if not seen[id] and MonsterRoster.weaponConfig(id) ~= nil then
			seen[id] = true
			table.insert(ids, id)
		end
	end
	for _, id in LootConfig.WEAPON_IDS do
		add(id)
	end
	local supers: { string } = {}
	for id in SuperWeaponSources.SOURCES :: { [string]: any } do
		table.insert(supers, id)
	end
	table.sort(supers)
	for _, id in supers do
		add(id)
	end
	return ids
end

function BalanceSim.weaponsOfTier(tier: string): { string }
	local out: { string } = {}
	for _, id in BalanceSim.weaponIds() do
		local cfg: any = MonsterRoster.weaponConfig(id)
		if cfg.tier == tier then
			table.insert(out, id)
		end
	end
	table.sort(out)
	return out
end

-- Seconds for `shots` landed shots from one weapon: fire interval and a reload after every full magazine, divided by
-- accuracy * shooters. Time of the first shot is 0.
local function shotTime(cfg: any, shotIndex: number, shooters: number): number
	local rate = if type(cfg.fireRate) == "number" and cfg.fireRate > 0 then cfg.fireRate else 1
	local mag = math.max(1, cfg.magSize or 1)
	local cycles = math.floor(shotIndex / mag)
	local t = cycles * (mag / rate + (cfg.reloadTime or 0)) + (shotIndex - cycles * mag) / rate
	return t / (Sim.ACCURACY * shooters)
end

-- Seconds to kill a monster profile of `hp` hp with a weapon (the last shot's interval counts). INF if the weapon does nothing.
local function killSeconds(hp: number, weaponId: string, profile: any): number
	local w: any = MonsterRoster.weaponConfig(weaponId)
	if w == nil then
		return INF
	end
	local dmg = MonsterDamage.apply(w.damage * (w.pellets or 1), w, profile)
	if dmg <= 0 then
		return INF
	end
	local shots = math.ceil(hp / dmg)
	local rate = if type(w.fireRate) == "number" and w.fireRate > 0 then w.fireRate else 1
	return shotTime(w, shots - 1, 1) + 1 / (rate * Sim.ACCURACY)
end

-- ===== monsters =====

local function levelRange(zone: string, phase: string): (number, number)
	local z: any = (SpawnCfg.ZONES :: any)[zone]
	local m = if phase == "night" then z.nightLevelMult else 1
	return math.floor(z.levelMin * m + 0.5), math.floor(z.levelMax * m + 0.5)
end

local function rosterFor(zone: string, phase: string): ({ any }, boolean)
	local z: any = (SpawnCfg.ZONES :: any)[zone]
	local function pick(p: string?): { any }
		local out = {}
		for _, e in z.monsters do
			if e.weight > 0 and (p == nil or e.phases[p] == true) then
				table.insert(out, e)
			end
		end
		return out
	end
	local live = pick(phase)
	if #live > 0 then
		return live, false
	end
	local night = pick("night")
	if #night == 0 then
		night = pick(nil)
	end
	return night, true
end

-- Armour a player has in a zone: average armour roll * pickups carried, capped at MAX_ARMOUR.
function BalanceSim.armourIn(zone: string): number
	local z: any = LootConfig.ZONES[zone]
	if z == nil then
		return 0
	end
	return math.min(HealthConfig.MAX_ARMOUR, (z.armour.min + z.armour.max) / 2 * Sim.ARMOUR_PICKUPS_CARRIED)
end

-- Spawn pressure: monsters per second per player (0 when nothing can spawn in that phase).
function BalanceSim.spawnPressure(zone: string, phase: string, players: number?): number
	local z: any = (SpawnCfg.ZONES :: any)[zone]
	if z == nil or z.interval <= 0 then
		return 0
	end
	local live, none = rosterFor(zone, phase)
	if none or #live == 0 then
		return 0
	end
	local n = if phase == "night" then math.floor(z.batch * z.nightCountMult + 0.5) else z.batch
	n = math.min(CoopScaling.batch(n, players), CoopScaling.playerCap(SpawnCfg.MAX_PER_PLAYER, players))
	return n / (z.interval)
end

-- Monster stats at the zone's average level in a phase, after level scaling, co-op hp and the Wastes night buff.
local function monsterStats(zone: string, phase: string, id: string, players: number): (number, number, number)
	local lo, hi = levelRange(zone, phase)
	local level = (lo + hi) / 2
	local ls: any = SpawnRules.levelStats(id, level)
	local e: any = (RosterCfg :: any)[id]
	local ps = SpawnRules.phaseStats(zone, phase, { hp = ls.hp, damage = ls.damage, speed = 1 }, e and e.nightBuff)
	local ai: any = (AiCfg.MONSTERS :: any)[id]
	local cd = if ai.attackCooldown > 0 then ai.attackCooldown else 1
	return CoopScaling.hp(ps.hp, players), ps.damage / cd, level
end

-- Best weapon id of a tier against one monster (lowest kill time); nil when the tier has no weapon.
local function bestWeapon(tier: string, hp: number, profile: any): (string?, number)
	local best, bestT = nil, INF
	for _, id in BalanceSim.weaponsOfTier(tier) do
		local t = killSeconds(hp, id, profile)
		if best == nil or t < bestT then
			best, bestT = id, t
		end
	end
	return best, bestT
end

function BalanceSim.row(zone: string, phase: string, tier: string, players: number?): Row
	local n = CoopScaling.clampPlayers(players)
	local roster, noSpawns = rosterFor(zone, phase)
	local total = 0
	for _, e in roster do
		total += e.weight
	end
	local lines: { MonsterLine } = {}
	local ttk, dpsMonster = 0, 0
	for _, e in roster do
		local hp, dps, level = monsterStats(zone, phase, e.id, n)
		local w, t = bestWeapon(tier, hp, (Balance.MONSTERS :: any)[e.id])
		local share = e.weight / total
		table.insert(lines, { id = e.id, share = share, level = level, hp = hp, dps = dps, ttk = t, weapon = w })
		ttk += share * t
		dpsMonster += share * dps
	end
	local pressure = BalanceSim.spawnPressure(zone, phase, n)
	local concurrent = math.min(CoopScaling.playerCap(SpawnCfg.MAX_PER_PLAYER, n), pressure * (ttk + Sim.APPROACH_SECONDS))
	if pressure == 0 then
		concurrent = 0
	end
	local dps = concurrent * dpsMonster * Sim.HIT_UPTIME
	local armour = BalanceSim.armourIn(zone)
	local eff = HealthConfig.MAX_HEALTH + armour
	return {
		zone = zone, phase = phase, tier = tier, players = n, noSpawns = noSpawns, monsters = lines,
		ttk = ttk, pressure = pressure, concurrent = concurrent, dps = dps,
		armour = armour, effectiveHp = eff, survival = if dps > 0 then eff / dps else INF, danger = dps,
	}
end

-- Row with the best tier the player has by the zone (Sim.BEST_TIER).
function BalanceSim.bestRow(zone: string, phase: string, players: number?): Row
	return BalanceSim.row(zone, phase, Sim.BEST_TIER[zone], players)
end

-- Every zone x phase x weapon tier row.
function BalanceSim.table(players: number?): { Row }
	local out: { Row } = {}
	for _, zone in Sim.ZONE_ORDER do
		for _, phase in Sim.PHASES do
			for _, tier in WeaponTiers.TIERS do
				table.insert(out, BalanceSim.row(zone, phase, tier, players))
			end
		end
	end
	return out
end

-- ===== loot =====

-- Odds of each weapon tier for one weapon roll in a zone at a monster level (level 1 = a container roll).
-- atLeast[t] = chance of tier t or higher. higherTier = atLeast[Sim.HIGHER_TIER]. Super is never rolled (always 0).
function BalanceSim.lootOdds(zone: string, level: number?): LootOdds
	local lv = math.clamp(math.floor(level or 1), 1, LootConfig.MONSTER_DROP.MAX_LEVEL)
	local z: any = LootConfig.ZONES[zone]
	local perTier: { [string]: number } = {}
	local atLeast: { [string]: number } = {}
	local total = 0
	local w: { [string]: number } = {}
	for i, tier in WeaponTiers.TIERS do
		local base = if z then (z.weaponTiers[tier] or 0) else 0
		local e = base * (1 + LootConfig.MONSTER_DROP.TIER_BIAS_PER_LEVEL * (lv - 1) * (math.max(1, i) - 1))
		w[tier] = e
		total += e
	end
	for _, tier in WeaponTiers.TIERS do
		perTier[tier] = if total > 0 then w[tier] / total else 0
	end
	local acc = 0
	for i = #WeaponTiers.TIERS, 1, -1 do
		acc += perTier[WeaponTiers.TIERS[i]]
		atLeast[WeaponTiers.TIERS[i]] = acc
	end
	return {
		zone = zone, level = lv, perTier = perTier, atLeast = atLeast,
		higherTier = atLeast[Sim.HIGHER_TIER] or 0, super = perTier.Super or 0,
	}
end

-- Odds at the zone's average monster level in a phase (what a monster drop rolls), via LootTables.levelForHp.
function BalanceSim.dropOdds(zone: string, phase: string): LootOdds
	local lo, hi = levelRange(zone, phase)
	return BalanceSim.lootOdds(zone, math.floor((lo + hi) / 2))
end

-- ===== Warden =====

export type WardenRun = {
	players: number, mode: string, weapons: { string }, seconds: number, shots: number, killed: boolean,
	phaseSeconds: { number }, maxHp: number, plates: number,
}

-- One fight. weaponFor(phase) returns the weapon id used in that boss phase. Shooters fire in parallel.
local function fight(players: number, weaponFor: (number) -> string): WardenRun
	local n = CoopScaling.clampPlayers(players)
	local maxHp = Warden.scaledHp(n)
	local state = { hp = maxHp, maxHp = maxHp, plates = Warden.platePool(n) }
	local t, shots, mag, last = 0, 0, 0, ""
	local phaseAt = { 0, -1, -1 }
	local used: { string } = {}
	while state.hp > 0 and shots < Sim.WARDEN.MAX_SHOTS do
		local id = weaponFor(Warden.phaseFor(state.hp, state.maxHp))
		local w: any = MonsterRoster.weaponConfig(id)
		if id ~= last then
			mag = 0
			last = id
			if not table.find(used, id) then
				table.insert(used, id)
			end
		end
		local rate = if type(w.fireRate) == "number" and w.fireRate > 0 then w.fireRate else 1
		t += 1 / (rate * Sim.ACCURACY * n)
		mag += 1
		if mag >= (w.magSize or 1) then
			t += (w.reloadTime or 0) / (Sim.ACCURACY * n)
			mag = 0
		end
		shots += 1
		Warden.applyHit(w.damage * (w.pellets or 1), w, state)
		local ph = Warden.phaseFor(state.hp, state.maxHp)
		if ph >= 2 and phaseAt[2] < 0 then
			phaseAt[2] = t
		end
		if ph >= 3 and phaseAt[3] < 0 then
			phaseAt[3] = t
		end
	end
	local killed = state.hp <= 0
	return {
		players = n, mode = "", weapons = used, seconds = if killed then t else INF, shots = shots, killed = killed,
		phaseSeconds = { if phaseAt[2] >= 0 then phaseAt[2] else INF, if phaseAt[3] >= 0 then phaseAt[3] else INF },
		maxHp = maxHp, plates = Warden.platePool(n),
	}
end

-- Best weapon id of a tier for the Warden fight (lowest total fight time); nil when the tier has none.
local function wardenWeapon(tier: string, players: number): string?
	local best, bestT = nil, INF
	for _, id in BalanceSim.weaponsOfTier(tier) do
		local r = fight(players, function()
			return id
		end)
		if best == nil or r.seconds < bestT then
			best, bestT = id, r.seconds
		end
	end
	return best
end

-- Warden fight for `players` fighters in three modes:
--   super       super weapons only (best one)
--   legendary   legendary weapons only (phase 1 plates make this impossible: seconds = INF)
--   mixed       super weapon in phase 1 (plates), legendary after
function BalanceSim.warden(players: number?): { super: WardenRun, legendary: WardenRun, mixed: WardenRun }
	local n = CoopScaling.clampPlayers(players)
	local sup = wardenWeapon("Super", n) :: string
	local leg = wardenWeapon("Legendary", n) :: string
	local a = fight(n, function()
		return sup
	end)
	a.mode = "super"
	local b = fight(n, function()
		return leg
	end)
	b.mode = "legendary"
	local c = fight(n, function(phase: number)
		return if phase == 1 then sup else leg
	end)
	c.mode = "mixed"
	return { super = a, legendary = b, mixed = c }
end

export type WardenThreat = { phase: number, bossDps: number, summonDps: number, dps: number, survival: number }

-- Damage per second a fighter takes from the Warden (plus phase-2 summons) and how long a fighter lasts.
-- Phase 3 is enraged. Summons only count in phase 2 (and 3 if SUMMON_IN_PHASE3).
function BalanceSim.wardenThreat(phase: number): WardenThreat
	local ai: any = (AiCfg.MONSTERS :: any)[WardenCfg.ID]
	local cd = if ai.attackCooldown > 0 then ai.attackCooldown else 1
	local boss = Warden.enrageStats(phase, { damage = ai.attackDamage / cd, speed = 1 }).damage * Sim.HIT_UPTIME
	local summon = 0
	if phase == 2 or (phase == 3 and WardenCfg.SUMMON_IN_PHASE3) then
		local sum = 0
		for _, id in WardenCfg.SUMMON_IDS do
			local ls: any = SpawnRules.levelStats(id, Sim.WARDEN.SUMMON_LEVEL)
			local a: any = (AiCfg.MONSTERS :: any)[id]
			sum += ls.damage / (if a.attackCooldown > 0 then a.attackCooldown else 1)
		end
		summon = WardenCfg.SUMMON_MAX_LIVE * (sum / #WardenCfg.SUMMON_IDS) * Sim.HIT_UPTIME
	end
	local dps = boss + summon
	local eff = HealthConfig.MAX_HEALTH + BalanceSim.armourIn(Sim.WARDEN.ZONE)
	return { phase = phase, bossDps = boss, summonDps = summon, dps = dps, survival = if dps > 0 then eff / dps else INF }
end

-- ===== loot supply =====
-- Items a zone offers if a player (or party) cleared every pickup/container and waited for the respawns, per hour.
-- kinds = number of spots per kind: "gun" (ground pickup, 1 item) or a container kind (Crate/Locker/Car/Body).
-- Gear = weapon + armour + medkit share of the zone's category weights (what makes a player stronger).
export type Supply = { stock: number, itemsPerHour: number, gearPerHour: number, gearShare: number }
function BalanceSim.gearShare(zone: string): number
	local z: any = LootConfig.ZONES[zone]
	local total, gear = 0, 0
	for cat, w in z.categories do
		total += w
		if cat == "weapon" or cat == "armour" or cat == "medkit" then
			gear += w
		end
	end
	return if total > 0 then gear / total else 0
end

function BalanceSim.lootSupply(zone: string, kinds: { [string]: number }, respawnMult: number?): Supply
	local mult = respawnMult or 1
	local stock, perHour = 0, 0
	for kind, n in kinds do
		local items, seconds = 1, LootConfig.PICKUPS.RESPAWN_SECONDS
		if kind ~= "gun" then
			local k: any = LootConfig.CONTAINER_KINDS[kind]
			items, seconds = (k.items.min + k.items.max) / 2, k.respawnSeconds
		end
		seconds *= mult
		stock += n * items
		perHour += n * items * 3600 / seconds
	end
	local g = BalanceSim.gearShare(zone)
	return { stock = stock, itemsPerHour = perHour, gearPerHour = perHour * g, gearShare = g }
end

-- What the old region system placed: PICKUPS.PER_REGION guns and containersPerRegion per ring box.
function BalanceSim.legacyKinds(zone: string, regions: number): { [string]: number }
	local out: { [string]: number } = { gun = regions * LootConfig.PICKUPS.PER_REGION }
	for kind, n in (LootConfig.ZONES[zone] :: any).containersPerRegion do
		out[kind] = regions * n
	end
	return out
end

return BalanceSim
