--!nocheck
-- Spec for the pure weapon modules. Run under Lune/Luau from the repo root: `lune run tests/Weapons.spec`.
local Check = require("../src/ReplicatedStorage/Shared/WeaponConfigCheck")
local Damage = require("../src/ReplicatedStorage/Shared/WeaponDamage")
local State = require("../src/ReplicatedStorage/Shared/WeaponState")
local Validator = require("../src/ReplicatedStorage/Shared/HitValidator")
local Types = require("../src/ReplicatedStorage/Shared/AmmoTypes")
local Pistol = require("../src/ReplicatedStorage/Configs/Weapons/PistolConfig")
local Rifle = require("../src/ReplicatedStorage/Configs/Weapons/RifleConfig")
local Shotgun = require("../src/ReplicatedStorage/Configs/Weapons/ShotgunConfig")
local Bat = require("../src/ReplicatedStorage/Configs/Weapons/BatConfig")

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

local function claim(over)
	local c = {
		config = Rifle,
		now = 10,
		lastShotTime = nil,
		shooterId = 1,
		shooterAlive = true,
		targetId = 2,
		shooterPos = { x = 0, y = 0, z = 0 },
		targetPos = { x = 50, y = 0, z = 0 },
		targetRadius = 3,
		direction = { x = 1, y = 0, z = 0 },
	}
	for k, v in pairs(over or {}) do
		c[k] = v
	end
	return c
end

local ALL = {
	Bat = Bat,
	Knife = require("../src/ReplicatedStorage/Configs/Weapons/KnifeConfig"),
	Pistol = Pistol,
	Revolver = require("../src/ReplicatedStorage/Configs/Weapons/RevolverConfig"),
	Shotgun = Shotgun,
	SMG = require("../src/ReplicatedStorage/Configs/Weapons/SMGConfig"),
	Rifle = Rifle,
	Sniper = require("../src/ReplicatedStorage/Configs/Weapons/SniperConfig"),
	LMG = require("../src/ReplicatedStorage/Configs/Weapons/LMGConfig"),
	GrenadeLauncher = require("../src/ReplicatedStorage/Configs/Weapons/GrenadeLauncherConfig"),
	Flamethrower = require("../src/ReplicatedStorage/Configs/Weapons/FlamethrowerConfig"),
}

test("configs: 11 weapons, all valid, ids match, all five tiers covered", function()
	local count, melee = 0, 0
	local tiers = {}
	for key, cfg in pairs(ALL) do
		count += 1
		local ok, why = Check.validate(cfg, Types)
		if not ok then
			error(key .. ": " .. why)
		end
		eq(cfg.id, key)
		tiers[cfg.tier] = true
		if cfg.class == "Melee" then
			melee += 1
		end
	end
	eq(count, 11)
	eq(melee, 2)
	for _, t in ipairs({ "Common", "Uncommon", "Rare", "Epic", "Legendary" }) do
		eq(tiers[t], true)
	end
	eq(tiers.Super, nil)
end)

test("configs: splashRadius is validated, and set on the launcher and flamethrower", function()
	eq(ALL.GrenadeLauncher.splashRadius > 0, true)
	eq(ALL.Flamethrower.splashRadius > 0, true)
	for _, bad in ipairs({ 0, -4, 9999 }) do
		local c = {}
		for k, v in pairs(ALL.GrenadeLauncher) do
			c[k] = v
		end
		c.splashRadius = bad
		eq((Check.validate(c, Types)), false)
	end
	local c2 = {}
	for k, v in pairs(ALL.GrenadeLauncher) do
		c2[k] = v
	end
	c2.splashRadius = "big"
	eq((Check.validate(c2, Types)), false)
end)

test("configs: bad tier, bad ammo and missing field are rejected", function()
	local bad = {}
	for k, v in pairs(Pistol) do
		bad[k] = v
	end
	bad.tier = "Mythic"
	eq((Check.validate(bad, Types)), false)
	bad.tier = "Common"
	bad.ammoType = "Shells"
	eq((Check.validate(bad, Types)), false)
	bad.ammoType = "PistolAmmo"
	bad.damage = nil
	eq((Check.validate(bad, Types)), false)
	eq((Check.validate(nil, Types)), false)
end)

test("spam: firing faster than fireRate is refused by state and validator", function()
	local s = State.new(Rifle, 90)
	eq((State.fire(s, 0)), true)
	local ok, why = State.fire(s, 0.05)
	eq(ok, false)
	eq(why, "cooldown")
	eq((State.fire(s, 0.05 + 1 / Rifle.fireRate)), true)
	local okV, whyV = Validator.validate(claim({ now = 10.01, lastShotTime = 10 }))
	eq(okV, false)
	eq(whyV, "rate_limited")
	eq((Validator.validate(claim({ now = 11, lastShotTime = 10 }))), true)
end)

