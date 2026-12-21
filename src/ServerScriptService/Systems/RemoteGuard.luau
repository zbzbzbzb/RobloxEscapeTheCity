--!strict
-- The only place that connects to OnServerEvent. Every client-to-server RemoteEvent handler goes through
-- RemoteGuard.connect: a per-player rate limit, argument validation and (for handlers that act on a world object)
-- a distance check from the player's character. The logic is Shared/RemoteGuardRules (pure); numbers are in
-- PerformanceConfig.REMOTES. The handler only ever sees arguments that passed; it must still compute everything
-- (damage, loot, prices) itself.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Rules = require(ReplicatedStorage.Shared.RemoteGuardRules)

export type Options = {
	-- Returns the world position the call names (a target character, a keypad...), or nil when there is none.
	-- The player must be within PerformanceConfig.REMOTES[remote].reach studs of it.
	target: ((player: Player, args: { any }) -> Vector3?)?,
}

local RemoteGuard = {}

local buckets: { [Player]: { [string]: Rules.Bucket } } = {}
local rejected: { [string]: number } = {}
local started = false

local function bucketFor(player: Player, name: string, limit: Rules.Limit): Rules.Bucket
	local perPlayer = buckets[player]
	if not perPlayer then
		perPlayer = {}
		buckets[player] = perPlayer
	end
	local b = perPlayer[name]
	if not b then
		b = Rules.newBucket(limit, os.clock())
		perPlayer[name] = b
	end
	return b
end

local function reject(name: string)
	rejected[name] = (rejected[name] or 0) + 1
end

local function rootPosition(player: Player): Vector3?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return root.Position
	end
	return nil
end

local function toPoint(v: Vector3): any
	return { x = v.X, y = v.Y, z = v.Z }
end

-- `validators` has one checker per argument the handler reads (see RemoteGuardRules.isString, isInt, ...).
function RemoteGuard.connect(
	remote: RemoteEvent,
	validators: { (any) -> boolean },
	handler: (player: Player, ...any) -> (),
	options: Options?
): RBXScriptConnection
	local name = remote.Name
	local limit = Rules.limitFor(name)
	if not started then
		started = true
		Players.PlayerRemoving:Connect(function(player)
			buckets[player] = nil
		end)
	end
	return remote.OnServerEvent:Connect(function(player: Player, ...: any)
		if not player:IsDescendantOf(Players) then
			return
		end
		if not Rules.take(bucketFor(player, name, limit), limit, os.clock()) then
			reject(name)
			return
		end
		local count = select("#", ...)
		local args = { ... }
		if not Rules.checkArgs(validators, args, count) then
			reject(name)
			return
		end
		if limit.reach ~= nil and options and options.target then
			local where = options.target(player, args)
			if where ~= nil then
				local mine = rootPosition(player)
				if not mine or not Rules.withinReach(toPoint(mine), toPoint(where), limit.reach) then
					reject(name)
					return
				end
			end
		end
		handler(player, ...)
	end)
end

-- Debug: how many calls each remote refused.
function RemoteGuard.getRejected(): { [string]: number }
	return rejected
end

-- Validators for the argument shapes used across the game (all of them are pure functions of one value).
RemoteGuard.isModel = function(v: any): boolean
	return typeof(v) == "Instance" and v:IsA("Model")
end
RemoteGuard.isPlayer = function(v: any): boolean
	return typeof(v) == "Instance" and v:IsA("Player") and v.Parent == Players
end
RemoteGuard.isVector3 = function(v: any): boolean
	return typeof(v) == "Vector3" and v.X == v.X and v.Y == v.Y and v.Z == v.Z and math.abs(v.X) < 1e6 and math.abs(v.Y) < 1e6 and math.abs(v.Z) < 1e6
end

-- Position of a model argument's root, for the `target` option.
function RemoteGuard.modelPosition(v: any): Vector3?
	if typeof(v) == "Instance" and v:IsA("Model") then
		local root = v:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			return root.Position
		end
	end
	return nil
end

return RemoteGuard
