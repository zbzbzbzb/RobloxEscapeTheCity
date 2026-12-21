--!nocheck
-- Spec for TutorialRules, TutorialConfig and the tutorialDone save field. Pure: no Roblox, no DataStore.
local Rules = require("../src/ReplicatedStorage/Shared/TutorialRules")
local Config = require("../src/ReplicatedStorage/Configs/Tutorial/TutorialConfig")
local SaveRules = require("../src/ReplicatedStorage/Shared/SaveRules")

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

local function run(events)
	local s = Rules.newState(false)
	for _, e in events do
		s = Rules.apply(s, e)
	end
	return s
end

test("steps are weapon, night, bike in that order", function()
	eq(#Config.STEPS, 3)
	eq(Config.STEPS[1].id, "FindWeapon")
	eq(Config.STEPS[2].id, "SurviveNight")
	eq(Config.STEPS[3].id, "FindBike")
end)

test("a new state starts at step 1, not done", function()
	local s = Rules.newState(false)
	eq(s.step, 1)
	eq(s.done, false)
end)

test("a saved-done player starts done and the HUD is hidden", function()
	local s = Rules.newState(true)
	eq(s.done, true)
	eq(Rules.view(s).visible, false)
end)

test("the full happy path finishes the tutorial", function()
	local s = run({ { kind = "weapon" }, { kind = "phase", phase = "night" }, { kind = "phase", phase = "dawn" }, { kind = "bike" } })
	eq(s.done, true)
	eq(s.skipped, false)
end)

test("a bike before the weapon does not skip steps", function()
	local s = run({ { kind = "bike" }, { kind = "phase", phase = "dawn" } })
	eq(s.step, 1)
end)

test("night counts only when you reach the morning", function()
	local s = run({ { kind = "weapon" }, { kind = "phase", phase = "night" } })
	eq(s.step, 2)
	eq(s.nightStarted, true)
	s = Rules.apply(s, { kind = "phase", phase = "dawn" })
	eq(s.step, 3)
end)

test("dawn without a night first does not complete the night step", function()
	local s = run({ { kind = "weapon" }, { kind = "phase", phase = "dawn" }, { kind = "phase", phase = "day" } })
	eq(s.step, 2)
end)

test("dying in the night restarts that night", function()
	local s = run({ { kind = "weapon" }, { kind = "phase", phase = "night" }, { kind = "died" } })
	eq(s.nightStarted, false)
	s = Rules.apply(s, { kind = "phase", phase = "dawn" })
	eq(s.step, 2)
end)

test("apply never changes its input", function()
	local s = Rules.newState(false)
	local n = Rules.apply(s, { kind = "weapon" })
	eq(s.step, 1)
	eq(n.step, 2)
end)

test("garbage events are ignored", function()
	local s = Rules.newState(false)
	eq(Rules.apply(s, nil).step, 1)
	eq(Rules.apply(s, 5).step, 1)
	eq(Rules.apply(s, { kind = "nonsense" }).step, 1)
end)

test("skip completes at once and is flagged", function()
	local s = Rules.skip(Rules.newState(false))
	eq(s.done, true)
	eq(s.skipped, true)
	eq(Rules.view(s).visible, false)
end)

test("view shows the current step title and counts", function()
	local v = Rules.view(Rules.newState(false))
	eq(v.visible, true)
	eq(v.index, 1)
	eq(v.total, 3)
	eq(v.title, "Find a weapon")
end)

test("every action has a tooltip for every scheme", function()
	eq(#Config.SCHEMES, 3)
	for _, a in Config.ACTIONS do
		for _, scheme in Config.SCHEMES do
			local t = Rules.tooltip(a.id, scheme)
			assert(type(t) == "string" and #t > 0, a.id .. "/" .. scheme)
		end
	end
	eq(Rules.tooltip("Nope", "Touch"), nil)
	eq(Rules.tooltip("Fire", "Nope"), nil)
	eq(#Rules.tooltipList("Gamepad"), #Config.ACTIONS)
end)

-- Keys the existing controllers bind (WeaponController, HealthHud, InventoryHud, BikeController, WeaponController
-- ContextActionService names). Kept here by hand; if a controller changes, this list and the tooltip must change.
test("keyboard tooltips match the keys the controllers bind", function()
	local function binds(id, scheme)
		return table.concat(Config.TOOLTIPS[id][scheme].binds, ",")
	end
	eq(binds("Reload", "KeyboardMouse"), "R")
	eq(binds("Bandage", "KeyboardMouse"), "Four")
	eq(binds("Medkit", "KeyboardMouse"), "Five")
	eq(binds("EquipSlot", "KeyboardMouse"), "One,Two,Three")
	eq(binds("Inventory", "KeyboardMouse"), "Tab")
	eq(binds("ExitVehicle", "KeyboardMouse"), "F")
	eq(binds("Fire", "KeyboardMouse"), "MouseButton1")
	eq(Rules.tooltip("Reload", "KeyboardMouse"), "R")
	eq(Rules.tooltip("Bandage", "KeyboardMouse"), "4")
	eq(Rules.tooltip("Medkit", "KeyboardMouse"), "5")
end)

test("gamepad tooltips match the bound buttons", function()
	eq(Config.TOOLTIPS.ExitVehicle.Gamepad.binds[1], "ButtonB")
	eq(Config.TOOLTIPS.Fire.Gamepad.binds[1], "ButtonR2")
	eq(Config.TOOLTIPS.Reload.Gamepad.binds[1], "ButtonL1")
	eq(Config.TOOLTIPS.Inventory.Gamepad.binds[1], "ButtonY")
end)

test("no two keyboard actions share a key", function()
	local seen, clashes = {}, 0
	for _, a in Config.ACTIONS do
		for _, b in Config.TOOLTIPS[a.id].KeyboardMouse.binds do
			if seen[b] then
				clashes += 1
			end
			seen[b] = a.id
		end
	end
	eq(clashes, 0)
end)

test("scheme detection from device flags and last input", function()
	eq(Rules.schemeFor(false, true, false, "Keyboard"), "KeyboardMouse")
	eq(Rules.schemeFor(true, true, false, "Touch"), "Touch")
	eq(Rules.schemeFor(false, true, true, "Gamepad1"), "Gamepad")
	eq(Rules.schemeFor(true, false, false, nil), "Touch")
	eq(Rules.schemeFor(false, false, true, nil), "Gamepad")
	eq(Rules.schemeFor(false, true, false, nil), "KeyboardMouse")
end)

test("every step has relevant tooltip actions that exist", function()
	local s = Rules.newState(false)
	for i = 1, 3 do
		s.step = i
		local acts = Rules.actionsForStep(s)
		assert(#acts > 0)
		for _, id in acts do
			assert(Config.TOOLTIPS[id], id)
		end
	end
end)

test("an old save without tutorialDone still loads, as not done", function()
	local old = { version = 1, safehouses = {}, lastCheckpoint = "DowntownSpawn", gates = {}, stash = {}, superWeapons = {}, stats = { kills = 3 } }
	local p, status = SaveRules.deserialize(old)
	eq(status, "ok")
	eq(p.tutorialDone, false)
	eq(p.stats.kills, 3)
end)

test("the SaveConfig default for tutorialDone is false and applies to records without the field", function()
	local SaveConfig = require("../src/ReplicatedStorage/Configs/Save/SaveConfig")
	eq(SaveConfig.DEFAULT_TUTORIAL_DONE, false)
	eq(SaveRules.sanitize({}).tutorialDone, false)
	eq(SaveRules.sanitize({ tutorialDone = "yes" }).tutorialDone, false)
	eq(SaveRules.sanitize({ tutorialDone = true }).tutorialDone, true)
end)

test("tutorialDone round-trips through serialize and deserialize", function()
	local p = SaveRules.defaultProfile()
	p.tutorialDone = true
	local rec = SaveRules.serialize(p, nil)
	eq(rec.tutorialDone, true)
	local back = SaveRules.deserialize(rec)
	eq(back.tutorialDone, true)
end)

test("a hostile tutorialDone value is not trusted", function()
	local p = SaveRules.sanitize({ tutorialDone = "yes" })
	eq(p.tutorialDone, false)
	eq(SaveRules.sanitize({ tutorialDone = 1 }).tutorialDone, false)
end)

test("saveTransform writes tutorialDone and a future record is still not overwritten", function()
	local p = SaveRules.defaultProfile()
	p.tutorialDone = true
	local old = { version = 1, lock = { jobId = "j", time = 1 } }
	local rec = SaveRules.saveTransform(old, p, "j", 2, false)
	eq(rec.tutorialDone, true)
	local nilRec, why = SaveRules.saveTransform({ version = 99, lock = { jobId = "j", time = 1 } }, p, "j", 2, false)
	eq(nilRec, nil)
	eq(why, "future version")
end)

test("nextStep spec events walk all three steps", function()
	local s = Rules.newState(false)
	s = Rules.nextStep(s, { kind = "weaponPickedUp" })
	s = Rules.nextStep(s, { kind = "phaseChanged", phase = "night" })
	s = Rules.nextStep(s, { kind = "died" })
	s = Rules.nextStep(s, { kind = "phaseChanged", phase = "dawn" })
	eq(Rules.currentStep(s).id, "SurviveNight")
	s = Rules.nextStep(s, { kind = "phaseChanged", phase = "night" })
	s = Rules.nextStep(s, { kind = "phaseChanged", phase = "dawn" })
	eq(Rules.currentStep(s).id, "FindBike")
	s = Rules.nextStep(s, { kind = "bikeSeated" })
	eq(Rules.isComplete(s), true)
end)

test("nextStep skip completes; isComplete false at start", function()
	local s = Rules.newState(false)
	eq(Rules.isComplete(s), false)
	eq(Rules.isComplete(Rules.nextStep(s, { kind = "skip" })), true)
end)

test("inputKind and tooltipsFor", function()
	eq(Rules.inputKind("Touch"), "Touch")
	eq(Rules.inputKind("Gamepad1"), "Gamepad")
	eq(Rules.inputKind("Keyboard"), "KeyboardMouse")
	eq(Rules.inputKind("Weird"), "KeyboardMouse")
	for _, kind in { "KeyboardMouse", "Touch", "Gamepad" } do
		eq(#Rules.tooltipsFor(kind), #Config.ACTIONS)
	end
	local r = Rules.tooltipsFor("KeyboardMouse", { state = Rules.newState(false) })
	assert(#r > 0 and #r < #Config.ACTIONS)
end)

test("shouldShowTutorial and step markers", function()
	eq(Rules.shouldShowTutorial(nil), true)
	eq(Rules.shouldShowTutorial({}), true)
	eq(Rules.shouldShowTutorial({ tutorialDone = true }), false)
	assert(Config.STEPS[1].marker.x > 0 and Config.STEPS[1].marker.x < 150, "weapon marker is in Downtown")
	eq(Config.STEPS[2].marker, nil)
	eq(Rules.tooltip("DriveBike", "Gamepad"), "Left stick")
end)

test("inputKind maps MouseButton1 to KeyboardMouse; other events do not advance FindWeapon", function()
	eq(Rules.inputKind("MouseButton1"), "KeyboardMouse")
	local s = Rules.newState(false)
	for _, e in { { kind = "bikeSeated" }, { kind = "phaseChanged", phase = "dawn" }, { kind = "died" } } do
		eq(Rules.nextStep(s, e).step, 1)
	end
	eq(Rules.nextStep(s, { kind = "weaponPickedUp" }).step, 2)
end)

print(("%d passed, %d failed"):format(passed, failed))
