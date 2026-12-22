--!nocheck
-- Spec for reloading from carried ammo (the inventory stack is the only reserve). Pure modules only.
local State = require("../src/ReplicatedStorage/Shared/WeaponState")
local Pistol = require("../src/ReplicatedStorage/Configs/Weapons/PistolConfig")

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

local function shoot(s, shots)
	for i = 1, shots do
		State.fire(s, i)
	end
end

-- Mimics WeaponService: carried is the inventory count; the moved count is what consume is called with.
local function reload(s, carried, now)
	local ok, why = State.startReload(s, now, carried)
	if not ok then
		return carried, 0, why
	end
	local _, _, moved = State.finishReload(s, now + Pistol.reloadTime, carried)
	return carried - moved, moved, ""
end

test("reload takes only the rounds it needs from the carried count", function()
	local s = State.new(Pistol, 0)
	shoot(s, 3)
	local carried, moved = reload(s, 50, 100)
	eq(moved, 3)
	eq(carried, 47)
	eq(s.ammo, Pistol.magSize)
end)

test("reload with 0 carried fails with no_reserve and changes nothing", function()
	local s = State.new(Pistol, 0)
	shoot(s, 4)
	local before = s.ammo
	local carried, moved, why = reload(s, 0, 100)
	eq(why, "no_reserve")
	eq(moved, 0)
	eq(carried, 0)
	eq(s.ammo, before)
	eq(s.reloading, false)
end)

test("a partial stack only partly fills the magazine", function()
	local s = State.new(Pistol, 0)
	shoot(s, Pistol.magSize)
	eq(s.ammo, 0)
	local carried, moved = reload(s, 2, 100)
	eq(moved, 2)
	eq(carried, 0)
	eq(s.ammo, 2)
	local _, _, why = reload(s, carried, 200)
	eq(why, "no_reserve")
end)

test("ammo after respawn is never higher than before death", function()
	local s = State.new(Pistol, 0)
	shoot(s, 5)
	local carried = 9
	local before = s.ammo + carried
	-- respawn keeps state and the carried stack; later reloads only move rounds between the pools
	for round = 1, 3 do
		carried = reload(s, carried, round * 100)
		eq(s.ammo + carried <= before, true)
		eq(s.ammo <= Pistol.magSize, true)
	end
	eq(s.ammo + carried, before)
end)

test("a new gun starts with a full magazine, so scarce-ammo guns (Railgun) can fire with 0 carried", function()
	local Railgun = require("../src/ReplicatedStorage/Configs/Weapons/RailgunConfig")
	local s = State.new(Railgun, 0)
	eq(s.ammo, Railgun.magSize)
	local ok = State.fire(s, 100)
	eq(ok, true)
	-- no rounds are created: with nothing carried the next reload is refused
	local _, why = State.startReload(s, 200, 0)
	eq(why, "no_reserve")
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then
	error("tests failed")
end