test("range: beyond range + tolerance is refused, inside is accepted", function()
	local far = claim({ config = Pistol, targetPos = { x = 200, y = 0, z = 0 } })
	local ok, why = Validator.validate(far)
	eq(ok, false)
	eq(why, "out_of_range")
	eq((Validator.validate(claim({ config = Pistol, targetPos = { x = 119, y = 0, z = 0 } }))), true)
end)

test("cone: aiming away from the target is refused", function()
	local ok, why = Validator.validate(claim({ direction = { x = 0, y = 0, z = 1 } }))
	eq(ok, false)
	eq(why, "outside_cone")
	-- 2 degrees off still inside rifle spread (2.5) + tolerance
	local a = math.rad(2)
	eq((Validator.validate(claim({ direction = { x = math.cos(a), y = 0, z = math.sin(a) } }))), true)
end)

test("cone: close shot at a head 2 studs above the root is accepted", function()
	local c = claim({ targetPos = { x = 5, y = 0, z = 0 }, direction = { x = 5, y = 2, z = 0 } })
	eq((Validator.validate(c)), true)
end)

test("self-hit and dead shooter are refused", function()
	local ok, why = Validator.validate(claim({ targetId = 1 }))
	eq(ok, false)
	eq(why, "self_hit")
	local _, why2 = Validator.validate(claim({ shooterAlive = false }))
	eq(why2, "shooter_dead")
end)

test("validator rejects NaN and malformed vectors", function()
	local _, why = Validator.validate(claim({ direction = { x = 0 / 0, y = 0, z = 0 } }))
	eq(why, "bad_vector")
	local _, why2 = Validator.validate(claim({ targetPos = "x" }))
	eq(why2, "bad_vector")
	local _, why3 = Validator.validate(claim({ direction = { x = 0, y = 0, z = 0 } }))
	eq(why3, "bad_vector")
end)

test("far-origin: a claimed shooter position far from the target is out of range", function()
	-- WeaponService also clamps the client ray origin to 5 studs of the Head (Roblox-only, not run here);
	-- the pure validator sees the claimed origin through shooterPos.
	local _, why = Validator.validate(claim({ shooterPos = { x = -500, y = 0, z = 0 } }))
	eq(why, "out_of_range")
end)

test("empty mag: firing is refused with no state change until reloaded", function()
	local s = State.new(Pistol, 0)
	for i = 1, Pistol.magSize do
		eq((State.fire(s, i)), true)
	end
	local ok, why = State.fire(s, 50)
	eq(ok, false)
	eq(why, "empty")
	eq(s.ammo, 0)
end)

test("reload-lock: cannot fire while reloading; reload completes only after reloadTime", function()
	local s = State.new(Pistol, 24)
	for i = 1, Pistol.magSize do
		eq((State.fire(s, i)), true)
	end
	local ok, why = State.fire(s, 100)
	eq(why, "empty")
	eq((State.startReload(s, 100)), true)
	local _, why2 = State.fire(s, 101)
	eq(why2, "reloading")
	local early = State.finishReload(s, 100.5)
	eq(early, false)
	eq((State.finishReload(s, 100 + Pistol.reloadTime)), true)
	eq(s.ammo, Pistol.magSize)
	eq(s.reserve, 12)
	eq((State.fire(s, 200)), true)
end)

test("reload: refused when full, no reserve, or melee", function()
	local s = State.new(Pistol, 10)
	local _, why = State.startReload(s, 0)
	eq(why, "full")
	local s2 = State.new(Pistol, 0)
	State.fire(s2, 0)
	local _, why2 = State.startReload(s2, 5)
	eq(why2, "no_reserve")
	local _, why3 = State.startReload(State.new(Bat, 0), 0)
	eq(why3, "melee")
end)

test("headshot multiplies damage", function()
	local body = Damage.compute(Pistol, { distance = 10, headshot = false, pellets = 1 })
	local head = Damage.compute(Pistol, { distance = 10, headshot = true, pellets = 1 })
	eq(body, 18)
	eq(head, 36)
end)

test("falloff reduces gun damage at long range, floor at 50%", function()
	eq(Damage.compute(Pistol, { distance = 120, headshot = false, pellets = 1 }), 9)
	eq(Damage.compute(Pistol, { distance = 90, headshot = false, pellets = 1 }), 13.5)
end)

test("shotgun pellets add up and are clamped to the config", function()
	eq(Damage.compute(Shotgun, { distance = 5, headshot = false, pellets = 4 }), 36)
	eq(Damage.compute(Shotgun, { distance = 5, headshot = false, pellets = 99 }), 72)
	eq(Damage.compute(Shotgun, { distance = 5, headshot = false, pellets = -3 }), 0)
	eq(Damage.compute(Shotgun, { distance = 5, headshot = false, pellets = 0 / 0 }), 0)
end)

