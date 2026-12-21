--!strict
-- Cars and armoured trucks. 4-wheel constraint chassis built in code (no toolbox kit):
--   Body (PrimaryPart) --HingeConstraint Motor--> RearLeft / RearRight wheels
--   Body --HingeConstraint Servo (axis Y)--> Knuckle (L/R) --HingeConstraint (free)--> FrontLeft / FrontRight wheels
-- Seats: DriverSeat (VehicleSeat, input only) + Passenger1..3 (Seat). Seat names come from CarMath.seatNames.
-- Network ownership: SetNetworkOwner(driver) when the driver seat fills, SetNetworkOwner(nil) when it empties (setNetworkOwner below).
-- Monsters: MonsterAiService calls our hit handler when its target is seated in a car; the vehicle takes the damage.
-- At 0 hp: eject everyone, real Explosion + CarMath.explosionDamage falloff to players and monsters, respawn later.
-- Pure rules live in Shared/CarMath (tested). Physics, ownership and HUD need Studio to verify, see README.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Remotes = require(ReplicatedStorage.Remotes)
local CarConfig = require(ReplicatedStorage.Configs.Vehicles.CarConfig)
local CarMath = require(ReplicatedStorage.Shared.CarMath)
local HealthService = require(script.Parent.HealthService)
local WeaponService = require(script.Parent.WeaponService)
local MonsterAiService = require(script.Parent.MonsterAiService)
local VehicleAccess = require(script.Parent.VehicleAccess)
local AtmosphereSounds = require(script.Parent.AtmosphereSounds)
local Rules = require(ReplicatedStorage.Shared.VehicleSpawnRules)
local RemoteGuard = require(script.Parent.RemoteGuard)
local GuardRules = require(ReplicatedStorage.Shared.RemoteGuardRules)

local CarService = {}

type Car = {
	model: Model,
	config: any,
	spawnCFrame: CFrame,
	body: BasePart,
	seats: { [string]: Seat }, -- seatName -> seat
	seatOrder: { string },
	motors: { HingeConstraint },
	steers: { HingeConstraint },
	hp: number,
	fuel: number,
	targetSpeed: number,
	lastRam: { [Model]: number },
	flippedFor: number,
	emptySince: number?,
	destroyed: boolean,
	conns: { RBXScriptConnection },
}

local cars: { [Model]: Car } = {}
local started = false
local VEHICLE_TAG = "Car"
local destroyedHandler: ((Model) -> ())? = nil

local function part(name: string, size: Vector3, color: Color3, parent: Instance): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.Color = color
	p.Material = Enum.Material.Metal
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function attach(parent: BasePart, name: string, offset: Vector3, orientation: Vector3?): Attachment
	local a = Instance.new("Attachment")
	a.Name = name
	a.Position = offset
	a.Orientation = orientation or Vector3.zero
	a.Parent = parent
	return a
end

local function wheel(name: string, cfg: any, parent: Instance): Part
	local w = part(name, Vector3.new(cfg.wheelWidth, cfg.wheelRadius * 2, cfg.wheelRadius * 2), Color3.fromRGB(25, 25, 25), parent)
	w.Shape = Enum.PartType.Cylinder -- axis is local X: the axle lies along X
	w.Material = Enum.Material.Rubber
	w.CustomPhysicalProperties = PhysicalProperties.new(0.7, 1.4, 0, 1, 1)
	return w
end

local function weld(a: BasePart, b: BasePart)
	local w = Instance.new("WeldConstraint")
	w.Part0 = a
	w.Part1 = b
	w.Parent = b
end

