--!strict
-- Escape-room barriers between zones: keycard reader, 4-digit keypad + notes, substation power, bridge control room.
-- Rules are in Shared/GateRules (pure), data in Configs/Zones/ZoneGatesConfig. This service owns the Instances and state.
-- Per-player state: attributes Key_<Name> (items, same pattern as SuperWeaponService) and Gate_<GateId> (Player-scope gates).
-- World-scope gates (power, bridge) open for everyone and stay open until the server restarts (not saved yet).
-- Enforcement: ZoneService.ZoneChanged -> enforce() at once, plus a poll every ZoneService.CHECK_INTERVAL that enforces for every
-- living player (a player pushed back who re-crosses before the next zone change is still caught). A player (or their vehicle)
-- in a locked zone is put back on every poll; only the HUD notice is rate-limited (NOTICE_COOLDOWN per player).
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Remotes = require(ReplicatedStorage.Remotes)
local Config = require(ReplicatedStorage.Configs.Zones.ZoneGatesConfig)
local GateRules = require(ReplicatedStorage.Shared.GateRules)
local SliceConfig = require(ReplicatedStorage.Configs.VerticalSliceConfig)
local SliceRules = require(ReplicatedStorage.Shared.SliceRules)
local ZoneMap = require(ReplicatedStorage.Shared.ZoneMap)
local ZoneService = require(script.Parent.ZoneService)
local SaveService = require(script.Parent.SaveService)
local InteriorPlan = require(ReplicatedStorage.Shared.InteriorPlan)
local SaveRules = require(ReplicatedStorage.Shared.SaveRules)
local RemoteGuard = require(script.Parent.RemoteGuard)
local GuardRules = require(ReplicatedStorage.Shared.RemoteGuardRules)

local started = false
local worldOpen: { [string]: boolean } = {}
local barriers: { [string]: { BasePart } } = {}
local powerStates: { [string]: any } = {}
local holdStart: { [Player]: number } = {}
local lastSafe: { [Player]: Vector3 } = {}
local KIND_NAMES = { Keycard = "checkpoint", Code = "gate", Power = "blast door", Bridge = "bridge" }
local controls: { [string]: BasePart } = {}
local takenKeys: { [Player]: { [string]: boolean } } = {}
local lastAction: { [Player]: number } = {}
local codeState: { [Player]: { [string]: any } } = {}
local lastLockNotice: { [Player]: number } = {}
local NOTICE_COOLDOWN = 2 -- seconds between lock notices per player

local ZoneGateService = {}

local function notice(player: Player, text: string)
	Remotes.SuperWeaponNotice:FireClient(player, text)
end

local function findGate(id: any): any
	if type(id) ~= "string" then
		return nil
	end
	for _, g in Config.GATES do
		if g.id == id then
			return g
		end
	end
	return nil
end

function ZoneGateService.isGateOpen(player: Player, gateId: string): boolean
	if not SliceRules.isGateOpenable(SliceConfig, gateId) then
		return false -- vertical slice: sealed gates stay shut (even for old saves)
	end
	return worldOpen[gateId] == true or player:GetAttribute("Gate_" .. gateId) == true
end

local function openSet(player: Player): { [string]: boolean }
	local set: { [string]: boolean } = {}
	for _, g in Config.GATES do
		set[g.id] = ZoneGateService.isGateOpen(player, g.id)
	end
	return set
end

local function groundY(x: number, z: number): number
	local result = Workspace:Raycast(Vector3.new(x, 300, z), Vector3.new(0, -600, 0))
	return if result then result.Position.Y else 0
end

local function makePart(name: string, size: Vector3, x: number, z: number, color: Color3, parent: Instance): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.Position = Vector3.new(x, groundY(x, z) + size.Y / 2, z)
	part.Color = color
	part.Anchored = true
	part.Material = Enum.Material.Metal
	part.Parent = parent
	return part
end