test("melee: same pipeline, no ammo use, no falloff, no reload", function()
	local s = State.new(Bat, 0)
	eq((State.fire(s, 0)), true)
	eq(s.ammo, 0)
	local _, why = State.fire(s, 0.1)
	eq(why, "cooldown")
	eq((State.fire(s, 1)), true)
	eq(Damage.compute(Bat, { distance = Bat.range, headshot = false, pellets = 1 }), 30)
	eq(Damage.compute(Bat, { distance = 3, headshot = true, pellets = 1 }), 37.5)
	local close = claim({ config = Bat, targetPos = { x = 4, y = 0, z = 0 } })
	eq((Validator.validate(close)), true)
	local far = claim({ config = Bat, targetPos = { x = 30, y = 0, z = 0 } })
	eq((Validator.validate(far)), false)
end)

local Splash = require("../src/ReplicatedStorage/Shared/WeaponSplash")
local GL = ALL.GrenadeLauncher

test("splash: one entry per model (nearest part), never the shooter, nothing outside the radius", function()
	local shooter, a, b, c = { n = "shooter" }, { n = "a" }, { n = "b" }, { n = "c" }
	local plan = Splash.plan({
		{ model = a, distance = 6 },
		{ model = a, distance = 2 }, -- second part of the same model
		{ model = shooter, distance = 0 },
		{ model = b, distance = 11 },
		{ model = c, distance = 13 }, -- outside 12
		{ model = b, distance = 0 / 0 }, -- NaN ignored
	}, shooter, GL.splashRadius)
	eq(#plan, 2)
	eq(plan[1].model, a)
	eq(plan[1].distance, 2)
	eq(plan[2].model, b)
	eq(plan[2].distance, 11)
	eq(#Splash.plan({ { model = a, distance = 1 } }, shooter, 0), 0)
	eq(#Splash.plan({ { model = shooter, distance = 1 } }, shooter, 10), 0)
end)

test("splash: damage is full at the centre, half at the edge, zero outside", function()
	eq(Damage.splash(GL, 0), 90)
	eq(Damage.splash(GL, 12), 45)
	eq(Damage.splash(GL, 6), 67.5)
	eq(Damage.splash(GL, 12.1), 0)
	eq(Damage.splash(GL, -1), 0)
	eq(Damage.splash(GL, 0 / 0), 0)
	eq(Damage.splash(Pistol, 0), 0) -- no splashRadius
end)

test("reload moves min(missing, carried) and reports exactly that for consume", function()
	local s = State.new(Pistol, 0)
	for i = 1, Pistol.magSize do
		State.fire(s, i)
	end
	eq((State.startReload(s, 100, 5)), true)
	local ok, _, moved = State.finishReload(s, 100 + Pistol.reloadTime, 5)
	eq(ok, true)
	eq(moved, 5) -- carried < missing: only 5 rounds move
	eq(s.ammo, 5)
	eq(s.reserve, 0)
	-- plenty carried: moves exactly the missing rounds
	local s2 = State.new(Pistol, 0)
	State.fire(s2, 0)
	State.fire(s2, 1)
	State.startReload(s2, 10, 100)
	local _, _, moved2 = State.finishReload(s2, 10 + Pistol.reloadTime, 100)
	eq(moved2, 2)
	eq(s2.reserve, 98)
end)

test("no carried ammo: startReload refuses with no_reserve (reserve param wins over the mirror)", function()
	local s = State.new(Pistol, 99)
	State.fire(s, 0)
	local ok, why = State.startReload(s, 5, 0)
	eq(ok, false)
	eq(why, "no_reserve")
	eq(s.reloading, false)
end)

test("respawn rule: weapon state is kept, so loaded + carried never rises on death", function()
	-- Model of WeaponService: state survives CharacterAdded, carried stacks are kept (loot kept on death).
	local carried = 7
	local s = State.new(Pistol, 0)
	for i = 1, 4 do
		State.fire(s, i)
	end
	local before = s.ammo + carried
	-- "respawn": nothing is reset. A reload afterwards only moves rounds between the two pools.
	State.startReload(s, 50, carried)
	local _, _, moved = State.finishReload(s, 50 + Pistol.reloadTime, carried)
	carried -= moved
	eq(s.ammo + carried, before)
	eq(s.ammo + carried <= Pistol.magSize + 7, true)
end)

test("ammo ids: guns map to their stack id, melee to none", function()
	eq(Types.forClass(Pistol.class), "PistolAmmo")
	eq(Types.forClass(Bat.class), "None")
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then
	error("tests failed")
end
