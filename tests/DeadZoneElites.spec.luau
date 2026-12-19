--!nocheck
-- Pure Dead Zone elite rules (Shared/EliteRules): Juggernaut plates, Wraith energy/UV + clamped blink, Hive Mother cap + time to kill.
local E = require("../src/ReplicatedStorage/Shared/EliteRules")
local MD = require("../src/ReplicatedStorage/Shared/MonsterDamage")
local R = require("../src/ReplicatedStorage/Shared/MonsterRoster")
local Balance = require("../src/ReplicatedStorage/Configs/Monsters/CombatBalanceConfig")
local Roster = require("../src/ReplicatedStorage/Configs/Monsters/MonsterRosterConfig")
local Spawn = require("../src/ReplicatedStorage/Configs/Monsters/SpawnConfig")

local passed, failed = 0, 0
local function test(name, fn)
	local ok, err = pcall(fn)
	if ok then passed += 1 print("PASS " .. name) else failed += 1 print("FAIL " .. name .. ": " .. tostring(err)) end
end
local function check(c, msg) if not c then error(msg, 2) end end
local function eq(a, b) if a ~= b then error(("expected %s, got %s"):format(tostring(b), tostring(a)), 2) end end
local function weapon(id) return require("../src/ReplicatedStorage/Configs/Weapons/" .. id .. "Config") end

local J, W, H = Balance.MONSTERS.DeadZone_Juggernaut, Balance.MONSTERS.DeadZone_Wraith, Balance.MONSTERS.DeadZone_HiveMother
local RIFLE = { id = "LegRifle", tier = "Legendary", ammoType = "RifleAmmo", damage = 60, fireRate = 9, magSize = 30, reloadTime = 2.2 }

test("plates: config pool exists and front hits drain it before hp", function()
	eq(E.plateHpOf(J), 3000)
	eq(E.plateHpOf(W), 0)
	local st = { plates = E.plateHpOf(J) }
	eq(E.damage(450, weapon("PlasmaCannon"), J, st, nil), 0)
	eq(st.plates, 2550)
	local hp = 0
	for _ = 1, 6 do hp += E.damage(450, weapon("PlasmaCannon"), J, st, nil) end
	eq(st.plates, 0)
	check(hp > 0 and hp < 450 * 6, "overflow reaches hp")
	eq(E.damage(450, weapon("PlasmaCannon"), J, st, nil), 450)
end)

test("plates: back hits bypass plates and take the weak-spot multiplier; rams use their own multiplier", function()
	local st = { plates = 3000 }
	local back = E.damage(100, weapon("PlasmaCannon"), J, st, { back = true })
	eq(back, 100 * J.backMultiplier)
	eq(st.plates, 3000)
	local front = E.damage(100, weapon("PlasmaCannon"), J, { plates = 0 }, nil)
	check(back > front, "back > front")
	local ramSt = { plates = 3000 }
	local ram = E.damage(MD.ramRaw(40), { tier = "Super" }, J, ramSt, { ram = true })
	eq(ram, 0)
	check(ramSt.plates < 3000, "ram drains plates")
	local ramNoPlates = E.damage(MD.ramRaw(40), { tier = "Super" }, J, { plates = 0 }, { ram = true })
	eq(ramNoPlates, MD.ramRaw(40) * J.ramMultiplier)
	check(ramNoPlates > front * 0 + MD.ramRaw(40), "ram > unmultiplied")
end)

test("plates: splitPlates never creates or loses damage and is safe on bad input", function()
	for _, c in { { 100, 30 }, { 100, 0 }, { 100, 500 }, { 0, 5 }, { -5, 5 } } do
		local hp, left = E.splitPlates(c[1], c[2], nil)
		check(hp >= 0 and left >= 0, "non-negative")
		check(hp + (c[2] - left) == math.max(0, c[1]) or c[1] <= 0, "conserved")
	end
	local hp = E.splitPlates(0 / 0, 5, nil)
	eq(hp, 0)
end)

test("solo player: a Legendary weapon takes very long, a Super is far faster, back hits help", function()
	local fire = weapon("Flamethrower")
	local legendary = E.timeToKill("DeadZone_Juggernaut", RIFLE, nil)
	check(legendary > 300, "Legendary rifle solo should take > 5 min, got " .. legendary)
	check(E.timeToKill("DeadZone_Juggernaut", RIFLE, { back = true }) < legendary, "back faster")
	local plasma = E.timeToKill("DeadZone_Juggernaut", weapon("PlasmaCannon"), nil)
	check(plasma < legendary / 5, "Super far faster: " .. plasma .. " vs " .. legendary)
	check(plasma > 20, "even a Super is not instant: " .. plasma)
	check(E.timeToKill("DeadZone_Juggernaut", weapon("Pistol"), nil) > legendary, "pistol worse")
end)

