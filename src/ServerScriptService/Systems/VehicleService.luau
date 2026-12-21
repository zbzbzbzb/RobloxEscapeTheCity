--!strict
-- Bikes (Bicycle, Motorbike). Constraint chassis built in code, no toolbox kit, no body movers:
--   Frame (PrimaryPart) --HingeConstraint Motor--> RearWheel
--   Frame --HingeConstraint Servo (steering, axis Y)--> Fork --HingeConstraint (free)--> FrontWheel
--   AlignOrientation (PrimaryAxisParallel) keeps the frame upright; yaw and a little lean stay free.
-- The driver sits in a VehicleSeat (only used for Throttle/Steer input, it moves nothing), the passenger in a Seat.
-- Server rules: enter prompts, exit, crash ejection, flip/destroy -> respawn, WeaponService.ramMonster with a per-monster cooldown.
-- Pure maths are in Shared/BikeMath (tested). Everything here needs Studio to verify, see README "Vehicles: bikes".
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Remotes = require(ReplicatedStorage.Remotes)
local BikeConfig = require(ReplicatedStorage.Configs.Vehicles.BikeConfig)
local BikeMath = require(ReplicatedStorage.Shared.BikeMath)
local HealthService = require(script.Parent.HealthService)
local WeaponService = require(script.Parent.WeaponService)
local VehicleAccess = require(script.Parent.VehicleAccess)
local AtmosphereSounds = require(script.Parent.AtmosphereSounds)
local RemoteGuard = require(script.Parent.RemoteGuard)
local GuardRules = require(ReplicatedStorage.Shared.RemoteGuardRules)

local VehicleService = {}

type Bike = {
	model: Model,
	config: any,
	spawnCFrame: CFrame,
	frame: BasePart,
	driverSeat: VehicleSeat,
	passengerSeat: Seat?,
	motor: HingeConstraint,
	steer: HingeConstraint,
	hp: number,
	targetSpeed: number,
	prevSpeed: number,
	lastRam: { [Model]: number },
	flippedFor: number,
	emptySince: number?,
	destroyed: boolean,
	conns: { RBXScriptConnection },
}

local bikes: { [Model]: Bike } = {}
local started = false
local VEHICLE_TAG = "Bike"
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
	w.Shape = Enum.PartType.Cylinder -- a Cylinder's axis is its local X: the axle lies along X, no rotation needed
	w.Material = Enum.Material.Rubber
	w.CustomPhysicalProperties = PhysicalProperties.new(0.7, 1.2, 0, 1, 1) -- grip
	return w
end

