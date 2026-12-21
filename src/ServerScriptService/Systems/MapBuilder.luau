--!strict
-- Generates the greybox city map in code. Does nothing if workspace.Map already exists.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local CollectionService = game:GetService("CollectionService")

local ZoneMap = require(ReplicatedStorage.Shared.ZoneMap)
local SliceConfig = require(ReplicatedStorage.Configs.VerticalSliceConfig)
local SliceRules = require(ReplicatedStorage.Shared.SliceRules)
local PerfRules = require(ReplicatedStorage.Shared.PerfRules)
local ArtConfig = require(ReplicatedStorage.Configs.Zones.MapArtConfig)
local ArtRules = require(ReplicatedStorage.Shared.MapArtRules)
local DetailRules = require(ReplicatedStorage.Shared.MapDetailRules)

local function rgb(c: { number }): Color3
	return Color3.fromRGB(c[1], c[2], c[3])
end

-- Art entry for a zone; falls back to Downtown's if a zone has no entry (the MapArt spec guards this).
local function artFor(zone: string): any
	return ArtConfig.zones[zone] or ArtConfig.zones.Downtown
end

-- Vertical slice: only the allowed zones are built (all five when the slice is off).
local function zoneConfigs(): { any }
	return SliceRules.filterZoneConfigs(SliceConfig, ZoneMap.ZONE_CONFIGS)
end

local MapBuilder = {}

local SEED = ArtConfig.seed
local GROUND_THICKNESS = 4
local WALL_HEIGHT = 80
local ROAD_THICKNESS = 0.4
local ROAD_CLEARANCE = 20
local BUILDINGS_PER_ZONE = { Downtown = 14, Suburbs = 24, Industrial = 16, Wastes = 10, DeadZone = 8 }

local function makePart(name: string, size: Vector3, position: Vector3, color: Color3, parent: Instance, material: Enum.Material?): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.Size = size
	part.Position = position
	part.Color = color
	part.Material = material or Enum.Material.Concrete -- callers pass the MapArtConfig material
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = parent
	return part
end

-- Low-detail far zones (PerformanceConfig.LOD): scenery in Industrial and beyond casts no shadows and is not touchable,
-- which cuts client render and server physics cost. Zone ring parts and buildings pass their zone name.
local function applyLod(part: BasePart, zone: string?)
	local lod = PerfRules.lodSettings(zone)
	part.CastShadow = lod.castShadow
	if PerfRules.lodLevel(zone) == "low" then
		part.CanTouch = false
	end
end

local function makeContainer(className: string, name: string, parent: Instance, persistent: boolean?): Instance
	local container = Instance.new(className)
	container.Name = name
	if persistent and container:IsA("Model") then
		container.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
	end
	container.Parent = parent
	return container
end

local function buildGround(map: Instance)
	local folder = makeContainer("Folder", "Ground", map)
	for _, cfg in zoneConfigs() do
		for index, box in ZoneMap.getRingBoxes(cfg.name) do
			local ground = makePart(
				("%sGround_%d"):format(cfg.name, index),
				Vector3.new(box.sx, GROUND_THICKNESS, box.sz),
				Vector3.new(box.cx, -GROUND_THICKNESS / 2, box.cz),
				rgb(artFor(cfg.name).ground.color),
				folder,
				artFor(cfg.name).ground.material
			)
			ground.CastShadow = false -- flat ground never needs to cast
		end
	end
end

-- Roads are cut into one piece per zone band so each zone gets its own road and pavement look.
local function zoneBands(): { any }
	local bands = {}
	for _, cfg in ZoneMap.ZONE_CONFIGS do
		table.insert(bands, { name = cfg.name, inner = cfg.innerHalfSize, outer = cfg.outerHalfSize })
	end
	return bands
end

local function buildRoads(map: Instance, roads: { ZoneMap.Road })
	-- Pavements and kerbs now come from the detail pass (MapDetailRules), so none are built here (no z-fighting).
	local folder = makeContainer("Folder", "Roads", map)
	local bands = zoneBands()
	for _, road in roads do
		local alongX = road.sx >= road.sz
		local pieces
		local ringZone = ArtRules.ringZone(road.name)
		if ringZone then
			pieces = { { zone = ringZone, c = if alongX then road.cx else road.cz, len = if alongX then road.sx else road.sz } }
		else
			pieces = ArtRules.splitByZone(road, bands)
		end
		local width = if alongX then road.sz else road.sx
		local fixedC = if alongX then road.cz else road.cx
		for i, piece in pieces do
			local art = artFor(piece.zone)
			local function box(across: number, w: number): (Vector3, Vector3)
				local size = if alongX then Vector3.new(piece.len, ROAD_THICKNESS, w) else Vector3.new(w, ROAD_THICKNESS, piece.len)
				local pos = if alongX then Vector3.new(piece.c, ROAD_THICKNESS / 2, fixedC + across) else Vector3.new(fixedC + across, ROAD_THICKNESS / 2, piece.c)
				return size, pos
			end
			local size, pos = box(0, width)
			local part = makePart(("%s_%d"):format(road.name, i), size, pos, rgb(art.road.color), folder, art.road.material)
			part.CastShadow = false
		end
	end
