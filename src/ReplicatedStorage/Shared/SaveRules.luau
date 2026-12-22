--!strict
-- Pure save rules: no Roblox globals, no DataStore calls. SaveService owns the DataStore and the clock; every decision
-- (what a record looks like, what is kept, who holds the lock, whether a write is allowed) is made here.
-- Records are plain tables only (strings, numbers, booleans, arrays, string-keyed tables).
local SaveConfig = require("../Configs/Save/SaveConfig")
local SafehouseConfig = require("../Configs/Zones/SafehouseConfig")
local ZoneGatesConfig = require("../Configs/Zones/ZoneGatesConfig")
local SuperWeaponSources = require("../Configs/Weapons/SuperWeaponSources")
local InventoryConfig = require("../Configs/Inventory/InventoryConfig")
local ScrapConfig = require("../Configs/Economy/ScrapConfig")
local CosmeticsConfig = require("../Configs/Economy/CosmeticsConfig")

export type Stats = { kills: number, deaths: number, escapes: number, bestZone: number, playTime: number }
export type StashEntry = { id: string, qty: number }
export type Profile = {
	safehouses: { string },
	lastCheckpoint: string,
	gates: { string },
	stash: { StashEntry },
	superWeapons: { string },
	stats: Stats,
	tutorialDone: boolean,
	scrap: number,
	cosmetics: { string },
	equipped: { string }, -- equipped cosmetic ids (one per slot is enforced when applied)
	purchases: { string }, -- processed Roblox PurchaseIds (idempotent receipts), newest last, capped
	garageKind: string, -- Garage pass: the stored vehicle KIND only ("" = none)
}
export type Lock = { jobId: string, time: number }

local SaveRules = {}
SaveRules.CONFIG = SaveConfig

local function cfg(config: any): any
	return config or SaveConfig
end

local function isNum(n: any): boolean
	return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

-- Whole number clamped to [lo, hi]; anything that is not a finite number becomes lo.
local function clampInt(n: any, lo: number, hi: number): number
	if not isNum(n) then
		return lo
	end
	return math.clamp(math.floor(n), lo, hi)
end

-- Sets of valid ids, built from the existing configs so the save can never invent one.
local function idSet(list: { any }, field: string?): { [string]: boolean }
	local s: { [string]: boolean } = {}
	for _, v in list do
		local id = if field then v[field] else v
		if type(id) == "string" then
			s[id] = true
		end
	end
	return s
end

function SaveRules.validSafehouses(): { [string]: boolean }
	return idSet(SafehouseConfig.HOUSES, "name")
end

function SaveRules.validGates(): { [string]: boolean }
	return idSet(ZoneGatesConfig.GATES, "id")
end

function SaveRules.validSuperWeapons(): { [string]: boolean }
	local s: { [string]: boolean } = {}
	for id in SuperWeaponSources.SOURCES do
		s[id] = true
	end
	return s
end

function SaveRules.validItems(): { [string]: boolean }
	local s: { [string]: boolean } = {}
	for id in InventoryConfig.STACK_SIZES do
		s[id] = true
	end
	return s
end

function SaveRules.validCosmetics(): { [string]: boolean }
	local s: { [string]: boolean } = {}
	for id in ScrapConfig.COSMETICS do
		s[id] = true
	end
	for id in CosmeticsConfig.BY_ID do
		s[id] = true
	end
	return s
end

function SaveRules.key(userId: number, config: any?): string
	return cfg(config).KEY_PREFIX .. tostring(math.floor(userId))
end

function SaveRules.defaultStats(): Stats
	return { kills = 0, deaths = 0, escapes = 0, bestZone = 0, playTime = 0 }
end

function SaveRules.defaultProfile(config: any?): Profile
	return {
		safehouses = {},
		lastCheckpoint = cfg(config).FALLBACK_CHECKPOINT,
		gates = {},
		stash = {},
		superWeapons = {},
		stats = SaveRules.defaultStats(),
		tutorialDone = cfg(config).DEFAULT_TUTORIAL_DONE == true,
		scrap = 0,
		cosmetics = {},
		equipped = {},
		purchases = {},
		garageKind = "",
	}
