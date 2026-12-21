--!strict
-- Pure car/truck rules: validation, motor/steer targets, fuel, seats, damage, ramming, explosions. No Roblox APIs.
local CarConfig = require("../Configs/Vehicles/CarConfig")
local Balance = require("../Configs/Monsters/CombatBalanceConfig")

local CarMath = {}

local KINDS = { "Car", "ArmouredTruck" }

local function num(v: any): boolean
	return type(v) == "number" and v == v and v > -math.huge and v < math.huge
end

local function clamp(v: number, lo: number, hi: number): number
	return math.max(lo, math.min(hi, v))
end

-- Returns a list of problems (empty = valid).
function CarMath.validate(config: any): { string }
	local errs: { string } = {}
	if type(config) ~= "table" then
		return { "config is not a table" }
	end
	if type(config.id) ~= "string" or config.id == "" then
		table.insert(errs, "id must be a non-empty string")
	end
	if config.seats ~= 4 then
		table.insert(errs, "seats must be 4")
	end
	for _, key in { "maxSpeed", "hp", "acceleration", "maxSteerAngle", "minSteerAngle", "wheelRadius", "wheelWidth", "wheelBase", "motorTorque" } do
		if not num(config[key]) or config[key] <= 0 then
			table.insert(errs, key .. " must be a positive number")
		end
	end
	if num(config.minSteerAngle) and num(config.maxSteerAngle) then
		if config.minSteerAngle > config.maxSteerAngle then
			table.insert(errs, "minSteerAngle must not exceed maxSteerAngle")
		end
		if config.maxSteerAngle > 60 then
			table.insert(errs, "maxSteerAngle over 60 degrees")
		end
	end
	if not num(config.ramMultiplier) or config.ramMultiplier < 1 then
		table.insert(errs, "ramMultiplier must be a number >= 1")
	end
	if not num(config.ramSelfReduction) or config.ramSelfReduction < 0 or config.ramSelfReduction >= 1 then
		table.insert(errs, "ramSelfReduction must be in [0, 1)")
	end
	local fuel = config.fuel
	if type(fuel) ~= "table" then
		table.insert(errs, "fuel must be a table")
	else
		if type(fuel.enabled) ~= "boolean" then
			table.insert(errs, "fuel.enabled must be a boolean")
		end
		if not num(fuel.tankSize) or fuel.tankSize <= 0 then
			table.insert(errs, "fuel.tankSize must be a positive number")
		end
		if not num(fuel.burnPerSecond) or fuel.burnPerSecond <= 0 then
			table.insert(errs, "fuel.burnPerSecond must be a positive number")
		end
	end
	if config.id == "Car" and config.ramMultiplier ~= 1 then
		table.insert(errs, "Car has no ram bonus (ramMultiplier must be 1)")
	end
	if config.id == "ArmouredTruck" then
		local car: any = CarConfig.Car
		if not (num(config.maxSpeed) and config.maxSpeed < car.maxSpeed) then
			table.insert(errs, "ArmouredTruck must be slower than the Car")
		end
		if not (num(config.hp) and config.hp > car.hp) then
			table.insert(errs, "ArmouredTruck must have more hp than the Car")
		end
		if not (num(config.ramMultiplier) and config.ramMultiplier > 1) then
			table.insert(errs, "ArmouredTruck ramMultiplier must exceed 1")
		end
		if not (num(config.ramSelfReduction) and config.ramSelfReduction > 0) then
			table.insert(errs, "ArmouredTruck must reduce ram self-damage")
		end
	end
	return errs
end

function CarMath.validateAll(): { string }
	local out: { string } = {}
	for _, kind in KINDS do
		for _, e in CarMath.validate((CarConfig :: any)[kind]) do
			table.insert(out, kind .. ": " .. e)
		end
	end
	return out
end

-- ===== Fuel =====
local function fuelOn(config: any): boolean
	return type(config) == "table" and type(config.fuel) == "table" and config.fuel.enabled == true
end

function CarMath.fuelEnabled(config: any): boolean
	return fuelOn(config)
end

function CarMath.fullTank(config: any): number
	return config.fuel.tankSize
end

-- Fuel left after `dt` seconds at `throttle` (-1..1; burn scales with |throttle|, idle burns nothing).
-- Returns the new fuel and the throttle the vehicle may actually use: with an empty tank that is 0.
-- With fuel disabled nothing burns and the throttle is never cut.
function CarMath.burnFuel(fuel: number, throttle: number, config: any, dt: number): (number, number)
	local t = if num(throttle) then clamp(throttle, -1, 1) else 0
	if not fuelOn(config) then
		return fuel, t
	end
	local f = if num(fuel) then math.max(0, fuel) else 0
	if f <= 0 then
		return 0, 0
	end
	local nf = math.max(0, f - math.abs(t) * config.fuel.burnPerSecond * (if num(dt) and dt > 0 then dt else 0))
	return nf, t
end

