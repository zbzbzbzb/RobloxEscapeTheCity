--!nocheck
-- Spec for ZoneGatesConfig + GateRules (pure). Run from the repo root on the real Luau VM (output/luau_run.mjs).
local Rules = require("../src/ReplicatedStorage/Shared/GateRules")
local Config = require("../src/ReplicatedStorage/Configs/Zones/ZoneGatesConfig")
local Sources = require("../src/ReplicatedStorage/Configs/Weapons/SuperWeaponSources")
if rawget(_G, "Color3") == nil then
	pcall(function() _G.Color3 = { fromRGB = function() return {} end } end)
end
local ZONE_CONFIGS = {}
for _, n in ipairs({ "Downtown", "Suburbs", "Industrial", "Wastes", "DeadZone" }) do
	ZONE_CONFIGS[#ZONE_CONFIGS + 1] = require("../src/ReplicatedStorage/Configs/Zones/" .. n .. "Config")
end
local function zoneAt(x, z)
	local m = math.max(math.abs(x), math.abs(z))
	for _, cfg in ipairs(ZONE_CONFIGS) do
		if m >= cfg.innerHalfSize and m < cfg.outerHalfSize then
			return cfg.name
		end
	end
	return nil
end

local passed, failed = 0, 0
local function test(name, fn)
	local ok, err = pcall(fn)
	if ok then
		passed += 1
		print("PASS " .. name)
	else
		failed += 1
		print("FAIL " .. name .. ": " .. tostring(err))
	end
end
local function eq(a, b)
	if a ~= b then
		error(("expected %s, got %s"):format(tostring(b), tostring(a)), 2)
	end
end
local function copy(t)
	if type(t) ~= "table" then
		return t
	end
	local c = {}
	for k, v in pairs(t) do
		c[k] = copy(v)
	end
	return c
end
local ZONES = { "Downtown", "Suburbs", "Industrial", "Wastes", "DeadZone", "Gate" }

test("exactly 4 gates on the 4 zone boundaries, centre to edge", function()
	eq(#Config.GATES, 4)
	local want = { { "Downtown", "Suburbs" }, { "Suburbs", "Industrial" }, { "Industrial", "Wastes" }, { "Wastes", "DeadZone" } }
	for i, g in ipairs(Config.GATES) do
		eq(g.from, want[i][1])
		eq(g.to, want[i][2])
	end
end)

test("the four gates use keycard, code, power and bridge", function()
	local kinds = {}
	for _, g in ipairs(Config.GATES) do
		kinds[g.kind] = true
	end
	assert(kinds.Keycard and kinds.Code and kinds.Power and kinds.Bridge)
end)

test("validate(config) returns no errors", function()
	local errs = Rules.validate(Config)
	eq(#errs, 0)
end)

test("validate with real zone bounds: every control, key and note sits in the `from` zone", function()
	local errs = Rules.validate(Config, ZONES, zoneAt)
	eq(#errs, 0)
end)

test("validate catches a missing gate, a bad code, a wrong boundary and a duplicate id", function()
	local c = copy(Config)
	table.remove(c.GATES)
	assert(#Rules.validate(c) > 0)
	c = copy(Config)
	c.GATES[2].code = "12a4"
	assert(#Rules.validate(c) > 0)
	c = copy(Config)
	c.GATES[3].to = "DeadZone"
	assert(#Rules.validate(c) > 0)
	c = copy(Config)
	c.GATES[2].id = c.GATES[1].id
	assert(#Rules.validate(c) > 0)
	assert(#Rules.validate(nil) > 0)
end)

test("validate catches a puzzle spot in the wrong zone", function()
	local c = copy(Config)
	c.GATES[1].keyPickup.x = 900
	assert(#Rules.validate(c, ZONES, zoneAt) > 0)
end)

test("isValidCode: only 4 ASCII digits in a string", function()
	eq(Rules.isValidCode("0000"), true)
	eq(Rules.isValidCode("7413"), true)
	for _, bad in ipairs({ "123", "12345", "12a4", "", " 123", "123\n", "1 34", "-123", "12.4" }) do
		eq(Rules.isValidCode(bad), false)
	end
	eq(Rules.isValidCode(1234), false)
	eq(Rules.isValidCode(nil), false)
	eq(Rules.isValidCode({}), false)
	eq(Rules.isValidCode(true), false)
end)

test("codeMatches: right code only, bad input never matches", function()
	local code = Config.GATES[2].code
	eq(Rules.codeMatches(code, code), true)
	eq(Rules.codeMatches("0000", code), false)
	eq(Rules.codeMatches(1234, "1234"), false)
	eq(Rules.codeMatches("1234", nil), false)
end)

test("notes: digits assembled in position order give the gate code", function()
	local g = Config.GATES[2]
	local digits = {}
	for _, note in ipairs(g.notes) do
		local text = Rules.noteText(g.code, note.position, note.text)
		assert(not string.find(text, "%s", 1, true))
		digits[note.position] = string.match(text, "%d")
	end
	eq(table.concat(digits), g.code)
end)

test("canInteract: alive, not downed, in range, not too fast", function()
	local ok = Rules.canInteract(5, 14, true, false, 1, 0.5)
	eq(ok, true)
	eq((Rules.canInteract(5, 14, false, false, 1, 0.5)), false)
	eq((Rules.canInteract(5, 14, true, true, 1, 0.5)), false)
	eq((Rules.canInteract(20, 14, true, false, 1, 0.5)), false)
	eq((Rules.canInteract(5, 14, true, false, 0.1, 0.5)), false)
	eq((Rules.canInteract(5, 14, true, false, nil, 0.5)), true) -- first action
	eq((Rules.canInteract(0 / 0, 14, true, false, 1, 0.5)), false)
	eq((Rules.canInteract("5", 14, true, false, 1, 0.5)), false)
	eq((Rules.canInteract(5, 14, nil, false, 1, 0.5)), false)
end)

test("codeAttempt: five wrong codes lock the keypad, then it opens again", function()
	local state = nil
	local checked
	for i = 1, 5 do
		state, checked = Rules.codeAttempt(state, 100, 5, 15, false)
		eq(checked, true)
	end
	eq(state.lockedUntil, 115)
	state, checked = Rules.codeAttempt(state, 110, 5, 15, true)
	eq(checked, false) -- locked: even the right code is not looked at
	state, checked = Rules.codeAttempt(state, 116, 5, 15, true)
	eq(checked, true)
	eq(state.fails, 0)
end)

test("checkZone: nothing past a closed gate is allowed, gates must be opened in order", function()
	local open = {}
	eq((Rules.checkZone(Config, "Downtown", open)), true)
	local ok, gate = Rules.checkZone(Config, "Suburbs", open)
	eq(ok, false)
	eq(gate.id, "DowntownSuburbs")
	open.DowntownSuburbs = true
	eq((Rules.checkZone(Config, "Suburbs", open)), true)
	eq((Rules.checkZone(Config, "Industrial", open)), false)
	-- opening gate 3 alone does not let you skip gate 2
	open.IndustrialWastes = true
	ok, gate = Rules.checkZone(Config, "Wastes", open)
	eq(ok, false)
	eq(gate.id, "SuburbsIndustrial")
end)

test("checkZone: the Gate zone and DeadZone need all four gates", function()
	local open = {}
	for i = 1, 3 do
		open[Config.GATES[i].id] = true
	end
	eq((Rules.checkZone(Config, "DeadZone", open)), false)
	eq((Rules.checkZone(Config, "Gate", open)), false)
	open[Config.GATES[4].id] = true
	eq((Rules.checkZone(Config, "DeadZone", open)), true)
	eq((Rules.checkZone(Config, "Gate", open)), true)
	eq((Rules.checkZone(Config, "Nowhere", {})), true)
end)

test("highestAllowedZone follows the first closed gate", function()
	eq(Rules.highestAllowedZone(Config, {}), "Downtown")
	eq(Rules.highestAllowedZone(Config, { DowntownSuburbs = true }), "Suburbs")
	eq(Rules.highestAllowedZone(Config, { DowntownSuburbs = true, IndustrialWastes = true }), "Suburbs")
end)

test("pushBack: puts the player inside the allowed ring on the same ray, never further out", function()
	local outer = ZONE_CONFIGS[1].outerHalfSize
	local x, z = Rules.pushBack(400, -200, outer, Config.PUSHBACK_MARGIN)
	eq(math.max(math.abs(x), math.abs(z)), outer - Config.PUSHBACK_MARGIN)
	eq(zoneAt(x, z), "Downtown")
	assert(math.abs(x / z - 400 / -200) < 1e-9)
	local x2, z2 = Rules.pushBack(10, 20, outer, 20)
	eq(x2, 10)
	eq(z2, 20)
	local x3, z3 = Rules.pushBack(0, 0, outer, 20)
	eq(x3 + z3, 0)
end)

test("pushBack from a fast vehicle deep inside a locked zone still lands in the allowed zone", function()
	for _, p in ipairs({ { 0, -700 }, { 850, 20 }, { -325, 345 } }) do
		local x, z = Rules.pushBack(p[1], p[2], 350, Config.PUSHBACK_MARGIN)
		eq(zoneAt(x, z), "Suburbs")
	end
end)

test("super weapon sources are unchanged: three locked sources and the gate keys do not clash", function()
	eq(Sources.SOURCES.Railgun.requiresKeys[1], "WastesKeycard")
	eq(Sources.SOURCES.Minigun.requiresKeys[1], "FoundryKeycard")
	eq(#Sources.SOURCES.TeslaRifle.solution, 4)
	for _, g in ipairs(Config.GATES) do
		if g.key then
			eq(Sources.KEYS[g.key], nil)
		end
	end
end)

test("gateForBoundary finds each gate and nothing for a non-boundary", function()
	eq(Rules.gateForBoundary(Config, "Downtown", "Suburbs").id, "DowntownSuburbs")
	eq(Rules.gateForBoundary(Config, "Wastes", "DeadZone").id, "WastesDeadZone")
	eq(Rules.gateForBoundary(Config, "Downtown", "Industrial"), nil)
	eq(Rules.gateForBoundary(Config, "DeadZone", "Gate"), nil)
end)

test("canEnterZone: you cannot skip a ring", function()
	eq(Rules.canEnterZone(Config, "Downtown", {}), true)
	eq(Rules.canEnterZone(Config, "Suburbs", {}), false)
	eq(Rules.canEnterZone(Config, "Wastes", { IndustrialWastes = true }), false)
	eq(Rules.canEnterZone(Config, "Wastes", { DowntownSuburbs = true, SuburbsIndustrial = true, IndustrialWastes = true }), true)
	eq(Rules.canEnterZone(Config, "DeadZone", { WastesDeadZone = true }), false)
end)

test("makeCode always gives 4 digits, even from a bad rand", function()
	eq(Rules.makeCode(function() return 7 end), "7777")
	local n = -1
	eq(Rules.makeCode(function() n += 1 return n end), "0123")
	eq(#Rules.makeCode(function() return 99 end), 4)
	eq(Rules.checkCode(Rules.makeCode(function() return 3 end), "3333"), true)
end)

test("checkCode rejects non-digits, wrong length and wrong types; a wrong code is just false", function()
	eq(Rules.checkCode("1234", "1234"), true)
	eq(Rules.checkCode("1235", "1234"), false)
	eq(Rules.checkCode("12a4", "12a4"), false)
	eq(Rules.checkCode("123", "1234"), false)
	eq(Rules.checkCode("12345", "1234"), false)
	eq(Rules.checkCode(" 123", "1234"), false)
	eq(Rules.checkCode(1234, "1234"), false)
	eq(Rules.checkCode(nil, "1234"), false)
end)

test("powerStep: switch before all fuses gives no power", function()
	local s = { fuses = 0, needed = 3, powered = false }
	s = Rules.powerStep(s, "switch")
	eq(s.powered, false)
	s = Rules.powerStep(s, "fuse")
	s = Rules.powerStep(s, "fuse")
	s = Rules.powerStep(s, "switch")
	eq(s.powered, false)
	eq(s.fuses, 2)
end)

test("powerStep: all fuses then switch powers; extra fuses are capped; input not mutated", function()
	local s0 = { fuses = 0, needed = 2, powered = false }
	local s = Rules.powerStep(s0, "fuse")
	eq(s0.fuses, 0)
	s = Rules.powerStep(s, "fuse")
	s = Rules.powerStep(s, "fuse")
	eq(s.fuses, 2)
	s = Rules.powerStep(s, "switch")
	eq(s.powered, true)
	eq(Rules.powerStep(s, "bogus").powered, true)
	eq(Rules.powerStep(nil, "fuse").fuses, 1)
end)

test("canOperate: the bridge stays locked without power, even with the key", function()
	local bridge = Config.GATES[4]
	local ok, why = Rules.canOperate(bridge, {}, { Key_ControlRoomKey = true }, 3)
	eq(ok, false)
	eq(why, "no power")
	ok = Rules.canOperate(bridge, { IndustrialWastes = true }, { Key_ControlRoomKey = true }, 3)
	eq(ok, true)
end)

test("canOperate: keycard, range and already-open checks", function()
	local g = Config.GATES[1]
	local ok, why = Rules.canOperate(g, {}, {}, 2)
	eq(why, "missing key")
	ok, why = Rules.canOperate(g, {}, { Key_PoliceKeycard = true }, g.promptRange + 1)
	eq(why, "too far")
	ok = Rules.canOperate(g, {}, { Key_PoliceKeycard = true }, 2)
	eq(ok, true)
	ok, why = Rules.canOperate(g, { DowntownSuburbs = true }, { Key_PoliceKeycard = true }, 2)
	eq(why, "already open")
	ok = Rules.canOperate(nil, {}, {}, 1)
	eq(ok, false)
end)

test("pushBack target: just past each boundary is locked, push-back lands inside the allowed zone", function()
	local zones = { "Downtown", "Suburbs", "Industrial", "Wastes", "DeadZone", "Gate" }
	for n = 1, #Config.GATES do
		local boundary = ZONE_CONFIGS[n].outerHalfSize
		local px, pz = boundary + 1, 0
		local beyond = zones[n + 1] -- zoneAt has no config for the Gate ring
		eq((Rules.checkZone(Config, beyond, {})), false)
		local open = {}
		for i = 1, n - 1 do
			open[Config.GATES[i].id] = true
		end
		eq((Rules.checkZone(Config, beyond, open)), false)
		local x, z = Rules.pushBack(px, pz, boundary, Config.PUSHBACK_MARGIN)
		eq(Rules.canEnterZone(Config, zoneAt(x, z), open), true)
		eq(math.max(math.abs(x), math.abs(z)) <= boundary - Config.PUSHBACK_MARGIN + 1e-6, true)
	end
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then
	error("ZoneGates spec failed")
end