end

local LAMP_SPACING = 120
local LAMP_HEIGHT = 16

local function makeLamp(name: string, x: number, z: number, parent: Instance, zone: string?)
	local lod = PerfRules.lodSettings(zone)
	if lod.poles then
		local pole = makePart(name .. "_Pole", Vector3.new(1, LAMP_HEIGHT, 1), Vector3.new(x, LAMP_HEIGHT / 2, z), Color3.fromRGB(40, 40, 45), parent, Enum.Material.Metal)
		pole.CanCollide = false
		applyLod(pole, zone)
	end
	local lamp = makePart(name, Vector3.new(2, 1, 2), Vector3.new(x, LAMP_HEIGHT + 0.5, z), Color3.fromRGB(255, 236, 170), parent)
	lamp.Material = Enum.Material.Neon
	if lod.lights then -- far zones get an unlit lamp head only: dynamic lights are the costliest part on phones
		local light = Instance.new("PointLight")
		light.Name = "Light"
		light.Range = 45
		light.Brightness = 2
		light.Color = Color3.fromRGB(255, 220, 150)
		light.Enabled = false -- DayNightService switches it on at dusk/night
		light.Parent = lamp
		CollectionService:AddTag(lamp, "StreetLight")
	end
	applyLod(lamp, zone)
end

