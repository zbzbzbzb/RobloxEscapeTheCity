--!nocheck
-- Spec for SaveRules (pure) against an in-test fake UpdateAsync store (a plain table). No Roblox, no DataStore.
local Rules = require("../src/ReplicatedStorage/Shared/SaveRules")
local Config = require("../src/ReplicatedStorage/Configs/Save/SaveConfig")
local SafehouseConfig = require("../src/ReplicatedStorage/Configs/Zones/SafehouseConfig")

local passed, failed = 0, 0
local function test(name, fn)
	local ok, err = pcall(fn)
	if ok then
		passed += 1
		print("PASS " .. name)
	else
		failed += 1
		print("FAIL " .. name .. ": " .. tostring(err))
	end
end
local function eq(a, b)
	if a ~= b then
		error(("expected %s, got %s"):format(tostring(b), tostring(a)), 2)
	end
end

-- Fake store: UpdateAsync(key, fn) runs fn(old) -> (new, reason); a nil result cancels the write. Mirrors Roblox:
-- the transform gets a copy, so mutating it never changes the store.
local function deepCopy(v)
	if type(v) ~= "table" then
		return v
	end
	local o = {}
	for k, x in pairs(v) do
		o[k] = deepCopy(x)
	end
	return o
end
local function newStore()
	local s = { data = {}, writes = 0 }
	function s:UpdateAsync(key, fn)
		local new, reason = fn(deepCopy(self.data[key]))
		if new ~= nil then
			self.data[key] = deepCopy(new)
			self.writes += 1
		end
		return new, reason
	end
	return s
end
local KEY = Rules.key(42)
local T0 = 1000

local function sampleProfile()
	local p = Rules.defaultProfile()
	p.safehouses = { "Downtown", "Suburbs" }
	p.lastCheckpoint = "Suburbs"
	p.gates = { "DowntownSuburbs" }
	p.stash = { { id = "PistolAmmo", qty = 30 } }
	p.superWeapons = { "Railgun" }
	p.stats = { kills = 7, deaths = 2, escapes = 1, bestZone = 3, playTime = 600 }
	return p
end

test("key uses the prefix and user id", function()
	eq(KEY, "Player_42")
end)

