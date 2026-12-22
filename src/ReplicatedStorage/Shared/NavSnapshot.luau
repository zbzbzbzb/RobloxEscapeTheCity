--!strict
-- Pure builder of the per-player marker payload. The server passes in only what the player may see; this module
-- never reads gate codes or notes, and it copies out a fixed set of fields so nothing else can leak into a payload.
local NavRules = require("./NavRules")

local NavSnapshot = {}

-- A zone is open to the player when it is the first zone or the `to` side of an open gate.
function NavSnapshot.zoneUnlocked(zone: string, firstZone: string, gates: { any }, isOpen: (string) -> boolean): boolean
	if zone == firstZone then
		return true
	end
	for _, g in gates do
		if g.to == zone and isOpen(g.id) then
			return true
		end
	end
	return false
end

local function pt(t: any, extra: { [string]: any }?): any
	local o: any = { x = math.floor(t.x * 10 + 0.5) / 10, z = math.floor(t.z * 10 + 0.5) / 10 }
	for k, v in extra or {} do
		o[k] = v
	end
	return o
end

-- input = { origin={x,z}, vehicles={ {id,x,z,kind} }, houses={ {id,x,z,name} } (already filtered to discovered safehouses),
--   stage={hasKeycard,escaped,done}, keycard={x,z}? (nil while its zone is not reached),
--   party={ {id,name,x,z} }, seen={ {id,x,z,kind} }, hints={ [inputType]=boolean } }
function NavSnapshot.build(input: any): any
	local origin = input.origin
	local out: any = { safehouses = {}, party = {}, seen = {}, hints = {} }
	local v, vd = NavRules.nearest(origin, input.vehicles)
	if v and vd then
		out.vehicle = pt(v, { kind = v.kind, d = math.floor(vd + 0.5) })
	end
	local h, hd = NavRules.nearest(origin, input.houses)
	if h and hd then
		out.safehouse = pt(h, { name = h.name, d = math.floor(hd + 0.5) })
	end
	for _, house in input.houses or {} do
		table.insert(out.safehouses, pt(house, { name = house.name }))
	end
	local goal = NavRules.goal(input.stage)
	local target = if goal.kind == "FindKeycard" then input.keycard else nil
	if goal.kind ~= "None" then
		out.goal = { kind = goal.kind, label = goal.label }
		if target and type(target.x) == "number" then
			out.goal.x, out.goal.z = pt(target).x, pt(target).z
			out.goal.d = math.floor(NavRules.distance(origin, target) + 0.5)
		end
	end
	for _, m in input.party or {} do
		table.insert(out.party, pt(m, { id = m.id, name = m.name }))
	end
	for _, s in input.seen or {} do
		table.insert(out.seen, pt(s, { id = s.id, kind = s.kind }))
	end
	for k, b in input.hints or {} do
		out.hints[k] = b == true
	end
	return out
end

return NavSnapshot
