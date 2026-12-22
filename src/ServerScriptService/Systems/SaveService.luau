--!strict
-- The only module that touches DataStoreService. Every read and write is DataStore:UpdateAsync with a SaveRules
-- transform (session lock, lost-lock refusal) wrapped in SaveRules.withRetry. What persists is documented in the README
-- section "Saving progress". Other services plug in with registerHook(name, apply, export, release?) and call markDirty.
-- release(player) runs once when the player is gone, after the final save has exported their data (or right away when
-- no save happens), so a hook can free per-player state without racing the save.
-- Nothing here has run in Roblox Studio and no live DataStore was used.
local Players = game:GetService("Players")
local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Constants = require(ReplicatedStorage.Shared.Constants)
local SaveRules = require(ReplicatedStorage.Shared.SaveRules)
local Config = require(ReplicatedStorage.Configs.Save.SaveConfig)

local SaveService = {}

type Session = {
	state: string, -- "loading" | "loaded" | "readonly" (newer save version) | "failed" | "lost" (lock taken by another server)
	profile: SaveRules.Profile,
	dirty: boolean,
	saving: boolean,
	leaving: boolean,
	lastSave: number,
	playMark: number,
}
type Hook = { apply: (Player, SaveRules.Profile) -> (), export: (Player, SaveRules.Profile) -> (), release: ((Player) -> ())? }

local started = false
local store: DataStore? = nil
local sessions: { [Player]: Session } = {}
local hooks: { { name: string, hook: Hook } } = {}
local jobId = if game.JobId ~= "" then game.JobId else ("studio-" .. tostring(math.random(1, 1e9)))

local function dataStore(): DataStore
	if not store then
		store = DataStoreService:GetDataStore(Config.STORE_NAME)
	end
	return store :: DataStore
end

-- One UpdateAsync under retry. `transform(old)` is a SaveRules transform returning (record or nil, reason).
-- Returns (ok, reason, lastStoredRecord). A "locked" refusal is retried (the other server may be saving out);
-- "lost lock" and similar refusals are final and are not retried.
local function update(userId: number, transform: (any) -> ({ [string]: any }?, string)): (boolean, string, any)
	local reason = "none"
	local refused = false
	local seen: any = nil
	local ok, err = SaveRules.withRetry(function()
		dataStore():UpdateAsync(SaveRules.key(userId), function(old)
			seen = old
			local rec, why = transform(old)
			reason = why
			refused = rec == nil
			return rec -- nil cancels the write
		end)
		if reason == "locked" then
			error("locked")
		end
		return true
	end, Config.RETRY_ATTEMPTS, task.wait)
	if not ok then
		if reason == "locked" then
			return false, "locked", seen
		end
		return false, "error: " .. tostring(err), seen
	end
	if refused then
		return false, reason, seen -- the transform said no (e.g. "lost lock"): nothing was written
	end
	return true, reason, seen
end

local function runReleases(player: Player)
	for _, h in hooks do
		local release = h.hook.release
		if release then
			local ok, err = pcall(release, player)
			if not ok then
				warn(("[Save] %s release failed: %s"):format(h.name, tostring(err)))
			end
		end
	end
end

local function setStatus(player: Player, status: string)
	player:SetAttribute("SaveStatus", status)
end

function SaveService.registerHook(name: string, apply: (Player, SaveRules.Profile) -> (), export: (Player, SaveRules.Profile) -> (), release: ((Player) -> ())?)
	local hook: Hook = { apply = apply, export = export, release = release }
	table.insert(hooks, { name = name, hook = hook })
	for player, s in sessions do
		if s.state == "loaded" or s.state == "readonly" then
			local ok, err = pcall(apply, player, s.profile)
			if not ok then
				warn(("[Save] %s apply failed: %s"):format(name, tostring(err)))
			end
		end
	end
end

function SaveService.isLoaded(player: Player): boolean
	local s = sessions[player]
	return s ~= nil and (s.state == "loaded" or s.state == "readonly")
end

-- Loaded AND able to write. Use this, not isLoaded, before taking Robux.
function SaveService.canPersist(player: Player): boolean
	local s = sessions[player]
	return s ~= nil and SaveRules.canPersist(s.state)
end

function SaveService.markDirty(player: Player)
	local s = sessions[player]
	if s then
		s.dirty = true
	end
end

-- Lifetime counters. Server events only; never called with client values.
function SaveService.addStat(player: Player, stat: string, amount: number?)
	local s = sessions[player]
	if not s or s.state ~= "loaded" then
		return
	end
	local stats: any = s.profile.stats
	if type(stats[stat]) == "number" and stat ~= "bestZone" then
		stats[stat] = math.min(stats[stat] + (amount or 1), Config.MAX_STAT)
		s.dirty = true
	end
end

function SaveService.noteZone(player: Player, zoneName: string)
	local s = sessions[player]
	local index = table.find(Constants.ZONES, zoneName)
	if s and s.state == "loaded" and index and index > s.profile.stats.bestZone then
		s.profile.stats.bestZone = index
		s.dirty = true
	end
end

local function runExports(player: Player, s: Session)
	local now = os.clock()
	s.profile.stats.playTime += math.floor(now - s.playMark)
	s.playMark = now
	for _, h in hooks do
		local ok, err = pcall(h.hook.export, player, s.profile)
		if not ok then
			warn(("[Save] %s export failed: %s"):format(h.name, tostring(err)))
		end
	end