test("default profile is empty with the fallback checkpoint", function()
	local p = Rules.defaultProfile()
	eq(#p.safehouses, 0)
	eq(#p.gates, 0)
	eq(#p.stash, 0)
	eq(#p.superWeapons, 0)
	eq(p.lastCheckpoint, Config.FALLBACK_CHECKPOINT)
	eq(p.stats.kills + p.stats.deaths + p.stats.escapes + p.stats.bestZone + p.stats.playTime, 0)
end)

test("MAX_STASH_SIZE matches SafehouseConfig.STASH_SLOTS", function()
	eq(Config.MAX_STASH_SIZE, SafehouseConfig.STASH_SLOTS)
end)

test("round trip through the store keeps the profile", function()
	local store = newStore()
	store:UpdateAsync(KEY, function(old) return Rules.acquireLock(old, "A", T0) end)
	local _, why = store:UpdateAsync(KEY, function(old) return Rules.saveTransform(old, sampleProfile(), "A", T0 + 5, true) end)
	eq(why, "ok")
	eq(store.data[KEY].lock, nil)
	local p, status = Rules.deserialize(store.data[KEY])
	eq(status, "ok")
	eq(p.lastCheckpoint, "Suburbs")
	eq(p.safehouses[2], "Suburbs")
	eq(p.gates[1], "DowntownSuburbs")
	eq(p.stash[1].id, "PistolAmmo")
	eq(p.stash[1].qty, 30)
	eq(p.superWeapons[1], "Railgun")
	eq(p.stats.kills, 7)
	eq(p.stats.bestZone, 3)
end)

test("serialized record is plain data with the schema version", function()
	local rec = Rules.serialize(sampleProfile(), { jobId = "A", time = T0 })
	eq(rec.version, Config.SCHEMA_VERSION)
	eq(rec.lock.jobId, "A")
	for k, v in pairs(rec) do
		eq(type(k), "string")
		eq(type(v) == "function" or type(v) == "userdata", false)
	end
end)

test("unknown ids are dropped", function()
	local p = Rules.sanitize({
		safehouses = { "Downtown", "Atlantis", "Downtown" },
		gates = { "Nope", "DowntownSuburbs" },
		superWeapons = { "Railgun", "FakeGun" },
		stash = { { id = "PistolAmmo", qty = 5 }, { id = "Bogus", qty = 5 }, "junk" },
		lastCheckpoint = "Atlantis",
	})
	eq(#p.safehouses, 1)
	eq(p.safehouses[1], "Downtown")
	eq(#p.gates, 1)
	eq(#p.superWeapons, 1)
	eq(#p.stash, 1)
	eq(p.lastCheckpoint, "Downtown")
end)

test("stash is clamped in size and quantity", function()
	local raw = { stash = {} }
	for i = 1, 40 do
		raw.stash[i] = { id = "PistolAmmo", qty = 99999 }
	end
	raw.stash[1].qty = -5
	local p = Rules.sanitize(raw)
	eq(#p.stash <= Config.MAX_STASH_SIZE, true)
	eq(#p.stash, Config.MAX_STASH_SIZE) -- entry 1 (qty <= 0) is dropped, 39 left, cut to the limit
	eq(p.stash[1].qty, 120) -- PistolAmmo stack size
end)

test("stats are clamped and non-numbers become 0", function()
	local p = Rules.sanitize({ stats = { kills = -4, deaths = 0 / 0, escapes = "x", bestZone = 99, playTime = math.huge } })
	eq(p.stats.kills, 0)
	eq(p.stats.deaths, 0)
	eq(p.stats.escapes, 0)
	eq(p.stats.bestZone, Config.MAX_ZONE_INDEX)
	eq(p.stats.playTime, 0)
end)

test("per-run fields are not saved", function()
	local p = sampleProfile()
	p.inventory = { { id = "Pistol" } }
	p.health = 50
	p.armour = 10
	p.ammoInHand = 12
	p.vehicles = { "Car" }
	p.clock = 13.5
	p.keycards = { "WastesKeycard" }
	local rec = Rules.serialize(p)
	for _, f in ipairs({ "inventory", "health", "armour", "ammoInHand", "vehicles", "clock", "keycards" }) do
		eq(rec[f], nil)
	end
	local back = Rules.deserialize(rec)
	eq(back.health, nil)
	eq(back.inventory, nil)
end)

test("lock acquired when the record is empty", function()
	local store = newStore()
	local rec, why = store:UpdateAsync(KEY, function(old) return Rules.acquireLock(old, "A", T0) end)
	eq(why, "new")
	eq(rec.lock.jobId, "A")
	eq(store.data[KEY].lock.time, T0)
end)

test("lock acquired when it is already ours (refreshes time)", function()
	local store = newStore()
	store:UpdateAsync(KEY, function(old) return Rules.acquireLock(old, "A", T0) end)
	local _, why = store:UpdateAsync(KEY, function(old) return Rules.acquireLock(old, "A", T0 + 60) end)
	eq(why, "ours")
	eq(store.data[KEY].lock.time, T0 + 60)
end)

test("stale lock of another job is taken over and data is kept", function()
	local store = newStore()
	store:UpdateAsync(KEY, function(old) return Rules.acquireLock(old, "A", T0) end)
	store:UpdateAsync(KEY, function(old) return Rules.saveTransform(old, sampleProfile(), "A", T0) end)
	local late = T0 + Config.LOCK_TIMEOUT_SECONDS
	local _, why = store:UpdateAsync(KEY, function(old) return Rules.acquireLock(old, "B", late) end)
	eq(why, "takeover")
	eq(store.data[KEY].lock.jobId, "B")
	eq(store.data[KEY].stats.kills, 7)
end)

test("lock refused while another job holds a fresh lock", function()
	local store = newStore()
	store:UpdateAsync(KEY, function(old) return Rules.acquireLock(old, "A", T0) end)
	local writes = store.writes
	local rec, why = store:UpdateAsync(KEY, function(old) return Rules.acquireLock(old, "B", T0 + Config.LOCK_TIMEOUT_SECONDS - 1) end)
	eq(rec, nil)
	eq(why, "locked")
	eq(store.writes, writes)
	eq(store.data[KEY].lock.jobId, "A")
end)

test("release clears only our own lock", function()
	local store = newStore()
	store:UpdateAsync(KEY, function(old) return Rules.acquireLock(old, "A", T0) end)
	local rec, why = store:UpdateAsync(KEY, function(old) return Rules.releaseLock(old, "B") end)
	eq(rec, nil)
	eq(why, "not ours")
	eq(store.data[KEY].lock.jobId, "A")
	_, why = store:UpdateAsync(KEY, function(old) return Rules.releaseLock(old, "A") end)
	eq(why, "ok")
	eq(store.data[KEY].lock, nil)
	rec, why = store:UpdateAsync(KEY, function(old) return Rules.releaseLock(old, "A") end)
	eq(why, "no lock")
end)

test("save is refused once the lock is lost", function()
	local store = newStore()
	store:UpdateAsync(KEY, function(old) return Rules.acquireLock(old, "A", T0) end)
	store:UpdateAsync(KEY, function(old) return Rules.acquireLock(old, "B", T0 + Config.LOCK_TIMEOUT_SECONDS) end)
	local writes = store.writes
	local rec, why = store:UpdateAsync(KEY, function(old) return Rules.saveTransform(old, sampleProfile(), "A", T0 + Config.LOCK_TIMEOUT_SECONDS + 1) end)
	eq(rec, nil)
	eq(why, "lost lock")
	eq(store.writes, writes)
	-- no record at all counts as lost too
	local _, why2 = Rules.saveTransform(nil, sampleProfile(), "A", T0)
	eq(why2, "lost lock")
end)

test("a record from a newer version is read-only", function()
	local store = newStore()
	store.data[KEY] = { version = Config.SCHEMA_VERSION + 1, stats = { kills = 99 }, lock = { jobId = "A", time = T0 } }
	local p, status = Rules.deserialize(store.data[KEY])
	eq(status, "future")
	eq(p.stats.kills, 0)
	local rec, why = store:UpdateAsync(KEY, function(old) return Rules.saveTransform(old, p, "A", T0 + 1) end)
	eq(rec, nil)
	eq(why, "future version")
	eq(store.data[KEY].stats.kills, 99)
end)

test("withRetry succeeds after N-1 failures", function()
	local calls, waits = 0, {}
	local ok, res, tries = Rules.withRetry(function()
		calls += 1
		if calls < 5 then
			error("throttled")
		end
		return "done"
	end, 5, function(s) waits[#waits + 1] = s end)
	eq(ok, true)
	eq(res, "done")
	eq(tries, 5)
	eq(#waits, 4)
	eq(waits[1], Config.RETRY_BASE_SECONDS)
	eq(waits[2], Config.RETRY_BASE_SECONDS * 2)
end)

test("withRetry gives up after N and does not wait after the last try", function()
	local calls, waits = 0, 0
	local ok, err, tries = Rules.withRetry(function()
		calls += 1
		error("down")
	end, 3, function() waits += 1 end)
	eq(ok, false)
	eq(calls, 3)
	eq(tries, 3)
	eq(waits, 2)
	eq(string.find(tostring(err), "down") ~= nil, true)
end)

test("backoff doubles and is capped", function()
	eq(Rules.backoff(1), Config.RETRY_BASE_SECONDS)
	eq(Rules.backoff(3), Config.RETRY_BASE_SECONDS * 4)
	eq(Rules.backoff(30), Config.RETRY_MAX_SECONDS)
end)

test("migration from no version / version 0 / junk", function()
	local p, st = Rules.migrate(nil)
	eq(st, "new")
	eq(#p.stash, 0)
	p, st = Rules.migrate({ stats = { kills = 3 }, safehouses = { "Downtown" } })
	eq(st, "migrated")
	eq(p.stats.kills, 3)
	eq(p.safehouses[1], "Downtown")
	p, st = Rules.migrate({ version = 0, gates = { "DowntownSuburbs", "Bad" } })
	eq(st, "migrated")
	eq(#p.gates, 1)
	p, st = Rules.migrate("garbage")
	eq(st, "corrupt")
	eq(p.lastCheckpoint, Config.FALLBACK_CHECKPOINT)
	p, st = Rules.migrate({ version = Config.SCHEMA_VERSION })
	eq(st, "ok")
end)

test("v1 record migrates to scrap = 0; sanitize clamps scrap and keeps only known cosmetics; schema bumped", function()
	local ScrapConfig = require("../src/ReplicatedStorage/Configs/Economy/ScrapConfig")
	assert(Config.SCHEMA_VERSION >= 2)
	local p, st = Rules.migrate({ version = 1, stats = { kills = 3 } })
	eq(st, "migrated")
	eq(p.scrap, 0)
	eq(#p.cosmetics, 0)
	eq(Rules.sanitize({ scrap = -5 }).scrap, 0)
	eq(Rules.sanitize({ scrap = 12.9 }).scrap, 12)
	eq(Rules.sanitize({ scrap = 1e12 }).scrap, ScrapConfig.MAX_SCRAP)
	eq(Rules.sanitize({ scrap = 0 / 0 }).scrap, 0)
	eq(Rules.sanitize({ scrap = math.huge }).scrap, 0)
	eq(Rules.sanitize({ scrap = "99" }).scrap, 0)
	local c = Rules.sanitize({ cosmetics = { "HatBeanie", "Bogus", "HatBeanie", 5 } }).cosmetics
	eq(#c, 1)
	eq(c[1], "HatBeanie")
	local rec = Rules.serialize({ scrap = 77, cosmetics = { "ScarfRed" } })
	eq(rec.scrap, 77)
	eq(rec.version, Config.SCHEMA_VERSION)
	eq(Rules.deserialize(rec).cosmetics[1], "ScarfRed")
end)

test("GamePass: stash limit 16 for non-owners, 24 for owners; garage kind sanitised", function()
	local stash = {}
	for i = 1, 30 do stash[i] = { id = "Bandage", qty = 1 } end
	eq(#Rules.sanitize({ stash = stash }).stash, 16)
	eq(#Rules.sanitize({ stash = stash }, nil, 24).stash, 24)
	eq(#Rules.sanitize({ stash = stash }, nil, 999).stash, 24) -- never above the pass size
	eq(#Rules.sanitize({ stash = stash }, nil, 0 / 0).stash, 16)
	eq(Rules.sanitize({ garageKind = "Car" }).garageKind, "Car")
	eq(Rules.sanitize({ garageKind = "x; drop" }).garageKind, "")
	eq(Rules.sanitize({ garageKind = 5 }).garageKind, "")
	local rec = Rules.serialize(Rules.sanitize({ stash = stash }, nil, 24))
	eq(#rec.stash, 24) -- an owner's 24 survives a save
end)
test("only a loaded session may take a purchase", function()
	eq(Rules.canPersist("loaded"), true)
	for _, state in { "loading", "readonly", "failed", "lost" } do
		eq(Rules.canPersist(state), false)
	end
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then
	error("SaveData spec failed")
end
