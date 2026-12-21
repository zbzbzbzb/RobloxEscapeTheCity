--!nocheck
-- Roster spec: ids in all four configs, assets/loot present, brief-matching stats, timeToKill.
local R = require("../src/ReplicatedStorage/Shared/MonsterRoster")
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

local IDS = { "Downtown_Shambler", "Suburbs_Runner", "Suburbs_Crawler", "Industrial_Brute", "Industrial_Spitter" }
local function hp(id) return Balance.MONSTERS[id].hp end
local function ai(id) return Ai.MONSTERS[id] end

local function inSpawn(id)
	for _, z in Spawn.ZONES do
		for _, m in z.monsters do if m.id == id then return true end end
	end
	return false
end

test("every id exists in all four configs", function()
	for _, id in IDS do
		check(Balance.MONSTERS[id], id .. " missing in CombatBalanceConfig")
		check(Ai.MONSTERS[id], id .. " missing in MonsterAiConfig")
		check(inSpawn(id), id .. " missing in SpawnConfig")
		check(Roster[id], id .. " missing in MonsterRosterConfig")
	end
end)

test("roster has the 5 zone 1-3 ids plus the 5 Wastes ids plus the 4 Dead Zone ids", function()
	local n = 0
	for _ in Roster do n += 1 end
	check(n == 14, "roster size " .. n)
end)

test("validate() reports no problems", function()
	local p = R.validate()
	check(#p == 0, table.concat(p, "; "))
end)

test("model, animations, sounds present", function()
	for _, id in IDS do
		local e = Roster[id]
		check(type(e.model.template) == "string" and e.model.template ~= "", id .. " template")
		check(#e.model.size == 3 and #e.model.color == 3, id .. " rig")
		for _, a in R.REQUIRED_ANIMS do check(type(e.animations[a]) == "string", id .. " anim " .. a) end
		for _, s in R.REQUIRED_SOUNDS do check(type(e.sounds[s]) == "string", id .. " sound " .. s) end
	end
	check(Roster.Suburbs_Crawler.animations.hide and Roster.Suburbs_Crawler.animations.emerge, "crawler hide/emerge")
	check(Roster.Industrial_Spitter.animations.spit, "spitter spit")
end)

test("loot tables non-empty with real weapon or ammo ids", function()
	for _, id in IDS do
		local e = Roster[id]
		check(#e.loot > 0, id .. " empty loot")
		for _, l in e.loot do
			if l.kind == "weapon" then
				check(R.weaponConfig(l.item) ~= nil, id .. " bad weapon " .. tostring(l.item))
			else
				check(l.kind == "ammo", id .. " bad kind")
				local found = false
				for _, a in require("../src/ReplicatedStorage/Shared/AmmoTypes").AMMO_BY_CLASS do
					if a == l.item then found = true end
				end
				check(found, id .. " bad ammo " .. tostring(l.item))
			end
			check(l.chance > 0 and l.chance <= 1 and l.qtyMin >= 1 and l.qtyMax >= l.qtyMin, id .. " loot numbers")
		end
	end
end)

test("rollLoot: rng 0 gives every entry, rng 0.999 none", function()
	for _, id in IDS do
		check(#R.rollLoot(id, function() return 0 end) == #Roster[id].loot, id .. " all")
		check(#R.rollLoot(id, function() return 0.999 end) == 0, id .. " none")
	end
end)

test("Shambler is slowest and lowest HP", function()
	local s = "Downtown_Shambler"
	for _, id in IDS do
		if id ~= s then
			check(ai(s).chaseSpeed < ai(id).chaseSpeed, "speed vs " .. id)
			check(hp(s) < hp(id), "hp vs " .. id)
		end
	end
end)

test("Runner is fastest, HP below Brute", function()
	for _, id in IDS do
		if id ~= "Suburbs_Runner" then check(ai("Suburbs_Runner").chaseSpeed > ai(id).chaseSpeed, "speed vs " .. id) end
	end
	check(hp("Suburbs_Runner") < hp("Industrial_Brute"), "hp")
end)

test("Brute has highest HP and knockback > 0", function()
	for _, id in IDS do
		if id ~= "Industrial_Brute" then check(hp("Industrial_Brute") > hp(id), "hp vs " .. id) end
	end
	check(ai("Industrial_Brute").knockback > 0, "knockback")
	check(Roster.Industrial_Brute.special.knockbackForce > 0, "special knockback")
end)

test("Spitter attackRange >= 20", function()
	check(ai("Industrial_Spitter").attackRange >= 20, "range")
end)

test("armour class never above Medium", function()
	local cls = Balance.ARMOUR_CLASSES
	for _, id in IDS do
		check(cls[Balance.MONSTERS[id].armourClass] <= cls.Medium, id .. " armour")
	end
end)

test("spawn phases: night-only for Shambler/Runner/Crawler/Spitter incl. night", function()
	for _, z in Spawn.ZONES do
		for _, m in z.monsters do
			for _, id in IDS do
				if m.id == id then check(m.phases.night, id .. " must spawn at night") end
			end
		end
	end
end)

test("timeToKill: Pistol (Common) kills each in <= 30 shots", function()
	for _, id in IDS do
		local t = R.timeToKill(id, "Pistol")
		check(t ~= nil, id .. " nil ttk")
		check(t.shots >= 1 and t.shots <= 30, id .. " shots " .. t.shots)
	end
end)

test("timeToKill: Rifle and Sniper (Rare) need no more shots than Pistol", function()
	for _, id in IDS do
		local p = R.timeToKill(id, "Pistol")
		for _, w in { "Rifle", "Sniper" } do
			local t = R.timeToKill(id, w)
			check(t ~= nil, id .. " " .. w .. " nil")
			check(t.shots <= p.shots, ("%s %s %d > pistol %d"):format(id, w, t.shots, p.shots))
		end
	end
end)

test("timeToKill: unknown ids give nil", function()
	check(R.timeToKill("Nope", "Pistol") == nil and R.timeToKill("Suburbs_Runner", "Nope") == nil, "nil expected")
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then error("spec failed") end