-- Car faces -Z. Body centre sits at axle height.
local function buildChassis(kind: string, cf: CFrame): Car
	local cfg = (CarConfig :: any)[kind]
	local r, base = cfg.wheelRadius, cfg.wheelBase
	local track = base * 0.5
	local halfTrack = track / 2 + cfg.wheelWidth / 2
	local c = cfg.bodyColor
	local model = Instance.new("Model")
	model.Name = kind

	local body = part("Body", Vector3.new(track, r * 0.9, base), Color3.fromRGB(c[1], c[2], c[3]), model)
	body.CustomPhysicalProperties = PhysicalProperties.new(2.5, 0.3, 0.1)
	body.CFrame = cf
	local cabin = part("Cabin", Vector3.new(track * 0.9, r * 1.1, base * 0.5), Color3.fromRGB(c[1] * 0.8, c[2] * 0.8, c[3] * 0.8), model)
	cabin.Transparency = 0.3
	cabin.CFrame = cf * CFrame.new(0, r, base * 0.05)
	weld(body, cabin)

	-- Seats (local to body): driver front-left, passengers front-right and rear row.
	local names = CarMath.seatNames(cfg)
	local seatPos = {
		Driver = Vector3.new(-track * 0.25, r * 0.9, -base * 0.1),
		Passenger1 = Vector3.new(track * 0.25, r * 0.9, -base * 0.1),
		Passenger2 = Vector3.new(-track * 0.25, r * 0.9, base * 0.2),
		Passenger3 = Vector3.new(track * 0.25, r * 0.9, base * 0.2),
	}
	local seats: { [string]: Seat } = {}
	for _, name in names do
		local s: Seat
		if name == "Driver" then
			local vs = Instance.new("VehicleSeat")
			vs.HeadsUpDisplay = false -- own HUD
			s = vs :: any
		else
			s = Instance.new("Seat")
		end
		s.Name = name .. "Seat"
		s.Size = Vector3.new(2, 0.5, 2)
		s.CFrame = cf * CFrame.new(seatPos[name])
		s.Parent = model
		weld(body, s)
		seats[name] = s
	end

	local motors: { HingeConstraint } = {}
	local steers: { HingeConstraint } = {}
	local rearZ, frontZ = base / 2 - r * 0.2, -base / 2 + r * 0.2
	for _, side in { -1, 1 } do
		local tag = if side < 0 then "Left" else "Right"
		local x = side * halfTrack
		-- Rear: motor hinge about X.
		local rw = wheel("Rear" .. tag, cfg, model)
		rw.CFrame = cf * CFrame.new(x, 0, rearZ)
		local m = Instance.new("HingeConstraint")
		m.Name = "RearMotor" .. tag
		m.Attachment0 = attach(body, "RearAxleBody" .. tag, Vector3.new(x, 0, rearZ))
		m.Attachment1 = attach(rw, "RearAxleWheel", Vector3.zero)
		m.ActuatorType = Enum.ActuatorType.Motor
		m.MotorMaxTorque = cfg.motorTorque
		m.MotorMaxAcceleration = 200
		m.AngularVelocity = 0
		m.Parent = body
		table.insert(motors, m)

		-- Front: servo hinge about Y on a knuckle, then a free hinge about X for the wheel.
		local knuckle = part("Knuckle" .. tag, Vector3.new(0.5, 0.5, 0.5), Color3.fromRGB(90, 90, 90), model)
		knuckle.CanCollide = false
		knuckle.CFrame = cf * CFrame.new(x, 0, frontZ)
		local fw = wheel("Front" .. tag, cfg, model)
		fw.CFrame = cf * CFrame.new(x, 0, frontZ)
		local st = Instance.new("HingeConstraint")
		st.Name = "Steering" .. tag
		st.Attachment0 = attach(body, "SteerBody" .. tag, Vector3.new(x, 0, frontZ), Vector3.new(0, 0, 90))
		st.Attachment1 = attach(knuckle, "SteerKnuckle", Vector3.zero, Vector3.new(0, 0, 90))
		st.ActuatorType = Enum.ActuatorType.Servo
		st.ServoMaxTorque = cfg.motorTorque
		st.AngularSpeed = 4
		st.TargetAngle = 0
		st.LimitsEnabled = true
		st.LowerAngle = -cfg.maxSteerAngle
		st.UpperAngle = cfg.maxSteerAngle
		st.Parent = body
		table.insert(steers, st)
		local free = Instance.new("HingeConstraint")
		free.Name = "FrontAxle" .. tag
		free.Attachment0 = attach(knuckle, "AxleKnuckle", Vector3.zero)
		free.Attachment1 = attach(fw, "AxleWheel", Vector3.zero)
		free.ActuatorType = Enum.ActuatorType.None
		free.Parent = knuckle
	end

	model.PrimaryPart = body
	model:SetAttribute("CarKind", kind)
	model:SetAttribute("Hp", cfg.hp)
	model:SetAttribute("MaxHp", cfg.hp)
	local fuelOn = CarMath.fuelEnabled(cfg)
	model:SetAttribute("FuelEnabled", fuelOn)
	model:SetAttribute("Fuel", if fuelOn then CarMath.fullTank(cfg) else 0)
	model:SetAttribute("MaxFuel", if fuelOn then CarMath.fullTank(cfg) else 0)

	return {
		model = model,
		config = cfg,
		spawnCFrame = cf,
		body = body,
		seats = seats,
		seatOrder = names,
		motors = motors,
		steers = steers,
		hp = cfg.hp,
		fuel = if fuelOn then CarMath.fullTank(cfg) else 0,
		targetSpeed = 0,
		lastRam = setmetatable({}, { __mode = "k" }) :: any,
		flippedFor = 0,
		emptySince = nil,
		destroyed = false,
		conns = {},
	}
