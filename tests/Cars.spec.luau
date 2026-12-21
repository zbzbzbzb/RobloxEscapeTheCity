--!nocheck
-- Pure car/truck rules (Shared/CarMath + Configs/Vehicles/CarConfig).
local M = require("../src/ReplicatedStorage/Shared/CarMath")
local Cfg = require("../src/ReplicatedStorage/Configs/Vehicles/CarConfig")
local Bikes = require("../src/ReplicatedStorage/Configs/Vehicles/BikeConfig")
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
local function fuelOff(c) local o = copy(c) o.fuel = copy(c.fuel) o.fuel.enabled = false return o end

local CAR, TRUCK = Cfg.Car, Cfg.ArmouredTruck

test("Car and truck both have 4 seats", function() eq(CAR.seats, 4) eq(TRUCK.seats, 4) end)

test("truck is slower, tougher, rams harder and takes less ram self-damage than the car", function()
	check(TRUCK.maxSpeed < CAR.maxSpeed, "slower")
	check(TRUCK.hp > CAR.hp, "hp")
	check(TRUCK.ramMultiplier > 1, "ram")
	eq(CAR.ramMultiplier, 1)
	check(TRUCK.ramSelfReduction > CAR.ramSelfReduction, "reduction")
end)

test("BikeConfig.DEFAULT_CAR is the real Car config", function() check(Bikes.DEFAULT_CAR == CAR, "same table") end)

