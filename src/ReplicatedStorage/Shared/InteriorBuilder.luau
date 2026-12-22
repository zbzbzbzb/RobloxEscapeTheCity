--!strict
-- The one shared builder for enterable buildings (pure: no Roblox globals). build() turns a building footprint and one
-- template of Configs/Zones/InteriorsConfig into plain part definitions (floor, walls with a doorway and windows,
-- ceiling, partitions, furniture, lamps) plus rooms, loot spots and the key spot. MapBuilder only instantiates them.
--
-- Local frame: u runs along the road-facing wall, v from the front wall (doorway) to the back wall; both measured
-- inside the walls (0..width, 0..depth). Walls sit inside the building footprint, so the footprint never changes.
local Config = require(script.Parent.Parent.Configs.Zones.InteriorsConfig)

local InteriorBuilder = {}

export type Part = {
	name: string, group: string, size: { number }, position: { number }, color: { number }, materialName: string,
	canCollide: boolean, transparency: number?, lamp: boolean?,
}

local function round(v: number): number
	return math.floor(v * 1000 + 0.5) / 1000
end

-- Inside size of a building footprint (width along the road-facing wall, depth towards the back).
function InteriorBuilder.insideSize(b: any, cfg: any?): (number, number)
	local c = cfg or Config
	local f = b.facing
	local w = if f.x ~= 0 then b.sz else b.sx
	local d = if f.x ~= 0 then b.sx else b.sz
	return w - 2 * c.WALL, d - 2 * c.WALL
end

-- The first (largest) template of `typeName` that fits an inside size of width x depth, or nil.
function InteriorBuilder.pickVariant(typeName: string, width: number, depth: number, cfg: any?): any?
	local c = cfg or Config
	for _, v in c.TEMPLATES[typeName] or {} do
		if width >= v.minWidth and depth >= v.minDepth then
			return v
		end
	end
	return nil
end

-- Smallest inside size any template of the type needs.
function InteriorBuilder.minSize(typeName: string, cfg: any?): (number, number)
	local c = cfg or Config
	local w, d = math.huge, math.huge
	for _, v in c.TEMPLATES[typeName] or {} do
		w, d = math.min(w, v.minWidth), math.min(d, v.minDepth)
	end
	return w, d
end

