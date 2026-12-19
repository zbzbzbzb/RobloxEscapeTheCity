--!nocheck
-- Spec for super weapons: configs, loot exclusion, Dead Zone damage, special-effect maths, obtain rules.
-- Run from the repo root (Lune/Luau). See output/test-run.txt for how it was actually run.
local Check = require("../src/ReplicatedStorage/Shared/WeaponConfigCheck")
local Types = require("../src/ReplicatedStorage/Shared/AmmoTypes")
local Tiers = require("../src/ReplicatedStorage/Shared/WeaponTiers")
local MD = require("../src/ReplicatedStorage/Shared/MonsterDamage")
local Math = require("../src/ReplicatedStorage/Shared/SuperWeaponMath")
local Unlock = require("../src/ReplicatedStorage/Shared/SuperWeaponUnlock")
local Damage = require("../src/ReplicatedStorage/Shared/WeaponDamage")
-- ZoneMap needs Roblox's `script`; the zone ring data is plain config, so use it directly.
if rawget(_G, "Color3") == nil then
	-- zone configs only use it for colours; a sandboxed runner may have a read-only _G and supply its own
	pcall(function() _G.Color3 = { fromRGB = function() return {} end } end)
end
local ZONE_CONFIGS = {}
for _, n in ipairs({ "Downtown", "Suburbs", "Industrial", "Wastes", "DeadZone" }) do
	ZONE_CONFIGS[#ZONE_CONFIGS + 1] = require("../src/ReplicatedStorage/Configs/Zones/" .. n .. "Config")
end
local function zoneAt(x, z)
	local m = math.max(math.abs(x), math.abs(z))
	for _, cfg in ipairs(ZONE_CONFIGS) do
		if m >= cfg.innerHalfSize and m < cfg.outerHalfSize then
			return cfg.name
		end
	end
	return nil
end
local Cfg = require("../src/ReplicatedStorage/Configs/Monsters/CombatBalanceConfig")
local Sources = require("../src/ReplicatedStorage/Configs/Weapons/SuperWeaponSources")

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
local function near(a, b)
	if math.abs(a - b) > 1e-6 then
		error(("expected %s, got %s"):format(tostring(b), tostring(a)), 2)
	end
end

local IDS = { "Railgun", "PlasmaCannon", "TeslaRifle", "Daybreaker", "Minigun" }
local LEGENDARY_IDS = { "GrenadeLauncher", "Flamethrower" }
local supers, legendaries, rollable = {}, {}, {}
for _, id in ipairs(IDS) do
	supers[id] = require("../src/ReplicatedStorage/Configs/Weapons/" .. id .. "Config")
end
for _, id in ipairs(LEGENDARY_IDS) do
	legendaries[id] = require("../src/ReplicatedStorage/Configs/Weapons/" .. id .. "Config")
end
for _, id in ipairs({ "Bat", "Knife", "Pistol", "Revolver", "Shotgun", "SMG", "Rifle", "Sniper", "LMG" }) do
	rollable[id] = require("../src/ReplicatedStorage/Configs/Weapons/" .. id .. "Config")
end
for k, v in pairs(legendaries) do
	rollable[k] = v
end

test("5 super configs: valid, ids match, tier Super, red-tier ammo/class known", function()
	local n = 0
	for id, cfg in pairs(supers) do
		n += 1
		local ok, why = Check.validate(cfg, Types)
		if not ok then
			error(id .. ": " .. why)
		end
		eq(cfg.id, id)
		eq(cfg.tier, "Super")
	end
	eq(n, 5)
end)

test("config check rejects bad pierce, chain and nightMultiplier", function()
	local function with(field, value)
		local c = {}
		for k, v in pairs(supers.Railgun) do
			c[k] = v
		end
		c[field] = value
		return (Check.validate(c, Types))
	end
	eq(with("pierce", { maxTargets = 1, falloff = 0.5 }), false)
	eq(with("pierce", { maxTargets = 3, falloff = 0 }), false)
	eq(with("pierce", { maxTargets = 3, falloff = 1.5 }), false)
	eq(with("chain", { maxJumps = 0, range = 10, falloff = 0.5 }), false)
	eq(with("chain", { maxJumps = 2, range = 500, falloff = 0.5 }), false)
	eq(with("nightMultiplier", 0.5), false)
	eq(with("nightMultiplier", 99), false)
	eq(with("pierce", { maxTargets = 3, falloff = 0.5 }), true)
end)

test("Super is never rolled as loot: not in ROLLABLE or any zone weights, sweep over every zone", function()
	eq(Tiers.isRollable("Super"), false)
	eq(table.find(Tiers.ROLLABLE, "Super"), nil)
	for zone, w in pairs(Tiers.ZONE_TIER_WEIGHTS) do
		eq(w.Super, nil)
		for i = 0, 999 do
			local t = Tiers.rollTier(zone, i / 1000)
			if t == "Super" or t == nil then
				error(zone .. " rolled " .. tostring(t))
			end
		end
	end
	eq(Tiers.rollTier("Gate", 0.5), nil)
end)

test("pickWeapon over the roster plus all super configs never returns a Super weapon", function()
	local all = {}
	for k, v in pairs(rollable) do
		all[k] = v
	end
	for k, v in pairs(supers) do
		all[k] = v
	end
	for _, tier in ipairs(Tiers.ROLLABLE) do
		for i = 0, 99 do
			local id = Tiers.pickWeapon(all, tier, i / 100)
			if id == nil or all[id].tier == "Super" then
				error(tier .. " -> " .. tostring(id))
			end
		end
	end
	eq(#Tiers.weaponsForTier("Super", all), 5)
end)

test("every super weapon does FULL penetration damage to every DeadZone elite (and the Gate warden)", function()
	local checked = 0
	for mid, p in pairs(Cfg.MONSTERS) do
		if (p.zone == "DeadZone" and p.armourClass == "Elite") or p.zone == "Gate" then
			checked += 1
			for id, w in pairs(supers) do
				if p.energyOnly and w.ammoType ~= "EnergyCells" then
					near(MD.apply(100, w, p), 0) -- Wraith: energy weapons only (see DeadZoneRoster.spec)
					continue
				end
				near(MD.apply(100, w, p), 100 * (1 - p.resistance))
			end
		end
	end
	if checked < 2 then
		error("expected a DeadZone and a Gate monster")
	end
end)

test("Legendary weapons do <=10% of raw to DeadZone elites; no rollable weapon beats that", function()
	local elite = Cfg.MONSTERS.DeadZone_Juggernaut
	for id, w in pairs(rollable) do
		local d = MD.apply(100, w, elite)
		if d > 10 or d <= 0 then
			error(id .. " did " .. d)
		end
	end
	for id, w in pairs(legendaries) do
		eq(w.tier, "Legendary")
		if MD.apply(100, w, elite) > 10 then
			error(id)
		end
	end
end)

test("super weapons are a real upgrade: effective DPS on an elite is >=10x the best Legendary", function()
	local elite = Cfg.MONSTERS.DeadZone_Juggernaut
	local function dps(w)
		local per = MD.apply(Damage.compute(w, { distance = 5, headshot = false, pellets = 1 }), w, elite)
		if w.splashRadius then
			per = MD.apply(Damage.splash(w, 0), w, elite)
		end
		return per * w.fireRate
	end
	local best = 0
	for _, w in pairs(legendaries) do
		best = math.max(best, dps(w))
	end
	for id, w in pairs(supers) do
		if dps(w) < best * 10 then
			error(id .. " dps " .. dps(w) .. " vs legendary " .. best)
		end
	end
end)

test("sources: every super weapon has a source, at least 3 different types, none unknown", function()
	local types, count = {}, 0
	for _, id in ipairs(IDS) do
		local s = Sources.SOURCES[id]
		if not s then
			error("no source for " .. id)
		end
		if table.find(Sources.SOURCE_TYPES, s.type) == nil then
			error(id .. " has unknown type " .. tostring(s.type))
		end
		types[s.type] = true
	end
	for id in pairs(Sources.SOURCES) do
		if supers[id] == nil then
			error("source for unknown weapon " .. id)
		end
	end
	for _ in pairs(types) do
		count += 1
	end
	if count < 3 then
		error("only " .. count .. " source types")
	end
end)

test("sources: every position lies inside its declared zone (keys, parts and sources)", function()
	local function inZone(label, zone, x, z)
		local got = zoneAt(x, z)
		if got ~= zone then
			error(("%s at %d,%d is in %s, expected %s"):format(label, x, z, tostring(got), zone))
		end
	end
	for id, s in pairs(Sources.SOURCES) do
		inZone(id, s.zone, s.x, s.z)
	end
	for name, k in pairs(Sources.KEYS) do
		inZone(name, k.zone, k.x, k.z)
	end
	for name, spots in pairs(Sources.PARTS) do
		for i, p in ipairs(spots) do
			inZone(name .. i, p.zone, p.x, p.z)
		end
	end
end)

test("sources: bunker keys exist, puzzle solution uses its switches, recipe parts exist, boss has a profile", function()
	for id, s in pairs(Sources.SOURCES) do
		if s.type == "Bunker" then
			for _, k in ipairs(s.requiresKeys) do
				if Sources.KEYS[k] == nil then
					error(id .. " needs unknown key " .. k)
				end
			end
		elseif s.type == "Puzzle" then
			for _, name in ipairs(s.solution) do
				if table.find(s.switches, name) == nil then
					error(id .. " solution uses unknown switch " .. name)
				end
			end
			eq(#s.solution, #s.switches)
		elseif s.type == "Crafting" then
			for part, need in pairs(s.recipe) do
				local spots = Sources.PARTS[part]
				if spots == nil or #spots < need then
					error(id .. " cannot collect enough " .. part)
				end
			end
		elseif s.type == "BossDrop" then
			if Cfg.MONSTERS[s.boss] == nil then
				error("no profile for boss " .. s.boss)
			end
		end
	end
end)

test("night bonus: only night monsters, only with nightMultiplier, never below 1", function()
	near(Math.nightMultiplier(supers.Daybreaker, true), 2.5)
	near(Math.nightMultiplier(supers.Daybreaker, false), 1)
	near(Math.nightMultiplier(supers.Railgun, true), 1)
	near(Math.nightMultiplier({ nightMultiplier = 0.2 }, true), 1)
	near(Math.nightMultiplier(nil, true), 1)
	near(Math.scaleForNight(supers.Daybreaker, 10, true), 25)
	near(Math.scaleForNight(supers.Daybreaker, 10, false), 10)
	near(Math.scaleForNight(supers.Daybreaker, -5, true), 0)
	near(Math.scaleForNight(supers.Daybreaker, 0 / 0, true), 0)
end)

test("pierce: damage falls x0.75 per monster, stops at maxTargets, bad input gives 0", function()
	eq(Math.pierceLimit(supers.Railgun), 4)
	eq(Math.pierceLimit(supers.Minigun), 1)
	near(Math.pierceDamage(supers.Railgun, 100, 0), 100)
	near(Math.pierceDamage(supers.Railgun, 100, 1), 75)
	near(Math.pierceDamage(supers.Railgun, 100, 2), 56.25)
	near(Math.pierceDamage(supers.Railgun, 100, 3), 42.19)
	eq(Math.pierceDamage(supers.Railgun, 100, 4), 0)
	eq(Math.pierceDamage(supers.Railgun, 100, -1), 0)
	eq(Math.pierceDamage(supers.Railgun, 100, 1.5), 0)
	eq(Math.pierceDamage(supers.Railgun, 0 / 0, 0), 0)
	near(Math.pierceDamage(supers.Minigun, 100, 0), 100)
	eq(Math.pierceDamage(supers.Minigun, 100, 1), 0)
end)

test("chain: nearest first, hops from the previous target, range/jump limits, no repeats or shooter", function()
	local start = { x = 0, y = 0, z = 0 }
	local a, b, c, d, far, shooter, primary = {}, {}, {}, {}, {}, {}, {}
	local cands = {
		{ model = primary, x = 1, y = 0, z = 0 }, -- the primary itself is never chained to
		{ model = shooter, x = 2, y = 0, z = 0 },
		{ model = b, x = 40, y = 0, z = 0 }, -- 20 from a
		{ model = a, x = 20, y = 0, z = 0 }, -- 20 from start
		{ model = c, x = 60, y = 0, z = 0 }, -- 20 from b
		{ model = far, x = 200, y = 0, z = 0 }, -- out of range of everything
		{ model = d, x = 80, y = 0, z = 0 }, -- 20 from c
	}
	local plan = Math.chainPlan(supers.TeslaRifle, 100, start, cands, primary, shooter)
	eq(#plan, 4)
	eq(plan[1].model, a)
	eq(plan[2].model, b)
	eq(plan[3].model, c)
	eq(plan[4].model, d)
	near(plan[1].damage, 70)
	near(plan[2].damage, 49)
	near(plan[3].damage, 34.3)
	near(plan[4].damage, 24.01)
	eq(plan[4].jump, 4)
	eq(#Math.chainPlan(supers.TeslaRifle, 100, start, { { model = far, x = 200, y = 0, z = 0 } }, primary, shooter), 0)
	eq(#Math.chainPlan(supers.Railgun, 100, start, cands, primary, shooter), 0) -- not a chain weapon
	eq(#Math.chainPlan(supers.TeslaRifle, 0, start, cands, primary, shooter), 0)
	eq(#Math.chainPlan(supers.TeslaRifle, 100, start, {}, primary, shooter), 0)
end)

test("bunker keys: all required keys needed, missing one is named", function()
	local ok = Unlock.hasKeys({ WastesKeycard = true }, { "WastesKeycard" })
	eq(ok, true)
	local ok2, missing = Unlock.hasKeys({ FoundryKeycard = true }, { "WastesKeycard" })
	eq(ok2, false)
	eq(missing, "WastesKeycard")
	eq((Unlock.hasKeys({}, { "A", "B" })), false)
	eq((Unlock.hasKeys(nil, { "A" })), false)
	eq((Unlock.hasKeys({ A = true }, nil)), false)
end)

test("puzzle: right order solves, wrong switch resets, first switch restarts at 1, bad input resets", function()
	local sol = Sources.SOURCES.TeslaRifle.solution
	local p, r = 0, nil
	p, r = Unlock.advancePuzzle(p, sol, sol[1])
	eq(r, "progress")
	eq(p, 1)
	p, r = Unlock.advancePuzzle(p, sol, sol[2])
	p, r = Unlock.advancePuzzle(p, sol, sol[3])
	eq(p, 3)
	p, r = Unlock.advancePuzzle(p, sol, sol[4])
	eq(r, "solved")
	eq(p, 0)
	p, r = Unlock.advancePuzzle(2, sol, "Breaker_2")
	eq(r, "reset")
	eq(p, 0)
	p, r = Unlock.advancePuzzle(2, sol, sol[1])
	eq(r, "reset")
	eq(p, 1)
	p, r = Unlock.advancePuzzle(2, sol, "Nonsense")
	eq(p, 0)
	p, r = Unlock.advancePuzzle(2, sol, 42)
	eq(r, "reset")
	p, r = Unlock.advancePuzzle(nil, {}, "x")
	eq(r, "reset")
	-- brute force: of all 24 orders of the four breakers exactly one solves
	local names, solved = Sources.SOURCES.TeslaRifle.switches, 0
	for i = 1, 4 do
		for j = 1, 4 do
			for k = 1, 4 do
				for l = 1, 4 do
					if i ~= j and i ~= k and i ~= l and j ~= k and j ~= l and k ~= l then
						local q, res = 0, nil
						for _, idx in ipairs({ i, j, k, l }) do
							q, res = Unlock.advancePuzzle(q, sol, names[idx])
						end
						if res == "solved" then
							solved += 1
						end
					end
				end
			end
		end
	end
	eq(solved, 1)
end)

test("boss drop: only players with >= minShare of the damage, sorted; none when nobody hit it", function()
	local got = Unlock.bossDropRecipients({ [3] = 600, [1] = 300, [2] = 50, [4] = 50 }, 0.15)
	eq(#got, 2)
	eq(got[1], 1)
	eq(got[2], 3)
	eq(#Unlock.bossDropRecipients({}, 0.15), 0)
	eq(#Unlock.bossDropRecipients({ [1] = 0 }, 0.15), 0)
	eq(#Unlock.bossDropRecipients({ [1] = 10 }, 0 / 0), 0)
	eq(#Unlock.bossDropRecipients(nil, 0.15), 0)
	eq(#Unlock.bossDropRecipients({ [1] = 1 }, Sources.BOSS_MIN_SHARE), 1)
end)

test("crafting: needs every part, consumes the recipe, does not change the input, extras kept", function()
	local recipe = Sources.SOURCES.PlasmaCannon.recipe
	local have = { PlasmaCore = 1, CoolantCell = 1, FocusLens = 1 }
	local ok, missing = Unlock.canCraft(have, recipe)
	eq(ok, false)
	eq(missing, "CoolantCell")
	eq(Unlock.craft(have, recipe), nil)
	have.CoolantCell = 3
	have.Scrap = 7
	local left = Unlock.craft(have, recipe)
	eq(left.PlasmaCore, 0)
	eq(left.CoolantCell, 1)
	eq(left.FocusLens, 0)
	eq(left.Scrap, 7)
	eq(have.CoolantCell, 3) -- input untouched
	eq((Unlock.canCraft({}, recipe)), false)
	eq((Unlock.canCraft(have, {})), false)
	eq((Unlock.canCraft(nil, recipe)), false)
end)

test("canClaim: range, alive, downed, already owned and bad input", function()
	local R = Sources.INTERACT_RANGE
	eq((Unlock.canClaim(5, R, true, false, false)), true)
	eq((Unlock.canClaim(R + 1, R, true, false, false)), false)
	eq((Unlock.canClaim(5, R, false, false, false)), false)
	eq((Unlock.canClaim(5, R, true, true, false)), false)
	eq((Unlock.canClaim(5, R, true, false, true)), false)
	eq((Unlock.canClaim(0 / 0, R, true, false, false)), false)
	eq((Unlock.canClaim(nil, R, true, false, false)), false)
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then
	error("tests failed")
end
