--!nocheck
-- Wastes roster: ids in all four configs, day/night stats, weapon gating, loot, Stalker/Howler/Hound rules.
local R = require("../src/ReplicatedStorage/Shared/MonsterRoster")
local SpawnRules = require("../src/ReplicatedStorage/Shared/SpawnRules")
local Roster = require("../src/ReplicatedStorage/Configs/Monsters/MonsterRosterConfig")
local Balance = require("../src/ReplicatedStorage/Configs/Monsters/CombatBalanceConfig")
local Ai = require("../src/ReplicatedStorage/Configs/Monsters/MonsterAiConfig")
local Spawn = require("../src/ReplicatedStorage/Configs/Monsters/SpawnConfig")

local passed, failed = 0, 0
local function test(name, fn)
	local ok, err = pcall(fn)
	if ok then passed += 1 print("PASS " .. name) else failed += 1 print("FAIL " .. name .. ": " .. tostring(err)) end
end
local function check(c, msg) if not c then error(msg, 2) end end
local function eq(a, b) if a ~= b then error(("expected %s, got %s"):format(tostring(b), tostring(a)), 2) end end

local IDS = { "Wastes_Ghoul", "Wastes_Stalker", "Wastes_Howler", "Wastes_MutantHound", "Wastes_Wraith" }
local NIGHT_VARIANT = "Wastes_Wraith"

local function spawnEntry(id)
	for _, m in Spawn.ZONES.Wastes.monsters do if m.id == id then return m end end
end

