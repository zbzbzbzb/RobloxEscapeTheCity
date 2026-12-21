--!strict
-- Pure HUD rules for the zone banner, danger pill, compass and exit hint. No Roblox services.
-- Health/armour, ammo, the night countdown and the boss bar live in their own HUD scripts; not here.
-- Zone names/order mirror Configs/Zones/*Config (tests/Hud.spec.luau checks they agree).

local ZoneMap = require(script.Parent.ZoneMap)

local HudRules = {}

export type Danger = { level: number, label: string, color: { number } }
export type Banner = { title: string, subtitle: string, color: { number } }
export type ExitHint = { bearing: number, cardinal: string, distance: number, text: string }

HudRules.GATE_X = ZoneMap.WALL_INNER -- the Gate opening is in the +X wall at z = 0
HudRules.GATE_Z = 0

local ZONES: { [string]: { title: string, order: number, color: { number } } } = {
	Downtown = { title = "Downtown", order = 1, color = { 200, 200, 210 } },
	Suburbs = { title = "The Suburbs", order = 2, color = { 120, 170, 100 } },
	Industrial = { title = "Industrial District", order = 3, color = { 150, 150, 130 } },
	Wastes = { title = "The Wastes", order = 4, color = { 90, 110, 60 } },
	DeadZone = { title = "Dead Zone", order = 5, color = { 120, 50, 50 } },
	Gate = { title = "The Gate", order = 6, color = { 230, 190, 60 } },
}
-- Zones whose monsters come at night only (DayNightConfig.DANGER_ZONES_AT_NIGHT).
local NIGHT_ONLY: { [string]: boolean } = { Downtown = true, Suburbs = true, Industrial = true }
-- Zones where monsters are out day and night.
local ALWAYS: { [string]: boolean } = { Wastes = true, DeadZone = true, Gate = true }

local LABELS = { "Safe", "Low", "Moderate", "High", "Deadly" }
local COLORS: { { number } } = {
	{ 90, 200, 90 },
	{ 170, 210, 70 },
	{ 240, 200, 50 },
	{ 240, 120, 40 },
	{ 220, 40, 40 },
}

function HudRules.zoneNames(): { string }
	local out = {}
	for name in ZONES do
		table.insert(out, name)
	end
	table.sort(out, function(a, b)
		return ZONES[a].order < ZONES[b].order
	end)
	return out
end

-- Danger 1..5 for a zone and DayPhase ("day"|"dusk"|"night"|"dawn").
-- Base = ring number (Gate = 5). Night-only zones are one lower by day/dawn (never below 1);
-- every zone is one higher at night (max 5). Unknown zone: level 0, "Unknown".
function HudRules.dangerLevel(zone: any, phase: any): Danger
	local z = if type(zone) == "string" then ZONES[zone] else nil
	if not z then
		return { level = 0, label = "Unknown", color = { 150, 150, 150 } }
	end
	local level = math.min(z.order, 5)
	if phase == "night" then
		level += 1
	elseif NIGHT_ONLY[zone :: string] and (phase == "day" or phase == "dawn") then
		level -= 1
	end
	level = math.clamp(level, 1, 5)
	return { level = level, label = LABELS[level], color = COLORS[level] }
end

function HudRules.isAlwaysDangerous(zone: string): boolean
	return ALWAYS[zone] == true
end

-- Banner for entering `zone` from `old`. nil when nothing should show (unknown zone, or same zone).
function HudRules.zoneBanner(zone: any, old: any): Banner?
	if type(zone) ~= "string" or zone == old then
		return nil
	end
	local z = ZONES[zone]
	if not z then
		return nil
	end
	local sub
	if zone == "Gate" then
		sub = "The way out"
	else
		sub = ("Zone %d of 5"):format(z.order)
	end
	return { title = z.title, subtitle = sub, color = z.color }
end

local CARDINALS = { "N", "NE", "E", "SE", "S", "SW", "W", "NW" }

function HudRules.cardinal(deg: number): string
	local d = deg % 360
	return CARDINALS[(math.floor((d + 22.5) / 45) % 8) + 1]
end

-- Compass heading in whole degrees [0,360) for a look/direction vector on the XZ plane.
-- Roblox convention: -Z is north (0), +X is east (90). Returns heading, cardinal. A zero vector gives 0, "N".
function HudRules.compassHeading(lookX: number, lookZ: number): (number, string)
	if lookX == 0 and lookZ == 0 then
		return 0, "N"
	end
	local deg = math.deg(math.atan2(lookX, -lookZ)) % 360
	local whole = math.floor(deg + 0.5) % 360
	return whole, HudRules.cardinal(whole)
end

-- Which way is out: bearing/distance from (px,pz) to the Gate, and a text such as "Exit: E 1,234 studs".
function HudRules.exitHint(px: number, pz: number): ExitHint
	local dx, dz = HudRules.GATE_X - px, HudRules.GATE_Z - pz
	local dist = math.floor(math.sqrt(dx * dx + dz * dz) + 0.5)
	local bearing, card = HudRules.compassHeading(dx, dz)
	local text
	if dist <= 40 then
		text = "Exit: you are at the Gate"
	else
		-- thousands separator
		local s = tostring(dist)
		while true do
			local n, k = string.gsub(s, "^(-?%d+)(%d%d%d)", "%1,%2")
			s = n
			if k == 0 then
				break
			end
		end
		text = ("Exit: %s %s studs"):format(card, s)
	end
	return { bearing = bearing, cardinal = card, distance = dist, text = text }
end

-- Signed angle in [-180,180] from the player's heading to a bearing (for placing a marker on the compass strip).
function HudRules.relativeAngle(heading: number, bearing: number): number
	local d = (bearing - heading) % 360
	if d > 180 then
		d -= 360
	end
	return d
end

return HudRules