end

-- Keeps only known string ids, once each, in the original order.
local function cleanIdList(raw: any, valid: { [string]: boolean }): { string }
	local out: { string } = {}
	if type(raw) ~= "table" then
		return out
	end
	local seen: { [string]: boolean } = {}
	for i = 1, #raw do
		local id = raw[i]
		if type(id) == "string" and valid[id] and not seen[id] then
			seen[id] = true
			table.insert(out, id)
		end
	end
	return out
end

-- Receipt ids: short strings, once each, keeping the newest MAX_PURCHASES.
SaveRules.MAX_PURCHASES = 500
local function cleanPurchases(raw: any): { string }
	local out: { string } = {}
	if type(raw) ~= "table" then
		return out
	end
	local seen: { [string]: boolean } = {}
	for i = 1, #raw do
		local id = raw[i]
		if type(id) == "string" and #id >= 1 and #id <= 64 and not seen[id] then
			seen[id] = true
			table.insert(out, id)
		end
	end
	while #out > SaveRules.MAX_PURCHASES do
		table.remove(out, 1)
	end
	return out
end

local function cleanStash(raw: any, config: any, limit: number): { StashEntry }
	local out: { StashEntry } = {}
	if type(raw) ~= "table" then
		return out
	end
	local valid = SaveRules.validItems()
	for i = 1, #raw do
		if #out >= limit then
			break
		end
		local e = raw[i]
		if type(e) == "table" and type(e.id) == "string" and valid[e.id] and isNum(e.qty) then
			local stackMax = InventoryConfig.STACK_SIZES[e.id] or InventoryConfig.DEFAULT_STACK
			local qty = clampInt(e.qty, 0, stackMax)
			if qty >= 1 then
				table.insert(out, { id = e.id, qty = qty })
			end
		end
	end
	return out
end

local function cleanStats(raw: any, config: any): Stats
	local s = SaveRules.defaultStats()
	if type(raw) ~= "table" then
		return s
	end
	local hi = config.MAX_STAT
	s.kills = clampInt(raw.kills, 0, hi)
	s.deaths = clampInt(raw.deaths, 0, hi)
	s.escapes = clampInt(raw.escapes, 0, hi)
	s.bestZone = clampInt(raw.bestZone, 0, config.MAX_ZONE_INDEX)
	s.playTime = clampInt(raw.playTime, 0, hi)
	return s
end

-- Validates every field of a (possibly hostile or corrupt) table; never trusts it. Always returns a full Profile.
-- Stash entries kept on load: the base size, or the larger Bigger Stash size when the caller (the server, after checking
-- ownership) passes it. Anything else, a bigger number included, is clamped into [MAX_STASH_SIZE, MAX_STASH_SIZE_PASS].
function SaveRules.stashLimit(requested: any, config: any?): number
	local c = cfg(config)
	if not isNum(requested) then
		return c.MAX_STASH_SIZE
	end
	return clampInt(requested, c.MAX_STASH_SIZE, c.MAX_STASH_SIZE_PASS)
end

-- A vehicle kind is a short plain word; the server checks it against the car/bike configs before using it.
local function cleanKind(raw: any): string
	if type(raw) == "string" and #raw <= 24 and string.match(raw, "^%a+$") ~= nil then
		return raw
	end
	return ""
end

