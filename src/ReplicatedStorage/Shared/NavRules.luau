--!strict
-- Pure marker rules: nearest target and the current goal. No Roblox services.
local NavConfig = require("../Configs/Nav/NavConfig")

export type Target = { id: string, x: number, z: number }
export type Origin = { x: number, z: number }

local NavRules = {}
NavRules.CONFIG = NavConfig

local function valid(t: any): boolean
	return type(t) == "table" and type(t.x) == "number" and type(t.z) == "number" and t.x == t.x and t.z == t.z
end

function NavRules.distance(a: Origin, b: Origin): number
	local dx, dz = a.x - b.x, a.z - b.z
	return math.sqrt(dx * dx + dz * dz)
end

-- Nearest target to origin, or nil, nil when the list is empty/nil or origin is bad. Malformed entries are skipped.
-- Tie-break (equal distance): lower id (string compare), then earlier position in the list.
function NavRules.nearest(origin: Origin, targets: { Target }?): (Target?, number?)
	if not valid(origin) or type(targets) ~= "table" then
		return nil, nil
	end
	local best: Target? = nil
	local bestD = math.huge
	for _, t in targets do
		if valid(t) then
			local d = NavRules.distance(origin, t)
			if d < bestD or (d == bestD and best ~= nil and tostring(t.id) < tostring(best.id)) then
				best, bestD = t, d
			end
		end
	end
	if best == nil then
		return nil, nil
	end
	return best, bestD
end

-- Stage of the player: { hasKeycard = boolean, escaped = boolean, done = boolean }.
-- No keycard -> find it; keycard held, escaped or done -> no goal (kind "None"): the player finds the gate themselves.
function NavRules.goal(stage: any): { kind: string, label: string }
	if type(stage) ~= "table" or stage.escaped == true or stage.done == true or stage.hasKeycard == true then
		return { kind = "None", label = "" }
	end
	return NavConfig.GOAL.FIND_KEYCARD
end

-- Marker text such as "Find the keycard 120 m"; distance rounded to whole studs.
function NavRules.label(name: string, dist: number?): string
	if dist == nil then
		return name
	end
	return ("%s %d"):format(name, math.floor(dist + 0.5))
end

return NavRules