end

local function occupantPlayer(seat: Seat?): Player?
	if seat and seat.Occupant then
		return Players:GetPlayerFromCharacter(seat.Occupant.Parent)
	end
	return nil
end

local function seatNameOf(car: Car, seatPart: Instance?): string?
	for name, s in car.seats do
		if s == seatPart then
			return name
		end
	end
	return nil
end

local function takenSeats(car: Car): { [string]: boolean }
	local t: { [string]: boolean } = {}
	for name, s in car.seats do
		t[name] = s.Occupant ~= nil
	end
	return t
end

local function isEmpty(car: Car): boolean
	for _, s in car.seats do
		if s.Occupant then
			return false
		end
	end
	return true
end

local function pushState(car: Car)
	local speed = car.body.AssemblyLinearVelocity.Magnitude
	for name, seat in car.seats do
		local p = occupantPlayer(seat)
		if p then
			Remotes.VehicleState:FireClient(p, {
				active = true,
				kind = car.config.id,
				seat = name,
				speed = speed,
				maxSpeed = car.config.maxSpeed,
				hp = car.hp,
				maxHp = car.config.hp,
				fuel = car.fuel,
				maxFuel = if CarMath.fuelEnabled(car.config) then CarMath.fullTank(car.config) else 0,
				fuelEnabled = CarMath.fuelEnabled(car.config),
				canShoot = CarMath.canShootFromSeat(name),
			})
		end
	end
end

local function updatePrompts(car: Car)
	local drive = car.body:FindFirstChild("DrivePrompt") :: ProximityPrompt?
	local pass = car.body:FindFirstChild("PassengerPrompt") :: ProximityPrompt?
	if drive then
		drive.Enabled = not car.destroyed and car.seats.Driver.Occupant == nil
	end
	if pass then
		local taken = takenSeats(car)
		taken.Driver = true
		pass.Enabled = not car.destroyed and CarMath.freeSeat(car.config, taken) ~= nil
	end
end

-- Ejects everybody. `launch` throws them clear (destroy/crash), otherwise they just stand up.
local function ejectAll(car: Car, launch: boolean)
	for _, seat in car.seats do
		local occ = seat.Occupant
		if occ then
			occ.Sit = false
			local root = occ.RootPart
			if root and launch then
				local v = car.body.AssemblyLinearVelocity
				local dir = if v.Magnitude > 1 then v.Unit else Vector3.zero
				root.AssemblyLinearVelocity = dir * CarConfig.EJECT_SPEED + Vector3.new(0, CarConfig.EJECT_SPEED * 0.6, 0)
			end
		end
	end
end

-- Only the driver simulates the car (smooth steering); with no driver the server owns it.
local function setNetworkOwner(car: Car)
	local driver = occupantPlayer(car.seats.Driver)
	if driver then
		pcall(function()
			car.body:SetNetworkOwner(driver)
		end)
	else
		pcall(function()
			car.body:SetNetworkOwner(nil)
		end)
	end
end

-- Falloff splash: players through HealthService, monsters through Humanoid:TakeDamage. The Explosion itself is cosmetic.
local function splash(center: Vector3, ignore: Model)
	local seen: { [Model]: boolean } = {}
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { ignore }
	for _, p in Workspace:GetPartBoundsInRadius(center, CarConfig.EXPLODE_RADIUS, params) do
		local model = p:FindFirstAncestorOfClass("Model")
		if model and not seen[model] then
			seen[model] = true
			local hum = model:FindFirstChildOfClass("Humanoid")
			local root = model:FindFirstChild("HumanoidRootPart") :: BasePart?
			if hum and root and hum.Health > 0 then
				local dmg = CarMath.explosionDamage((root.Position - center).Magnitude)
				if dmg > 0 then
					local player = Players:GetPlayerFromCharacter(model)
					if player then
						HealthService.damage(player, dmg, "VehicleExplosion")
					elseif model:GetAttribute("MonsterId") ~= nil then
						hum:TakeDamage(dmg)
					end
				end
			end
		end
	end