local function addLabel(part: BasePart, text: string)
	local gui = Instance.new("BillboardGui")
	gui.Name = "Label"
	gui.Size = UDim2.fromOffset(240, 40)
	gui.StudsOffset = Vector3.new(0, 3, 0)
	gui.MaxDistance = 40
	gui.Parent = part
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = text
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextStrokeTransparency = 0.3
	label.TextScaled = true
	label.Font = Enum.Font.GothamBold
	label.Parent = gui
end

local function addPrompt(part: BasePart, action: string, object: string, onTriggered: (Player) -> ())
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = action
	prompt.ObjectText = object
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.Parent = part
	prompt.Triggered:Connect(onTriggered)
end

local function characterRoot(player: Player): BasePart?
	local character = player.Character
	local hrp = if character then character:FindFirstChild("HumanoidRootPart") else nil
	return if hrp and hrp:IsA("BasePart") then hrp else nil
end

local function isAlive(player: Player): boolean
	local character = player.Character
	local hum = if character then character:FindFirstChildOfClass("Humanoid") else nil
	return hum ~= nil and hum.Health > 0 and characterRoot(player) ~= nil
end

-- Server gate for every prompt and remote: alive, not downed, in range, not spamming. Stamps the rate clock.
local function canUse(player: Player, part: BasePart?): boolean
	local now = os.clock()
	local last = lastAction[player]
	lastAction[player] = now
	local hrp = characterRoot(player)
	local distance = if hrp and part then (hrp.Position - part.Position).Magnitude else math.huge
	local ok = GateRules.canInteract(
		distance,
		Config.INTERACT_RANGE,
		isAlive(player),
		player:GetAttribute("Downed"),
		if last then now - last else nil,
		Config.RATE_SECONDS
	)
	return ok
end

local function setBarrierOpen(gate: any, isOpen: boolean)
	for _, part in barriers[gate.id] or {} do
		if gate.kind == "Bridge" then
			-- the raised deck sinks to ground level and becomes walkable
			local target = part.Position - Vector3.new(0, if isOpen then part.Size.Y + 1 else 0, 0)
			TweenService:Create(part, TweenInfo.new(4), { Position = target }):Play()
			part.CanCollide = not isOpen
			part.Color = if isOpen then Color3.fromRGB(80, 160, 90) else Color3.fromRGB(150, 60, 50)
		elseif gate.scope == "World" then
			part.CanCollide = not isOpen
			part.Transparency = if isOpen then 0.85 else 0
		end
	end
end

local function openWorldGate(gate: any)
	if not SliceRules.isGateOpenable(SliceConfig, gate.id) then
		return
	end
	if worldOpen[gate.id] then
		return
	end
	worldOpen[gate.id] = true
	Workspace:SetAttribute("GateOpen_" .. gate.id, true)
	setBarrierOpen(gate, true)
	for _, p in Players:GetPlayers() do
		SaveService.markDirty(p)
		notice(p, ("%s is open."):format(gate.name))
	end
end

local function openPlayerGate(player: Player, gate: any)
	if not SliceRules.isGateOpenable(SliceConfig, gate.id) then
		notice(player, SliceRules.endOfSliceMessage(SliceConfig) or "")
		return
	end
	player:SetAttribute("Gate_" .. gate.id, true)
	SaveService.markDirty(player)
	notice(player, ("%s unlocked."):format(gate.name))
end

local function hasKey(player: Player, gate: any): boolean
	return player:GetAttribute("Key_" .. tostring(gate.key)) == true
end