function SaveRules.sanitize(raw: any, config: any?, stashLimit: number?): Profile
	local c = cfg(config)
	local p = SaveRules.defaultProfile(c)
	if type(raw) ~= "table" then
		return p
	end
	p.safehouses = cleanIdList(raw.safehouses, SaveRules.validSafehouses())
	p.gates = cleanIdList(raw.gates, SaveRules.validGates())
	p.superWeapons = cleanIdList(raw.superWeapons, SaveRules.validSuperWeapons())
	p.stash = cleanStash(raw.stash, c, SaveRules.stashLimit(stashLimit, c))
	p.garageKind = cleanKind(raw.garageKind)
	p.stats = cleanStats(raw.stats, c)
	p.scrap = clampInt(raw.scrap, 0, ScrapConfig.MAX_SCRAP) -- missing (v1 record), NaN, negative or huge -> 0..MAX_SCRAP
	p.cosmetics = cleanIdList(raw.cosmetics, SaveRules.validCosmetics())
	p.equipped = cleanIdList(raw.equipped, SaveRules.validCosmetics()) -- optional field, missing = nothing equipped
	p.purchases = cleanPurchases(raw.purchases) -- optional field, missing = none (no version bump)
	p.tutorialDone = if raw.tutorialDone == nil then c.DEFAULT_TUTORIAL_DONE == true else raw.tutorialDone == true -- records from before the tutorial have no field: false
	-- Checkpoint only counts if that house is unlocked; else the most recently unlocked one; else the fallback.
	local cp = raw.lastCheckpoint
	local ok = false
	if type(cp) == "string" then
		for _, h in p.safehouses do
			if h == cp then
				ok = true
			end
		end
	end
	if ok then
		p.lastCheckpoint = cp
	elseif #p.safehouses > 0 then
		p.lastCheckpoint = p.safehouses[#p.safehouses]
	end
	return p
end

-- Upgrades a raw stored record. Returns (profile, status):
--   "new"      raw is nil (first join)
--   "ok"       current version
--   "migrated" older version (or no version), upgraded in the profile
--   "future"   written by a newer game version: the profile is DEFAULT and read-only; saveTransform will not write
--              over the stored record, so a newer server's data is never lost to an older one.
--   "corrupt"  not a table: defaults
function SaveRules.migrate(raw: any, config: any?, stashLimit: number?): (Profile, string)
	local c = cfg(config)
	if raw == nil then
		return SaveRules.defaultProfile(c), "new"
	end
	if type(raw) ~= "table" then
		return SaveRules.defaultProfile(c), "corrupt"
	end
	local v = raw.version
	if isNum(v) and v > c.SCHEMA_VERSION then
		return SaveRules.defaultProfile(c), "future"
	end
	-- v1 -> v2: scrap and cosmetics did not exist; sanitize gives scrap = 0 and no cosmetics. Add steps here per bump.
	local status = if v == c.SCHEMA_VERSION then "ok" else "migrated"
	return SaveRules.sanitize(raw, c, stashLimit), status
end

-- May a session in this state write to the DataStore? Only then is it safe to sell something that must be saved:
-- "readonly" sessions are loaded but never rewrite the record, so a purchase made in one would be lost.
function SaveRules.canPersist(state: any): boolean
	return state == "loaded"
end

-- Plain-table record for the DataStore. `lock` is nil to leave the lock empty.
function SaveRules.serialize(profile: Profile, lock: Lock?, config: any?): { [string]: any }
	local c = cfg(config)
	-- The profile comes from the server (never a client), so the stash may use the largest size here.
	local p = SaveRules.sanitize(profile, c, c.MAX_STASH_SIZE_PASS)
	local rec: { [string]: any } = {
		version = c.SCHEMA_VERSION,
		safehouses = p.safehouses,
		lastCheckpoint = p.lastCheckpoint,
		gates = p.gates,
		stash = p.stash,
		superWeapons = p.superWeapons,
		stats = p.stats,
		tutorialDone = p.tutorialDone,
		scrap = p.scrap,
		cosmetics = p.cosmetics,
		equipped = p.equipped,
		purchases = p.purchases,
		garageKind = p.garageKind,
	}
	if lock then
		rec.lock = { jobId = lock.jobId, time = lock.time }
	end
	return rec
end

-- Record -> (Profile, status). The lock is not part of the profile.
function SaveRules.deserialize(raw: any, config: any?, stashLimit: number?): (Profile, string)
	return SaveRules.migrate(raw, config, stashLimit)
end

-- Reads a lock out of a stored record; nil when missing or malformed (a malformed lock counts as empty).
function SaveRules.readLock(raw: any): Lock?
	if type(raw) ~= "table" or type(raw.lock) ~= "table" then
		return nil
	end
	local l = raw.lock
	if type(l.jobId) ~= "string" or l.jobId == "" or not isNum(l.time) then
		return nil
	end
	return { jobId = l.jobId, time = l.time }
end

function SaveRules.isStale(lock: Lock, now: number, config: any?): boolean
	return now - lock.time >= cfg(config).LOCK_TIMEOUT_SECONDS
end

-- Shallow-ish copy of a stored record so a transform never mutates the table UpdateAsync gave it.
local function copyRecord(raw: any): { [string]: any }
	local out: { [string]: any } = {}
	if type(raw) == "table" then
		for k, v in raw do
			out[k] = v
		end
	end
	return out
end

-- UpdateAsync transform for joining. Returns (newRecord or nil, reason). nil cancels the update (nothing written).
--   empty / ours / stale lock  -> take it ("ok", "ours", "takeover", "new")
--   fresh lock of another job  -> refuse ("locked")
-- The rest of the stored record is kept exactly as is (a "future" record is not rewritten, only the lock changes).
function SaveRules.acquireLock(old: any, jobId: string, now: number, config: any?): ({ [string]: any }?, string)
	local c = cfg(config)
	if type(jobId) ~= "string" or jobId == "" or not isNum(now) then
		return nil, "bad arguments"
	end
	local lock = SaveRules.readLock(old)
	local reason = "ok"
	if old == nil then
		reason = "new"
	elseif lock ~= nil and lock.jobId == jobId then
		reason = "ours"
	elseif lock ~= nil then
		if not SaveRules.isStale(lock, now, c) then
			return nil, "locked"
		end
		reason = "takeover"
	end
	local rec = copyRecord(old)
	if old == nil or type(old) ~= "table" then
		rec = SaveRules.serialize(SaveRules.defaultProfile(c), nil, c)
	end
	rec.lock = { jobId = jobId, time = now }
	return rec, reason
end

-- UpdateAsync transform for saving. Refuses (nil, reason) unless we still hold the lock, and never overwrites a
-- record from a newer schema version. release=true clears the lock in the same write.
function SaveRules.saveTransform(old: any, profile: Profile, jobId: string, now: number, release: boolean?, config: any?): ({ [string]: any }?, string)
	local c = cfg(config)
	if type(jobId) ~= "string" or jobId == "" or not isNum(now) then
		return nil, "bad arguments"
	end
	local lock = SaveRules.readLock(old)
	if lock == nil or lock.jobId ~= jobId then
		return nil, "lost lock"
	end
	if type(old) == "table" and isNum(old.version) and old.version > c.SCHEMA_VERSION then
		return nil, "future version"
	end
	local newLock: Lock? = if release == true then nil else { jobId = jobId, time = now }
	return SaveRules.serialize(profile, newLock, c), "ok"
end

-- UpdateAsync transform for leaving without saving data (e.g. a read-only "future" profile): clears the lock only if ours.
function SaveRules.releaseLock(old: any, jobId: string): ({ [string]: any }?, string)
	local lock = SaveRules.readLock(old)
	if type(old) ~= "table" or lock == nil then
		return nil, "no lock"
	end
	if lock.jobId ~= jobId then
		return nil, "not ours"
	end
	local rec = copyRecord(old)
	rec.lock = nil
	return rec, "ok"
end

-- Seconds to wait after failed try number `attempt` (1-based): base * 2^(attempt-1), capped.
function SaveRules.backoff(attempt: number, config: any?): number
	local c = cfg(config)
	return math.min(c.RETRY_BASE_SECONDS * 2 ^ (attempt - 1), c.RETRY_MAX_SECONDS)
end

-- Calls fn() up to `attempts` times; an error (throw) is a failed try, a return is success. Between tries it calls
-- waitFn(seconds), passed in by the caller so tests never wait. Returns (ok, valueOrLastError, triesUsed).
function SaveRules.withRetry(fn: () -> any, attempts: number, waitFn: (number) -> (), config: any?): (boolean, any, number)
	local n = if isNum(attempts) then math.max(1, math.floor(attempts)) else 1
	local lastErr: any = "no attempt"
	for i = 1, n do
		local ok, res = pcall(fn)
		if ok then
			return true, res, i
		end
		lastErr = res
		if i < n then
			waitFn(SaveRules.backoff(i, config))
		end
	end
	return false, lastErr, n
end

return SaveRules
