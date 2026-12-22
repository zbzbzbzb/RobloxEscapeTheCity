--!strict
-- Server side of the first-minutes tutorial: find a weapon, survive a night, find a bike. All decisions are made by
-- Shared/TutorialRules; this file only watches the game (tool pickups, Workspace DayPhase, deaths, bike seats),
-- feeds events in, tells the client (Remotes.TutorialUpdate) and saves completion/skip through SaveService.
-- The client may only ask to skip (TutorialSkip / RequestSkipTutorial) or to (re)send its state (TutorialStart).
-- Player attribute TutorialStep = current step id (FindWeapon/SurviveNight/FindBike) or "Done". Not run in Roblox Studio.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Remotes = require(ReplicatedStorage.Remotes)
local TutorialRules = require(ReplicatedStorage.Shared.TutorialRules)
local Config = require(ReplicatedStorage.Configs.Tutorial.TutorialConfig)
local SaveService = require(script.Parent.SaveService)
local LootService = require(script.Parent.LootService)
local VehicleSpawnerService = require(script.Parent.VehicleSpawnerService)
local RemoteGuard = require(script.Parent.RemoteGuard)
local GuardRules = require(ReplicatedStorage.Shared.RemoteGuardRules)

local TutorialService = {}

type Entry = { state: TutorialRules.State, lastPhase: string?, wasDowned: boolean }

local started = false
local entries: { [Player]: Entry } = {}
local lastSkip: { [Player]: number } = {}
local lastStart: { [Player]: number } = {}
local weaponPickup: Part? = nil
local tutorialBike: Model? = nil
local TUTORIAL_WEAPON = "Pistol" -- Common tier; checked at spawn time against WeaponConfigs

local function stepId(entry: Entry): string
	local step = TutorialRules.currentStep(entry.state)
	return if entry.state.done or not step then "Done" else step.id
end

local function send(player: Player, entry: Entry)
	player:SetAttribute("TutorialStep", stepId(entry))
	local view = TutorialRules.view(entry.state)
	Remotes.TutorialUpdate:FireClient(player, {
		visible = view.visible,
		title = view.title,
		hint = view.hint,
		index = view.index,
		total = view.total,
		done = view.done,
		actions = TutorialRules.actionsForStep(entry.state),
	})
end

local function finish(player: Player)
	SaveService.markDirty(player)
	task.spawn(SaveService.save, player, false) -- persist completion now, not at the next autosave
end

local function feed(player: Player, entry: Entry, event: any)
	local before = entry.state
	entry.state = TutorialRules.apply(before, event)
	if entry.state.step ~= before.step or entry.state.nightStarted ~= before.nightStarted or entry.state.done ~= before.done then
		send(player, entry)
	end
	if entry.state.done and not before.done then
		finish(player)
	end
end

local function holdsWeapon(player: Player): boolean
	local function hasTool(container: Instance?): boolean
		if not container then
			return false
		end
		for _, child in container:GetChildren() do
			if child:IsA("Tool") and child:GetAttribute("WeaponId") ~= nil then
				return true
			end
		end
		return false
	end
	return hasTool(player:FindFirstChildOfClass("Backpack")) or hasTool(player.Character)
end

local function ridingBike(player: Player): boolean
	local hum = if player.Character then player.Character:FindFirstChildOfClass("Humanoid") else nil
	local seat = if hum then hum.SeatPart else nil
	local model = if seat then seat:FindFirstAncestorOfClass("Model") else nil
	return model ~= nil and model:GetAttribute("BikeKind") ~= nil
end

local function poll(player: Player, entry: Entry)
	if entry.state.done then
		return
	end
	local phase = Workspace:GetAttribute("DayPhase")
	if type(phase) == "string" and (phase ~= entry.lastPhase or entry.state.step == 2) then
		entry.lastPhase = phase
		feed(player, entry, { kind = "phase", phase = phase })
	end
	local downed = player:GetAttribute("Downed") == true
	local hum = if player.Character then player.Character:FindFirstChildOfClass("Humanoid") else nil
	local dead = hum ~= nil and hum.Health <= 0
	if (downed and not entry.wasDowned) or dead then
		feed(player, entry, { kind = "died" })
	end
	entry.wasDowned = downed
	if holdsWeapon(player) then
		feed(player, entry, { kind = "weapon" })
	end
	if ridingBike(player) then
		feed(player, entry, { kind = "bike" })
	end
