--!nocheck
-- Spec for MapArtConfig + Shared/MapArtRules. Enum is stubbed so each Enum.Material.X is the string "X".
if rawget(_G, "Enum") == nil then
	pcall(function()
		_G.Enum = { Material = setmetatable({}, { __index = function(_, k) return k end }) }
	end)
end
local Cfg = require("../src/ReplicatedStorage/Configs/Zones/MapArtConfig")
local Rules = require("../src/ReplicatedStorage/Shared/MapArtRules")

local passed, failed = 0, 0
local function test(name, fn)
	local ok, err = pcall(fn)
	if ok then
		passed += 1
	else
		failed += 1
		print("FAIL " .. name .. ": " .. tostring(err))
	end
end

local ZONES = { "Downtown", "Suburbs", "Industrial", "Wastes", "DeadZone" }
-- Built-in Enum.Material names the config may use (no assets, no textures).
local ALLOWED = {}
for _, n in ipairs({ "Asphalt", "Concrete", "Brick", "Grass", "Wood", "WoodPlanks", "Metal", "CorrodedMetal", "DiamondPlate",
	"Ground", "Mud", "Rock", "Basalt", "CrackedLava", "Slate", "Pavement", "Cobblestone", "Sand", "Granite", "Limestone" }) do
	ALLOWED[n] = true
end
local function isMaterial(m) return type(m) == "string" and ALLOWED[m] == true end

-- Small deterministic generator with the Random interface, so the spec does not depend on the VM's Random.
local function lcg(seed)
	local state = seed % 2147483647
	local function nextf()
		state = (state * 48271) % 2147483647
		return state / 2147483647
	end
	return {
		NextInteger = function(_, a, b) return a + math.floor(nextf() * (b - a + 1)) end,
		NextNumber = function(_, a, b) return a + nextf() * (b - a) end,
	}
end

