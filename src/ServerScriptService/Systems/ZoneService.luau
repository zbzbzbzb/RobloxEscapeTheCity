--!strict
-- Tracks which zone each player is in and announces changes.
-- Zone maths come from ZoneMap (no second copy of the boundaries).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage.Remotes)
local ZoneMap = require(ReplicatedStorage.Shared.ZoneMap)

local CHECK_INTERVAL = 0.35 -- seconds between zone checks

type Listener = (player: Player, newZone: string, oldZone: string?) -> ()

-- Small Connect-style signal.
local listeners: { Listener } = {}
local ZoneChanged = {}
function ZoneChanged:Connect(fn: Listener)
	table.insert(listeners, fn)
	local connected = true
	return {
		Disconnect = function()
			if connected then
				connected = false
				local i = table.find(listeners, fn)
				if i then
					table.remove(listeners, i)
				end
			end
		end,
	}
end

local playerZones: { [Player]: string } = {}
local SaveService = require(script.Parent.SaveService)
local started = false

local ZoneService = {
	ZoneChanged = ZoneChanged,
	CHECK_INTERVAL = CHECK_INTERVAL,
}

-- Pure: returns (changed, zoneToKeep). A nil new zone keeps the previous one and never fires.
function ZoneService._computeTransition(prevZone: string?, newZone: string?): (boolean, string?)
	if newZone == nil then
		return false, prevZone
	end
	if newZone == prevZone then
		return false, prevZone
	end
	return true, newZone
end

function ZoneService.getZoneAt(pos: Vector3): string?
	return ZoneMap.getZoneAt(pos)
end

function ZoneService.getPlayerZone(player: Player): string?
	return playerZones[player]
end

function ZoneService.getPlayersInZone(zone: string): { Player }
	local result: { Player } = {}
	for player, z in playerZones do
		if z == zone then
			table.insert(result, player)
		end
	end
	return result
end

local function updatePlayer(player: Player)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return
	end
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid.Health <= 0 then
		return
	end
	local old = playerZones[player]
	local changed, zone = ZoneService._computeTransition(old, ZoneMap.getZoneAt(root.Position))
	if not changed or zone == nil then
		return
	end
	playerZones[player] = zone
	player:SetAttribute("Zone", zone)
	SaveService.noteZone(player, zone)
	for _, fn in table.clone(listeners) do
		task.spawn(fn, player, zone, old)
	end
	Remotes.ZoneChanged:FireClient(player, zone, old)
end

function ZoneService.start()
	if started then
		return
	end
	started = true
	Players.PlayerRemoving:Connect(function(player)
		playerZones[player] = nil
	end)
	task.spawn(function()
		while true do
			for _, player in Players:GetPlayers() do
				updatePlayer(player)
			end
			task.wait(CHECK_INTERVAL)
		end
	end)
end

return ZoneService
