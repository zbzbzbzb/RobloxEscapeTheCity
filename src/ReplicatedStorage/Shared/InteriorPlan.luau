--!strict
-- Pure, seeded choice of the enterable buildings (no Roblox globals) and the registry the services read.
--
-- generate(opts) -> { zones = { [zone] = { entries } }, counts, keySpots, keycard }
--   opts.seed        same seed and same buildings give the same plan
--   opts.buildings   { [zone] = { building } } as recorded by MapBuilder ({ x, z, sx, sy, sz, facing, wall, ... })
--   opts.keySpots    VehicleSpawnConfig.KEYS ({ [id] = { zone, spots = { { place, x, z } } } })
--   opts.gates       ZoneGatesConfig.GATES (the gate whose spot is "PoliceStation" has keyPickup)
-- An entry: { zone, index (into buildings[zone]), type, role?, built = InteriorBuilder.build(...) }.
-- About FRACTION of each zone's buildings is enterable. The police station is the building nearest the configured
-- keycard position that is big enough for a two-room station; each configured key spot (a Garage or House) gets the
-- nearest free building and that type, so the key is always inside a garage / house.
local Config = require(script.Parent.Parent.Configs.Zones.InteriorsConfig)
local Builder = require(script.Parent.InteriorBuilder)

local InteriorPlan = {}

local MOD = 2147483647
local function makeRng(seed: number)
	local state = (math.floor(seed) * 2654435761 + 4242) % MOD
	if state == 0 then
		state = 1
	end
	return function(): number
		state = (state * 48271) % MOD
		return state / MOD
	end
end

local function dist2(b: any, x: number, z: number): number
	return (b.x - x) ^ 2 + (b.z - z) ^ 2
end

-- Nearest free building to (x, z) that fits `typeName`; prefers those that fit `preferW` if given.
local function nearestFree(list: { any }, taken: { [number]: any }, x: number, z: number, typeName: string, preferW: number?): number?
	local minW, minD = Builder.minSize(typeName)
	local best, bestD, bestPref = nil, math.huge, false
	for i, b in list do
		if not taken[i] then
			local w, d = Builder.insideSize(b)
			if w >= minW and d >= minD then
				local pref = preferW == nil or w >= preferW
				local dd = dist2(b, x, z)
				if (pref and not bestPref) or (pref == bestPref and dd < bestD) then
					best, bestD, bestPref = i, dd, pref
				end
			end
		end
	end
	return best
end

local TYPE_ORDER = { "shop", "house", "garage", "clinic" }

function InteriorPlan.quota(zone: string, count: number): number
	return math.floor(count * Config.FRACTION + 0.5)
end