local function buildStreetLights(map: Instance, roads: { ZoneMap.Road })
	local folder = makeContainer("Folder", "StreetLights", map)
	local count = 0
	for _, road in roads do
		local alongX = road.sx >= road.sz
		local length = if alongX then road.sx else road.sz
		local side = (if alongX then road.sz else road.sx) / 2 + 2
		local n = math.max(1, math.floor(length / LAMP_SPACING))
		for i = 1, n do
			local offset = -length / 2 + (i - 0.5) * (length / n)
			local x = if alongX then road.cx + offset else road.cx + side
			local z = if alongX then road.cz + side else road.cz + offset
			local zone = ZoneMap.getZoneAt({ X = x, Z = z })
			-- Thin out lamps in far zones: every Nth lamp of the road (N = the zone's lampSpacingMult).
			if (i - 1) % PerfRules.lodSettings(zone).lampSpacingMult == 0 then
				count += 1
				makeLamp(("StreetLight_%d"):format(count), x, z, folder, zone)
			end
		end
	end
end

local function nearRoad(x: number, z: number, halfX: number, halfZ: number, roads: { ZoneMap.Road }): boolean
	for _, road in roads do
		if
			math.abs(x - road.cx) < road.sx / 2 + halfX + ROAD_CLEARANCE
			and math.abs(z - road.cz) < road.sz / 2 + halfZ + ROAD_CLEARANCE
		then
			return true
		end
	end
	return false
end

local function buildBlockouts(map: Instance, roads: { ZoneMap.Road }): { [string]: { any } }
	local recorded: { [string]: { any } } = {}
	local folder = makeContainer("Folder", "Blockouts", map)
	local rng = Random.new(SEED)
	for _, cfg in zoneConfigs() do
		local look = Random.new(ArtRules.zoneSeed(SEED, cfg.order)) -- separate stream: look never shifts the layout
		local boxes = ZoneMap.getRingBoxes(cfg.name)
		local wanted = PerfRules.buildingCount(cfg.name, BUILDINGS_PER_ZONE[cfg.name] or 8) -- fewer in low-detail zones
		local placed, attempts = 0, 0
		while placed < wanted and attempts < wanted * 30 do
			attempts += 1
			local box = boxes[rng:NextInteger(1, #boxes)]
			local sx, sz = rng:NextInteger(16, 50), rng:NextInteger(16, 50)
			local height = rng:NextInteger(12, 60)
			local x = box.cx + rng:NextNumber(-1, 1) * math.max(box.sx / 2 - sx / 2 - 4, 0)
			local z = box.cz + rng:NextNumber(-1, 1) * math.max(box.sz / 2 - sz / 2 - 4, 0)
			if not nearRoad(x, z, sx / 2, sz / 2, roads) then
				placed += 1
				local pick = ArtRules.pickBuilding(artFor(cfg.name), look)
				local building = makePart(
					("%sBuilding_%d"):format(cfg.name, placed),
					Vector3.new(sx, height, sz),
					Vector3.new(x, height / 2, z),
					rgb(pick.wall.color),
					folder,
					pick.wall.material
				)
				applyLod(building, cfg.name)
				local roof = makePart(
					("%sRoof_%d"):format(cfg.name, placed),
					Vector3.new(sx + 1, 1, sz + 1),
					Vector3.new(x, height + 0.5, z),
					rgb(pick.roof.color),
					folder,
					pick.roof.material
				)
				applyLod(roof, cfg.name)
				recorded[cfg.name] = recorded[cfg.name] or {}
				table.insert(recorded[cfg.name], {
					name = building.Name,
					x = x,
					z = z,
					sx = sx,
					sy = height,
					sz = sz,
					wall = { material = pick.wall.material, color = pick.wall.color },
					roof = { material = pick.roof.material, color = pick.roof.color },
				})
			end
		end
	end
	return recorded
end

local SPAWN_XZ = { x = 40, z = 40, sx = 12, sz = 12 } -- keep in step with buildSpawn

local function protectedAreas(): { any }
	local sources: any = {
		gates = require(ReplicatedStorage.Configs.Zones.ZoneGatesConfig),
		safehouses = require(ReplicatedStorage.Configs.Zones.SafehouseConfig),
		vehicleSpawns = require(ReplicatedStorage.Configs.Vehicles.VehicleSpawnConfig),
		spawn = SPAWN_XZ,
	}
	if SliceRules.buildsOuterWorld(SliceConfig) then
		sources.wall = { inner = ZoneMap.WALL_INNER, outer = ZoneMap.WALL_OUTER, gateWidth = ZoneMap.GATE_WIDTH }
	end
	-- Loot containers are random at run time, so they are not listed here. Instead buildDetails registers every prop
	-- footprint with DetailRules.setLootExclusions and LootService re-rolls any spot that touches one.
	return DetailRules.collectProtected(sources)
end

local function detailPart(def: any, parent: Instance, zone: string)
	local size = Vector3.new(def.size[1], def.size[2], def.size[3])
	local part: Part | WedgePart
	if def.kind == "Wedge" then
		part = Instance.new("WedgePart")
	else
		part = Instance.new("Part")
		if def.kind == "Cylinder" then
			part.Shape = Enum.PartType.Cylinder
		elseif def.kind == "Ball" then
			part.Shape = Enum.PartType.Ball
		end
	end
	part.Name = def.name
	part.Anchored = true
	part.Size = size
	local rot = CFrame.new()
	if def.kind == "Cylinder" then -- a Roblox cylinder runs along X
		if def.axis == "y" then
			rot = CFrame.Angles(0, 0, math.pi / 2)
		elseif def.axis == "z" then
			rot = CFrame.Angles(0, math.pi / 2, 0)
		end
	elseif def.kind == "Wedge" then -- slope faces -Z by default; turn it toward slopeDown
		local turn = { ["-z"] = 0, ["+z"] = math.pi, ["+x"] = -math.pi / 2, ["-x"] = math.pi / 2 }
		rot = CFrame.Angles(0, turn[def.slopeDown or "-z"] or 0, 0)
	end
	part.CFrame = CFrame.new(def.position[1], def.position[2], def.position[3]) * rot
	part.Color = rgb(def.color)
	part.Material = if def.materialName then (Enum.Material :: any)[def.materialName] else def.material
	if def.lit then
		part.Material = Enum.Material.Neon -- lit windows and signs glow; DayNightService may switch them by tag
		CollectionService:AddTag(part, "NightLit")
	end
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.CanCollide = def.canCollide
	part.CastShadow = def.castShadow and PerfRules.lodSettings(zone).castShadow
	if not def.canCollide then
		part.CanTouch = false
		part.CanQuery = false -- small decor must not catch raycasts (loot placement, bullets)
	end
	if def.tag then
		CollectionService:AddTag(part, def.tag) -- wrecks: "Wreck", never a vehicle tag
	end
	if PerfRules.lodLevel(zone) == "low" then
		part.CanTouch = false
	end
	part.Parent = parent
end

-- One Details folder per built zone, capped by PerformanceConfig.detailPartLimits. Returns the part count per zone.
local function buildDetails(map: Instance, roads: { ZoneMap.Road }, buildings: { [string]: { any } }): { [string]: number }
	local counts: { [string]: number } = {}
	local protected = protectedAreas()
	local detailRoot = makeContainer("Folder", "Details", map) -- Map.Details.<Zone>
	local exclusions: { any } = {}
	for _, cfg in zoneConfigs() do
		local limit = PerfRules.detailLimit(cfg.name)
		local result = DetailRules.generate(cfg.name, SEED, buildings[cfg.name] or {}, roads, protected, limit, {
			art = artFor(cfg.name),
			bounds = { inner = cfg.innerHalfSize, outer = cfg.outerHalfSize },
			castShadow = PerfRules.lodSettings(cfg.name).castShadow,
		})
		local folder = makeContainer("Folder", cfg.name, detailRoot)
		for _, def in result.parts do
			detailPart(def, folder, cfg.name)
		end
		for _, rect in DetailRules.footprints(result.parts) do
			table.insert(exclusions, rect)
		end
		counts[cfg.name] = #result.parts
	end
	DetailRules.setLootExclusions(exclusions)
	return counts
end

local function buildWallAndGate(map: Instance)
	local wall = makeContainer("Model", "Wall", map, true)
	local gate = makeContainer("Model", "Gate", map, true)
	local inner, outer = ZoneMap.WALL_INNER, ZoneMap.WALL_OUTER
	local thick = outer - inner
	local mid = (outer + inner) / 2
	local y = WALL_HEIGHT / 2
	local color = rgb(ArtConfig.outerWall.color)
	local wallMaterial = ArtConfig.outerWall.material
	local halfGap = ZoneMap.GATE_WIDTH / 2
	makePart("Wall_North", Vector3.new(2 * outer, WALL_HEIGHT, thick), Vector3.new(0, y, -mid), color, wall, wallMaterial)
	makePart("Wall_South", Vector3.new(2 * outer, WALL_HEIGHT, thick), Vector3.new(0, y, mid), color, wall, wallMaterial)
	makePart("Wall_West", Vector3.new(thick, WALL_HEIGHT, 2 * inner), Vector3.new(-mid, y, 0), color, wall, wallMaterial)
	-- East wall is split by the Gate opening centred on z = 0.
	local eastLen = inner - halfGap
	local eastOffset = halfGap + eastLen / 2
	makePart("Wall_East_A", Vector3.new(thick, WALL_HEIGHT, eastLen), Vector3.new(mid, y, -eastOffset), color, wall, wallMaterial)
	makePart("Wall_East_B", Vector3.new(thick, WALL_HEIGHT, eastLen), Vector3.new(mid, y, eastOffset), color, wall, wallMaterial)

	makePart(
		"GateDoor",
		Vector3.new(thick, WALL_HEIGHT, ZoneMap.GATE_WIDTH),
		Vector3.new(mid, y, 0),
		Color3.fromRGB(150, 40, 40),
		gate,
		Enum.Material.Metal
	)
	local trigger = makePart(
		"GateTrigger",
		Vector3.new(30, 20, ZoneMap.GATE_WIDTH),
		Vector3.new(inner - 20, 10, 0),
		Color3.fromRGB(255, 200, 0),
		gate
	)
	trigger.Transparency = 1
	trigger.CanCollide = false
	trigger.CanQuery = true
	trigger.CanTouch = true
end

-- Warden arena in the Dead Zone before the gate: a ring of low barrier walls (with 4 entrances), cover pillars
-- inside, and a floor marker. Greybox only; cover is spread so players can break line of sight from the Warden.
local function buildWardenArena(map: Instance)
	local WardenConfig = require(ReplicatedStorage.Configs.Monsters.WardenConfig)
	local arena = makeContainer("Model", "GateArena", map, true)
	local cx, r = WardenConfig.ARENA_CENTER_X, WardenConfig.ARENA_RADIUS
	local floor = makePart("ArenaFloor", Vector3.new(2 * r, 0.4, 2 * r), Vector3.new(cx, 0.2, 0), Color3.fromRGB(60, 30, 30), arena, Enum.Material.Slate)
	floor.CanCollide = false
	local color = Color3.fromRGB(80, 80, 85)
	local seg, gap = 2 * r - 60, 30 -- each side is two walls with a 30-stud entrance in the middle
	local half = (seg) / 2
	for _, side in { -1, 1 } do
		for _, sign in { -1, 1 } do
			makePart("ArenaWallZ", Vector3.new(4, 14, half - gap / 2 + 30), Vector3.new(cx + side * r, 7, sign * (gap / 2 + (half - gap / 2 + 30) / 2)), color, arena)
			makePart("ArenaWallX", Vector3.new(half - gap / 2 + 30, 14, 4), Vector3.new(cx + sign * (gap / 2 + (half - gap / 2 + 30) / 2), 7, side * r), color, arena)
		end
	end
	for i, off in { { -50, -50 }, { -50, 50 }, { 50, -50 }, { 50, 50 }, { 0, -70 }, { 0, 70 } } do
		makePart("ArenaCover_" .. i, Vector3.new(10, 12, 10), Vector3.new(cx + off[1], 6, off[2]), color, arena)
	end
	-- Entry trigger + entry barriers across the 4 entrances; WardenService closes them (CanCollide on)
	-- while the fight runs and opens them on reset / victory.
	local trigger = makePart("EntryTrigger", Vector3.new(2 * r, 20, 2 * r), Vector3.new(cx, 10, 0), color, arena)
	trigger.Transparency = 1
	trigger.CanCollide = false
	trigger.CanQuery = false
	trigger.CanTouch = true
	local barriers = makeContainer("Folder", "EntryBarriers", arena)
	for i, e in { { -r, 0, 4, 30 }, { r, 0, 4, 30 }, { 0, -r, 30, 4 }, { 0, r, 30, 4 } } do
		local b = makePart("EntryBarrier_" .. i, Vector3.new(e[3], 14, e[4]), Vector3.new(cx + e[1], 7, e[2]), Color3.fromRGB(200, 40, 40), barriers)
		b.Material = Enum.Material.ForceField
		b.Transparency = 0.9
		b.CanCollide = false
	end
end

local function buildRegions(map: Instance)
	local folder = makeContainer("Folder", "Regions", map)
	for _, cfg in zoneConfigs() do
		for index, box in ZoneMap.getRingBoxes(cfg.name) do
			local height = 200
			local part = makePart(
				("%sRegion_%d"):format(cfg.name, index),
				Vector3.new(box.sx, height, box.sz),
				Vector3.new(box.cx, height / 2 - GROUND_THICKNESS, box.cz),
				cfg.color,
				folder
			)
			part.Transparency = 1
			part.CanCollide = false
			part.CanQuery = true
			part.CanTouch = false
			part:SetAttribute("ZoneName", cfg.name)
		end
	end
end

local function buildSpawn(map: Instance)
	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "DowntownSpawn"
	spawn.Anchored = true
	spawn.Size = Vector3.new(12, 1, 12)
	spawn.Position = Vector3.new(40, 0.5, 40) -- Downtown, clear of the arterial roads
	spawn.Neutral = true
	spawn.Parent = map
end

-- One safehouse marker per zone, mid-ring and clear of the arterial roads.
-- HealthService listens for the "Checkpoint" tag and records the touched one as LastCheckpoint.
local function buildCheckpoints(map: Instance)
	local folder = makeContainer("Folder", "Checkpoints", map)
	for _, cfg in zoneConfigs() do
		local mid = (cfg.innerHalfSize + cfg.outerHalfSize) / 2
		local marker = makePart(
			"Checkpoint_" .. cfg.name,
			Vector3.new(14, 1, 14),
			Vector3.new(mid, 0.5, 60),
			Color3.fromRGB(80, 200, 120),
			folder
		)
		marker.Material = Enum.Material.Neon
		marker.CanCollide = false
		marker.CanTouch = true
		marker:SetAttribute("ZoneName", cfg.name)
		marker:SetAttribute("CheckpointName", marker.Name)
		CollectionService:AddTag(marker, "Checkpoint")
	end
end

-- Returns the new Map model, or nil if workspace.Map already existed.
function MapBuilder.build(): Instance?
	if Workspace:FindFirstChild("Map") then
		return nil
	end
	local map = Instance.new("Model")
	map.Name = "Map"
	local roads = SliceRules.clipRoads(SliceConfig, ZoneMap.getRoadSegments(), ZoneMap.ZONE_CONFIGS, ZoneMap.ROAD_WIDTH / 2)
	buildGround(map)
	buildRoads(map, roads)
	buildStreetLights(map, roads)
	local buildings = buildBlockouts(map, roads)
	buildDetails(map, roads, buildings)
	if SliceRules.buildsOuterWorld(SliceConfig) then
		buildWallAndGate(map)
		buildWardenArena(map)
	end
	buildRegions(map)
	buildSpawn(map)
	buildCheckpoints(map)
	map.Parent = Workspace
	return map
end

return MapBuilder
