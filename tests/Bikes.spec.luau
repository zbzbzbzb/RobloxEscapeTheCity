--!nocheck
-- Pure bike rules (Shared/BikeMath + Configs/Vehicles/BikeConfig).
local B = require("../src/ReplicatedStorage/Shared/BikeMath")
local Cfg = require("../src/ReplicatedStorage/Configs/Vehicles/BikeConfig")
local Balance = require("../src/ReplicatedStorage/Configs/Monsters/CombatBalanceConfig")
local MD = require("../src/ReplicatedStorage/Shared/MonsterDamage")

local passed, failed = 0, 0
local function test(name, fn)
	local ok, err = pcall(fn)
	if ok then passed += 1 print("PASS " .. name) else failed += 1 print("FAIL " .. name .. ": " .. tostring(err)) end
end
local function check(c, msg) if not c then error(msg, 2) end end
local function eq(a, b) if a ~= b then error(("expected %s, got %s"):format(tostring(b), tostring(a)), 2) end end
local function copy(t) local o = {} for k, v in t do o[k] = v end return o end

local BI, MO = Cfg.Bicycle, Cfg.Motorbike

test("Bicycle has 1 seat, Motorbike has 2", function() eq(BI.seats, 1) eq(MO.seats, 2) end)

test("Motorbike is faster and more fragile than the default car", function()
	check(MO.maxSpeed > Cfg.DEFAULT_CAR.maxSpeed, "speed")
	check(MO.hp < Cfg.DEFAULT_CAR.hp, "hp")
	check(BI.hp < MO.hp, "bicycle even more fragile")
end)

test("validateAll: both shipped configs have no errors", function()
	local e = B.validateAll()
	eq(#e, 0)
end)

test("validate rejects bad seats, hp, steer range and non-tables", function()
	local c = copy(MO) c.seats = 3 check(#B.validate(c) > 0, "seats")
	c = copy(MO) c.hp = 0 check(#B.validate(c) > 0, "hp")
	c = copy(MO) c.minSteerAngle = 50 c.maxSteerAngle = 10 check(#B.validate(c) > 0, "steer")
	c = copy(MO) c.maxSpeed = 0 / 0 check(#B.validate(c) > 0, "nan")
	check(#B.validate(nil) > 0, "nil")
end)

test("validate flags a Motorbike that is slower or tougher than the car", function()
	local c = copy(MO) c.maxSpeed = 50 check(#B.validate(c, Cfg.DEFAULT_CAR) > 0, "slow")
	c = copy(MO) c.hp = 999 check(#B.validate(c, Cfg.DEFAULT_CAR) > 0, "tough")
end)

test("targetSpeed accelerates gradually, caps at maxSpeed, reverse is slower", function()
	local s = B.targetSpeed(0, 1, MO, 0.1)
	check(s > 0 and s < MO.maxSpeed, "step")
	eq(B.targetSpeed(MO.maxSpeed, 1, MO, 1), MO.maxSpeed)
	local r = B.targetSpeed(0, -1, MO, 100)
	check(r < 0 and -r < MO.maxSpeed * 0.5, "reverse")
	eq(B.targetSpeed(10, 0 / 0, MO, 0.0), 10)
end)

test("targetSpeed coasts to 0 with no throttle", function()
	local s = 40
	for _ = 1, 100 do s = B.targetSpeed(s, 0, MO, 0.1) end
	eq(s, 0)
end)

test("steerAngle: full lock at standstill, less at speed, clamped, signed", function()
	eq(B.steerAngle(1, 0, MO), MO.maxSteerAngle)
	eq(B.steerAngle(-1, 0, MO), -MO.maxSteerAngle)
	eq(B.steerAngle(1, MO.maxSteerAngle * 1000, MO), MO.minSteerAngle)
	check(B.steerAngle(1, MO.maxSpeed / 2, MO) < MO.maxSteerAngle, "shrinks")
	eq(B.steerAngle(5, 0, MO), MO.maxSteerAngle)
end)

test("motorAngularVelocity scales with speed, inverse to wheel radius, forward sign", function()
	eq(B.motorAngularVelocity(0, MO), 0)
	check(B.motorAngularVelocity(20, MO) * B.FORWARD_SIGN > 0, "sign")
	check(math.abs(B.motorAngularVelocity(20, BI)) > math.abs(B.motorAngularVelocity(20, MO)), "smaller wheel spins faster")
end)

test("crash: only a big one-tick speed drop, damage grows with the drop", function()
	local c1 = B.crash(50, 45)
	eq(c1, false)
	local c2, r2, b2 = B.crash(60, 20)
	eq(c2, true) check(r2 > 0 and b2 > 0, "damage")
	local _, r3, b3 = B.crash(90, 10)
	check(r3 > r2 and b3 > b2, "bigger drop hurts more")
	eq(B.crash(0 / 0, 1), false)
end)

test("ramReady: first hit ok, blocked inside the cooldown, ok after", function()
	eq(B.ramReady(nil, 5), true)
	eq(B.ramReady(10, 10 + Cfg.RAM_COOLDOWN - 0.1), false)
	eq(B.ramReady(10, 10 + Cfg.RAM_COOLDOWN), true)
end)

test("ram uses the shared RAM_* balance: slow bike = 0, fast bike hits", function()
	eq(MD.ramRaw(Balance.RAM_MIN_SPEED - 1), 0)
	check(MD.ramRaw(MO.maxSpeed) > 0, "motorbike rams")
	check(MD.ramRaw(MO.maxSpeed) > MD.ramRaw(BI.maxSpeed), "motorbike rams harder")
end)

test("ramSelfDamage and applyDamage: hp never below 0, destroyed at 0", function()
	check(B.ramSelfDamage(100) > 0 and B.ramSelfDamage(0) == 0 and B.ramSelfDamage(-5) == 0, "self")
	local hp, dead = B.applyDamage(50, 20) eq(hp, 30) eq(dead, false)
	hp, dead = B.applyDamage(10, 999) eq(hp, 0) eq(dead, true)
	hp = B.applyDamage(10, -5) eq(hp, 10)
end)

test("freeSeat: driver first, passenger only on the Motorbike, full = nil", function()
	eq(B.freeSeat(MO, false, false), "Driver")
	eq(B.freeSeat(MO, true, false), "Passenger")
	eq(B.freeSeat(MO, true, true), nil)
	eq(B.freeSeat(BI, true, false), nil)
	eq(#B.seatNames(BI), 1) eq(#B.seatNames(MO), 2)
end)

test("canEnter distance, isFlipped, exit sides differ", function()
	eq(B.canEnter(Cfg.ENTER_MAX_DISTANCE), true)
	eq(B.canEnter(Cfg.ENTER_MAX_DISTANCE + 1), false)
	eq(B.canEnter(0 / 0), false)
	eq(B.isFlipped(1), false) eq(B.isFlipped(-0.5), true)
	check(B.exitOffset("Driver").x ~= B.exitOffset("Passenger").x, "sides")
end)

test("spawns reference real kinds", function()
	for _, s in Cfg.SPAWNS do check(Cfg[s.kind] ~= nil, s.kind) end
end)

print(passed .. " passed, " .. failed .. " failed")
if failed > 0 then error("failures") end