end

local function destroyCar(car: Car)
	if car.destroyed then
		return
	end
	car.destroyed = true
	ejectAll(car, true)
	local center = car.body.Position
	local boom = Instance.new("Explosion")
	boom.BlastRadius = CarConfig.EXPLODE_RADIUS * 0.5
	boom.BlastPressure = 0 -- no physics push, damage is done by splash() with CarMath falloff
	boom.DestroyJointRadiusPercent = 0
	boom.ExplosionType = Enum.ExplosionType.NoCraters
	boom.Position = center
	boom.Parent = Workspace
	splash(center, car.model)
	pcall(function()
		car.body:SetNetworkOwner(nil)
	end)
	car.model:Destroy()
	cars[car.model] = nil
	for _, cn in car.conns do
		cn:Disconnect()
	end
	if destroyedHandler then
		-- VehicleSpawnerService owns respawning: the slot is freed and refilled under the server cap.
		destroyedHandler(car.model)
	else
		task.delay(CarConfig.RESPAWN_SECONDS, function()
			CarService.spawnCar(car.config.id, car.spawnCFrame)
		end)
	end
end

function CarService.setDestroyedHandler(fn: ((Model) -> ())?)
	destroyedHandler = fn
end

-- Live (not destroyed) cars and trucks.
function CarService.count(): number
	local n = 0
	for _, car in cars do
		if not car.destroyed then
			n += 1
		end
	end
	return n
end

function CarService.isTracked(model: Model): boolean
	return cars[model] ~= nil
end

-- os.clock() time the car was last left empty, or nil when someone is in it (or it was never used).
function CarService.emptySince(model: Model): number?
	local car = cars[model]
	return if car then car.emptySince else nil
end

-- Removes a car quietly (no explosion, no respawn). Used for abandoned cars.
function CarService.despawn(model: Model)
	local car = cars[model]
	if not car or car.destroyed then
		return
	end
	car.destroyed = true
	ejectAll(car, false)
	cars[model] = nil
	for _, cn in car.conns do
		cn:Disconnect()
	end
	model:Destroy()
end

-- Sets the tank to `fraction` of full (spawn roll). No-op for fuel-less kinds.
function CarService.setFuelFraction(model: Model, fraction: number)
	local car = cars[model]
	if car and CarMath.fuelEnabled(car.config) then
		car.fuel = Rules.refuel(0, CarMath.fullTank(car.config) * fraction, CarMath.fullTank(car.config))
		model:SetAttribute("Fuel", car.fuel)
	end
end

-- The car the player sits in, else the nearest car within `range` studs of `position`.
function CarService.findFor(position: Vector3, seatPart: BasePart?, range: number): Model?
	if seatPart then
		local m = seatPart:FindFirstAncestorOfClass("Model")
		if m and cars[m] and not cars[m].destroyed then
			return m
		end
	end
	local best, bestD = nil, range
	for m, car in cars do
		local d = (car.body.Position - position).Magnitude
		if not car.destroyed and d <= bestD then
			best, bestD = m, d
		end
	end
	return best
end

-- Adds `amount` fuel clamped to tankSize. Returns the new fuel, or nil when the car takes no fuel.
function CarService.addFuel(model: Model, amount: number): number?
	local car = cars[model]
	if not car or car.destroyed or not CarMath.fuelEnabled(car.config) then
		return nil
	end
	car.fuel = Rules.refuel(car.fuel, amount, CarMath.fullTank(car.config))
	model:SetAttribute("Fuel", car.fuel)
	return car.fuel
end

function CarService.damageCar(car: Car, amount: number)
	if car.destroyed then
		return
	end
	local hp, dead = CarMath.applyDamage(car.hp, amount)
	car.hp = hp
	car.model:SetAttribute("Hp", hp)
	if dead then
		destroyCar(car)
	end
end

local function carOfCharacter(character: Model): Car?
	local hum = character:FindFirstChildOfClass("Humanoid")
	local seatPart = hum and hum.SeatPart
	if not seatPart then
		return nil
	end
	for _, car in cars do
		if seatNameOf(car, seatPart) then
			return car
		end
	end
	return nil
