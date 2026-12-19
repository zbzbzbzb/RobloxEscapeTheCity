--!nocheck
-- Spec for monster damage scaling (armour classes, tier penetration). Run from the repo root.
local MD = require("../src/ReplicatedStorage/Shared/MonsterDamage")
local Cfg = require("../src/ReplicatedStorage/Configs/Monsters/CombatBalanceConfig")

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
local function near(a, b)
	if math.abs(a - b) > 1e-9 then
		error(("expected %s, got %s"):format(tostring(b), tostring(a)), 2)
	end
end

local names = { "Bat", "Knife", "Pistol", "Revolver", "Shotgun", "SMG", "Rifle", "Sniper", "LMG", "GrenadeLauncher", "Flamethrower" }
local roster = {}
for _, n in ipairs(names) do
	roster[#roster + 1] = require("../src/ReplicatedStorage/Configs/Weapons/" .. n .. "Config")
end
local SUPER = { id = "TestSuper", tier = "Super" }

test("pen >= class: full damage minus resistance", function()
	near(MD.multiplier(3, 3, 0.25), 0.75)
	near(MD.multiplier(5, 2, 0), 1)
	near(MD.apply(100, { penetration = 3 }, { armourClass = 3, resistance = 0.25 }), 75)
end)

test("pen < class: a further x0.1 (90% reduction)", function()
	near(MD.multiplier(2, 3, 0.25), 0.075)
	near(MD.apply(100, { penetration = 2 }, { armourClass = 3, resistance = 0.25 }), 7.5)
	near(MD.apply(100, { penetration = 0 }, { armourClass = 1, resistance = 0 }), 10)
end)

test("armourClass names resolve through ARMOUR_CLASSES; unknown name gives 0", function()
	near(MD.multiplier(6, "Elite", 0), 1)
	near(MD.multiplier(5, "Elite", 0), 0.1)
	near(MD.multiplier(5, "Nonsense", 0), 0)
end)

test("penetrationOf: tier default, config override, bad input", function()
	near(MD.penetrationOf({ tier = "Common" }), Cfg.TIER_PENETRATION.Common)
	near(MD.penetrationOf({ tier = "Super" }), Cfg.TIER_PENETRATION.Super)
	near(MD.penetrationOf({ tier = "Common", penetration = 9 }), 9)
	near(MD.penetrationOf({ tier = "Nope" }), 0)
	near(MD.penetrationOf(nil), 0)
end)

test("every non-Super roster weapon does <=10% of raw to every DeadZone elite", function()
	local count = 0
	for id, p in pairs(Cfg.MONSTERS) do
		if p.zone == "DeadZone" and p.armourClass == "Elite" then
			count += 1
			for _, w in ipairs(roster) do
				local d = MD.apply(100, w, p)
				if d > 10 then
					error(w.id .. " did " .. d .. " to " .. id)
				end
				if d <= 0 and not p.energyOnly then
					error(w.id .. " did nothing to " .. id)
				end
			end
		end
	end
	if count < 1 then
		error("no DeadZone monsters")
	end
end)

test("Super tier and Super-penetration config do full damage (minus resistance) to DeadZone elites", function()
	local elite = Cfg.MONSTERS.DeadZone_Juggernaut
	near(MD.apply(100, SUPER, elite), 100 * (1 - elite.resistance))
	near(MD.apply(100, { tier = "Common", penetration = Cfg.TIER_PENETRATION.Super }, elite), 100 * (1 - elite.resistance))
end)

test("Downtown monsters take full damage from Common", function()
	local common = { tier = "Common" }
	for _, p in pairs(Cfg.MONSTERS) do
		if p.zone == "Downtown" then
			near(MD.apply(50, common, p), 50 * (1 - p.resistance))
		end
	end
end)

test("NaN, negative, zero and malformed input give 0", function()
	local p = { armourClass = 0, resistance = 0 }
	near(MD.apply(0 / 0, SUPER, p), 0)
	near(MD.apply(-10, SUPER, p), 0)
	near(MD.apply(0, SUPER, p), 0)
	near(MD.apply("10", SUPER, p), 0)
	near(MD.apply(10, SUPER, nil), 0)
	near(MD.apply(10, SUPER, { armourClass = 0, resistance = 0 / 0 }), 0)
	near(MD.apply(10, SUPER, { armourClass = 0 / 0, resistance = 0 }), 0)
	near(MD.multiplier(0 / 0, 1, 0), 0)
end)

test("resistance is clamped to [0, MAX_RESISTANCE]; never heals", function()
	near(MD.multiplier(6, 0, 5), 1 - Cfg.MAX_RESISTANCE)
	near(MD.multiplier(6, 0, 1), 1 - Cfg.MAX_RESISTANCE)
	near(MD.multiplier(6, 0, -3), 1)
	near(MD.apply(100, SUPER, { armourClass = 0, resistance = -3 }), 100)
end)

test("result is rounded to 2 decimals", function()
	near(MD.apply(1, { penetration = 6 }, { armourClass = 0, resistance = 1 / 3 }), 0.67)
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then
	error("spec failed")
end