end

local function groundY(x: number, z: number): number
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local ignore = {}
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(ignore, p.Character)
		end
	end
	params.FilterDescendantsInstances = ignore
	local hit = Workspace:Raycast(Vector3.new(x, 300, z), Vector3.new(0, -600, 0), params)
	return if hit then hit.Position.Y else 0
end

local function anyOnStep(id: string): boolean
	for _, entry in entries do
		if stepId(entry) == id then
			return true
		end
	end
	return false
end

local function markerOf(id: string): { x: number, z: number }?
	for _, step in Config.STEPS do
		if step.id == id then
			return step.marker
		end
	end
	return nil
end

-- Guarantees one Common weapon pickup / one bicycle near DowntownSpawn while some player still needs them.
local function ensureSpawns()
	local wm = markerOf("FindWeapon")
	if wm and anyOnStep("FindWeapon") and not (weaponPickup and weaponPickup.Parent) then
		weaponPickup = LootService.spawnFixedPickup(TUTORIAL_WEAPON, Vector3.new(wm.x, groundY(wm.x, wm.z) + 2, wm.z), "Downtown")
	end
	local bm = markerOf("FindBike")
	if bm and anyOnStep("FindBike") and not (tutorialBike and tutorialBike.Parent) then
		tutorialBike = VehicleSpawnerService.spawnTutorialBike(bm.x, groundY(bm.x, bm.z), bm.z)
	end
end

local function applySave(player: Player, profile: any)
	local entry = entries[player]
	if entry and profile.tutorialDone == true and not entry.state.done then
		entry.state = TutorialRules.newState(true)
		send(player, entry)
	end
end

local function exportSave(player: Player, profile: any)
	local entry = entries[player]
	if entry and entry.state.done then
		profile.tutorialDone = true
	end
end

local function onSkip(player: Player)
	local entry = entries[player]
	local now = os.clock()
	if not Config.SKIP_ALLOWED or not entry or entry.state.done then
		return
	end
	if now - (lastSkip[player] or -10) < 1 then
		return
	end
	lastSkip[player] = now
	entry.state = TutorialRules.skip(entry.state)
	send(player, entry)
	finish(player)
end

local function onStart(player: Player)
	local entry = entries[player]
	local now = os.clock()
	if not entry or now - (lastStart[player] or -10) < 1 then
		return
	end
	lastStart[player] = now
	send(player, entry) -- the client sends no data we trust; it only asks for its state again
	ensureSpawns()
end

local function onPlayerAdded(player: Player)
	local entry: Entry = { state = TutorialRules.newState(false), lastPhase = nil, wasDowned = false }
	entries[player] = entry
	send(player, entry)
	ensureSpawns()
end

-- World x/z of the live tutorial pistol / bike (nil when absent); StartKitService uses them to avoid duplicates.
function TutorialService.pistolPosition(): { x: number, z: number }?
	if weaponPickup and weaponPickup.Parent then
		return { x = weaponPickup.Position.X, z = weaponPickup.Position.Z }
	end
	return nil
end

function TutorialService.bikePosition(): { x: number, z: number }?
	if tutorialBike and tutorialBike.Parent then
		local p = tutorialBike:GetPivot().Position
		return { x = p.X, z = p.Z }
	end
	return nil
end

function TutorialService.stepOf(player: Player): string?
	local entry = entries[player]
	return if entry then stepId(entry) else nil
end

function TutorialService.isDone(player: Player): boolean
	local entry = entries[player]
	return entry ~= nil and entry.state.done
end

function TutorialService.start()
	if started then
		return
	end
	started = true
	SaveService.registerHook("tutorial", applySave, exportSave)
	RemoteGuard.connect(Remotes.RequestSkipTutorial, {}, onSkip)
	RemoteGuard.connect(Remotes.TutorialSkip, {}, onSkip)
	RemoteGuard.connect(Remotes.TutorialStart, {}, onStart)
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, p in Players:GetPlayers() do
		onPlayerAdded(p)
	end
	Players.PlayerRemoving:Connect(function(p)
		entries[p] = nil
		lastSkip[p] = nil
		lastStart[p] = nil
	end)
	task.spawn(function()
		while true do
			task.wait(Config.POLL_SECONDS)
			for player, entry in entries do
				poll(player, entry)
			end
			ensureSpawns()
		end
	end)
end

return TutorialService