function InteriorPlan.generate(opts: any): any
	local rng = makeRng(opts.seed or 0)
	local out = { zones = {} :: { [string]: { any } }, counts = {} :: { [string]: any }, keySpots = {} :: { [string]: { [number]: any } }, keycard = nil :: any }
	for _, zone in Config.ZONES do
		local list: { any } = opts.buildings[zone] or {}
		local taken: { [number]: any } = {}
		local quota = InteriorPlan.quota(zone, #list)

		-- the police station (one, in Config.POLICE.zone)
		if zone == Config.POLICE.zone and #list > 0 then
			local at = { x = 0, z = 0 }
			for _, g in opts.gates or {} do
				if g.spot == "PoliceStation" and g.keyPickup then
					at = g.keyPickup
					out.keycardGate = g.key
				end
			end
			local pw = Builder.minSize("police")
			local police = Builder.pickVariant("police", 999, 999)
			pw = if police then police.minWidth else pw
			local i = nearestFree(list, taken, at.x, at.z, "police", pw)
			if i then
				taken[i] = { type = "police", role = "police" }
			end
		end
		-- key spots: the nearest free building becomes the garage / house the config names
		for _, id in InteriorPlan.sortedKeyIds(opts.keySpots) do
			local def = opts.keySpots[id]
			if def.zone == zone then
				for n, s in def.spots do
					local typeName = string.lower(s.place)
					if Config.TEMPLATES[typeName] then
						local i = nearestFree(list, taken, s.x, s.z, typeName, nil)
						if i then
							taken[i] = { type = typeName, role = "key", keyId = id, spot = n }
						end
					end
				end
			end
		end

		-- the rest of the quota: types by MIX share (largest remainder), placed on a seeded shuffle of the free buildings
		local have = 0
		local haveByType: { [string]: number } = {}
		for _, t in taken do
			have += 1
			haveByType[t.type] = (haveByType[t.type] or 0) + 1
		end
		quota = math.max(quota, have)
		local mix = Config.MIX[zone] or {}
		local total = 0
		for _, w in mix do
			total += w
		end
		local want: { [string]: number } = {}
		local fracs = {}
		local given = 0
		for _, t in TYPE_ORDER do
			local share = (mix[t] or 0) / math.max(total, 1) * quota
			want[t] = math.floor(share)
			given += want[t]
			table.insert(fracs, { t = t, f = share - math.floor(share) })
		end
		table.sort(fracs, function(a, b) return a.f > b.f end)
		local k = 1
		while given < quota and #fracs > 0 do
			want[fracs[k].t] += 1
			given += 1
			k = k % #fracs + 1
		end
		local sequence: { string } = {}
		for _, t in TYPE_ORDER do
			for _ = 1, math.max(0, want[t] - (haveByType[t] or 0)) do
				table.insert(sequence, t)
			end
		end
		local free: { number } = {}
		for i = 1, #list do
			if not taken[i] then
				table.insert(free, i)
			end
		end
		for i = #free, 2, -1 do
			local j = 1 + math.floor(rng() * i)
			free[i], free[j] = free[j], free[i]
		end
		local cursor = 1
		for _, t in sequence do
			-- take the next shuffled building that fits this type
			while cursor <= #free do
				local i = free[cursor]
				cursor += 1
				local w, d = Builder.insideSize(list[i])
				if Builder.pickVariant(t, w, d) then
					taken[i] = { type = t, role = nil }
					break
				end
			end
		end

		-- build, in building order
		local entries: { any } = {}
		local counts = { total = 0, byType = {} :: { [string]: number }, parts = 0 }
		for i = 1, #list do
			local t = taken[i]
			if t then
				local b = list[i]
				local w, d = Builder.insideSize(b)
				local variant = Builder.pickVariant(t.type, w, d)
				if variant then
					local built = Builder.build(b, variant)
					local entry = { zone = zone, index = i, type = t.type, role = t.role, keyId = t.keyId, spot = t.spot, built = built, building = b }
					table.insert(entries, entry)
					counts.total += 1
					counts.byType[t.type] = (counts.byType[t.type] or 0) + 1
					counts.parts += #built.parts
					if t.role == "police" and built.keySpot then
						out.keycard = { x = built.keySpot.x, y = built.keySpot.y, z = built.keySpot.z, zone = zone, index = i }
					elseif t.role == "key" and built.keySpot then
						out.keySpots[t.keyId] = out.keySpots[t.keyId] or {}
						out.keySpots[t.keyId][t.spot] = { x = built.keySpot.x, y = built.keySpot.y, z = built.keySpot.z, place = t.type, zone = zone, index = i }
					end
				end
			end
		end
		out.zones[zone] = entries
		out.counts[zone] = counts
	end
	return out
end

function InteriorPlan.sortedKeyIds(keys: any): { string }
	local ids = {}
	for id in keys or {} do
		table.insert(ids, id)
	end
	table.sort(ids)
	return ids
end

-- ===== themed loot (server rolls; rng in [0, 1)) =====
function InteriorPlan.rollTheme(theme: string, rng: () -> number): { { category: string, item: string, qty: number } }
	local def = Config.THEMES[theme]
	if not def then
		return {}
	end
	local total = 0
	for _, it in def.items do
		total += it.weight
	end
	local n = def.rolls.min + math.floor(rng() * (def.rolls.max - def.rolls.min + 1))
	local out = {}
	for _ = 1, n do
		local pick, acc = def.items[#def.items], 0
		local r = rng() * total
		for _, it in def.items do
			acc += it.weight
			if r < acc then
				pick = it
				break
			end
		end
		table.insert(out, { category = pick.category, item = pick.item, qty = pick.qty[1] + math.floor(rng() * (pick.qty[2] - pick.qty[1] + 1)) })
	end
	return out
end

-- ===== registry (MapBuilder fills it, services read it) =====
local registered: any = nil
local footprints: { any } = {}

function InteriorPlan.set(plan: any?, allBuildings: { any }?)
	registered = plan
	footprints = allBuildings or {}
end

function InteriorPlan.get(): any?
	return registered
end

-- Where the Downtown keycard lies, or nil when no police station was built (the configured spot is used then).
function InteriorPlan.keycardSpot(): any?
	return if registered then registered.keycard else nil
end

-- Where spot `n` of key `id` lies, or nil (the configured spot is used then).
function InteriorPlan.keySpot(id: string, n: number): any?
	local list = if registered then registered.keySpots[id] else nil
	return if list then list[n] else nil
end

-- True when (x, z) is inside, or within `pad` of, any building footprint (enterable or solid): monsters never spawn
-- there, so none appears indoors or on a roof.
function InteriorPlan.insideFootprint(x: number, z: number, pad: number?): boolean
	local p = pad or 0
	for _, b in footprints do
		if math.abs(x - b.x) < b.sx / 2 + p and math.abs(z - b.z) < b.sz / 2 + p then
			return true
		end
	end
	return false
end

return InteriorPlan
