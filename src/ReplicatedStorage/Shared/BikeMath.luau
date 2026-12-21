--!strict
-- Pure bike rules: config validation, motor/steer targets, crash and ram maths. No Instances.
local BikeConfig = require("../Configs/Vehicles/BikeConfig")

local BikeMath = {}

local function num(v: any): boolean
	return type(v) == "number" and v == v and v > -math.huge and v < math.huge
end

-- Returns a list of problems (empty = valid).
function BikeMath.validate(config: any, car: any?): { string }
	local errs: { string } = {}
	if type(config) ~= "table" then
		return { "config is not a table" }
	end
	if type(config.id) ~= "string" or config.id == "" then
		table.insert(errs, "id must be a non-empty string")
	end
	if config.seats ~= 1 and config.seats ~= 2 then
		table.insert(errs, "seats must be 1 or 2")
	end
	for _, key in { "maxSpeed", "hp", "acceleration", "maxSteerAngle", "minSteerAngle", "wheelRadius", "wheelWidth", "wheelBase", "motorTorque" } do
		if not num(config[key]) or config[key] <= 0 then
			table.insert(errs, key .. " must be a positive number")
		end
	end
	if num(config.minSteerAngle) and num(config.maxSteerAngle) and config.minSteerAngle > config.maxSteerAngle then
		table.insert(errs, "minSteerAngle must not exceed maxSteerAngle")
	end
	if num(config.maxSteerAngle) and config.maxSteerAngle > 60 then
		table.insert(errs, "maxSteerAngle over 60 degrees")
	end
	if car ~= nil and config.id == "Motorbike" then
		if not (num(config.maxSpeed) and config.maxSpeed > (car :: any).maxSpeed) then
			table.insert(errs, "Motorbike must be faster than the default car")
		end
		if not (num(config.hp) and config.hp < (car :: any).hp) then
			table.insert(errs, "Motorbike must have less hp than the default car")
		end
	end
	return errs
end

-- Validates every bike kind in BikeConfig; returns all problems prefixed with the kind.
function BikeMath.validateAll(): { string }
	local out: { string } = {}
	for _, kind in { "Bicycle", "Motorbike" } do
		for _, e in BikeMath.validate((BikeConfig :: any)[kind], BikeConfig.DEFAULT_CAR) do
			table.insert(out, kind .. ": " .. e)
		end
	end
	return out
end

local function clamp(v: number, lo: number, hi: number): number
	return math.max(lo, math.min(hi, v))
end

-- Move the motor's target speed toward throttle * maxSpeed (throttle -1..1; reverse is capped at 30% of max).
function BikeMath.targetSpeed(current: number, throttle: number, config: any, dt: number): number
	local t = if num(throttle) then clamp(throttle, -1, 1) else 0
	local goal = if t >= 0 then t * config.maxSpeed else t * config.maxSpeed * 0.3
	local step = config.acceleration * dt
	if t == 0 then
		step = step * 1.5 -- coast down a bit faster than accelerating
	end
	return clamp(goal, current - step, current + step)
end

-- Steering angle in degrees: full lock at standstill, shrinking linearly to minSteerAngle at maxSpeed.
function BikeMath.steerAngle(steer: number, speed: number, config: any): number
	local s = if num(steer) then clamp(steer, -1, 1) else 0
	local frac = clamp(math.abs(speed) / config.maxSpeed, 0, 1)
	local lock = config.maxSteerAngle + (config.minSteerAngle - config.maxSteerAngle) * frac
	return s * lock
end

-- Motor AngularVelocity (rad/s) for a forward ground speed. FORWARD_SIGN is -1 for a bike facing -Z with the axle on +X.
BikeMath.FORWARD_SIGN = -1
function BikeMath.motorAngularVelocity(speed: number, config: any): number
	return BikeMath.FORWARD_SIGN * speed / config.wheelRadius
end

-- Crash when the speed dropped by at least CRASH_MIN_DROP in one tick. Returns crashed, riderDamage, bikeDamage.
function BikeMath.crash(prevSpeed: number, speed: number): (boolean, number, number)
	if not num(prevSpeed) or not num(speed) then
		return false, 0, 0
	end
	local drop = prevSpeed - speed
	if drop < BikeConfig.CRASH_MIN_DROP then
		return false, 0, 0
	end
	local extra = drop - BikeConfig.CRASH_MIN_DROP
	return true, math.floor(10 + extra * BikeConfig.CRASH_RIDER_DAMAGE), math.floor(10 + extra * BikeConfig.CRASH_BIKE_DAMAGE)
end

-- Ram cooldown per target: true if `now` is far enough past the last ram (nil = never rammed).
function BikeMath.ramReady(lastRamAt: number?, now: number): boolean
	return lastRamAt == nil or now - lastRamAt >= BikeConfig.RAM_COOLDOWN - 1e-9
end

function BikeMath.ramSelfDamage(dealt: number): number
	if not num(dealt) or dealt <= 0 then
		return 0
	end
	return dealt * BikeConfig.RAM_SELF_DAMAGE
end

-- Applies damage to a bike hp value; returns the new hp (never below 0) and whether it was destroyed.
function BikeMath.applyDamage(hp: number, amount: number): (number, boolean)
	if not num(amount) or amount <= 0 then
		return hp, hp <= 0
	end
	local n = math.max(0, hp - amount)
	return n, n <= 0
end

function BikeMath.isFlipped(upY: number): boolean
	return upY < BikeConfig.FLIP_DOT
end

-- Which seat a new rider takes: "Driver" first, then "Passenger" (only if the bike has 2 seats). nil = full.
function BikeMath.freeSeat(config: any, driverTaken: boolean, passengerTaken: boolean): string?
	if not driverTaken then
		return "Driver"
	end
	if config.seats >= 2 and not passengerTaken then
		return "Passenger"
	end
	return nil
end

-- Which prompt a seat uses; passenger prompt only exists for 2-seat bikes.
function BikeMath.seatNames(config: any): { string }
	return if config.seats >= 2 then { "Driver", "Passenger" } else { "Driver" }
end

-- Distance check for ride/exit requests.
function BikeMath.canEnter(distance: number): boolean
	return num(distance) and distance <= BikeConfig.ENTER_MAX_DISTANCE
end

-- Exit position: beside the bike (left for the driver, right for the passenger), `side` = 1 or -1.
function BikeMath.exitOffset(seat: string): { x: number, y: number, z: number }
	return { x = if seat == "Driver" then -4 else 4, y = 2, z = 0 }
end

return BikeMath