test("wraith: 0 damage unless EnergyCells ammo or Daybreaker (UV)", function()
	for _, id in { "Pistol", "Rifle", "Railgun", "Minigun", "Shotgun", "Sniper", "LMG", "GrenadeLauncher", "Flamethrower" } do
		local w = weapon(id)
		eq(MD.apply(w.damage * (w.pellets or 1), w, W), 0)
		check(not E.hurtsWraith(w), id)
	end
	for _, id in { "TeslaRifle", "PlasmaCannon", "Daybreaker" } do
		local w = weapon(id)
		check(MD.apply(w.damage * (w.pellets or 1), w, W) > 0, id .. " hurts")
		check(E.hurtsWraith(w), id)
	end
	-- UV id works even if its ammo were changed; a non-UV weapon with the same non-energy ammo does not.
	local uv = { id = "Daybreaker", tier = "Super", ammoType = "RifleAmmo" }
	check(MD.apply(100, uv, W) > 0, "UV id")
	eq(MD.apply(100, { id = "Other", tier = "Super", ammoType = "RifleAmmo" }, W), 0)
	check(E.timeToKill("DeadZone_Wraith", weapon("Railgun"), nil) == math.huge, "never")
	check(E.timeToKill("DeadZone_Wraith", weapon("TeslaRifle"), nil) < math.huge, "tesla kills")
end)

test("wraith blink: lands behind the target, respects cooldown and range, result is clamped", function()
	local sp = Roster.DeadZone_Wraith.special
	local me, tgt = { x = 0, y = 0, z = 0 }, { x = 30, y = 5, z = 0 }
	local spot = E.blink("DeadZone_Wraith", {}, me, tgt, 100)
	check(spot, "blinks")
	eq(spot.x, 30 + sp.teleportBehind)
	eq(E.blink("DeadZone_Wraith", { lastTeleportAt = 100 }, me, tgt, 100 + sp.teleportCooldown - 0.1), nil)
	check(E.blink("DeadZone_Wraith", { lastTeleportAt = 100 }, me, tgt, 100 + sp.teleportCooldown), "off cooldown")
	eq(E.blink("DeadZone_Wraith", {}, me, { x = sp.teleportMinDistance, y = 0, z = 0 }, 0), nil)
	eq(E.blink("DeadZone_Wraith", {}, me, { x = sp.teleportMaxDistance + 1, y = 0, z = 0 }, 0), nil)
	-- target at max range: landing (max + behind) is clamped to max.
	local edge = E.blink("DeadZone_Wraith", {}, me, { x = sp.teleportMaxDistance, y = 0, z = 0 }, 0)
	check(edge.x <= sp.teleportMaxDistance + 1e-9, "clamped " .. edge.x)
	eq(E.blink("DeadZone_Juggernaut", {}, me, tgt, 0), nil)
end)

test("hive mother: 10-minute simulation never exceeds live cap, caps, or cooldown", function()
	local sp = Roster.DeadZone_HiveMother.special
	local lastAt, live, lastSpawnTime = nil, 0, nil
	local total = 0
	for step = 0, 600 * 10 do
		local now = step * 0.1
		-- a player kills 1 hiveling every 7 s
		if step % 70 == 0 and live > 0 then live -= 1 end
		local n = E.hiveSpawn("DeadZone_HiveMother", { lastSpawnAt = lastAt, live = live }, { perPlayer = 0, server = 0 }, now)
		if n > 0 then
			if lastSpawnTime then check(now - lastSpawnTime >= sp.spawnCooldown - 1e-9, "cooldown at " .. now) end
			lastSpawnTime, lastAt = now, now
			live += n
			total += n
		end
		check(live <= sp.maxLive, "live cap exceeded: " .. live)
	end
	check(total > 0, "spawned something")
	-- global caps win
	eq(E.hiveSpawn("DeadZone_HiveMother", {}, { perPlayer = Spawn.MAX_PER_PLAYER, server = 0 }, 0), 0)
	eq(E.hiveSpawn("DeadZone_HiveMother", {}, { perPlayer = Spawn.MAX_PER_PLAYER - 1, server = 0 }, 0), 1)
	eq(E.hiveSpawn("DeadZone_HiveMother", { live = sp.maxLive }, { perPlayer = 0, server = 0 }, 0), 0)
	eq(E.hiveSpawn("DeadZone_Juggernaut", {}, { perPlayer = 0, server = 0 }, 0), 0)
end)

test("hive mother: time-to-kill estimate is finite, grows with the brood, and Supers beat Legendary", function()
	local ttkRifle = E.timeToKill("DeadZone_HiveMother", RIFLE, nil)
	local plasma = E.timeToKill("DeadZone_HiveMother", weapon("PlasmaCannon"), nil)
	check(ttkRifle < math.huge and plasma < math.huge, "finite")
	check(plasma < ttkRifle, "super faster")
	local bare = H.hp / (MD.apply(450, weapon("PlasmaCannon"), H, nil)) / weapon("PlasmaCannon").fireRate
	check(plasma > bare, "brood adds time")
	check(E.timeToKill("DeadZone_HiveMother", RIFLE, { back = true }) < ttkRifle, "back faster")
end)

test("EliteRules config: plateHp only on the Juggernaut, validate still passes", function()
	check(#R.validate() == 0, table.concat(R.validate(), "; "))
	for id, p in Balance.MONSTERS do check((p.plateHp ~= nil) == (id == "DeadZone_Juggernaut"), id) end
end)

print(("DeadZoneElites: %d passed, %d failed"):format(passed, failed))
if failed > 0 then error("failures") end