-- Builds the interior of building `b` ({ x, z, sx, sz, sy, facing = { x, z }, name? }) from `variant`.
-- Returns { parts, rooms, furniture, loot, keySpot, doorway, innerDoors, height, width, depth, toWorld, variant }.
function InteriorBuilder.build(b: any, variant: any, cfg: any?): any
	local c = cfg or Config
	local wall = c.WALL
	local width, depth = InteriorBuilder.insideSize(b, c)
	assert(width >= variant.minWidth and depth >= variant.minDepth, "InteriorBuilder: building too small for " .. variant.id)
	local f = b.facing
	local rx, rz = -f.z, f.x -- "right" as seen from the road
	local H, floorT, ceilT = c.ROOM_HEIGHT, c.FLOOR, c.CEILING
	local height = math.max(b.sy, c.MIN_BUILDING_HEIGHT)
	local S = c.STYLE
	local wallStyle = { color = b.wall and b.wall.color or { 150, 144, 136 }, material = (b.wall and b.wall.material) or "Concrete" }

	-- local (u, v) -> world (x, z)
	local function toWorld(u: number, v: number): (number, number)
		local du, dv = u - width / 2, v - depth / 2
		return b.x + rx * du - f.x * dv, b.z + rz * du - f.z * dv
	end

	local parts: { Part } = {}
	local counts: { [string]: number } = {}
	local function box(group: string, u0: number, u1: number, v0: number, v1: number, y0: number, y1: number, style: any, extra: any?)
		if y1 - y0 < 0.01 or u1 - u0 < 0.01 or v1 - v0 < 0.01 then
			return
		end
		local ax, az = toWorld(u0, v0)
		local bx, bz = toWorld(u1, v1)
		counts[group] = (counts[group] or 0) + 1
		local part: Part = {
			name = ("%s_%d"):format(group, counts[group]),
			group = group,
			size = { round(math.abs(bx - ax)), round(y1 - y0), round(math.abs(bz - az)) },
			position = { round((ax + bx) / 2), round((y0 + y1) / 2), round((az + bz) / 2) },
			color = style.color,
			materialName = style.material,
			canCollide = true,
		}
		if extra then
			for k, v in extra do
				(part :: any)[k] = v
			end
		end
		table.insert(parts, part)
	end

	-- A straight wall run: along = "u" (the wall extends in u at v in [p0, p1]) or "v". Openings are cut out of it.
	local function run(along: string, p0: number, p1: number, a0: number, a1: number, openings: { any }, top: number, style: any, group: string)
		table.sort(openings, function(x, y) return x.a < y.a end)
		local function seg(s0: number, s1: number, y0: number, y1: number, g: string, st: any, extra: any?)
			if along == "u" then
				box(g, s0, s1, p0, p1, y0, y1, st, extra)
			else
				box(g, p0, p1, s0, s1, y0, y1, st, extra)
			end
		end
		local cursor = a0
		for _, o in openings do
			seg(cursor, o.a, 0, top, group, style)
			seg(o.a, o.b, 0, o.bottom, group, style)
			seg(o.a, o.b, o.top, top, group, style)
			if o.glass then
				local mid = (p0 + p1) / 2
				local t = 0.3
				if along == "u" then
					box("Glass", o.a, o.b, mid - t / 2, mid + t / 2, o.bottom, o.top, S.glass, { transparency = c.WINDOW.transparency })
				else
					box("Glass", mid - t / 2, mid + t / 2, o.a, o.b, o.bottom, o.top, S.glass, { transparency = c.WINDOW.transparency })
				end
			end
			cursor = o.b
		end
		seg(cursor, a1, 0, top, group, style)
	end

	-- ===== rooms =====
	local partitionU: { number } = {}
	local partitionV: { number } = {}
	for _, p in variant.partitions do
		table.insert(if p.axis == "u" then partitionU else partitionV, p.at * (if p.axis == "u" then width else depth))
	end
	local rooms: { any } = {}
	local roomById: { [string]: any } = {}
	for _, r in variant.rooms do
		local function edge(fr: number, len: number, lowSide: boolean): number
			local v = fr * len
			if lowSide then
				return if fr > 0 then v + wall / 2 else v
			end
			return if fr < 1 then v - wall / 2 else v
		end
		local room = {
			id = r.id,
			u0 = edge(r.u[1], width, true), u1 = edge(r.u[2], width, false),
			v0 = edge(r.v[1], depth, true), v1 = edge(r.v[2], depth, false),
		}
		table.insert(rooms, room)
		roomById[r.id] = room
	end

	-- ===== shell =====
	box("Floor", -wall, width + wall, -wall, depth + wall, 0, floorT, S.floor)
	box("Ceiling", -wall, width + wall, -wall, depth + wall, H, H + ceilT, S.ceiling)
	box("Fill", -wall, width + wall, -wall, depth + wall, H + ceilT, height, wallStyle)

	local entranceRoom = roomById[variant.entrance.room]
	local doorW, doorH = c.DOOR.width, c.DOOR.height
	local doorC = (entranceRoom.u0 + entranceRoom.u1) / 2
	local doorA, doorB = doorC - doorW / 2, doorC + doorW / 2

	local function windowsFor(wallName: string, len: number, avoid: { { number } }): { any }
		local out = {}
		for _, fr in (variant.windows :: any)[wallName] or {} do
			local centre = fr * len
			local a, bb = centre - c.WINDOW.width / 2, centre + c.WINDOW.width / 2
			local ok = a >= 1 and bb <= len - 1
			for _, av in avoid do
				if a < av[2] + 1 and bb > av[1] - 1 then
					ok = false
				end
			end
			if ok then
				table.insert(out, { a = a, b = bb, bottom = c.WINDOW.bottom, top = c.WINDOW.top, glass = true })
			end
		end
		return out
	end

	-- front (with the doorway), back, left, right
	local frontOpen = { { a = doorA, b = doorB, bottom = 0, top = doorH, glass = false } }
	local frontAvoid = { { doorA, doorB } }
	for _, pu in partitionU do
		table.insert(frontAvoid, { pu - wall / 2, pu + wall / 2 })
	end
	for _, o in windowsFor("front", width, frontAvoid) do
		table.insert(frontOpen, o)
	end
	run("u", -wall, 0, -wall, width + wall, frontOpen, H, wallStyle, "Wall")
	local backAvoid = {}
	for _, pu in partitionU do
		table.insert(backAvoid, { pu - wall / 2, pu + wall / 2 })
	end
	run("u", depth, depth + wall, -wall, width + wall, windowsFor("back", width, backAvoid), H, wallStyle, "Wall")
	local sideAvoid = {}
	for _, pv in partitionV do
		table.insert(sideAvoid, { pv - wall / 2, pv + wall / 2 })
	end
	run("v", -wall, 0, 0, depth, windowsFor("left", depth, sideAvoid), H, wallStyle, "Wall")
	run("v", width, width + wall, 0, depth, windowsFor("right", depth, sideAvoid), H, wallStyle, "Wall")

	-- ===== partitions =====
	local innerDoors: { any } = {}
	for _, p in variant.partitions do
		local len = if p.axis == "u" then depth else width
		local at = p.at * (if p.axis == "u" then width else depth)
		local openings = {}
		for _, d in p.doors do
			local half = c.INNER_DOOR.width / 2
			local centre = math.clamp(d.at * len, half + wall / 2, len - half - wall / 2)
			table.insert(openings, { a = centre - half, b = centre + half, bottom = 0, top = c.INNER_DOOR.height, glass = false })
			local x, z
			if p.axis == "u" then
				x, z = toWorld(at, centre)
			else
				x, z = toWorld(centre, at)
			end
			local clear = if p.axis == "u"
				then { u0 = at - 3, u1 = at + 3, v0 = centre - half, v1 = centre + half }
				else { u0 = centre - half, u1 = centre + half, v0 = at - 3, v1 = at + 3 }
			table.insert(innerDoors, { x = x, z = z, width = c.INNER_DOOR.width, height = c.INNER_DOOR.height, axis = p.axis, at = at, centre = centre, clearLocal = clear })
		end
		if p.axis == "u" then
			run("v", at - wall / 2, at + wall / 2, 0, depth, openings, H, S.partition, "Partition")
		else
			run("u", at - wall / 2, at + wall / 2, 0, width, openings, H, S.partition, "Partition")
		end
	end

	-- ===== furniture =====
	local furniture: { any } = {}
	local loot: { any } = {}
	local keySpot: any = nil
	for index, item in variant.furniture do
		local def = c.FURNITURE[item.kind]
		assert(def, "InteriorBuilder: unknown furniture " .. tostring(item.kind))
		local room = roomById[item.room]
		local fw, fd = def.footprint[1], def.footprint[2]
		local wallName = item.wall
		-- furniture space (a along the wall, b out from it) -> local (u, v)
		local function place(a: number, bb: number, uc: number, vc: number, wallV: number, wallU: number): (number, number)
			if wallName == "back" or wallName == "centre" then
				return uc + a, wallV - bb
			elseif wallName == "front" then
				return uc + a, wallV + bb
			elseif wallName == "left" then
				return wallU + bb, vc + a
			end
			return wallU - bb, vc + a
		end
		local uc, vc = 0, 0
		local wallV, wallU = 0, 0
		local alongWidth = wallName == "back" or wallName == "front" or wallName == "centre"
		if wallName == "centre" then
			uc = room.u0 + (room.u1 - room.u0) * (item.fu or 0.5)
			wallV = room.v0 + (room.v1 - room.v0) * (item.fv or 0.5) + fd / 2
		elseif alongWidth then
			local lo, hi = room.u0 + fw / 2 + 0.1, room.u1 - fw / 2 - 0.1
			uc = lo + (hi - lo) * (item.along or 0.5)
			wallV = if wallName == "back" then room.v1 - 0.05 else room.v0 + 0.05
		else
			local lo, hi = room.v0 + fw / 2 + 0.1, room.v1 - fw / 2 - 0.1
			vc = lo + (hi - lo) * (item.along or 0.5)
			wallU = if wallName == "left" then room.u0 + 0.05 else room.u1 - 0.05
		end
		for _, p in def.parts do
			local pu, pv = place(p.a, p.b, uc, vc, wallV, wallU)
			local su, sv = if alongWidth then p.size[1] else p.size[3], if alongWidth then p.size[3] else p.size[1]
			local sy = p.size[2]
			box("Furniture", pu - su / 2, pu + su / 2, pv - sv / 2, pv + sv / 2, floorT + p.y - sy / 2, floorT + p.y + sy / 2,
				{ color = p.color, material = p.material }, { furniture = index, kind = item.kind })
		end
		-- footprint rectangle in local space
		local ua, va = place(-fw / 2, 0, uc, vc, wallV, wallU)
		local ub, vb = place(fw / 2, fd, uc, vc, wallV, wallU)
		local entry = {
			index = index, kind = item.kind, room = item.room,
			u0 = math.min(ua, ub), u1 = math.max(ua, ub), v0 = math.min(va, vb), v1 = math.max(va, vb),
			surface = round(floorT + def.surface),
		}
		table.insert(furniture, entry)
		local function spot(a: number): any
			local su, sv = place(a, fd / 2, uc, vc, wallV, wallU)
			local x, z = toWorld(su, sv)
			return { x = round(x), y = entry.surface, z = round(z), u = su, v = sv }
		end
		local both = item.loot ~= nil and item.key == true
		if item.loot then
			local s = spot(if both then -fw * 0.22 else 0)
			s.theme, s.support, s.furniture, s.room = item.loot, "furniture", index, item.room
			table.insert(loot, s)
		end
		if item.key then
			local s = spot(if both then fw * 0.22 else 0)
			s.support, s.furniture, s.room = "furniture", index, item.room
			keySpot = s
		end
	end
	for _, fl in variant.floorLoot do
		local room = roomById[fl.room]
		local u = room.u0 + (room.u1 - room.u0) * fl.fu
		local v = room.v0 + (room.v1 - room.v0) * fl.fv
		local x, z = toWorld(u, v)
		table.insert(loot, { x = round(x), y = floorT, z = round(z), u = u, v = v, theme = fl.theme, support = "floor", room = fl.room })
	end

	-- ===== lamps (one per room, dim; MapBuilder adds the PointLight) =====
	for _, room in rooms do
		local u, v = (room.u0 + room.u1) / 2, (room.v0 + room.v1) / 2
		box("Lamp", u - 0.6, u + 0.6, v - 0.6, v + 0.6, H - 0.3, H, S.lamp, { canCollide = false, lamp = true })
	end

	-- ===== world-space results =====
	local function worldRect(r: any): any
		local ax, az = toWorld(r.u0, r.v0)
		local bx, bz = toWorld(r.u1, r.v1)
		return { x0 = math.min(ax, bx), x1 = math.max(ax, bx), z0 = math.min(az, bz), z1 = math.max(az, bz) }
	end
	for _, room in rooms do
		local w = worldRect(room)
		room.x0, room.x1, room.z0, room.z1 = w.x0, w.x1, w.z0, w.z1
		local cx, cz = toWorld((room.u0 + room.u1) / 2, (room.v0 + room.v1) / 2)
		room.cx, room.cz = cx, cz
	end
	for _, fu in furniture do
		local w = worldRect(fu)
		fu.x0, fu.x1, fu.z0, fu.z1 = w.x0, w.x1, w.z0, w.z1
	end
	for _, dd in innerDoors do
		dd.clear = worldRect(dd.clearLocal)
	end
	local entranceClear = worldRect({ u0 = doorA, u1 = doorB, v0 = 0, v1 = 3 })
	local dx, dz = toWorld(doorC, 0)
	local ox, oz = toWorld(doorC, -wall - 3)
	return {
		variant = variant, parts = parts, rooms = rooms, furniture = furniture, loot = loot, keySpot = keySpot,
		doorway = { x = dx, z = dz, width = doorW, height = doorH, clear = entranceClear, outsideX = ox, outsideZ = oz, facing = f },
		innerDoors = innerDoors, height = height, width = width, depth = depth, toWorld = toWorld,
	}
end

return InteriorBuilder
