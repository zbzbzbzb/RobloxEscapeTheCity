--!nocheck
-- Dead Zone elites: ids in all four configs, armour/energy rules, back hits, rams, Hive Mother caps, Wraith blink.
local R = require("../src/ReplicatedStorage/Shared/MonsterRoster")
local MD = require("../src/ReplicatedStorage/Shared/MonsterDamage")
local Roster = require("../src/ReplicatedStorage/Configs/Monsters/MonsterRosterConfig")
local Balance = require("../src/ReplicatedStorage/Configs/Monsters/CombatBalanceConfig")
local Ai = require("../src/ReplicatedStorage/Configs/Monsters/MonsterAiConfig")
local Spawn = require("../src/ReplicatedStorage/Configs/Monsters/SpawnConfig")
local SpawnRules = require("../src/ReplicatedStorage/Shared/SpawnRules")

local passed, failed = 0, 0
local function test(name, fn)
	local ok, err = pcall(fn)
	if ok then passed += 1 print("PASS " .. name) else failed += 1 print("FAIL " .. name .. ": " .. tostring(err)) end
end
local function check(c, msg) if not c then error(msg, 2) end end
local function eq(a, b) if a ~= b then error(("expected %s, got %s"):format(tostring(b), tostring(a)), 2) end end
local function near(a, b) if math.abs(a - b) > 1e-6 then error(("expected %s, got %s"):format(tostring(b), tostring(a)), 2) end end

local IDS = { "DeadZone_Juggernaut", "DeadZone_Wraith", "DeadZone_HiveMother", "DeadZone_Hiveling" }
local ELITES = { "DeadZone_Juggernaut", "DeadZone_Wraith", "DeadZone_HiveMother" }
local function weapon(id) return require("../src/ReplicatedStorage/Configs/Weapons/" .. id .. "Config") end
local LEGENDARY_RIFLE = { id = "LegendaryRifle", tier = "Legendary", ammoType = "RifleAmmo" }
local SUPER_PLAIN = { id = "SuperPlain", tier = "Super", ammoType = "HeavyAmmo" }
local ENERGY = { "TeslaRifle", "PlasmaCannon", "Daybreaker" }
local J, W, H = Balance.MONSTERS.DeadZone_Juggernaut, Balance.MONSTERS.DeadZone_Wraith, Balance.MONSTERS.DeadZone_HiveMother