test("validateAll: no errors for the shipped configs", function() eq(#M.validateAll(), 0) end)

test("validate rejects bad seats, hp, nan, ram, fuel and non-tables", function()
	local c = copy(CAR) c.seats = 2 check(#M.validate(c) > 0, "seats")
	c = copy(CAR) c.hp = 0 check(#M.validate(c) > 0, "hp")
	c = copy(CAR) c.maxSpeed = 0 / 0 check(#M.validate(c) > 0, "nan")
	c = copy(CAR) c.ramMultiplier = 2 check(#M.validate(c) > 0, "car ram bonus")
	c = copy(TRUCK) c.ramMultiplier = 1 check(#M.validate(c) > 0, "truck ram")
	c = copy(TRUCK) c.maxSpeed = 90 check(#M.validate(c) > 0, "truck fast")
	c = copy(TRUCK) c.hp = 10 check(#M.validate(c) > 0, "truck weak")
	c = copy(TRUCK) c.ramSelfReduction = 0 check(#M.validate(c) > 0, "truck reduction")
	c = copy(CAR) c.fuel = { enabled = true, tankSize = 0, burnPerSecond = 1 } check(#M.validate(c) > 0, "tank")
	c = copy(CAR) c.fuel = nil check(#M.validate(c) > 0, "no fuel table")
	check(#M.validate(nil) > 0, "nil")
end)

test("spawns reference real kinds", function()
	for _, s in Cfg.SPAWNS do check(Cfg[s.kind] ~= nil and type(s.zone) == "string", s.kind) end
end)

test("targetSpeed: gradual, capped, reverse slower, coasts to 0", function()
	local s = M.targetSpeed(0, 1, CAR, 0.1)
	check(s > 0 and s < CAR.maxSpeed, "step")
	eq(M.targetSpeed(CAR.maxSpeed, 1, CAR, 1), CAR.maxSpeed)
	local r = M.targetSpeed(0, -1, CAR, 100)
	check(r < 0 and -r < CAR.maxSpeed * 0.5, "reverse")
	eq(M.targetSpeed(10, 0 / 0, CAR, 0), 10)
	s = 40 for _ = 1, 100 do s = M.targetSpeed(s, 0, CAR, 0.1) end
	eq(s, 0)
end)

test("empty tank gives zero target speed (from rest and while rolling)", function()
	eq(M.targetSpeed(0, 1, CAR, 1, 0), 0)
	local s = M.targetSpeed(30, 1, CAR, 0.1, 0)
	check(s < 30, "decelerates")
	s = 30 for _ = 1, 100 do s = M.targetSpeed(s, 1, CAR, 0.1, 0) end
	eq(s, 0)
	check(M.targetSpeed(0, 1, CAR, 1, 5) > 0, "some fuel still drives")
end)

test("disabling fuel never stops the vehicle", function()
	local c = fuelOff(CAR)
	check(M.targetSpeed(0, 1, c, 1, 0) > 0, "zero fuel but disabled")
	local f, t = M.burnFuel(0, 1, c, 1)
	eq(f, 0) eq(t, 1)
	f, t = M.burnFuel(50, 1, c, 10)
	eq(f, 50) eq(t, 1) -- nothing burns
	check(#M.validate(c) == 0, "still valid")
end)

test("burnFuel: burns with |throttle|, idle burns nothing, empty cuts throttle, never negative", function()
	local f, t = M.burnFuel(100, 1, CAR, 2)
	eq(f, 100 - 2 * CAR.fuel.burnPerSecond) eq(t, 1)
	f = M.burnFuel(100, -0.5, CAR, 2)
	eq(f, 100 - 0.5 * 2 * CAR.fuel.burnPerSecond)
	eq((M.burnFuel(100, 0, CAR, 5)), 100)
	f, t = M.burnFuel(0.1, 1, CAR, 10)
	eq(f, 0) eq(t, 1) -- the last drop still drove this tick
	f, t = M.burnFuel(f, 1, CAR, 1)
	eq(f, 0) eq(t, 0)
	f, t = M.burnFuel(0 / 0, 1, CAR, 1)
	eq(f, 0) eq(t, 0)
	eq(M.fullTank(TRUCK), 160)
end)

test("steerAngle: full lock at rest, less at speed, clamped, signed", function()
	eq(M.steerAngle(1, 0, CAR), CAR.maxSteerAngle)
	eq(M.steerAngle(-1, 0, CAR), -CAR.maxSteerAngle)
	eq(M.steerAngle(1, 99999, CAR), CAR.minSteerAngle)
	check(M.steerAngle(1, CAR.maxSpeed / 2, CAR) < CAR.maxSteerAngle, "shrinks")
	eq(M.steerAngle(5, 0, CAR), CAR.maxSteerAngle)
end)

test("motorAngularVelocity scales with speed and inverse wheel radius", function()
	eq(M.motorAngularVelocity(0, CAR), 0)
	check(M.motorAngularVelocity(20, CAR) < 0, "forward sign")
	check(math.abs(M.motorAngularVelocity(20, TRUCK)) < math.abs(M.motorAngularVelocity(20, CAR)), "bigger wheels turn slower")
end)

test("freeSeat over 4 seats: driver first, then passengers, then full", function()
	local taken = {}
	eq(M.freeSeat(CAR, taken), "Driver") taken.Driver = true
	eq(M.freeSeat(CAR, taken), "Passenger1") taken.Passenger1 = true
	eq(M.freeSeat(CAR, taken), "Passenger2") taken.Passenger2 = true
	eq(M.freeSeat(CAR, taken), "Passenger3") taken.Passenger3 = true
	eq(M.freeSeat(CAR, taken), nil)
	taken.Passenger2 = nil
	eq(M.freeSeat(CAR, taken), "Passenger2")
	eq(#M.seatNames(TRUCK), 4)
end)

test("canShootFromSeat: passengers yes, driver no", function()
	eq(M.canShootFromSeat("Driver"), false)
	for _, n in M.seatNames(CAR) do if n ~= "Driver" then eq(M.canShootFromSeat(n), true) end end
	eq(M.canShootFromSeat(nil), false)
end)

test("applyDamage clamps at 0, flags destroyed, ignores bad amounts", function()
	local hp, dead = M.applyDamage(100, 30) eq(hp, 70) eq(dead, false)
	hp, dead = M.applyDamage(20, 500) eq(hp, 0) eq(dead, true)
	hp, dead = M.applyDamage(50, -10) eq(hp, 50) eq(dead, false)
	hp = M.applyDamage(50, 0 / 0) eq(hp, 50)
end)

test("monsterDamage scales the attack, never negative", function()
	eq(M.monsterDamage(10), 10 * Cfg.MONSTER_DAMAGE_FACTOR)
	eq(M.monsterDamage(-5), 0) eq(M.monsterDamage(0 / 0), 0)
	local hp, dead = M.applyDamage(CAR.hp, M.monsterDamage(40))
	check(hp < CAR.hp and not dead, "dented")
end)

test("ramDamage uses the shared RAM_* balance; truck deals more; below min speed = 0", function()
	eq(M.ramDamage(Balance.RAM_MIN_SPEED - 1, CAR), 0)
	eq(M.ramDamage(40, CAR), MD.ramRaw(40))
	eq(M.ramDamage(40, TRUCK), MD.ramRaw(40) * TRUCK.ramMultiplier)
	check(M.ramDamage(40, TRUCK) > M.ramDamage(40, CAR), "truck more")
	eq(M.ramDamage(0 / 0, CAR), 0)
end)

test("ramSelfDamage: truck takes far less than the car for the same hit", function()
	local dealtCar, dealtTruck = M.ramDamage(40, CAR), M.ramDamage(40, TRUCK)
	check(M.ramSelfDamage(dealtCar, CAR) > 0, "car pays")
	check(M.ramSelfDamage(dealtTruck, TRUCK) < M.ramSelfDamage(dealtCar, CAR), "truck pays less despite hitting harder")
	eq(M.ramSelfDamage(0, CAR), 0) eq(M.ramSelfDamage(-3, TRUCK), 0)
end)

test("ramReady: first ok, blocked in cooldown, ok after", function()
	eq(M.ramReady(nil, 0), true)
	eq(M.ramReady(10, 10.5), false)
	eq(M.ramReady(10, 10 + Cfg.RAM_COOLDOWN), true)
end)

test("explosionDamage: full at centre, falls off, edge fraction at radius, 0 outside/bad", function()
	eq(M.explosionDamage(0), Cfg.EXPLODE_DAMAGE)
	local mid = M.explosionDamage(Cfg.EXPLODE_RADIUS / 2)
	check(mid < Cfg.EXPLODE_DAMAGE and mid > M.explosionDamage(Cfg.EXPLODE_RADIUS), "monotonic")
	check(math.abs(M.explosionDamage(Cfg.EXPLODE_RADIUS) - Cfg.EXPLODE_DAMAGE * Cfg.EXPLODE_EDGE_FRACTION) < 1e-9, "edge")
	eq(M.explosionDamage(Cfg.EXPLODE_RADIUS + 0.01), 0)
	eq(M.explosionDamage(-1), 0) eq(M.explosionDamage(0 / 0), 0)
end)

test("window shooting: passenger seat parts may fire, the driver seat part may not", function()
	eq(M.seatNameFromPart("Passenger2Seat"), "Passenger2")
	eq(M.canShootFromPart("Passenger1Seat"), true)
	eq(M.canShootFromPart("Passenger3Seat"), true)
	eq(M.canShootFromPart("DriverSeat"), false)
	eq(M.canShootFromPart(5 :: any), false)
end)

test("canEnter distance and isFlipped", function()
	eq(M.canEnter(Cfg.ENTER_MAX_DISTANCE), true) eq(M.canEnter(Cfg.ENTER_MAX_DISTANCE + 1), false)
	eq(M.isFlipped(1), false) eq(M.isFlipped(-0.5), true)
end)

test("occupantDamage: config says how much of a monster hit still reaches the player", function()
	eq(M.occupantDamage(30), 30 * Cfg.OCCUPANT_DAMAGE_FACTOR)
	eq(M.occupantDamage(0), 0) eq(M.occupantDamage(-5), 0) eq(M.occupantDamage(0/0), 0)
	check(M.monsterDamage(30) > 0, "vehicle takes the hit")
end)

test("fuelEnabled reflects the config flag and rejects bad input", function()
	eq(M.fuelEnabled(CAR), CAR.fuel.enabled)
	eq(M.fuelEnabled(fuelOff(CAR)), false)
	eq(M.fuelEnabled({}), false)
	eq(M.fuelEnabled(nil), false)
end)

print(passed .. " passed, " .. failed .. " failed")
if failed > 0 then error("failures") end