end

-- MonsterAiService hook: a monster hit a seated character. If that is a car, the car takes the damage and the
-- occupant only the configured fraction (CarConfig.OCCUPANT_DAMAGE_FACTOR). Returns the damage left for the player.
local function onMonsterHit(character: Model, attackDamage: number, _source: string): number?
	local car = carOfCharacter(character)
	if not car or car.destroyed then
		return nil
	end
	CarService.damageCar(car, CarMath.monsterDamage(attackDamage))
	return CarMath.occupantDamage(attackDamage)
end

local function humanoidOf(player: Player): Humanoid?
	local ch = player.Character
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	if hum and hum.Health > 0 then
		return hum
	end
	return nil
end

local function onSeatChanged(car: Car, seatName: string)
	local seat = car.seats[seatName]
	if seat and seat.Occupant ~= nil and not VehicleAccess.checkOccupant(car.model, seat.Occupant) then
		return -- locked and the occupant has no key: they are stood up, this fires again with an empty seat
	end
	updatePrompts(car)
	if seatName == "Driver" then
		setNetworkOwner(car) -- SetNetworkOwner(driver) on sit, SetNetworkOwner(nil) when the seat empties
		if car.seats.Driver.Occupant == nil then
			car.targetSpeed = 0
			for _, m in car.motors do
				m.AngularVelocity = 0
			end
		end
	end
	car.emptySince = if isEmpty(car) then os.clock() else nil
end

local function tryEnter(car: Car, player: Player, driverOnly: boolean)
	local hum = humanoidOf(player)
	if not hum or car.destroyed or hum.SeatPart ~= nil then
		return
	end
	if not VehicleAccess.allowed(player, car.model, nil, driverOnly) then
		return
	end
	local root = hum.RootPart
	if not root or not CarMath.canEnter((root.Position - car.body.Position).Magnitude) then
		return
	end
	local taken = takenSeats(car)
	if not driverOnly then
		taken.Driver = true -- passenger prompt never takes the driver seat
	end
	local name = CarMath.freeSeat(car.config, taken)
	if name == nil or (driverOnly and name ~= "Driver") then
		return
	end
	local seat = car.seats[name]
	if seat and seat.Occupant == nil then
		seat:Sit(hum)
	end
end

local function exitPlayer(player: Player)
	local hum = humanoidOf(player)
	local seatPart = hum and hum.SeatPart
	if not hum or not seatPart then
		return
	end
	for _, car in cars do
		local name = seatNameOf(car, seatPart)
		if name then
			hum.Sit = false
			local root = hum.RootPart
			if root then
				-- Driver and left-side seats step out to the left, the others to the right.
				local side = if name == "Driver" or name == "Passenger2" then -1 else 1
				local out = car.body.CFrame * CFrame.new(side * (car.config.wheelBase * 0.25 + 4), 2, 0)
				task.defer(function()
					if root.Parent then
						root.CFrame = out
					end
				end)
			end
			Remotes.VehicleState:FireClient(player, { active = false })
			return
		end
	end
end

local function onBodyTouched(car: Car, other: BasePart)
	local driver = occupantPlayer(car.seats.Driver)
	if not driver or car.destroyed then
		return
	end
	local model = other:FindFirstAncestorOfClass("Model")
	if not model or model:GetAttribute("MonsterId") == nil then
		return
	end
	local now = os.clock()
	if not CarMath.ramReady(car.lastRam[model], now) then
		return
	end
	local speed = car.body.AssemblyLinearVelocity.Magnitude
	if CarMath.ramDamage(speed, car.config) <= 0 then
		return -- below RAM_MIN_SPEED
	end
	car.lastRam[model] = now
	-- ramMonster computes speed * RAM_DAMAGE_PER_SPEED; scaling the speed by ramMultiplier applies the truck bonus
	-- (equals CarMath.ramDamage).
	local dealt = WeaponService.ramMonster(driver, model, speed * car.config.ramMultiplier)
	if dealt > 0 then
		CarService.damageCar(car, CarMath.ramSelfDamage(dealt, car.config))
	end
end