local function onControl(player: Player, gate: any)
	local part = controls[gate.id]
	if not canUse(player, part) then
		return
	end
	if ZoneGateService.isGateOpen(player, gate.id) then
		notice(player, "Already open.")
		return
	end
	if gate.kind == "Code" then
		Remotes.OpenGateKeypad:FireClient(player, gate.id)
		return
	end
	local ok, reason = GateRules.canOperate(gate, openSet(player), {
		["Key_" .. tostring(gate.key)] = player:GetAttribute("Key_" .. tostring(gate.key)),
	}, nil)
	if not ok then
		notice(player, if reason == "no power" then "The lever has no power. Restore the substation first." else gate.hint)
	elseif gate.kind == "Keycard" then
		openPlayerGate(player, gate)
	elseif gate.kind == "Bridge" then
		-- the lever must really be held: the server compares hold start and trigger time
		local began = holdStart[player]
		holdStart[player] = nil
		if not began or os.clock() - began < gate.leverHoldSeconds - 0.5 then
			notice(player, ("Hold the lever for %d seconds."):format(gate.leverHoldSeconds))
			return
		end
		openWorldGate(gate)
	end
end

-- Power gate: fuses are picked up per player, inserted into the panel (world state), then the main switch is pulled.
local function onFuseInsert(player: Player, gate: any, panel: BasePart)
	if not canUse(player, panel) or worldOpen[gate.id] then
		return
	end
	local held = player:GetAttribute("Fuses")
	if type(held) ~= "number" or held < 1 then
		notice(player, gate.hint)
		return
	end
	player:SetAttribute("Fuses", held - 1)
	local state = GateRules.powerStep(powerStates[gate.id], "fuse")
	powerStates[gate.id] = state
	notice(player, ("Fuse inserted (%d/%d)."):format(state.fuses, state.needed))
end

local function onMainSwitch(player: Player, gate: any, part: BasePart)
	if not canUse(player, part) or worldOpen[gate.id] then
		return
	end
	local state = GateRules.powerStep(powerStates[gate.id], "switch")
	powerStates[gate.id] = state
	if state.powered then
		openWorldGate(gate)
	else
		notice(player, ("No power. The panel needs %d fuses (%d inserted)."):format(state.needed, state.fuses))
	end
end

-- One-time-per-player pickup of a key item (it stays for other players).
local function buildKeyPickup(folder: Instance, gate: any)
	local spot = gate.keyPickup
	-- Downtown's keycard lies on the evidence locker inside the police station (Shared/InteriorPlan); the configured
	-- position is the fallback when no station was built.
	local indoor = if gate.spot == "PoliceStation" then InteriorPlan.keycardSpot() else nil
	local part = makePart("Pickup_" .. gate.key, Vector3.new(1.5, 1.5, 1.5), if indoor then indoor.x else spot.x, if indoor then indoor.z else spot.z, Color3.fromRGB(255, 214, 0), folder)
	part.Material = Enum.Material.Neon
	part.CanCollide = false
	if indoor then
		part.Position = Vector3.new(indoor.x, indoor.y + 1, indoor.z) -- on the locker top; a ground ray would hit the ceiling
	else
		part.Position += Vector3.new(0, 1, 0)
	end
	addLabel(part, spot.label)
	addPrompt(part, "Take", spot.label, function(player)
		if not canUse(player, part) then
			return
		end
		local mine = takenKeys[player]
		if not mine then
			mine = {}
			takenKeys[player] = mine
		end
		if mine[gate.key] then
			return
		end
		mine[gate.key] = true
		player:SetAttribute("Key_" .. gate.key, true)
		notice(player, ("Picked up: %s"):format(spot.label))
	end)
end

local function buildFuses(folder: Instance, gate: any)
	for i, spot in gate.fuses do
		local part = makePart(("Part_Fuse_%d"):format(i), Vector3.new(1, 1.5, 1), spot.x, spot.z, Color3.fromRGB(255, 160, 0), folder)
		part.Material = Enum.Material.Neon
		part.CanCollide = false
		part.Position += Vector3.new(0, 1, 0)
		addLabel(part, spot.label)
		addPrompt(part, "Take", spot.label, function(player)
			if not canUse(player, part) then
				return
			end
			local mine = takenKeys[player]
			if not mine then
				mine = {}
				takenKeys[player] = mine
			end
			local id = "Fuse" .. i
			if mine[id] then
				return
			end
			mine[id] = true
			local held = player:GetAttribute("Fuses")
			player:SetAttribute("Fuses", (if type(held) == "number" then held else 0) + 1)
			notice(player, ("Picked up: %s"):format(spot.label))
		end)
	end