-- Builds the unanchored model at `cf`. Bike faces -Z.
local function buildChassis(kind: string, cf: CFrame): Bike
	local cfg = (BikeConfig :: any)[kind]
	local r, base = cfg.wheelRadius, cfg.wheelBase
	local c = cfg.bodyColor
	local model = Instance.new("Model")
	model.Name = kind

	local frame = part("Frame", Vector3.new(0.8, 0.8, base), Color3.fromRGB(c[1], c[2], c[3]), model)
	frame.CustomPhysicalProperties = PhysicalProperties.new(2, 0.3, 0.1)
	local rear = wheel("RearWheel", cfg, model)
	local front = wheel("FrontWheel", cfg, model)
	local fork = part("Fork", Vector3.new(0.5, r * 1.4, 0.5), Color3.fromRGB(90, 90, 90), model)
	fork.CanCollide = false
	local driverSeat = Instance.new("VehicleSeat")
	driverSeat.Name = "DriverSeat"
	driverSeat.Size = Vector3.new(1.2, 0.5, 2)
	driverSeat.HeadsUpDisplay = false -- we use our own HUD
	driverSeat.Parent = model
	local passengerSeat: Seat? = nil
	if cfg.seats >= 2 then
		local s = Instance.new("Seat")
		s.Name = "PassengerSeat"
		s.Size = Vector3.new(1.2, 0.5, 1.6)
		s.Parent = model
		passengerSeat = s
	end

	-- Layout (local to frame, -Z forward). Frame centre sits at wheel-axle height.
	local rearZ, frontZ = base / 2, -base / 2
	frame.CFrame = cf
	rear.CFrame = cf * CFrame.new(0, 0, rearZ)
	fork.CFrame = cf * CFrame.new(0, 0, frontZ + 0.2)
	front.CFrame = cf * CFrame.new(0, 0, frontZ)
	driverSeat.CFrame = cf * CFrame.new(0, 0.9, base * 0.12)
	if passengerSeat then
		passengerSeat.CFrame = cf * CFrame.new(0, 0.9, base * 0.12 + 1.9)
	end
	for _, seat in { driverSeat :: BasePart, passengerSeat :: BasePart? } do
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = frame
		weld.Part1 = seat
		weld.Parent = seat
	end

	-- Rear wheel: motor hinge about X.
	local motor = Instance.new("HingeConstraint")
	motor.Name = "RearMotor"
	motor.Attachment0 = attach(frame, "RearAxleF", Vector3.new(0, 0, rearZ))
	motor.Attachment1 = attach(rear, "RearAxleW", Vector3.zero)
	motor.ActuatorType = Enum.ActuatorType.Motor
	motor.MotorMaxTorque = cfg.motorTorque
	motor.MotorMaxAcceleration = 200
	motor.AngularVelocity = 0
	motor.Parent = frame

	-- Steering: servo hinge about Y (attachment rotated so its X axis points up).
	local steer = Instance.new("HingeConstraint")
	steer.Name = "Steering"
	steer.Attachment0 = attach(frame, "SteerF", Vector3.new(0, 0, frontZ + 0.2), Vector3.new(0, 0, 90))
	steer.Attachment1 = attach(fork, "SteerFork", Vector3.zero, Vector3.new(0, 0, 90))
	steer.ActuatorType = Enum.ActuatorType.Servo
	steer.ServoMaxTorque = cfg.motorTorque
	steer.AngularSpeed = 6
	steer.TargetAngle = 0
	steer.LimitsEnabled = true
	steer.LowerAngle = -cfg.maxSteerAngle
	steer.UpperAngle = cfg.maxSteerAngle
	steer.Parent = frame

	-- Front wheel: free hinge about X, on the fork.
	local free = Instance.new("HingeConstraint")
	free.Name = "FrontAxle"
	free.Attachment0 = attach(fork, "FrontAxleFork", Vector3.new(0, 0, -0.2))
	free.Attachment1 = attach(front, "FrontAxleW", Vector3.zero)
	free.ActuatorType = Enum.ActuatorType.None
	free.Parent = fork

	-- Keep the frame upright, free to yaw (and lean a little through physics). Attachment X axis = frame up.
	local upAtt = attach(frame, "UprightAtt", Vector3.zero, Vector3.new(0, 0, 90))
	local align = Instance.new("AlignOrientation")
	align.Name = "Upright"
	align.Mode = Enum.OrientationAlignmentMode.OneAttachment
	align.Attachment0 = upAtt
	align.AlignType = Enum.AlignType.PrimaryAxisParallel
	align.PrimaryAxis = Vector3.yAxis
	align.MaxTorque = cfg.motorTorque * 2
	align.Responsiveness = 18
	align.RigidityEnabled = false
	align.Parent = frame

	model.PrimaryPart = frame
	model:SetAttribute("BikeKind", kind)
	model:SetAttribute("Hp", cfg.hp)
	model:SetAttribute("MaxHp", cfg.hp)

	return {
		model = model,
		config = cfg,
		spawnCFrame = cf,
		frame = frame,
		driverSeat = driverSeat,
		passengerSeat = passengerSeat,
		motor = motor,
		steer = steer,
		hp = cfg.hp,
		targetSpeed = 0,
		prevSpeed = 0,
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

local function pushState(bike: Bike)
	local speed = bike.frame.AssemblyLinearVelocity.Magnitude
	for _, seat in { bike.driverSeat :: Seat, bike.passengerSeat } do
		local p = occupantPlayer(seat)
		if p then
			Remotes.VehicleState:FireClient(p, {
				active = true,
				kind = bike.config.id,
				seat = if seat == bike.driverSeat then "Driver" else "Passenger",
				speed = speed,
				maxSpeed = bike.config.maxSpeed,
				hp = bike.hp,
				maxHp = bike.config.hp,
			})
		end
	end
end

local function updatePrompts(bike: Bike)
	local ride = bike.frame:FindFirstChild("RidePrompt") :: ProximityPrompt?
	local pass = bike.frame:FindFirstChild("PassengerPrompt") :: ProximityPrompt?
	if ride then
		ride.Enabled = not bike.destroyed and bike.driverSeat.Occupant == nil
	end
	if pass then
		pass.Enabled = not bike.destroyed and bike.passengerSeat ~= nil and bike.passengerSeat.Occupant == nil
	end
end

local function humanoidOf(player: Player): Humanoid?
	local ch = player.Character
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	if hum and hum.Health > 0 then
		return hum
	end
	return nil
end

local function ejectAll(bike: Bike, launch: boolean)
	for _, seat in { bike.driverSeat :: Seat, bike.passengerSeat } do
		local occ = seat.Occupant
		if occ then
			occ.Sit = false
			local root = occ.RootPart
			if root and launch then
				root.AssemblyLinearVelocity = bike.frame.AssemblyLinearVelocity.Unit * BikeConfig.EJECT_SPEED
					+ Vector3.new(0, BikeConfig.EJECT_SPEED * 0.6, 0)
			end
		end
	end
end

local function setNetworkOwner(bike: Bike)
	local driver = occupantPlayer(bike.driverSeat)
	-- Only the driver simulates the bike; nobody (server) otherwise.
	pcall(function()
		bike.frame:SetNetworkOwner(driver)
	end)
end

local function destroyBike(bike: Bike)
	if bike.destroyed then
		return
	end
	bike.destroyed = true
	ejectAll(bike, true)
	local boom = Instance.new("Explosion")
	boom.BlastRadius = 0
	boom.BlastPressure = 0
	boom.Position = bike.frame.Position
	boom.Parent = Workspace
	bike.model:Destroy()
	bikes[bike.model] = nil
	for _, c in bike.conns do
		c:Disconnect()
	end
	if destroyedHandler then
		-- VehicleSpawnerService owns respawning: the slot is freed and refilled under the server cap.
		destroyedHandler(bike.model)
	else
		task.delay(BikeConfig.RESPAWN_SECONDS, function()
			VehicleService.spawnBike(bike.config.id, bike.spawnCFrame)
		end)
	end
end

-- The spawner registers one callback that runs after a bike is destroyed (the model is already gone).
function VehicleService.setDestroyedHandler(fn: ((Model) -> ())?)
	destroyedHandler = fn
end

-- Live (not destroyed) bikes.
function VehicleService.count(): number
	local n = 0
	for _, bike in bikes do
		if not bike.destroyed then
			n += 1
		end
	end
	return n
end

function VehicleService.isTracked(model: Model): boolean
	return bikes[model] ~= nil
end

-- os.clock() time the bike was last left empty, or nil when someone is on it (or it was never ridden).
function VehicleService.emptySince(model: Model): number?
	local bike = bikes[model]
	return if bike then bike.emptySince else nil
end

-- Removes a bike quietly (no explosion, no respawn). Used for abandoned bikes.
function VehicleService.despawn(model: Model)
	local bike = bikes[model]
	if not bike or bike.destroyed then
		return
	end
	bike.destroyed = true
	ejectAll(bike, false)
	bikes[model] = nil
	for _, c in bike.conns do
		c:Disconnect()
	end
	model:Destroy()
end

function VehicleService.damageBike(bike: Bike, amount: number)
	local hp, dead = BikeMath.applyDamage(bike.hp, amount)
	bike.hp = hp
	bike.model:SetAttribute("Hp", hp)
	if dead then
		destroyBike(bike)
	end
end

local function exitPosition(bike: Bike, seatName: string): CFrame
	local o = BikeMath.exitOffset(seatName)
	return bike.frame.CFrame * CFrame.new(o.x, o.y, o.z)
end

local function onSeatChanged(bike: Bike, seat: Seat, seatName: string)
	if seat.Occupant ~= nil and not VehicleAccess.checkOccupant(bike.model, seat.Occupant) then
		return -- locked and the rider has no key: they are stood up, this fires again with an empty seat
	end
	updatePrompts(bike)
	setNetworkOwner(bike)
	if seat.Occupant == nil then
		bike.emptySince = if bike.driverSeat.Occupant == nil and (bike.passengerSeat == nil or bike.passengerSeat.Occupant == nil)
			then os.clock()
			else nil
		bike.targetSpeed = if seat == bike.driverSeat then 0 else bike.targetSpeed
		bike.motor.AngularVelocity = 0
	else
		bike.emptySince = nil
	end
end

local function tryEnter(bike: Bike, player: Player, wantSeat: string)
	local hum = humanoidOf(player)
	if not hum or bike.destroyed or hum.SeatPart ~= nil then
		return
	end
	if not VehicleAccess.allowed(player, bike.model, nil, wantSeat == "Driver") then
		return
	end
	local root = hum.RootPart
	if not root or not BikeMath.canEnter((root.Position - bike.frame.Position).Magnitude) then
		return
	end
	local free = BikeMath.freeSeat(bike.config, bike.driverSeat.Occupant ~= nil, bike.passengerSeat ~= nil and bike.passengerSeat.Occupant ~= nil)
	-- The Ride prompt only fills the driver seat, the passenger prompt only the passenger seat.
	if free == nil or (wantSeat == "Driver" and free ~= "Driver") then
		return
	end
	local seat: Seat? = if wantSeat == "Driver" then bike.driverSeat else bike.passengerSeat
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
	for _, bike in bikes do
		if seatPart == bike.driverSeat or seatPart == bike.passengerSeat then
			local name = if seatPart == bike.driverSeat then "Driver" else "Passenger"
			hum.Sit = false
			local root = hum.RootPart
			if root then
				task.defer(function()
					if root.Parent then
						root.CFrame = exitPosition(bike, name)
					end
				end)
			end
			Remotes.VehicleState:FireClient(player, { active = false })
			return
		end
	end
end

local function onFrameTouched(bike: Bike, other: BasePart)
	local driver = occupantPlayer(bike.driverSeat)
	if not driver or bike.destroyed then
		return
	end
	local model = other:FindFirstAncestorOfClass("Model")
	if not model or model:GetAttribute("MonsterId") == nil then
		return
	end
	local now = os.clock()
	if not BikeMath.ramReady(bike.lastRam[model], now) then
		return
	end
	local speed = bike.frame.AssemblyLinearVelocity.Magnitude
	bike.lastRam[model] = now
	local dealt = WeaponService.ramMonster(driver, model, speed)
	if dealt > 0 then
		VehicleService.damageBike(bike, BikeMath.ramSelfDamage(dealt))
	end
end

local function step(bike: Bike, dt: number)
	if bike.destroyed or not bike.model.Parent then
		return
	end
	local vel = bike.frame.AssemblyLinearVelocity
	local speed = vel.Magnitude

	-- Input comes from the VehicleSeat (keyboard, gamepad and the touch thumbstick all write Throttle/Steer there).
	local driver = bike.driverSeat.Occupant
	local throttle = if driver then bike.driverSeat.ThrottleFloat else 0
	local steerIn = if driver then bike.driverSeat.SteerFloat else 0
	bike.targetSpeed = BikeMath.targetSpeed(bike.targetSpeed, throttle, bike.config, dt)
	bike.motor.AngularVelocity = BikeMath.motorAngularVelocity(bike.targetSpeed, bike.config)
	bike.steer.TargetAngle = BikeMath.steerAngle(steerIn, speed, bike.config)

	-- Crash: big speed loss in one tick (hit a wall / monster at speed).
	local crashed, riderDmg, bikeDmg = BikeMath.crash(bike.prevSpeed, speed)
	bike.prevSpeed = speed
	if crashed and (driver or bike.passengerSeat and bike.passengerSeat.Occupant) then
		for _, seat in { bike.driverSeat :: Seat, bike.passengerSeat } do
			local p = occupantPlayer(seat)
			if p then
				HealthService.damage(p, riderDmg, "BikeCrash")
			end
		end
		ejectAll(bike, true)
		bike.targetSpeed = 0
		VehicleService.damageBike(bike, bikeDmg)
		return
	end

	-- Flipped: eject, stand it back up.
	if BikeMath.isFlipped(bike.frame.CFrame.UpVector.Y) then
		bike.flippedFor += dt
		if bike.flippedFor >= BikeConfig.FLIP_SECONDS then
			bike.flippedFor = 0
			ejectAll(bike, false)
			local pos = bike.frame.Position + Vector3.new(0, 3, 0)
			local _, yaw = bike.frame.CFrame:ToEulerAnglesYXZ()
			bike.model:PivotTo(CFrame.new(pos) * CFrame.Angles(0, yaw, 0))
			bike.frame.AssemblyLinearVelocity = Vector3.zero
		end
	else
		bike.flippedFor = 0
	end
end

local function addPrompt(bike: Bike, name: string, action: string, seatName: string)
	local p = Instance.new("ProximityPrompt")
	p.Name = name
	p.ActionText = action
	p.ObjectText = bike.config.displayName
	p.KeyboardKeyCode = Enum.KeyCode.E
	p.GamepadKeyCode = Enum.KeyCode.ButtonX
	p.HoldDuration = 0.2
	p.MaxActivationDistance = BikeConfig.PROMPT_DISTANCE
	p.RequiresLineOfSight = false
	p.Parent = bike.frame
	table.insert(
		bike.conns,
		p.Triggered:Connect(function(player: Player)
			tryEnter(bike, player, seatName)
		end)
	)
end

-- Builds a bike of `kind` at `cf` and registers it. Returns the model.
function VehicleService.spawnBike(kind: string, cf: CFrame): Model
	local bike = buildChassis(kind, cf)
	bikes[bike.model] = bike
	CollectionService:AddTag(bike.model, VEHICLE_TAG)
	addPrompt(bike, "RidePrompt", "Ride", "Driver")
	if bike.passengerSeat then
		addPrompt(bike, "PassengerPrompt", "Ride as passenger", "Passenger")
	end
	table.insert(bike.conns, bike.driverSeat:GetPropertyChangedSignal("Occupant"):Connect(function()
		onSeatChanged(bike, bike.driverSeat, "Driver")
	end))
	if bike.passengerSeat then
		local ps = bike.passengerSeat
		table.insert(bike.conns, ps:GetPropertyChangedSignal("Occupant"):Connect(function()
			onSeatChanged(bike, ps, "Passenger")
		end))
	end
	table.insert(bike.conns, bike.frame.Touched:Connect(function(other)
		onFrameTouched(bike, other)
	end))
	bike.model.Parent = Workspace
	AtmosphereSounds.attachVehicleLoop(bike.model, bike.frame, kind)
	pcall(function()
		bike.frame:SetNetworkOwner(nil)
	end)
	updatePrompts(bike)
	return bike.model
end

-- Safe to call more than once.
function VehicleService.start()
	if started then
		return
	end
	started = true
	local errs = BikeMath.validateAll()
	if #errs > 0 then
		warn("[VehicleService] bike config problems: " .. table.concat(errs, "; "))
		return
	end
	RemoteGuard.connect(Remotes.RequestExitVehicle, {}, function(player: Player)
		exitPlayer(player)
	end)
	local acc, push = 0, 0
	RunService.Heartbeat:Connect(function(dt)
		acc += dt
		push += dt
		if acc < BikeConfig.TICK then
			return
		end
		local d = acc
		acc = 0
		for _, bike in bikes do
			step(bike, d)
		end
		if push >= 0.1 then
			push = 0
			for _, bike in bikes do
				if not bike.destroyed then
					pushState(bike)
				end
			end
		end
	end)
	-- A rider who leaves any way (jump, reset, death) gets the HUD hidden.
	local function hookPlayer(player: Player)
		player.CharacterAdded:Connect(function(ch)
			local hum = ch:WaitForChild("Humanoid") :: Humanoid
			hum:GetPropertyChangedSignal("SeatPart"):Connect(function()
				if hum.SeatPart == nil then
					Remotes.VehicleState:FireClient(player, { active = false })
				end
			end)
		end)
	end
	Players.PlayerAdded:Connect(hookPlayer)
	for _, player in Players:GetPlayers() do
		hookPlayer(player)
	end
end

return VehicleService