local function step(car: Car, dt: number)
	if car.destroyed or not car.model.Parent then
		return
	end
	local speed = car.body.AssemblyLinearVelocity.Magnitude
	local driverSeat = car.seats.Driver :: any
	local hasDriver = driverSeat.Occupant ~= nil
	local throttle = if hasDriver then driverSeat.ThrottleFloat else 0
	local steerIn = if hasDriver then driverSeat.SteerFloat else 0

	-- Fuel tick: empty tank (fuel enabled) cuts the throttle; disabled fuel never does.
	local usable
	local fuelBefore = car.fuel
	car.fuel, usable = CarMath.burnFuel(car.fuel, throttle, car.config, dt)
	if CarMath.fuelEnabled(car.config) then
		car.model:SetAttribute("Fuel", car.fuel)
	end
	car.targetSpeed = CarMath.targetSpeed(car.targetSpeed, usable, car.config, dt, if CarMath.fuelEnabled(car.config) then fuelBefore else nil)
	local av = CarMath.motorAngularVelocity(car.targetSpeed, car.config)
	for _, m in car.motors do
		m.AngularVelocity = av
	end
	local angle = CarMath.steerAngle(steerIn, speed, car.config)
	for _, s in car.steers do
		s.TargetAngle = angle
	end

	if CarMath.isFlipped(car.body.CFrame.UpVector.Y) then
		car.flippedFor += dt
		if car.flippedFor >= CarConfig.FLIP_SECONDS then
			car.flippedFor = 0
			ejectAll(car, false)
			local _, yaw = car.body.CFrame:ToEulerAnglesYXZ()
			car.model:PivotTo(CFrame.new(car.body.Position + Vector3.new(0, 4, 0)) * CFrame.Angles(0, yaw, 0))
			car.body.AssemblyLinearVelocity = Vector3.zero
		end
	else
		car.flippedFor = 0
	end

end

local function addPrompt(car: Car, name: string, action: string, driverOnly: boolean)
	local p = Instance.new("ProximityPrompt")
	p.Name = name
	p.ActionText = action
	p.ObjectText = car.config.displayName
	p.KeyboardKeyCode = Enum.KeyCode.E
	p.GamepadKeyCode = Enum.KeyCode.ButtonX
	p.HoldDuration = 0.2
	p.MaxActivationDistance = CarConfig.PROMPT_DISTANCE
	p.RequiresLineOfSight = false
	p.Parent = car.body
	table.insert(
		car.conns,
		p.Triggered:Connect(function(player: Player)
			tryEnter(car, player, driverOnly)
		end)
	)
end

function CarService.spawnCar(kind: string, cf: CFrame): Model
	local car = buildChassis(kind, cf)
	cars[car.model] = car
	CollectionService:AddTag(car.model, VEHICLE_TAG)
	addPrompt(car, "DrivePrompt", "Drive", true)
	addPrompt(car, "PassengerPrompt", "Ride as passenger", false)
	for name, seat in car.seats do
		table.insert(
			car.conns,
			seat:GetPropertyChangedSignal("Occupant"):Connect(function()
				onSeatChanged(car, name)
			end)
		)
	end
	table.insert(
		car.conns,
		car.body.Touched:Connect(function(other)
			onBodyTouched(car, other)
		end)
	)
	car.model.Parent = Workspace
	AtmosphereSounds.attachVehicleLoop(car.model, car.body, kind)
	pcall(function()
		car.body:SetNetworkOwner(nil)
	end)
	updatePrompts(car)
	return car.model
end

-- Safe to call more than once.
function CarService.start()
	if started then
		return
	end
	started = true
	local errs = CarMath.validateAll()
	if #errs > 0 then
		warn("[CarService] car config problems: " .. table.concat(errs, "; "))
		return
	end
	MonsterAiService.setVehicleHitHandler(onMonsterHit)
	-- Exit requests are handled by whichever service owns the seat (VehicleService ignores a seat it does not know).
	RemoteGuard.connect(Remotes.RequestExitVehicle, {}, function(player: Player)
		exitPlayer(player)
	end)
	local acc, push = 0, 0
	RunService.Heartbeat:Connect(function(dt)
		acc += dt
		push += dt
		if acc < CarConfig.TICK then
			return
		end
		local d = acc
		acc = 0
		for _, car in cars do
			step(car, d)
		end
		if push >= 0.1 then
			push = 0
			for _, car in cars do
				if not car.destroyed then
					pushState(car)
				end
			end
		end
	end)
end

return CarService
