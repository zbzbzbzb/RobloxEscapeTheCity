--!nocheck
-- Spec for MovementRules and MovementConfig. Pure: no Roblox.
local Rules = require("../src/ReplicatedStorage/Shared/MovementRules")
local Config = require("../src/ReplicatedStorage/Configs/Movement/MovementConfig")
local HealthConfig = require("../src/ReplicatedStorage/Configs/Health/HealthConfig")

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

local MAX = Config.STAMINA_MAX
local DELAY = Config.STAMINA_REGEN_DELAY

test("config: walk is 16 and crouch < walk < sprint", function()
	eq(Config.WALK_SPEED, 16)
	eq(Config.CROUCH_SPEED < Config.WALK_SPEED, true)
	eq(Config.WALK_SPEED < Config.SPRINT_SPEED, true)
	eq(Config.STAMINA_MIN_TO_SPRINT <= MAX, true)
end)

test("speedFor: each mode gives its configured speed", function()
	eq(Rules.speedFor("Walk", false), Config.WALK_SPEED)
	eq(Rules.speedFor("Sprint", false), Config.SPRINT_SPEED)
	eq(Rules.speedFor("Crouch", false), Config.CROUCH_SPEED)
end)

test("speedFor: downed overrides every mode", function()
	for _, m in { "Walk", "Sprint", "Crouch" } do
		eq(Rules.speedFor(m, true), HealthConfig.DOWNED.DOWNED_WALK_SPEED)
	end
end)

test("nextMode: no input stays Walk", function()
	eq(Rules.nextMode("Walk", false, false, MAX, true), "Walk")
	eq(Rules.nextMode("Sprint", false, false, MAX, true), "Walk")
end)

test("nextMode: sprint needs movement", function()
	eq(Rules.nextMode("Walk", true, false, MAX, false), "Walk")
	eq(Rules.nextMode("Sprint", true, false, MAX, false), "Walk")
end)

test("nextMode: sprint starts with enough stamina, not with empty or too little", function()
	eq(Rules.nextMode("Walk", true, false, MAX, true), "Sprint")
	eq(Rules.nextMode("Walk", true, false, Config.STAMINA_MIN_TO_SPRINT, true), "Sprint")
	eq(Rules.nextMode("Walk", true, false, 0, true), "Walk")
	eq(Rules.nextMode("Walk", true, false, Config.STAMINA_MIN_TO_SPRINT - 1, true), "Walk")
end)

test("nextMode: a running sprint continues on low stamina but stops at 0", function()
	eq(Rules.nextMode("Sprint", true, false, 1, true), "Sprint")
	eq(Rules.nextMode("Sprint", true, false, 0, true), "Walk")
end)

test("nextMode: crouch cancels sprint and wins when both are wanted", function()
	eq(Rules.nextMode("Sprint", false, true, MAX, true), "Crouch")
	eq(Rules.nextMode("Walk", true, true, MAX, true), "Crouch")
	eq(Rules.nextMode("Sprint", true, true, MAX, true), "Crouch")
end)

test("nextMode: crouch works standing still and with empty stamina", function()
	eq(Rules.nextMode("Walk", false, true, 0, false), "Crouch")
end)

test("nextMode: leaving crouch with sprint held needs stamina to start", function()
	eq(Rules.nextMode("Crouch", true, false, MAX, true), "Sprint")
	eq(Rules.nextMode("Crouch", true, false, 1, true), "Walk")
end)

test("tickStamina: sprinting while moving drains", function()
	eq(Rules.tickStamina(50, "Sprint", true, 1, 0), 50 - Config.STAMINA_DRAIN_PER_SEC)
end)

test("tickStamina: never goes below 0", function()
	eq(Rules.tickStamina(5, "Sprint", true, 10, 0), 0)
	eq(Rules.tickStamina(0, "Sprint", true, 1, 0), 0)
end)

test("tickStamina: never goes above max", function()
	eq(Rules.tickStamina(MAX, "Walk", true, 1, DELAY), MAX)
	eq(Rules.tickStamina(MAX - 1, "Walk", false, 100, DELAY + 5), MAX)
end)

test("tickStamina: regen waits for the delay, then refills", function()
	eq(Rules.tickStamina(10, "Walk", true, 1, DELAY - 0.1), 10)
	eq(Rules.tickStamina(10, "Walk", true, 1, DELAY), 10 + Config.STAMINA_REGEN_PER_SEC)
	eq(Rules.tickStamina(10, "Crouch", false, 1, DELAY), 10 + Config.STAMINA_REGEN_PER_SEC)
end)

test("tickStamina: sprint mode standing still does not drain", function()
	eq(Rules.tickStamina(50, "Sprint", false, 1, 0), 50)
end)

test("tickStamina: dt 0 changes nothing", function()
	eq(Rules.tickStamina(42, "Sprint", true, 0, 0), 42)
	eq(Rules.tickStamina(42, "Walk", true, 0, DELAY), 42)
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then
	error("spec failed")
end
