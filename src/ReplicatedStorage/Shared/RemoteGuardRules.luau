--!strict
-- Pure RemoteEvent guard logic (no Roblox globals). Rate limits (token bucket), argument validators, reach checks
-- and the abuse mute. The thin Roblox side is ServerScriptService/Systems/RemoteGuard.
local Config = require(script.Parent.Parent.Configs.PerformanceConfig)

local RemoteGuardRules = {}

export type Limit = { burst: number, perSecond: number, reach: number? }
export type Bucket = { tokens: number, last: number, strikes: { number }, mutedUntil: number }

local function isNum(v: any): boolean
	return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

function RemoteGuardRules.limitFor(remoteName: any): Limit
	local l = if type(remoteName) == "string" then (Config.REMOTES :: any)[remoteName] else nil
	return (l or Config.DEFAULT_REMOTE) :: Limit
end

function RemoteGuardRules.newBucket(limit: Limit, now: number): Bucket
	return { tokens = limit.burst, last = now, strikes = {}, mutedUntil = -math.huge }
end

-- Spends one token. Returns true when the call may go on. A rejected call is a strike; too many strikes mute the player.
function RemoteGuardRules.take(bucket: Bucket, limit: Limit, now: number): boolean
	if not isNum(now) then
		return false
	end
	if now < bucket.mutedUntil then
		return false
	end
	local dt = math.max(0, now - bucket.last)
	bucket.last = now
	bucket.tokens = math.min(limit.burst, bucket.tokens + dt * limit.perSecond)
	if bucket.tokens >= 1 then
		bucket.tokens -= 1
		return true
	end
	local strikes = bucket.strikes
	table.insert(strikes, now)
	while #strikes > 0 and now - strikes[1] > Config.ABUSE_WINDOW do
		table.remove(strikes, 1)
	end
	if #strikes >= Config.ABUSE_LIMIT then
		bucket.mutedUntil = now + Config.MUTE_SECONDS
		table.clear(strikes)
	end
	return false
end

-- ===== validators: each takes one argument and returns true when it is acceptable =====
function RemoteGuardRules.isString(maxLen: number?): (any) -> boolean
	local limit = maxLen or Config.MAX_STRING_LENGTH
	return function(v: any): boolean
		return type(v) == "string" and #v <= limit
	end
end

function RemoteGuardRules.isInt(min: number, max: number): (any) -> boolean
	return function(v: any): boolean
		return isNum(v) and v == math.floor(v) and v >= min and v <= max
	end
end

function RemoteGuardRules.isBool(v: any): boolean
	return type(v) == "boolean"
end

function RemoteGuardRules.isFinite(v: any): boolean
	return isNum(v)
end

-- Wraps a validator so that nil is accepted too.
function RemoteGuardRules.optional(check: (any) -> boolean): (any) -> boolean
	return function(v: any): boolean
		return v == nil or check(v)
	end
end

-- Argument check. `validators` is a list, one per argument position. Extra arguments are refused (a client sending
-- more than the server reads is probing). Returns true, or false and the 1-based position that failed (0 = too many).
function RemoteGuardRules.checkArgs(validators: { (any) -> boolean }, args: { any }, argCount: number): (boolean, number?)
	if argCount > #validators then
		return false, 0
	end
	for i, check in validators do
		if not check(args[i]) then
			return false, i
		end
	end
	return true, nil
end

-- Distance check between two {x,y,z} points. A missing point or a non-finite number fails.
function RemoteGuardRules.withinReach(a: any, b: any, maxDistance: number): boolean
	if type(a) ~= "table" or type(b) ~= "table" then
		return false
	end
	if not (isNum(a.x) and isNum(a.y) and isNum(a.z) and isNum(b.x) and isNum(b.y) and isNum(b.z)) then
		return false
	end
	local dx, dy, dz = a.x - b.x, a.y - b.y, a.z - b.z
	return dx * dx + dy * dy + dz * dz <= maxDistance * maxDistance
end

return RemoteGuardRules
