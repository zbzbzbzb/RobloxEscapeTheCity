--!strict
-- Pure client-view maths for the compass markers, the map screen and the pickup hint. No Roblox globals.
-- The server decides WHAT is shown (NavSnapshot); this only places it on screen and decides when a hint may show.
local HintRules = require("./HintRules")
local NavConfig = require("../Configs/Nav/NavConfig")

local NavView = {}

NavView.COMPASS_HALF_ARC = 90 -- degrees either side of the heading that fit on the strip
NavView.ICONS = { vehicle = "🚗", safehouse = "⌂", goal = "★" }

local function heading(dx: number, dz: number): number
	-- Roblox: -Z is north (0), +X is east (90)
	return math.floor(math.deg(math.atan2(dx, -dz)) % 360 + 0.5) % 360
end

-- Horizontal position on the compass strip, 0..1, clamped to the edges (edge = "off to that side").
function NavView.compassFraction(lookHeading: number, bearing: number): (number, boolean)
	local d = (bearing - lookHeading) % 360
	if d > 180 then
		d -= 360
	end
	local clamped = math.clamp(d, -NavView.COMPASS_HALF_ARC, NavView.COMPASS_HALF_ARC)
	return 0.5 + clamped / (NavView.COMPASS_HALF_ARC * 2) * 0.9, clamped ~= d
end

-- Compass rows from a server snapshot, distance recomputed from the player's own position every frame.
-- Order: goal, vehicle, safehouse. A target without a position is skipped (e.g. keycard spot of an unreached zone).
function NavView.compassEntries(snap: any, px: number, pz: number, lookHeading: number): { any }
	local out = {}
	if type(snap) ~= "table" then
		return out
	end
	local function add(kind: string, t: any, label: string)
		if type(t) ~= "table" or type(t.x) ~= "number" or type(t.z) ~= "number" then
			return
		end
		local dx, dz = t.x - px, t.z - pz
		local b = heading(dx, dz)
		local frac, off = NavView.compassFraction(lookHeading, b)
		table.insert(out, {
			kind = kind,
			icon = NavView.ICONS[kind],
			label = label,
			bearing = b,
			distance = math.floor(math.sqrt(dx * dx + dz * dz) + 0.5),
			fraction = frac,
			offStrip = off,
		})
	end
	if snap.goal then
		add("goal", snap.goal, snap.goal.label or "Goal")
	end
	if snap.vehicle then
		add("vehicle", snap.vehicle, snap.vehicle.kind or "Vehicle")
	end
	if snap.safehouse then
		add("safehouse", snap.safehouse, "Safehouse")
	end
	return out
end

function NavView.distanceText(entry: any): string
	return ("%s %s %dm"):format(entry.icon, entry.label, entry.distance)
end

-- Map: world (x,z) -> pixel inside a square of `size` px that shows [-half, half] on both axes. +X right, -Z up.
function NavView.mapPoint(x: number, z: number, half: number, size: number): (number, number)
	return (x / half * 0.5 + 0.5) * size, (z / half * 0.5 + 0.5) * size
end

-- Axis-aligned world box -> pixel rect {x,y,w,h}, clamped to the map square.
function NavView.mapRect(cx: number, cz: number, sx: number, sz: number, half: number, size: number): any
	local x0, y0 = NavView.mapPoint(math.max(cx - sx / 2, -half), math.max(cz - sz / 2, -half), half, size)
	local x1, y1 = NavView.mapPoint(math.min(cx + sx / 2, half), math.min(cz + sz / 2, half), half, size)
	return { x = x0, y = y0, w = math.max(x1 - x0, 0), h = math.max(y1 - y0, 0) }
end

-- Map markers from a snapshot: only what the server sent (discovered safehouses, goal, party, seen vehicles).
function NavView.mapMarkers(snap: any): { any }
	local out = {}
	if type(snap) ~= "table" then
		return out
	end
	local function add(kind: string, t: any, label: string)
		if type(t) == "table" and type(t.x) == "number" and type(t.z) == "number" then
			table.insert(out, { kind = kind, x = t.x, z = t.z, label = label })
		end
	end
	for _, h in snap.safehouses or {} do
		add("safehouse", h, "Safehouse")
	end
	add("goal", snap.goal, if snap.goal then snap.goal.label else "")
	add("vehicle", snap.vehicle, "Nearest vehicle")
	for _, m in snap.party or {} do
		add("party", m, m.name or "Party")
	end
	for _, s in snap.seen or {} do
		add("seen", s, s.kind or "Vehicle")
	end
	return out
end

-- LastInputType name -> hint input type. Unknown types keep the previous one (nil = no change).
function NavView.inputTypeOf(lastInputType: string): string?
	if lastInputType == "Touch" then
		return "Touch"
	elseif string.sub(lastInputType, 1, 7) == "Gamepad" then
		return "Gamepad"
	elseif lastInputType == "Keyboard" or string.sub(lastInputType, 1, 5) == "Mouse" then
		return "Keyboard"
	end
	return nil
end

-- Pickup hint, on the rising edge of "a Take prompt is in reach". Returns the new state, the text to show (or nil),
-- and whether the server should be told (a showing was counted).
function NavView.onPromptShown(state: any, inputType: string, actionText: string): (any, string?, boolean)
	if actionText ~= "Take" and actionText ~= "Swap" then
		return state, nil, false
	end
	if not HintRules.shouldShow(state, inputType) then
		return state, nil, false
	end
	return HintRules.recordShown(state, inputType), HintRules.text(inputType), true
end

-- The server's flags win: a type it reports as no longer shown is stopped locally too.
function NavView.applyServerHints(state: any, hints: any): any
	local s = HintRules.copy(state)
	if type(hints) == "table" then
		for _, t in NavConfig.HINTS.INPUT_TYPES do
			if hints[t] == false then
				s.shown[t] = math.max(s.shown[t], NavConfig.HINTS.MAX_SHOWN)
			end
		end
	end
	return s
end

return NavView
