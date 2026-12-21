--!nocheck
-- Checks every target in Configs/Balance/BalanceTargetsConfig against Shared/BalanceSim. A numbers model, NOT a play-through.
local Sim = require("../src/ReplicatedStorage/Shared/BalanceSim")
local T = require("../src/ReplicatedStorage/Configs/Balance/BalanceTargetsConfig")
local SimCfg = require("../src/ReplicatedStorage/Configs/Balance/BalanceSimConfig")
local Roster = require("../src/ReplicatedStorage/Shared/MonsterRoster")
local WeaponTiers = require("../src/ReplicatedStorage/Shared/WeaponTiers")

local passed, failed = 0, 0
local function test(name, fn)
	local ok, err = pcall(fn)
	if ok then passed += 1 print("PASS " .. name) else failed += 1 print("FAIL " .. name .. ": " .. tostring(err)) end
end
local function check(c, msg) if not c then error(msg, 2) end end
local function eq(a, b) if a ~= b then error(("expected %s, got %s"):format(tostring(b), tostring(a)), 2) end end

local Z = SimCfg.ZONE_ORDER
local function best(z, p, n) return Sim.bestRow(z, p, n) end

test("zone order is Downtown..DeadZone", function()
	eq(#Z, 5) eq(Z[1], "Downtown") eq(Z[5], "DeadZone")
end)

-- Zones that actually spawn in a phase must rise strictly; zones with no spawns are skipped (by design).
for _, phase in { "day", "dusk", "night" } do
	test("strict rise by zone in " .. phase .. ": danger, ttk, spawn pressure", function()
		local prev, prevZone = nil, nil
		local count = 0
		for _, z in Z do
			local r = best(z, phase)
			if not r.noSpawns then
				count += 1
				if prev then
					check(r.danger > prev.danger * T.MIN_STEP_DANGER, ("danger %s>%s: %f vs %f"):format(z, prevZone, r.danger, prev.danger))
					check(r.ttk > prev.ttk * T.MIN_STEP_TTK, ("ttk %s>%s: %f vs %f"):format(z, prevZone, r.ttk, prev.ttk))
					check(r.pressure > prev.pressure * T.MIN_STEP_PRESSURE, ("pressure %s>%s: %f vs %f"):format(z, prevZone, r.pressure, prev.pressure))
				end
				prev, prevZone = r, z
			end
		end
		check(count >= 2, "need at least two spawning zones in " .. phase)
	end)
end

test("night: all five zones rise strictly (stricter, every zone spawns)", function()
	for i = 2, #Z do
		local a, b = best(Z[i - 1], "night"), best(Z[i], "night")
		check(not a.noSpawns and not b.noSpawns, "spawns at night")
		check(b.danger > a.danger and b.ttk > a.ttk and b.pressure > a.pressure and b.survival < a.survival, Z[i])
	end
end)

test("Downtown has 0 spawns by day", function()
	local r = best("Downtown", "day")
	eq(r.pressure, 0) eq(r.noSpawns, true) eq(r.concurrent, 0)
	eq(T.DOWNTOWN_DAY_SPAWNS, 0)
end)

test("Downtown is easy at night: pistol kills fast, long survival", function()
	local pistol = Sim.row("Downtown", "night", "Common")
	check(pistol.ttk <= T.DOWNTOWN_PISTOL_MAX_TTK, "pistol ttk " .. pistol.ttk)
	local r = best("Downtown", "night")
	check(r.survival >= T.DOWNTOWN_NIGHT_MIN_SURVIVAL, "survival " .. r.survival)
end)

test("survival floors per zone at night, and survival falls by zone", function()
	for _, z in Z do
		local r = best(z, "night")
		check(r.survival >= T.MIN_NIGHT_SURVIVAL[z], ("%s survival %f < %f"):format(z, r.survival, T.MIN_NIGHT_SURVIVAL[z]))
	end
	for i = 2, #Z do
		check(T.MIN_NIGHT_SURVIVAL[Z[i]] < T.MIN_NIGHT_SURVIVAL[Z[i - 1]], "floors fall " .. Z[i])
	end
end)

test("Wastes night is worse than Wastes day", function()
	local d, n = best("Wastes", "day"), best("Wastes", "night")
	check(not d.noSpawns, "wastes spawn by day")
	check(n.danger >= d.danger * T.WASTES_NIGHT_DANGER_MULT, "danger " .. n.danger .. " vs " .. d.danger)
	check(n.ttk >= d.ttk * T.WASTES_NIGHT_TTK_MULT, "ttk")
	check(n.pressure > d.pressure and n.survival < d.survival, "pressure/survival")
	check(d.survival >= T.WASTES_DAY_MIN_SURVIVAL, "day survival " .. d.survival)
end)

test("Dead Zone elites: Legendary does at most 10%, Super does full damage", function()
	check(T.DEADZONE_MAX_LEGENDARY_SHARE <= 0.10, "target is 10%")
	local checkedLeg, checkedSup = 0, 0
	for _, id in Roster.DEADZONE_IDS do
		local prof = require("../src/ReplicatedStorage/Configs/Monsters/CombatBalanceConfig").MONSTERS[id]
		if prof.armourClass == "Elite" then
			-- "full damage" = the monster's own resistance only, with no under-penetration penalty
			local full = 1 - prof.resistance
			for _, w in Sim.weaponsOfTier("Legendary") do
				local f = Roster.damageFraction(id, w)
				check(f <= full * T.DEADZONE_MAX_LEGENDARY_SHARE + 1e-9, ("%s vs %s: %f"):format(id, w, f))
				checkedLeg += 1
			end
			for _, w in Sim.weaponsOfTier("Super") do
				-- energyOnly elites (Wraith) ignore non-energy weapons entirely, even Supers
				local wc = Roster.weaponConfig(w)
				if prof.energyOnly and wc.ammoType ~= "EnergyCells" then
					eq(Roster.damageFraction(id, w), 0)
					continue
				end
				local f = Roster.damageFraction(id, w)
				check(math.abs(f - full * T.DEADZONE_SUPER_SHARE) < 1e-9, ("%s vs %s: %f"):format(id, w, f))
				checkedSup += 1
			end
		end
	end
	check(checkedLeg > 0 and checkedSup > 0, "elites and weapons were checked")
end)

test("Dead Zone: Super works within the ttk window, Legendary is nearly useless", function()
	local s = Sim.row("DeadZone", "night", "Super")
	check(s.ttk >= T.DEADZONE_SUPER_MIN_TTK and s.ttk <= T.DEADZONE_SUPER_MAX_TTK, "super ttk " .. s.ttk)
	local l = Sim.row("DeadZone", "night", "Legendary")
	check(l.ttk >= s.ttk * 10, "legendary ttk " .. l.ttk .. " vs super " .. s.ttk)
end)

test("Warden: super weapons kill it inside the window for 1 and 4 players", function()
	for _, n in { 1, 4 } do
		local r = Sim.warden(n).super
		check(r.killed, "killed " .. n)
		check(r.seconds >= T.WARDEN_SUPER_MIN_SECONDS and r.seconds <= T.WARDEN_SUPER_MAX_SECONDS, ("%d players: %f s"):format(n, r.seconds))
		check(r.seconds <= SimCfg.WARDEN.TARGET_SECONDS[n] * 1.6 + 100, "near the sim target")
	end
end)

test("Warden: Legendary takes far longer (or cannot kill)", function()
	for _, n in { 1, 4 } do
		local w = Sim.warden(n)
		eq(w.legendary.killed, false)
		check(w.legendary.seconds == math.huge, "legendary-only cannot break the plates")
		check(w.mixed.seconds >= w.super.seconds * T.WARDEN_LEGENDARY_MIN_MULT, ("mixed %f vs super %f"):format(w.mixed.seconds, w.super.seconds))
	end
end)

test("Warden: survival per phase meets the floors and is not trivial", function()
	for ph = 1, 3 do
		local th = Sim.wardenThreat(ph)
		check(th.survival >= T.WARDEN_MIN_SURVIVAL[ph], ("phase %d survival %f"):format(ph, th.survival))
		check(th.survival < T.MIN_NIGHT_SURVIVAL.Suburbs * 1, "boss is dangerous phase " .. ph)
	end
end)

test("loot: Rare-or-better odds rise by zone, Super is never rolled", function()
	local prev = -1
	for _, z in Z do
		for lv = 1, 10 do
			local o = Sim.lootOdds(z, lv)
			eq(o.super, 0) eq(o.perTier.Super, 0) eq(o.atLeast.Super, 0)
		end
		local o = Sim.lootOdds(z, 1)
		check(o.higherTier >= prev + T.LOOT_MIN_STEP - 1e-9, ("%s %f vs %f"):format(z, o.higherTier, prev))
		prev = o.higherTier
		for _, ph in { "day", "dusk", "night" } do
			eq(Sim.dropOdds(z, ph).super, T.LOOT_SUPER_ODDS)
		end
	end
	check(Sim.lootOdds("Downtown", 1).higherTier < Sim.lootOdds("DeadZone", 1).higherTier, "ends higher")
end)

test("loot: tier weights give Super no entry in any zone (WeaponTiers)", function()
	for _, z in Z do
		local w = WeaponTiers.ZONE_TIER_WEIGHTS[z]
		check(w ~= nil, z)
		check((w.Super or 0) == 0, z .. " Super weight")
	end
end)

test("co-op: 4 players are at least as dangerous per zone as 1 at night", function()
	for _, z in Z do
		check(best(z, "night", 4).pressure >= best(z, "night", 1).pressure, z)
	end
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then error("Balance.spec failed") end