test("4 ids exist in all four configs, validate passes, the placeholder id is gone", function()
	for _, id in IDS do
		check(Balance.MONSTERS[id] and Balance.MONSTERS[id].zone == "DeadZone", id .. " balance")
		check(Ai.MONSTERS[id], id .. " ai")
		check(Roster[id], id .. " roster")
		local inSpawn = false
		for _, m in Spawn.ZONES.DeadZone.monsters do if m.id == id then inSpawn = true end end
		check(inSpawn, id .. " spawn")
	end
	check(Balance.MONSTERS["DeadZone_" .. "Elite"] == nil and Roster["DeadZone_" .. "Elite"] == nil, "old id left")
	local p = R.validate()
	check(#p == 0, table.concat(p, "; "))
	for i, id in IDS do eq(R.DEADZONE_IDS[i], id) end
end)

test("elites are armourClass Elite with high hp; Hiveling is much weaker and never spawns naturally", function()
	for _, id in ELITES do
		eq(Balance.MONSTERS[id].armourClass, "Elite")
		check(Balance.MONSTERS[id].hp >= 2000, id .. " hp")
	end
	check(Balance.MONSTERS.DeadZone_Hiveling.hp * 20 < H.hp, "hiveling hp")
	check(Balance.ARMOUR_CLASSES[Balance.MONSTERS.DeadZone_Hiveling.armourClass] < Balance.ARMOUR_CLASSES.Elite, "hiveling armour")
	for _, ph in { "day", "dusk", "night", "dawn" } do
		for i = 0, 99 do
			local plan = SpawnRules.spawnPlan("DeadZone", ph, { perPlayer = 0, server = 0 }, function() return i / 100 end)
			for _, e in plan do check(e.id ~= "DeadZone_Hiveling", "natural hiveling") end
		end
	end
end)

test("loot has EnergyCells ammo and a Legendary weapon on every elite", function()
	for _, id in ELITES do
		local energy, leg = false, false
		for _, l in Roster[id].loot do
			if l.kind == "ammo" and l.item == "EnergyCells" then energy = true end
			if l.kind == "weapon" and R.weaponConfig(l.item).tier == "Legendary" then leg = true end
		end
		check(energy and leg, id)
	end
end)

test("Juggernaut: Legendary Rifle does <=10% of raw, every real Legendary too, Super does full damage", function()
	check(MD.apply(100, LEGENDARY_RIFLE, J) <= 10, "legendary rifle")
	check(MD.apply(100, LEGENDARY_RIFLE, J) > 0, "legendary rifle > 0")
	for _, id in { "Flamethrower", "GrenadeLauncher" } do
		check(MD.apply(100, weapon(id), J) <= 10, id)
	end
	near(MD.apply(100, SUPER_PLAIN, J), 100 * (1 - J.resistance))
	eq(J.resistance, 0) -- so "full damage" is literally 100%
	near(MD.apply(100, SUPER_PLAIN, J), 100)
	for _, id in { "Railgun", "Minigun", "TeslaRifle", "PlasmaCannon", "Daybreaker" } do
		near(MD.apply(100, weapon(id), J), 100)
	end
end)

test("Juggernaut: back hits and vehicle rams deal more than front hits", function()
	local look = { x = 0, y = 0, z = 1 }
	local pos = { x = 0, y = 0, z = 0 }
	check(not MD.isBackHit(look, pos, { x = 0, y = 0, z = 10 }), "front is not back")
	check(not MD.isBackHit(look, pos, { x = 10, y = 0, z = 0 }), "side is not back")
	check(MD.isBackHit(look, pos, { x = 0, y = 0, z = -10 }), "behind is back")
	check(not MD.isBackHit(look, pos, pos), "same spot")
	check(not MD.isBackHit(nil, pos, pos), "bad input")
	for _, w in { LEGENDARY_RIFLE, SUPER_PLAIN } do
		local front = MD.apply(100, w, J, { back = false })
		local back = MD.apply(100, w, J, { back = true })
		check(back > front, w.id .. " back vs front")
		near(front, MD.apply(100, w, J))
	end
	local raw = MD.ramRaw(40)
	check(raw > 0, "ram raw")
	local front = MD.apply(raw, LEGENDARY_RIFLE, J)
	local ram = MD.ram(40, J)
	check(ram > front, "ram vs front")
	check(ram > MD.apply(raw, LEGENDARY_RIFLE, J, { back = true }), "ram vs legendary back")
	eq(MD.ram(Balance.RAM_MIN_SPEED - 1, J), 0)
	check(MD.ram(60, J) > MD.ram(30, J), "faster ram hits harder")
	eq(MD.ram(40, W), 0) -- Wraith ignores vehicles
	check(MD.ram(40, H) > 0, "ram hurts the Hive Mother")
end)

test("Hive Mother takes extra back damage too", function()
	check(MD.apply(100, SUPER_PLAIN, H, { back = true }) > MD.apply(100, SUPER_PLAIN, H, { back = false }), "hive back")
end)

test("Wraith: 0 damage from every non-energy weapon; >0 from Tesla, Plasma, Daybreaker", function()
	for _, id in { "Bat", "Knife", "Pistol", "Revolver", "Shotgun", "SMG", "Rifle", "Sniper", "LMG", "GrenadeLauncher", "Flamethrower", "Railgun", "Minigun" } do
		eq(MD.apply(100, weapon(id), W), 0)
	end
	eq(MD.apply(100, LEGENDARY_RIFLE, W), 0)
	eq(MD.apply(100, SUPER_PLAIN, W), 0)
	eq(MD.apply(100, { tier = "Super" }, W), 0)
	eq(MD.apply(100, nil, W), 0)
	for _, id in ENERGY do
		local d = MD.apply(100, weapon(id), W)
		check(d > 0, id .. " did " .. d)
		near(d, 100 * (1 - W.resistance))
	end
	eq(MD.apply(100, weapon("Railgun"), W, { back = true }), 0)
	eq(R.timeToKill("DeadZone_Wraith", "Rifle"), nil)
	check(R.timeToKill("DeadZone_Wraith", "PlasmaCannon").shots > 0, "plasma ttk")
	-- Non-Wraith monsters are not energy-gated.
	check(MD.apply(100, weapon("Rifle"), Balance.MONSTERS.Wastes_Ghoul) > 0, "ghoul")
end)

test("Hive Mother spawns: never above the live cap, never faster than the cooldown, never over spawner caps", function()
	local id = "DeadZone_HiveMother"
	local sp = Roster[id].special
	local free = { perPlayer = 0, server = 0 }
	eq(R.hiveSpawn(id, { live = 0 }, free, 100), sp.spawnCount)
	eq(R.hiveSpawn(id, { live = sp.maxLive - 1 }, free, 100), 1)
	eq(R.hiveSpawn(id, { live = sp.maxLive }, free, 100), 0)
	eq(R.hiveSpawn(id, { live = sp.maxLive + 5 }, free, 100), 0)
	eq(R.hiveSpawn(id, { lastSpawnAt = 100, live = 0 }, free, 100 + sp.spawnCooldown - 0.01), 0)
	eq(R.hiveSpawn(id, { lastSpawnAt = 100, live = 0 }, free, 100 + sp.spawnCooldown), sp.spawnCount)
	eq(R.hiveSpawn(id, { live = 0 }, { perPlayer = Spawn.MAX_PER_PLAYER - 1, server = 0 }, 100), 1)
	eq(R.hiveSpawn(id, { live = 0 }, { perPlayer = Spawn.MAX_PER_PLAYER, server = 0 }, 100), 0)
	eq(R.hiveSpawn(id, { live = 0 }, { perPlayer = 0, server = Spawn.MAX_PER_SERVER }, 100), 0)
	eq(R.hiveSpawn("DeadZone_Juggernaut", { live = 0 }, free, 100), 0)
	-- Simulate 10 minutes, killing nothing: live count is capped and each brood is >= cooldown apart.
	local live, last, now, times = 0, nil, 0, {}
	while now < 600 do
		local n = R.hiveSpawn(id, { lastSpawnAt = last, live = live }, free, now)
		if n > 0 then
			live += n last = now times[#times + 1] = now
			check(live <= sp.maxLive, "live " .. live)
		end
		now += 0.5
	end
	eq(live, sp.maxLive)
	for i = 2, #times do check(times[i] - times[i - 1] >= sp.spawnCooldown, "cooldown") end
	-- With the player killing hivelings, broods keep coming but still never exceed the cap.
	live, last, now, times = 0, nil, 0, {}
	while now < 600 do
		local n = R.hiveSpawn(id, { lastSpawnAt = last, live = live }, free, now)
		if n > 0 then
			live += n last = now times[#times + 1] = now
			check(live <= sp.maxLive, "live2")
		end
		if now % 7 == 0 then live = math.max(0, live - 2) end
		now += 0.5
	end
	for i = 2, #times do check(times[i] - times[i - 1] >= sp.spawnCooldown, "cooldown2") end
	check(sp.minionId == "DeadZone_Hiveling" and Roster[sp.minionId], "minion")
end)

test("Wraith blink: cooldown, distance window, lands behind the target", function()
	local id = "DeadZone_Wraith"
	local sp = Roster[id].special
	local me, tgt = { x = 0, y = 0, z = 0 }, { x = 30, y = 2, z = 0 }
	local spot = R.teleportPlan(id, {}, me, tgt, 10)
	check(spot ~= nil, "blinks")
	near(spot.x, 30 + sp.teleportBehind) near(spot.z, 0) near(spot.y, 2)
	eq(R.teleportPlan(id, { lastTeleportAt = 10 }, me, tgt, 10 + sp.teleportCooldown - 0.1), nil)
	check(R.teleportPlan(id, { lastTeleportAt = 10 }, me, tgt, 10 + sp.teleportCooldown) ~= nil, "after cooldown")
	eq(R.teleportPlan(id, {}, me, { x = sp.teleportMinDistance, y = 0, z = 0 }, 0), nil)
	eq(R.teleportPlan(id, {}, me, { x = sp.teleportMaxDistance + 1, y = 0, z = 0 }, 0), nil)
	eq(R.teleportPlan("DeadZone_Juggernaut", {}, me, tgt, 0), nil)
end)

test("validate catches a broken elite (no energy loot)", function()
	local saved = Roster.DeadZone_Juggernaut.loot
	Roster.DeadZone_Juggernaut.loot = { { kind = "weapon", item = "Flamethrower", chance = 0.1, qtyMin = 1, qtyMax = 1 } }
	local p = R.validate()
	Roster.DeadZone_Juggernaut.loot = saved
	check(#p > 0, "should fail")
	eq(#R.validate(), 0)
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then error("spec failed") end
