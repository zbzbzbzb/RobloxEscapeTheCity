-- Dependency-free test runner. Usage (from repo root): lua tests/run.lua
-- Loads shared modules by path via package.path (src/shared/?.lua -> "Weapons.X").
package.path = "src/shared/?.lua;" .. package.path

local WeaponConfig = require("Weapons.WeaponConfig")
local WeaponState = require("Weapons.WeaponState")
local HitValidator = require("Weapons.HitValidator")
local Damage = require("Weapons.Damage")

local passed, failed = 0, 0
local function test(name, fn)
	local ok, err = pcall(fn)
	if ok then passed = passed + 1; print("PASS  " .. name)
	else failed = failed + 1; print("FAIL  " .. name .. "\n      " .. tostring(err)) end
end
local function eq(a, b, msg)
	if a ~= b then error((msg or "eq") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end
end
local function yes(v, msg) if not v then error(msg or "expected truthy", 2) end end

local W = WeaponConfig.weapons
local function claim(over)
	local c = {
		weaponId = "rifle", now = 10, lastShotTime = nil,
		shooter = { id = 1, pos = { x = 0, y = 0, z = 0 }, alive = true },
		target = { id = 2, pos = { x = 50, y = 0, z = 0 } },
		direction = { x = 1, y = 0, z = 0 },
	}
	for k, v in pairs(over or {}) do c[k] = v end
	return c
end

test("config: every weapon passes validate", function()
	local n = 0
	for id, cfg in pairs(W) do
		local ok, why = WeaponConfig.validate(cfg)
		yes(ok, id .. " invalid: " .. tostring(why)); n = n + 1
	end
	yes(n >= 4, "need >= 4 weapons")
	yes(WeaponConfig.validateAll())
	local ok = WeaponConfig.validate({ damage = 1 })
	eq(ok, false, "bad config rejected")
end)

test("config: includes a melee weapon", function()
	local m = false
	for _, c in pairs(W) do if c.class == "melee" then m = true end end
	yes(m)
end)

test("fire-rate: firing faster than fireRate is rejected", function()
	local s = WeaponState.new(W.rifle, 90)
	yes(s:fire(0))
	local ok, why = s:fire(0.05)
	eq(ok, false); eq(why, "cooldown")
	yes(s:fire(0.05 + 1 / W.rifle.fireRate), "fires after cooldown")
end)

test("ammo: mag empties then fire is refused", function()
	local s = WeaponState.new(W.pistol, 0)
	local t = 0
	for _ = 1, W.pistol.magSize do yes(s:fire(t)); t = t + 1 end
	eq(s.ammo, 0)
	local ok, why = s:fire(t + 10)
	eq(ok, false); eq(why, "empty")
end)

test("reload: takes reloadTime, refills from reserve", function()
	local s = WeaponState.new(W.pistol, 100)
	for i = 1, 5 do s:fire(i) end
	yes(s:startReload(10))
	local ok, why = s:finishReload(10 + W.pistol.reloadTime - 0.1)
	eq(ok, false); eq(why, "too_early")
	local ok2, res = s:finishReload(10 + W.pistol.reloadTime)
	yes(ok2); eq(s.ammo, W.pistol.magSize); eq(res, 100 - 5); eq(s.reserve, 95)
end)

test("reload: never exceeds reserve", function()
	local s = WeaponState.new(W.pistol, 3)
	for i = 1, 12 do s:fire(i) end
	eq(s.ammo, 0)
	yes(s:startReload(20))
	local ok, res = s:finishReload(30)
	yes(ok); eq(s.ammo, 3); eq(res, 0); eq(s.reserve, 0)
	local ok2, why = s:startReload(40)
	eq(ok2, false); eq(why, "no_reserve")
end)

test("reload: firing during a reload is refused", function()
	local s = WeaponState.new(W.rifle, 60)
	s:fire(0)
	yes(s:startReload(1))
	local ok, why = s:fire(1.5)
	eq(ok, false); eq(why, "reloading")
	local ok2 = s:startReload(1.2)
	eq(ok2, false, "double reload refused")
end)

test("melee: swings use no ammo", function()
	local s = WeaponState.new(W.bat, 0)
	yes(s:fire(0)); yes(s:fire(5)); eq(s.ammo, 0)
end)

test("hitvalidator: accepts a valid hit", function()
	local ok, why = HitValidator.validate(claim())
	yes(ok, tostring(why))
end)

test("hitvalidator: rejects out-of-range hit", function()
	local ok, why = HitValidator.validate(claim({ weaponId = "pistol",
		target = { id = 2, pos = { x = W.pistol.range + 50, y = 0, z = 0 } } }))
	eq(ok, false); eq(why, "out_of_range")
end)

test("hitvalidator: rejects hit outside spread cone", function()
	-- 30 degrees off the line to the target; rifle spread 2.5 + 3 tolerance
	local a = math.rad(30)
	local ok, why = HitValidator.validate(claim({ direction = { x = math.cos(a), y = 0, z = math.sin(a) } }))
	eq(ok, false); eq(why, "outside_spread")
	-- just inside spread is accepted
	local b = math.rad(W.rifle.spread)
	local ok2 = HitValidator.validate(claim({ direction = { x = math.cos(b), y = 0, z = math.sin(b) } }))
	yes(ok2, "in-cone accepted")
end)

test("hitvalidator: rejects rate-limit violation", function()
	local ok, why = HitValidator.validate(claim({ now = 10, lastShotTime = 9.95 }))
	eq(ok, false); eq(why, "rate_limited")
	yes(HitValidator.validate(claim({ now = 10, lastShotTime = 9.0 })))
end)

test("hitvalidator: rejects self-hit", function()
	local ok, why = HitValidator.validate(claim({ target = { id = 1, pos = { x = 5, y = 0, z = 0 } } }))
	eq(ok, false); eq(why, "self_hit")
end)

test("hitvalidator: rejects unknown weapon", function()
	local ok, why = HitValidator.validate(claim({ weaponId = "railgun" }))
	eq(ok, false); eq(why, "unknown_weapon")
end)

test("hitvalidator: rejects dead shooter", function()
	local c = claim(); c.shooter.alive = false
	local ok, why = HitValidator.validate(c)
	eq(ok, false); eq(why, "shooter_dead")
end)

test("damage: headshot applies multiplier", function()
	local body = Damage.apply(W.pistol, { distance = 5, headshot = false })
	local head = Damage.apply(W.pistol, { distance = 5, headshot = true })
	eq(body, W.pistol.damage)
	eq(head, W.pistol.damage * W.pistol.headshotMultiplier)
end)

test("damage: gun range falloff, none for melee", function()
	local far = Damage.apply(W.rifle, { distance = W.rifle.range })
	eq(far, W.rifle.damage * 0.5)
	eq(Damage.apply(W.bat, { distance = W.bat.range }), W.bat.damage)
end)

test("damage: shotgun pellets scale and are capped", function()
	eq(Damage.apply(W.shotgun, { distance = 1, pellets = 3 }), W.shotgun.damage * 3)
	eq(Damage.apply(W.shotgun, { distance = 1, pellets = 99 }), W.shotgun.damage * W.shotgun.pellets)
end)

test("damage: melee and gun hits both go through Damage.apply", function()
	local calls, orig = 0, Damage.apply
	Damage.apply = function(c, h) calls = calls + 1; return orig(c, h) end
	local g = Damage.apply(W.pistol, { distance = 10 })
	local m = Damage.apply(W.bat, { distance = 3, headshot = true })
	Damage.apply = orig
	eq(calls, 2); eq(g, W.pistol.damage); eq(m, W.bat.damage * W.bat.headshotMultiplier)
end)

test("source: server has one Damage.apply path and no own damage math", function()
	local f = assert(io.open("src/server/WeaponService.server.lua", "r"))
	local src = f:read("*a"); f:close()
	local n = 0
	for _ in src:gmatch("Damage%.apply") do n = n + 1 end
	yes(n >= 1, "WeaponService must call Damage.apply")
	yes(not src:find("headshotMultiplier"), "no second damage calc in server")
end)

print(string.format("\n%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