end

local function buildNotes(folder: Instance, gate: any)
	for _, note in gate.notes do
		local part = makePart(("Note_%s_%d"):format(gate.id, note.position), Vector3.new(1.5, 0.2, 1.1), note.x, note.z, Color3.fromRGB(235, 225, 180), folder)
		part.Position += Vector3.new(0, 1, 0)
		part.CanCollide = false
		local text = GateRules.noteText(gate.code, note.position, note.text)
		addPrompt(part, "Read", "Handwritten note", function(player)
			if canUse(player, part) then
				notice(player, text)
			end
		end)
	end
end

-- One barrier on each of the 4 arterial roads (+X, -X, -Z, +Z) at the boundary, so no road is open.
local ARTERIALS = { { "Gate", 1, 0 }, { "West", -1, 0 }, { "North", 0, -1 }, { "South", 0, 1 } }

local function buildGate(folder: Folder, gate: any)
	local b = gate.barrier
	local height = if gate.kind == "Bridge" then 4 else 14
	local isWorld = gate.scope == "World"
	local list = {}
	for _, dir in ARTERIALS do
		local alongX = dir[2] ~= 0
		local size = if alongX then Vector3.new(b.sz, height, b.sx) else Vector3.new(b.sx, height, b.sz)
		local barrier = makePart(("Barrier_%s_%s"):format(gate.id, dir[1]), size, dir[2] * gate.halfSize, dir[3] * gate.halfSize, Color3.fromRGB(150, 60, 50), folder)
		barrier.CanCollide = isWorld -- Player-scope barriers are a hologram; zone enforcement stops the player
		barrier.Transparency = if isWorld then 0 else 0.5
		barrier.Material = if isWorld then Enum.Material.Metal else Enum.Material.ForceField
		addLabel(barrier, gate.name)
		table.insert(list, barrier)
	end
	barriers[gate.id] = list

	local c = if gate.lever then gate.lever else gate.control
	local control = makePart("Control_" .. gate.id, Vector3.new(3, 5, 2), c.x, c.z, Color3.fromRGB(60, 80, 120), folder)
	addLabel(control, c.label)
	controls[gate.id] = control

	if gate.kind == "Power" then
		-- control = fuse panel (insert fuses), plus a separate main switch beside it
		local panel = control
		addPrompt(panel, "Insert fuse", "Fuse panel", function(player)
			onFuseInsert(player, gate, panel)
		end)
		local switch = makePart("MainSwitch_" .. gate.id, Vector3.new(2, 4, 2), c.x + 5, c.z, Color3.fromRGB(120, 40, 40), folder)
		addLabel(switch, "Main switch")
		addPrompt(switch, "Pull switch", "Main switch", function(player)
			onMainSwitch(player, gate, switch)
		end)
		buildFuses(folder, gate)
		powerStates[gate.id] = { fuses = 0, needed = gate.fuseCount, powered = false }
		return
	end

	local action = if gate.kind == "Code" then "Enter code" elseif gate.kind == "Keycard" then "Swipe keycard" else "Hold lever"
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = action
	prompt.ObjectText = c.label
	prompt.MaxActivationDistance = gate.promptRange
	prompt.RequiresLineOfSight = false
	if gate.kind == "Bridge" then
		prompt.HoldDuration = gate.leverHoldSeconds
		prompt.PromptButtonHoldBegan:Connect(function(player)
			holdStart[player] = os.clock()
		end)
	end
	prompt.Parent = control
	prompt.Triggered:Connect(function(player)
		onControl(player, gate)
	end)

	if gate.keyPickup then
		buildKeyPickup(folder, gate)
	end
	if gate.notes then
		buildNotes(folder, gate)
	end