-- ===== Driving =====
-- Move the motor's target speed toward throttle * maxSpeed (reverse capped at 30%). Empty tank (fuel enabled) = no throttle.
-- `fuel` may be nil when the caller does not track it.
function CarMath.targetSpeed(current: number, throttle: number, config: any, dt: number, fuel: number?): number
	local t = if num(throttle) then clamp(throttle, -1, 1) else 0
	if fuelOn(config) and fuel ~= nil and not (num(fuel) and (fuel :: number) > 0) then
		t = 0
	end
	local goal = if t >= 0 then t * config.maxSpeed else t * config.maxSpeed * 0.3
	local step = config.acceleration * dt
	if t == 0 then
		step = step * 1.5
	end
	return clamp(goal, current - step, current + step)
end

-- Steering angle in degrees: full lock at standstill, shrinking linearly to minSteerAngle at maxSpeed.
function CarMath.steerAngle(steer: number, speed: number, config: any): number
	local s = if num(steer) then clamp(steer, -1, 1) else 0
	local frac = clamp(math.abs(num(speed) and speed or 0) / config.maxSpeed, 0, 1)
	return s * (config.maxSteerAngle + (config.minSteerAngle - config.maxSteerAngle) * frac)
end

CarMath.FORWARD_SIGN = -1
function CarMath.motorAngularVelocity(speed: number, config: any): number
	return CarMath.FORWARD_SIGN * speed / config.wheelRadius
end

-- ===== Seats =====
-- Seat names for N seats: index 1 = "Driver", then "Passenger1".."PassengerN-1".
function CarMath.seatNames(config: any): { string }
	local out = { "Driver" }
	for i = 1, config.seats - 1 do
		table.insert(out, "Passenger" .. i)
	end
	return out
end

-- taken: map seatName -> true. Returns the first free seat (Driver first) or nil when full.
function CarMath.freeSeat(config: any, taken: { [string]: boolean }): string?
	for _, name in CarMath.seatNames(config) do
		if not taken[name] then
			return name
		end
	end
	return nil
end

-- Passengers may shoot from the windows; the driver may not.
function CarMath.canShootFromSeat(seatName: string): boolean
	return type(seatName) == "string" and string.sub(seatName, 1, 9) == "Passenger"
end

-- Seat parts are named "<seatName>Seat" (e.g. "Passenger2Seat", "DriverSeat").
function CarMath.seatNameFromPart(partName: string): string
	if type(partName) == "string" and string.sub(partName, -4) == "Seat" then
		return string.sub(partName, 1, -5)
	end
	return tostring(partName)
end

function CarMath.canShootFromPart(partName: string): boolean
	return CarMath.canShootFromSeat(CarMath.seatNameFromPart(partName))
end

function CarMath.canEnter(distance: number): boolean
	return num(distance) and distance <= CarConfig.ENTER_MAX_DISTANCE
end

-- ===== Damage =====
-- Returns the new hp (never below 0) and whether the vehicle is destroyed.
function CarMath.applyDamage(hp: number, amount: number): (number, boolean)
	if not num(amount) or amount <= 0 then
		return hp, hp <= 0
	end
	local n = math.max(0, hp - amount)
	return n, n <= 0
end

-- Damage a monster attack does to the vehicle it is attacking (a seated player's vehicle).
function CarMath.monsterDamage(attackDamage: number): number
	if not num(attackDamage) or attackDamage <= 0 then
		return 0
	end
	return attackDamage * CarConfig.MONSTER_DAMAGE_FACTOR
end

-- Damage the seated player still takes from a monster attack that hit their vehicle.
function CarMath.occupantDamage(attackDamage: number): number
	if not num(attackDamage) or attackDamage <= 0 then
		return 0
	end
	return attackDamage * CarConfig.OCCUPANT_DAMAGE_FACTOR
end

-- Raw ram damage to a monster: shared RAM_* balance (speed * RAM_DAMAGE_PER_SPEED, 0 below RAM_MIN_SPEED) * ramMultiplier.
function CarMath.ramDamage(speed: number, config: any): number
	if not num(speed) or speed < Balance.RAM_MIN_SPEED then
		return 0
	end
	return speed * Balance.RAM_DAMAGE_PER_SPEED * config.ramMultiplier
end

-- Damage the vehicle takes back for having dealt `dealt` ram damage.
function CarMath.ramSelfDamage(dealt: number, config: any): number
	if not num(dealt) or dealt <= 0 then
		return 0
	end
	return dealt * CarConfig.RAM_SELF_DAMAGE * (1 - config.ramSelfReduction)
end

function CarMath.ramReady(lastRamAt: number?, now: number): boolean
	return lastRamAt == nil or now - lastRamAt >= CarConfig.RAM_COOLDOWN - 1e-9
end

-- Explosion damage at `distance` studs from the centre: full at 0, EXPLODE_EDGE_FRACTION of it at the radius, 0 beyond.
function CarMath.explosionDamage(distance: number): number
	if not num(distance) or distance < 0 or distance > CarConfig.EXPLODE_RADIUS then
		return 0
	end
	local frac = 1 - (1 - CarConfig.EXPLODE_EDGE_FRACTION) * (distance / CarConfig.EXPLODE_RADIUS)
	return CarConfig.EXPLODE_DAMAGE * frac
end

function CarMath.isFlipped(upY: number): boolean
	return upY < CarConfig.FLIP_DOT
end

return CarMath