test("Wastes ids exist in all four configs and validate passes", function()
	for _, id in IDS do
		check(Balance.MONSTERS[id] and Balance.MONSTERS[id].zone == "Wastes", id .. " balance")
		check(Ai.MONSTERS[id], id .. " ai")
		check(spawnEntry(id), id .. " spawn")
		check(Roster[id], id .. " roster")
	end
	local p = R.validate()
	check(#p == 0, table.concat(p, "; "))
	for i, id in IDS do eq(R.WASTES_IDS[i], id) end
end)

test("SpawnConfig Wastes has a day monster; the night variant is dusk/night only", function()
	local day = 0
	for _, m in Spawn.ZONES.Wastes.monsters do
		if m.phases.day then day += 1 end
	end
	check(day >= 1, "no day monster")
	local v = spawnEntry(NIGHT_VARIANT)
	check(v.phases.dusk or v.phases.night, "variant has no dusk/night")
	check(not v.phases.day and not v.phases.dawn, "variant must not spawn by day/dawn")
	check(SpawnRules.canSpawn("Wastes", "day", "Wastes_Ghoul") and not SpawnRules.canSpawn("Wastes", "day", NIGHT_VARIANT), "canSpawn")
	check(SpawnRules.canSpawn("Wastes", "night", NIGHT_VARIANT), "night canSpawn")
	for _ = 1, 50 do
		for _, e in SpawnRules.spawnPlan("Wastes", "day", { perPlayer = 0, server = 0 }, math.random) do
			check(e.id ~= NIGHT_VARIANT, "variant spawned by day")
		end
	end
end)

test("phaseStats: base by day, buffed (>1x hp and damage) at night", function()
	for _, id in IDS do
		local d = R.phaseStats(id, "day")
		eq(d.hp, Balance.MONSTERS[id].hp)
		eq(d.damage, Ai.MONSTERS[id].attackDamage)
		eq(d.chaseSpeed, Ai.MONSTERS[id].chaseSpeed)
		check(not d.buffed, id .. " day buffed")
		for _, ph in { "dusk", "dawn" } do eq(R.phaseStats(id, ph).hp, d.hp) end
		local n = R.phaseStats(id, "night")
		check(n.buffed and n.hp > d.hp and n.damage > d.damage, id .. " night not buffed")
		check(n.chaseSpeed >= d.chaseSpeed, id .. " night speed")
	end
	eq(R.phaseStats("Nope", "day"), nil)
end)

test("phaseStats: non-Wastes monsters and the Broodmother boss are never buffed", function()
	local n = 0
	for id, b in Balance.MONSTERS do
		if Roster[id] == nil or b.zone ~= "Wastes" then
			n += 1
			for _, ph in { "day", "dusk", "night", "dawn" } do
				local st = R.phaseStats(id, ph)
				if st then
					check(not st.buffed, id .. " buffed in " .. ph)
					eq(st.hp, b.hp)
				end
			end
		end
	end
	check(n > 0, "no non-Wastes ids checked")
	check(R.phaseStats("Wastes_Broodmother", "night") ~= nil and not R.phaseStats("Wastes_Broodmother", "night").buffed, "boss")
	check(R.phaseStats("Downtown_Shambler", "night") == nil or not R.phaseStats("Downtown_Shambler", "night").buffed, "shambler")
end)

test("Common Pistol does <= 10% damage to every Wastes monster; Rare Rifle and Epic LMG do more", function()
	for _, id in IDS do
		local pist = R.damageFraction(id, "Pistol")
		check(pist > 0 and pist <= 0.10, ("%s pistol %.3f"):format(id, pist))
		check(R.damageFraction(id, "Rifle") > 0.10, id .. " rifle")
		check(R.damageFraction(id, "LMG") > 0.10, id .. " lmg")
		local tp, tr, tl = R.timeToKill(id, "Pistol"), R.timeToKill(id, "Rifle"), R.timeToKill(id, "LMG")
		check(tr.shots < tp.shots and tl.shots < tp.shots, id .. " ttk not better")
		check(tp.damagePerShot <= 1.8, id .. " pistol dmg " .. tp.damagePerShot)
	end
	eq(R.weaponConfig("Pistol").tier, "Common")
	eq(R.weaponConfig("Rifle").tier, "Rare")
	eq(R.weaponConfig("LMG").tier, "Epic")
end)

test("every Wastes loot table has a Rare/Epic weapon and only real ids", function()
	local ammo = {}
	for _, a in require("../src/ReplicatedStorage/Shared/AmmoTypes").AMMO_BY_CLASS do ammo[a] = true end
	for _, id in IDS do
		local good = false
		for _, l in Roster[id].loot do
			if l.kind == "weapon" then
				local w = R.weaponConfig(l.item)
				check(w ~= nil, id .. " fake weapon " .. tostring(l.item))
				if w.tier == "Rare" or w.tier == "Epic" then good = true end
			else
				check(l.kind == "ammo" and ammo[l.item], id .. " bad ammo " .. tostring(l.item))
			end
		end
		check(good, id .. " has no Rare/Epic weapon")
		check(#R.rollLoot(id, function() return 0 end) == #Roster[id].loot, id .. " rollLoot")
	end
end)

test("Stalker: hidden far away, revealed when close or just attacked/hurt, ambush x2 only from hidden", function()
	local id = "Wastes_Stalker"
	local sp = Roster[id].special
	check(R.stalkerHidden(id, 50, 10, nil), "far = hidden")
	check(R.stalkerHidden(id, nil, 10, nil), "no player = hidden")
	check(not R.stalkerHidden(id, sp.revealRadius, 10, nil), "at radius = revealed")
	check(not R.stalkerHidden(id, 5, 10, nil), "close = revealed")
	local until_ = R.revealUntil(id, 10)
	eq(until_, 10 + sp.revealDuration)
	check(not R.stalkerHidden(id, 50, 11, until_), "inside reveal window = visible")
	check(R.stalkerHidden(id, 50, until_, until_), "after window = hidden again")
	eq(R.ambushMultiplier(id, true), sp.ambushMultiplier)
	check(sp.ambushMultiplier > 1, "multiplier > 1")
	eq(R.ambushMultiplier(id, false), 1)
	eq(R.ambushMultiplier("Wastes_Ghoul", true), 1)
	eq(R.stalkerHidden("Wastes_Ghoul", 50, 0, nil), false)
end)

test("Howler: call clamped by callCount, maxCalled, cooldown and the spawner caps", function()
	local id = "Wastes_Howler"
	local sp = Roster[id].special
	local free = { perPlayer = 0, server = 0 }
	eq(R.howlerCall(id, { called = 0 }, free, 100), sp.callCount)
	eq(R.howlerCall(id, { called = sp.maxCalled - 1 }, free, 100), 1)
	eq(R.howlerCall(id, { called = sp.maxCalled }, free, 100), 0)
	eq(R.howlerCall(id, { called = 0 }, { perPlayer = Spawn.MAX_PER_PLAYER - 1, server = 0 }, 100), 1)
	eq(R.howlerCall(id, { called = 0 }, { perPlayer = Spawn.MAX_PER_PLAYER, server = 0 }, 100), 0)
	eq(R.howlerCall(id, { called = 0 }, { perPlayer = 0, server = Spawn.MAX_PER_SERVER - 1 }, 100), 1)
	eq(R.howlerCall(id, { called = 0 }, { perPlayer = 0, server = Spawn.MAX_PER_SERVER + 5 }, 100), 0)
	eq(R.howlerCall(id, { lastCallAt = 100, called = 0 }, free, 100 + sp.callCooldown - 0.1), 0)
	eq(R.howlerCall(id, { lastCallAt = 100, called = 0 }, free, 100 + sp.callCooldown), sp.callCount)
	eq(R.howlerCall("Wastes_Ghoul", { called = 0 }, free, 100), 0)
	for _, cid in sp.callIds do check(Roster[cid] and Balance.MONSTERS[cid], "callId " .. cid) end
end)

test("Mutant Hound prefers a seated target and chases vehicles faster", function()
	local id = "Wastes_MutantHound"
	local sp = Roster[id].special
	local foot = { id = 1, distance = 10, seated = false }
	local car = { id = 2, distance = 40, seated = true }
	eq(R.houndPickTarget(id, { foot, car }).id, 2)
	eq(R.houndPickTarget(id, { car, foot }).id, 2)
	eq(R.houndPickTarget(id, { foot, { id = 3, distance = sp.seatedPriority + 1, seated = true } }).id, 1)
	eq(R.houndPickTarget(id, { foot, { id = 4, distance = 30, seated = false } }).id, 1)
	eq(R.houndPickTarget(id, {}), nil)
	local normal = R.houndChaseSpeed(id, false, "day")
	local vehicle = R.houndChaseSpeed(id, true, "day")
	eq(normal, Ai.MONSTERS[id].chaseSpeed)
	eq(vehicle, sp.vehicleChaseSpeed)
	check(vehicle > normal, "vehicle speed")
	check(R.houndChaseSpeed(id, true, "night") > vehicle, "night buff on vehicle speed")
end)

test("Wastes armour never above Heavy, night variant is the toughest-per-hit", function()
	local cls = Balance.ARMOUR_CLASSES
	for _, id in IDS do check(cls[Balance.MONSTERS[id].armourClass] <= cls.Heavy, id .. " armour") end
	check(Balance.MONSTERS.Wastes_Wraith.hp > Balance.MONSTERS.Wastes_Ghoul.hp, "wraith hp")
end)

test("SpawnRules.phaseStats: zone nightStatMult (all > 1) applies at night only", function()
	local m = Spawn.ZONES.Wastes.nightStatMult
	check(m and m.hp > 1 and m.damage > 1 and m.speed > 1, "mult > 1")
	local base = { hp = 100, damage = 10, speed = 16 }
	for _, ph in { "day", "dusk", "dawn" } do
		local r = SpawnRules.phaseStats("Wastes", ph, base)
		check(not r.buffed and r.hp == 100 and r.damage == 10 and r.speed == 16, ph .. " buffed")
	end
	local n = SpawnRules.phaseStats("Wastes", "night", base)
	check(n.buffed, "night not buffed")
	eq(n.hp, 100 * m.hp) eq(n.damage, 10 * m.damage) eq(n.speed, 16 * m.speed)
	eq(base.hp, 100)
	check(not SpawnRules.phaseStats("Downtown", "night", base).buffed, "other zone buffed")
	check(not SpawnRules.phaseStats("Nope", "night", base).buffed, "unknown zone buffed")
	check(SpawnRules.phaseStats("Nope", "night", base, { hp = 2, damage = 2, speed = 2 }).buffed, "override")
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then error("spec failed") end