test("config is valid for all 5 zones and every surface", function()
	local problems = Rules.validate(Cfg, ZONES, isMaterial)
	assert(#problems == 0, table.concat(problems, "; "))
end)
test("every zone has ground, road, pavement, roof and building variants", function()
	for _, z in ipairs(ZONES) do
		local e = Cfg.zones[z]
		assert(e, z)
		for _, s in ipairs(Rules.SURFACES) do assert(e[s] and e[s].material and e[s].color, z .. s) end
		assert(#e.buildingWall.variants >= 3, z .. " needs >= 3 wall variants")
	end
	assert(Cfg.outerWall.material and Cfg.outerWall.color)
end)
test("no SmoothPlastic anywhere unless allowSmoothPlastic", function()
	local bad = Rules.validate({ zones = {}, outerWall = { material = "SmoothPlastic", color = { 1, 2, 3 } } }, {}, function() return true end)
	assert(#bad == 1)
	local ok = Rules.validate({ zones = {}, outerWall = { material = "SmoothPlastic", color = { 1, 2, 3 }, allowSmoothPlastic = true } }, {}, function() return true end)
	assert(#ok == 0)
end)
test("validate catches a missing zone, bad colour and unknown material", function()
	local copy = { seed = 1, zones = { Downtown = Cfg.zones.Downtown }, outerWall = { material = "Nope", color = { 1, 2 } } }
	local p = Rules.validate(copy, ZONES, isMaterial)
	assert(#p >= 5, #p) -- 4 missing zones + outerWall
end)
test("zones look different: ground materials are not all the same", function()
	local seen, n = {}, 0
	for _, z in ipairs(ZONES) do
		if not seen[Cfg.zones[z].ground.material] then seen[Cfg.zones[z].ground.material] = true n += 1 end
	end
	assert(n >= 4, n)
end)
test("building variation is identical for the same seed", function()
	for i, z in ipairs(ZONES) do
		local a, b = lcg(Rules.zoneSeed(Cfg.seed, i)), lcg(Rules.zoneSeed(Cfg.seed, i))
		for _ = 1, 40 do
			local x, y = Rules.pickBuilding(Cfg.zones[z], a), Rules.pickBuilding(Cfg.zones[z], b)
			assert(x.wall.material == y.wall.material and x.roof.material == y.roof.material)
			for k = 1, 3 do assert(x.wall.color[k] == y.wall.color[k] and x.roof.color[k] == y.roof.color[k]) end
		end
	end
end)
test("same seed with the VM's Random is also repeatable", function()
	if rawget(_G, "Random") == nil then return end
	local a, b = Random.new(Cfg.seed), Random.new(Cfg.seed)
	local x, y = Rules.pickBuilding(Cfg.zones.Suburbs, a), Rules.pickBuilding(Cfg.zones.Suburbs, b)
	assert(x.wall.material == y.wall.material and x.wall.color[1] == y.wall.color[1])
end)
test("different seeds vary buildings (materials and colours)", function()
	local mats, cols, n = {}, {}, 0
	local rng = lcg(7)
	for _ = 1, 60 do
		local p = Rules.pickBuilding(Cfg.zones.Downtown, rng)
		mats[p.wall.material] = true
		cols[table.concat(p.wall.color, ",")] = true
	end
	for _ in pairs(mats) do n += 1 end
	assert(n >= 2, "materials vary")
	local c = 0
	for _ in pairs(cols) do c += 1 end
	assert(c > 5, "colours vary")
end)
test("picked colours stay in 0-255", function()
	local rng = lcg(99)
	for _, z in ipairs(ZONES) do
		for _ = 1, 50 do
			local p = Rules.pickBuilding(Cfg.zones[z], rng)
			for k = 1, 3 do assert(p.wall.color[k] >= 0 and p.wall.color[k] <= 255 and p.roof.color[k] >= 0 and p.roof.color[k] <= 255) end
		end
	end
end)
test("zone seeds differ per zone", function()
	assert(Rules.zoneSeed(5, 1) ~= Rules.zoneSeed(5, 2))
end)
test("ringZone parses ring road names", function()
	assert(Rules.ringZone("Ring_Downtown_N") == "Downtown" and Rules.ringZone("Arterial_West") == nil)
end)
test("splitByZone cuts an arterial into zone pieces covering its length", function()
	local bands = { { name = "A", inner = 0, outer = 300 }, { name = "B", inner = 300, outer = 600 }, { name = "C", inner = 600, outer = 900 } }
	local road = { cx = 500, cz = 0, sx = 1000, sz = 24 } -- x from 0 to 1000
	local total, zones = 0, {}
	for _, p in ipairs(Rules.splitByZone(road, bands)) do total += p.len zones[p.zone] = true end
	assert(math.abs(total - 1000) < 0.01 and zones.A and zones.B and zones.C)
end)

local function sig(st)
	return st.wall.material .. ":" .. table.concat(st.wall.color, ",") .. "|" .. st.roof.material .. ":" .. table.concat(st.roof.color, ",")
end
local function seq(zone, seed)
	local t = {}
	for i = 1, 30 do t[i] = sig(Rules.pickBuildingStyle(zone, i, seed)) end
	return table.concat(t, ";")
end
test("pickBuildingStyle: same seed gives the same sequence in every zone", function()
	for _, z in ipairs(ZONES) do assert(seq(z, 1234) == seq(z, 1234), z) end
end)
test("pickBuildingStyle: another seed gives a different sequence", function()
	for _, z in ipairs(ZONES) do assert(seq(z, 1234) ~= seq(z, 98765), z) end
end)
test("every surface has a material (Enum.Material) and a 3-number colour, variants non-empty", function()
	local function chk(e, label)
		assert(isMaterial(e.material), label .. " material")
		assert(type(e.color) == "table" and #e.color == 3, label .. " colour")
		for k = 1, 3 do assert(type(e.color[k]) == "number", label .. " channel") end
	end
	for _, z in ipairs(ZONES) do
		for _, s in ipairs({ "ground", "road", "pavement", "roof" }) do chk(Cfg.zones[z][s], z .. "." .. s) end
		assert(#Cfg.zones[z].buildingWall.variants > 0, z .. " variants")
		for i, v in ipairs(Cfg.zones[z].buildingWall.variants) do chk(v, z .. ".wall" .. i) end
	end
	chk(Cfg.outerWall, "outerWall")
end)
test("no surface is SmoothPlastic and no rbxassetid strings", function()
	local function walk(t, path)
		for k, v in pairs(t) do
			local label = path .. "." .. tostring(k)
			if type(v) == "string" then
				assert(not string.find(string.lower(v), "rbxassetid", 1, true), label)
				assert(not string.find(string.lower(v), "rbxasset://", 1, true), label)
				assert(v ~= "SmoothPlastic" or t.allowSmoothPlastic == true, label)
			elseif type(v) == "table" then
				walk(v, label)
			end
		end
	end
	walk(Cfg, "cfg")
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then error("MapArt spec failed") end