end

-- Put a trespasser (and the vehicle they sit in) back inside the highest zone they may enter.
function ZoneGateService.enforce(player: Player, reportedZone: string?)
	local hrp = characterRoot(player)
	if not hrp then
		return
	end
	local zone = ZoneMap.getZoneAt(hrp.Position) or reportedZone
	local open = openSet(player)
	local allowed, gate = GateRules.checkZone(Config, zone, open)
	if allowed then
		return
	end
	local allowedZone = GateRules.highestAllowedZone(Config, open)
	local zoneConfig = ZoneMap.getConfig(allowedZone)
	if not zoneConfig then
		return
	end
	local pos = hrp.Position
	-- highestAllowedZone is the zone behind the first closed gate's `from` side, i.e. the zone before the locked one
	local x, z = GateRules.pushBack(pos.X, pos.Z, zoneConfig.outerHalfSize, Config.PUSHBACK_MARGIN)
	local target = Vector3.new(x, groundY(x, z) + 5, z)
	local safe = lastSafe[player]
	if safe and GateRules.canEnterZone(Config, ZoneMap.getZoneAt(safe), open) then
		local candidate = safe + Vector3.new(0, 3, 0) -- last position seen in an allowed zone
		-- only use it if the spot itself is allowed; otherwise keep the push-back position
		if GateRules.canEnterZone(Config, ZoneMap.getZoneAt(candidate), open) then
			target = candidate
		end
	end

	local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	local seat = if hum then hum.SeatPart else nil
	local vehicle: Model? = nil
	if seat then
		local node: Instance? = seat
		while node and node ~= Workspace do
			if node:IsA("Model") and (CollectionService:HasTag(node, "Car") or CollectionService:HasTag(node, "Bike")) then
				vehicle = node
				break
			end
			node = node.Parent
		end
		if not vehicle then
			vehicle = seat:FindFirstAncestorOfClass("Model")
		end
	end
	if vehicle then
		local delta = target - pos
		vehicle:PivotTo(vehicle:GetPivot() + delta)
		for _, d in vehicle:GetDescendants() do
			if d:IsA("BasePart") and not d.Anchored then
				d.AssemblyLinearVelocity = Vector3.zero
				d.AssemblyAngularVelocity = Vector3.zero
			end
		end
	else
		if hum then
			hum.Sit = false
		end
		hrp.AssemblyLinearVelocity = Vector3.zero
		hrp.CFrame = CFrame.new(target)
	end
	local nowClock = os.clock()
	local lastNotice = lastLockNotice[player]
	if lastNotice and nowClock - lastNotice < NOTICE_COOLDOWN then
		return -- pushed back already; do not spam the HUD
	end
	lastLockNotice[player] = nowClock
	local kindName = if gate then KIND_NAMES[gate.kind] or "way" else "way"
	if gate and not SliceRules.isGateOpenable(SliceConfig, gate.id) then
		-- vertical slice: the end of the playable part (SuperWeaponNotice is the existing HUD notice remote)
		notice(player, "End of the playable slice. " .. (SliceRules.endOfSliceMessage(SliceConfig) or ""))
		return
	end
	notice(player, ("The %s is locked. %s"):format(kindName, if gate then tostring(gate.hint) else ""))
end

