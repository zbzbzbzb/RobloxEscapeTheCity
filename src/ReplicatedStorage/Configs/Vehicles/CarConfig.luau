--!strict
-- Car and armoured-truck data only (no behaviour). Validated by Shared/CarMath.validate. Speeds in studs/s, hp in health points.
-- Car is the reference the bikes are balanced against (BikeConfig.DEFAULT_CAR points here).
local CarConfig = {
	-- Server rules shared by every car/truck.
	ENTER_MAX_DISTANCE = 16,
	PROMPT_DISTANCE = 10,
	RAM_COOLDOWN = 1.2, -- seconds between rams of the SAME monster by the same vehicle
	RAM_SELF_DAMAGE = 0.05, -- fraction of ram damage dealt that the vehicle takes back (before the kind's reduction)
	MONSTER_DAMAGE_FACTOR = 0.6, -- vehicle takes this fraction of a monster's attack damage while a player is seated
	OCCUPANT_DAMAGE_FACTOR = 0, -- fraction of a monster attack that still hurts the seated player (0 = the vehicle takes it all)
	EXPLODE_RADIUS = 28, -- studs
	EXPLODE_DAMAGE = 120, -- at the centre; falls off linearly to EXPLODE_EDGE_FRACTION * damage at the edge, 0 outside
	EXPLODE_EDGE_FRACTION = 0.25,
	EJECT_SPEED = 30,
	FLIP_DOT = 0.25,
	FLIP_SECONDS = 3,
	RESPAWN_SECONDS = 30, -- after a vehicle is destroyed
	ABANDON_SECONDS = 120,
	TICK = 1 / 30,
	WINDOW_SHOOT_COOLDOWN = 0.4, -- passengers fire from windows at most this often

	Car = {
		id = "Car",
		displayName = "Car",
		seats = 4, -- seat 1 = driver, seats 2-4 = passengers
		maxSpeed = 70,
		hp = 400,
		acceleration = 45,
		maxSteerAngle = 30,
		minSteerAngle = 6,
		wheelRadius = 1.6,
		wheelWidth = 1.2,
		wheelBase = 9,
		motorTorque = 40000,
		ramMultiplier = 1, -- no ram bonus
		ramSelfReduction = 0,
		fuel = { enabled = true, tankSize = 100, burnPerSecond = 1.5 }, -- ~67 s at full throttle
		bodyColor = { 200, 200, 210 },
	},
	ArmouredTruck = {
		id = "ArmouredTruck",
		displayName = "Armoured Truck",
		seats = 4,
		maxSpeed = 48,
		hp = 1400,
		acceleration = 24,
		maxSteerAngle = 24,
		minSteerAngle = 4,
		wheelRadius = 2.2,
		wheelWidth = 1.8,
		wheelBase = 13,
		motorTorque = 90000,
		ramMultiplier = 2.5,
		ramSelfReduction = 0.8, -- takes 80% less self-damage from its own rams
		fuel = { enabled = true, tankSize = 160, burnPerSecond = 3 }, -- ~53 s at full throttle
		bodyColor = { 70, 85, 60 },
	},

	-- World spawns: kind, zone, offset from the zone mid-line (same convention as BikeConfig.SPAWNS).
	SPAWNS = {
		{ kind = "Car", zone = "Suburbs", x = 40, z = 0 },
		{ kind = "Car", zone = "Industrial", x = -40, z = 0 },
		{ kind = "ArmouredTruck", zone = "Industrial", x = 40, z = 20 },
		{ kind = "ArmouredTruck", zone = "Wastes", x = 40, z = 0 },
	},
}

return CarConfig
