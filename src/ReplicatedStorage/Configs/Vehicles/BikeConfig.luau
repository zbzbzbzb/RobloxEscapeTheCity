--!strict
-- Bike data only (no behaviour). Validated by Shared/BikeMath.validate. Speeds in studs/s, hp in health points.
-- DEFAULT_CAR is the reference the bikes are balanced against (no car system exists yet; the cars task should reuse these numbers
-- or replace them). A Motorbike must be faster and more fragile than it.
local BikeConfig = {
	DEFAULT_CAR = { maxSpeed = 70, hp = 400 },

	-- Server rules shared by every bike.
	PROMPT_DISTANCE = 10, -- ProximityPrompt MaxActivationDistance
	ENTER_MAX_DISTANCE = 16, -- server re-checks the distance on trigger
	RAM_COOLDOWN = 1.2, -- seconds between rams of the SAME monster by the same bike
	RAM_SELF_DAMAGE = 0.05, -- fraction of ram damage dealt that the bike takes back
	CRASH_MIN_DROP = 28, -- studs/s lost in one tick that counts as a crash
	CRASH_RIDER_DAMAGE = 0.5, -- rider damage per stud/s of speed lost beyond the threshold
	CRASH_BIKE_DAMAGE = 1.5, -- bike hp per stud/s lost beyond the threshold
	EJECT_SPEED = 30, -- upward/forward speed given to an ejected rider
	FLIP_DOT = 0.25, -- up.Y below this = flipped
	FLIP_SECONDS = 3,
	RESPAWN_SECONDS = 20, -- after a bike is destroyed
	ABANDON_SECONDS = 90, -- empty and away from its spawn this long: returns to the spawn
	TICK = 1 / 30,

	Bicycle = {
		id = "Bicycle",
		displayName = "Bicycle",
		seats = 1,
		maxSpeed = 38,
		hp = 60,
		acceleration = 40, -- studs/s^2 the motor target changes by
		maxSteerAngle = 32, -- degrees at standstill
		minSteerAngle = 8, -- degrees at max speed
		wheelRadius = 1.4,
		wheelWidth = 0.3,
		wheelBase = 5.2,
		motorTorque = 6000,
		bodyColor = { 60, 120, 200 },
	},
	Motorbike = {
		id = "Motorbike",
		displayName = "Motorbike",
		seats = 2,
		maxSpeed = 95,
		hp = 150,
		acceleration = 70,
		maxSteerAngle = 26,
		minSteerAngle = 5,
		wheelRadius = 1.7,
		wheelWidth = 0.6,
		wheelBase = 6.4,
		motorTorque = 22000,
		bodyColor = { 190, 40, 40 },
	},

	-- World spawns: kind, zone (position = ring middle on the +Z side, clear of the +X gate road), offset from the zone mid-line.
	SPAWNS = {
		{ kind = "Bicycle", zone = "Downtown", x = -40, z = 40 },
		{ kind = "Bicycle", zone = "Suburbs", x = 0, z = 0 },
		{ kind = "Motorbike", zone = "Industrial", x = 0, z = 0 },
		{ kind = "Motorbike", zone = "Wastes", x = 0, z = 0 },
	},
}

return BikeConfig