local function onSubmitCode(player: Player, gateId: any, code: any)
	-- type checks first: anything that is not a 4-digit string is dropped before touching any state
	if type(gateId) ~= "string" or not GateRules.isValidCode(code) then
		return
	end
	local gate = findGate(gateId)
	if not gate or gate.kind ~= "Code" then
		return
	end
	if not canUse(player, controls[gate.id]) then
		return
	end
	if ZoneGateService.isGateOpen(player, gate.id) then
		return
	end
	local perPlayer = codeState[player]
	if not perPlayer then
		perPlayer = {}
		codeState[player] = perPlayer
	end
	local now = os.clock()
	local correct = GateRules.codeMatches(code, gate.code)
	local state, checked = GateRules.codeAttempt(perPlayer[gate.id], now, Config.CODE_MAX_ATTEMPTS, Config.CODE_LOCKOUT_SECONDS, correct)
	perPlayer[gate.id] = state
	if not checked then
		notice(player, "The keypad is locked out. Wait a moment.")
	elseif correct then
		openPlayerGate(player, gate)
	elseif state.lockedUntil > now then
		notice(player, "Too many wrong codes. Keypad locked.")
	else
		notice(player, "Wrong code.")
	end
end

-- Safe to call more than once. Call after MapBuilder.build() and ZoneService.start().
-- Save hooks. Gates a player has open (their own Gate_<id> or a world gate that is open) are saved per player; on join they
-- come back as Gate_<id>, which isGateOpen already accepts.
local function applySave(player: Player, profile: any)
	for _, id in profile.gates do
		player:SetAttribute("Gate_" .. id, true)
	end
end

local function exportSave(player: Player, profile: any)
	local open: { string } = {}
	for id in SaveRules.validGates() do
		if ZoneGateService.isGateOpen(player, id) then
			table.insert(open, id)
		end
	end
	table.sort(open)
	profile.gates = open
end

function ZoneGateService.start()
	if started then
		return
	end
	SaveService.registerHook("gates", applySave, exportSave)
	started = true
	local errors = GateRules.validate(Config)
	if #errors > 0 then
		warn("[ZoneGateService] bad ZoneGatesConfig: " .. table.concat(errors, "; "))
	end
	local map = Workspace:FindFirstChild("Map") or Workspace
	local folder = Instance.new("Folder")
	folder.Name = "ZoneGates"
	folder.Parent = map
	for _, gate in Config.GATES do
		if gate.randomCode then
			local rng = Random.new()
			gate.code = string.format("%04d", rng:NextInteger(0, 9999))
		end
		buildGate(folder, gate)
	end
	ZoneService.ZoneChanged:Connect(function(player: Player, newZone: string, _old: string?)
		ZoneGateService.enforce(player, newZone)
	end)
	-- The keypad position is the object the call names, so RemoteGuard checks reach before onSubmitCode runs.
	RemoteGuard.connect(Remotes.SubmitGateCode, { GuardRules.isString(16), GuardRules.isString(8) }, onSubmitCode, {
		target = function(_: Player, args: { any }): Vector3?
			local part = controls[args[1] :: string]
			return if part then part.Position else nil
		end,
	})
	Players.PlayerRemoving:Connect(function(player)
		takenKeys[player] = nil
		lastAction[player] = nil
		codeState[player] = nil
		holdStart[player] = nil
		lastSafe[player] = nil
		lastLockNotice[player] = nil
	end)
	-- poll: enforce every living player each interval, whether or not their zone changed
	task.spawn(function()
		while true do
			for _, p in Players:GetPlayers() do
				if isAlive(p) then
					local ok, err = pcall(ZoneGateService.enforce, p, ZoneService.getPlayerZone(p))
					if not ok then
						warn("[ZoneGateService] enforce failed: " .. tostring(err))
					end
				end
			end
			task.wait(ZoneService.CHECK_INTERVAL)
		end
	end)
	-- remember where each player last stood in an allowed zone (used as the push-back target)
	task.spawn(function()
		while true do
			task.wait(1)
			for _, p in Players:GetPlayers() do
				local hrp = characterRoot(p)
				if hrp and GateRules.canEnterZone(Config, ZoneMap.getZoneAt(hrp.Position), openSet(p)) then
					lastSafe[p] = hrp.Position
				end
			end
		end
	end)
end

return ZoneGateService
