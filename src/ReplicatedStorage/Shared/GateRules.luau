--!strict
-- Pure rules for zone gates (escape-room barriers). No Roblox globals, no Instances.
-- ZoneGateService owns the world; every decision is made here.

local GateRules = {}

local KINDS = { Keycard = true, Code = true, Power = true, Bridge = true }
local SCOPES = { Player = true, World = true }

local function isNumber(v: any): boolean
	return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function isXZ(v: any): boolean
	return type(v) == "table" and isNumber(v.x) and isNumber(v.z)
end

-- Structural check. Returns a list of error strings (empty = fine).
-- `zones` (optional) = zone names centre to edge; `zoneAt(x, z)` (optional) is used to check positions lie in the `from` zone.
function GateRules.validate(config: any, zones: { string }?, zoneAt: ((number, number) -> string?)?): { string }
	local errors: { string } = {}
	local function err(msg: string)
		table.insert(errors, msg)
	end
	if type(config) ~= "table" or type(config.GATES) ~= "table" then
		return { "config.GATES missing" }
	end
	zones = zones or { "Downtown", "Suburbs", "Industrial", "Wastes", "DeadZone", "Gate" }
	local index: { [string]: number } = {}
	for i, z in zones :: { string } do
		index[z] = i
	end
	for _, field in { "INTERACT_RANGE", "RATE_SECONDS", "CODE_MAX_ATTEMPTS", "CODE_LOCKOUT_SECONDS", "PUSHBACK_MARGIN" } do
		if not isNumber(config[field]) or config[field] <= 0 then
			err("config." .. field .. " must be a positive number")
		end
	end
	if #config.GATES ~= 4 then
		err(("expected exactly 4 gates, got %d"):format(#config.GATES))
	end
	local ids: { [string]: boolean } = {}
	local kinds: { [string]: boolean } = {}
	local boundaries: { [number]: boolean } = {}
	for n, g in ipairs(config.GATES) do
		local tag = ("gate %d"):format(n)
		if type(g) ~= "table" then
			err(tag .. " is not a table")
			continue
		end
		if type(g.id) ~= "string" or g.id == "" then
			err(tag .. " needs an id")
		elseif ids[g.id] then
			err(tag .. " duplicate id " .. g.id)
		else
			ids[g.id] = true
			tag = g.id
		end
		if not KINDS[g.kind] then
			err(tag .. " has unknown kind " .. tostring(g.kind))
		else
			kinds[g.kind] = true
		end
		if not SCOPES[g.scope] then
			err(tag .. " has unknown scope " .. tostring(g.scope))
		end
		local fi, ti = index[g.from], index[g.to]
		if not fi or not ti then
			err(tag .. " from/to is not a known zone")
		elseif ti ~= fi + 1 then
			err(tag .. " must connect two neighbouring zones")
		elseif boundaries[fi] then
			err(tag .. " duplicates a boundary")
		else
			boundaries[fi] = true
			if fi ~= n then
				err(tag .. " is out of order (gates run centre to edge)")
			end
		end
		if not isXZ(g.barrier) or not isNumber(g.barrier.sx) or not isNumber(g.barrier.sz) then
			err(tag .. " needs barrier {x,z,sx,sz}")
		end
		if not isXZ(g.control) then
			err(tag .. " needs control {x,z}")
		end
		if g.kind == "Keycard" or g.kind == "Power" or g.kind == "Bridge" then
			if type(g.key) ~= "string" or g.key == "" then
				err(tag .. " needs a key name")
			end
			if not isXZ(g.keyPickup) then
				err(tag .. " needs keyPickup {x,z}")
			end
		end
		if g.kind == "Power" and (not isNumber(g.fuseCount) or g.fuseCount < 1 or type(g.fuses) ~= "table" or #g.fuses ~= g.fuseCount) then
			err(tag .. " needs fuseCount >= 1 and that many fuses")
		end
		if g.kind == "Bridge" then
			if not isNumber(g.leverHoldSeconds) or g.leverHoldSeconds <= 0 then
				err(tag .. " needs leverHoldSeconds > 0")
			end
			if not ids[g.requiresGate] or g.requiresGate == g.id then
				err(tag .. " requiresGate must name an earlier gate")
			end
		end
		if g.kind == "Code" then
			if not GateRules.isValidCode(g.code) then
				err(tag .. " code must be a 4-digit string")
			end
			if type(g.notes) ~= "table" or #g.notes ~= 4 then
				err(tag .. " needs 4 notes")
			else
				local seen: { [number]: boolean } = {}
				for _, note in ipairs(g.notes) do
					if not isXZ(note) or type(note.text) ~= "string" or not string.find(note.text, "%s", 1, true) then
						err(tag .. " has a note without x/z or a %s in its text")
					elseif seen[note.position] or type(note.position) ~= "number" or note.position < 1 or note.position > 4 then
						err(tag .. " notes must cover digit positions 1-4 once each")
					else
						seen[note.position] = true
					end
				end
			end
		end
		if zoneAt and fi then
			local want = g.from
			local spots = { g.control, g.keyPickup }
			if type(g.fuses) == "table" then
				for _, f in ipairs(g.fuses) do
					table.insert(spots, f)
				end
			end
			table.insert(spots, g.lever)
			if g.notes then
				for _, note in ipairs(g.notes) do
					table.insert(spots, note)
				end
			end
			for _, spot in spots do
				if isXZ(spot) and zoneAt(spot.x, spot.z) ~= want then
					err(("%s: a puzzle spot (%s, %s) is not in %s"):format(tag, tostring(spot.x), tostring(spot.z), want))
				end
			end
		end
	end
	for _, needed in { "Keycard", "Code", "Power", "Bridge" } do
		if not kinds[needed] then
			err("no gate of kind " .. needed)
		end
	end
	return errors
end

-- A code is valid only as a string of exactly four ASCII digits.
function GateRules.isValidCode(value: any): boolean
	return type(value) == "string" and #value == 4 and string.match(value, "^%d%d%d%d$") ~= nil
end

function GateRules.codeMatches(submitted: any, expected: any): boolean
	if not GateRules.isValidCode(submitted) or not GateRules.isValidCode(expected) then
		return false
	end
	local diff = 0
	for i = 1, 4 do
		if string.byte(submitted :: string, i) ~= string.byte(expected :: string, i) then
			diff += 1
		end
	end
	return diff == 0
end

-- Text of a note: the digit at `position` of `code` is filled into the note's "%s".
function GateRules.noteText(code: string, position: number, text: string): string
	local digit = string.sub(code, position, position)
	return (string.gsub(text, "%%s", digit))
end

-- Shared gate for every prompt/remote: (true, "") or (false, reason). `sinceLast` = seconds since the player's last accepted action.
function GateRules.canInteract(distance: any, range: any, alive: any, downed: any, sinceLast: any, minInterval: any): (boolean, string)
	if not isNumber(distance) or not isNumber(range) or not isNumber(minInterval) then
		return false, "bad number"
	end
	if alive ~= true or downed == true then
		return false, "not alive"
	end
	if distance > range then
		return false, "too far"
	end
	if isNumber(sinceLast) and sinceLast < minInterval then
		return false, "too fast"
	end
	return true, ""
end

-- Wrong-code tracking. state = { fails = n, lockedUntil = t }. Returns the new state and whether the attempt may be checked.
function GateRules.codeAttempt(state: any, now: number, maxAttempts: number, lockoutSeconds: number, correct: boolean): ({ fails: number, lockedUntil: number }, boolean)
	local fails = if type(state) == "table" and isNumber(state.fails) then state.fails else 0
	local lockedUntil = if type(state) == "table" and isNumber(state.lockedUntil) then state.lockedUntil else 0
	if now < lockedUntil then
		return { fails = fails, lockedUntil = lockedUntil }, false
	end
	if correct then
		return { fails = 0, lockedUntil = 0 }, true
	end
	fails += 1
	if fails >= maxAttempts then
		return { fails = 0, lockedUntil = now + lockoutSeconds }, true
	end
	return { fails = fails, lockedUntil = 0 }, true
end

-- Position of a zone in the gate order (1 = first zone). Unknown zone -> nil.
function GateRules.zoneIndex(zone: any, zones: { string }): number?
	for i, z in zones do
		if z == zone then
			return i
		end
	end
	return nil
end

-- Which gate keeps `zone` locked? `open` = { [gateId] = true }. Returns (allowed, blockingGate or nil).
-- A zone needs every gate with an index below it to be open ("Gate" after DeadZone needs all four).
function GateRules.checkZone(config: any, zone: any, open: { [string]: boolean }, zones: { string }?): (boolean, any)
	local list = zones or { "Downtown", "Suburbs", "Industrial", "Wastes", "DeadZone", "Gate" }
	local idx = GateRules.zoneIndex(zone, list)
	if not idx then
		return true, nil -- unknown zone: nothing to enforce
	end
	for n, g in ipairs(config.GATES) do
		if n < idx and open[g.id] ~= true then
			return false, g
		end
	end
	return true, nil
end

-- Furthest zone name the player may stand in, given open gates.
function GateRules.highestAllowedZone(config: any, open: { [string]: boolean }, zones: { string }?): string
	local list = zones or { "Downtown", "Suburbs", "Industrial", "Wastes", "DeadZone", "Gate" }
	local best = 1
	for n, g in ipairs(config.GATES) do
		if open[g.id] == true and best == n then
			best = n + 1
		end
	end
	return list[best]
end

-- The gate on the boundary from -> to (nil if there is none).
function GateRules.gateForBoundary(config: any, fromZone: any, toZone: any): any
	for _, g in ipairs(config.GATES) do
		if g.from == fromZone and g.to == toZone then
			return g
		end
	end
	return nil
end

-- A zone is reachable only if every gate inward of it is open. Rings cannot be skipped.
function GateRules.canEnterZone(config: any, zone: any, openGates: { [string]: boolean }, zones: { string }?): boolean
	local ok = GateRules.checkZone(config, zone, openGates or {}, zones)
	return ok
end

-- rand(lo, hi) -> integer in [lo, hi] (e.g. Random.new():NextInteger). Always returns exactly 4 digits.
function GateRules.makeCode(rand: (number, number) -> number): string
	local out = ""
	for _ = 1, 4 do
		local d = math.floor(tonumber(rand(0, 9)) or 0)
		out ..= tostring(math.clamp(d, 0, 9))
	end
	return out
end

-- Exactly 4 ASCII digits and equal to the code. Anything else (numbers, 5 digits, spaces, "12a4") is rejected.
function GateRules.checkCode(input: any, code: any): boolean
	return GateRules.codeMatches(input, code)
end

-- Substation puzzle. state = { fuses = n inserted, needed = n, powered = bool }. action = "fuse" | "switch".
-- A switch pulled before all fuses are in does nothing (no power). Returns a new state; the input is not changed.
function GateRules.powerStep(state: any, action: any): { fuses: number, needed: number, powered: boolean }
	local needed = if type(state) == "table" and isNumber(state.needed) and state.needed >= 1 then state.needed else 1
	local fuses = if type(state) == "table" and isNumber(state.fuses) then state.fuses else 0
	local powered = type(state) == "table" and state.powered == true
	if powered then
		return { fuses = fuses, needed = needed, powered = true }
	end
	if action == "fuse" then
		fuses = math.min(needed, fuses + 1)
	elseif action == "switch" and fuses >= needed then
		powered = true
	end
	return { fuses = fuses, needed = needed, powered = powered }
end

-- May this player work the gate's puzzle now? Checks dependency, keycard (player attribute Key_<id>) and range.
-- distance may be nil to skip the range check. Returns (true, "") or (false, reason).
function GateRules.canOperate(gate: any, openGates: { [string]: boolean }, playerAttrs: any, distance: any): (boolean, string)
	if type(gate) ~= "table" then
		return false, "no gate"
	end
	if openGates and openGates[gate.id] == true then
		return false, "already open"
	end
	if gate.requiresGate ~= nil and not (openGates and openGates[gate.requiresGate] == true) then
		return false, "no power"
	end
	if gate.kind == "Keycard" or gate.kind == "Bridge" then
		local attrs = if type(playerAttrs) == "table" then playerAttrs else {}
		if gate.key ~= nil and attrs["Key_" .. gate.key] ~= true then
			return false, "missing key"
		end
	end
	if distance ~= nil then
		local range = if isNumber(gate.promptRange) then gate.promptRange else 10
		if not isNumber(distance) or distance > range then
			return false, "too far"
		end
	end
	return true, ""
end

-- Where to put a trespasser: the same ray from the centre, scaled so max(|x|,|z|) = outerHalf - margin.
-- Never returns a point further out than the input.
function GateRules.pushBack(x: number, z: number, outerHalf: number, margin: number): (number, number)
	local m = math.max(math.abs(x), math.abs(z))
	local target = outerHalf - margin
	if m <= target or m == 0 then
		return x, z
	end
	local f = target / m
	return x * f, z * f
end

return GateRules