end

-- Writes the profile (and optionally releases the lock). Never writes for a session that did not load.
function SaveService.save(player: Player, release: boolean?): boolean
	local s = sessions[player]
	if not s or s.saving then
		return false
	end
	if s.state == "readonly" or s.state == "loaded" then
		s.saving = true
		local ok, why
		if s.state == "readonly" then
			-- Newer-version record: only give the lock back, never rewrite the data.
			ok, why = update(player.UserId, function(old)
				return SaveRules.releaseLock(old, jobId)
			end)
			ok = ok or why == "no lock" or why == "not ours"
		else
			runExports(player, s)
			ok, why = update(player.UserId, function(old)
				return SaveRules.saveTransform(old, s.profile, jobId, os.time(), release)
			end)
			if ok then
				s.dirty = false
				s.lastSave = os.clock()
			elseif why == "lost lock" then
				s.state = "lost"
				setStatus(player, "lost")
				warn(("[Save] %s lost the session lock; saving stopped for this server"):format(player.Name))
			end
		end
		s.saving = false
		if not ok then
			warn(("[Save] save for %s failed: %s"):format(player.Name, tostring(why)))
		end
		return ok
	end
	return false
end

-- GamePassService sets this: how many stash entries this player's record may keep (waits for the ownership check).
local stashLimitProvider: ((Player) -> number)? = nil
function SaveService.setStashLimitProvider(fn: (Player) -> number)
	stashLimitProvider = fn
end

local function load(player: Player)
	local s: Session = {
		state = "loading",
		profile = SaveRules.defaultProfile(),
		dirty = false,
		saving = false,
		leaving = false,
		lastSave = os.clock(),
		playMark = os.clock(),
	}
	sessions[player] = s
	setStatus(player, "loading")
	local ok, why, old = update(player.UserId, function(rec)
		return SaveRules.acquireLock(rec, jobId, os.time())
	end)
	if not ok then
		if why == "locked" then
			s.state = "failed"
			setStatus(player, "locked")
			player:Kick("Your progress is still open on another server. Wait a minute and rejoin.")
		else
			-- Never save over a record we could not read: this session stays "failed" and writes nothing.
			s.state = "failed"
			setStatus(player, "failed")
			warn(("[Save] load for %s failed (%s); progress will not be saved this session"):format(player.Name, why))
		end
		if s.leaving or player.Parent ~= Players then
			runReleases(player) -- left while loading: nothing was applied, just free the hooks' data
		end
		return
	end
	local profile, status = SaveRules.deserialize(old, nil, if stashLimitProvider then stashLimitProvider(player) else nil)
	s.profile = profile
	s.state = if status == "future" then "readonly" else "loaded"
	s.playMark = os.clock()
	if s.leaving or player.Parent ~= Players then
		-- Left while loading: hand the lock straight back.
		s.state = "readonly"
		SaveService.save(player, true)
		sessions[player] = nil
		runReleases(player)
		return
	end
	for _, h in hooks do
		local applied, err = pcall(h.hook.apply, player, profile)
		if not applied then
			warn(("[Save] %s apply failed: %s"):format(h.name, tostring(err)))
		end
	end
	setStatus(player, s.state)
end

local function watchDeaths(player: Player)
	local function onCharacter(character: Model)
		local hum = character:WaitForChild("Humanoid", 10)
		if hum and hum:IsA("Humanoid") then
			hum.Died:Connect(function()
				SaveService.addStat(player, "deaths", 1)
			end)
		end
	end
	player.CharacterAdded:Connect(onCharacter)
	if player.Character then
		task.spawn(onCharacter, player.Character)
	end
end

local function onPlayerAdded(player: Player)
	watchDeaths(player)
	load(player)
end

local function onPlayerRemoving(player: Player)
	local s = sessions[player]
	if not s then
		runReleases(player)
		return
	end
	s.leaving = true
	if s.state == "loading" then
		return -- load() finishes, sees `leaving`, releases the lock and runs the hook releases
	end
	local waited = 0
	while s.saving and waited < Config.SHUTDOWN_WAIT_SECONDS do
		task.wait(0.25)
		waited += 0.25
	end
	SaveService.save(player, true)
	sessions[player] = nil
	runReleases(player)
end

local function autosaveLoop()
	while true do
		task.wait(Config.AUTOSAVE_SECONDS)
		for player, s in sessions do
			if s.state == "loaded" and (s.dirty or os.clock() - s.lastSave >= Config.LOCK_REFRESH_SECONDS) then
				task.spawn(SaveService.save, player, false)
			end
		end
	end
end

local function onClose()
	local pending = 0
	for player in sessions do
		pending += 1
		task.spawn(function()
			onPlayerRemoving(player)
			pending -= 1
		end)
	end
	local deadline = os.clock() + Config.SHUTDOWN_WAIT_SECONDS
	while pending > 0 and os.clock() < deadline do
		task.wait(0.1)
	end
end

function SaveService.start()
	if started then
		return
	end
	started = true
	dataStore() -- GetDataStore is called exactly once
	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(onPlayerRemoving)
	for _, p in Players:GetPlayers() do
		task.spawn(onPlayerAdded, p)
	end
	task.spawn(autosaveLoop)
	game:BindToClose(onClose)
end

return SaveService
