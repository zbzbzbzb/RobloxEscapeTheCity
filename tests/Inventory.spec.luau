--!nocheck
-- Spec for InventoryRules / InventoryConfig and tier colours. Run from the repo root.
local Rules = require("../src/ReplicatedStorage/Shared/InventoryRules")
local Config = require("../src/ReplicatedStorage/Configs/Inventory/InventoryConfig")
local Tiers = require("../src/ReplicatedStorage/Shared/WeaponTiers")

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

local function fullHotbar()
	local s = Rules.newState()
	for i = 1, Config.HOTBAR_SLOTS do
		eq(Rules.add(s, "weapon", "W" .. i).status, "added")
	end
	return s
end

test("config limits are 4 hotbar and 8 backpack slots", function()
	eq(Config.HOTBAR_SLOTS, 4)
	eq(Config.BACKPACK_SLOTS, 8)
end)

test("weapons fill hotbar slots in order", function()
	local s = Rules.newState()
	local r = Rules.add(s, "weapon", "Pistol")
	eq(r.ok, true)
	eq(r.slot, 1)
	eq(Rules.add(s, "weapon", "Rifle").slot, 2)
	eq(Rules.hotbarCount(s), 2)
	eq(s.hotbar[1], "Pistol")
end)

test("full hotbar returns full + swapSlot and never exceeds the limit", function()
	local s = fullHotbar()
	eq(Rules.canAdd(s, "weapon", "Extra"), false)
	local r = Rules.add(s, "weapon", "Extra")
	eq(r.ok, false)
	eq(r.status, "full")
	eq(r.swapSlot, 1)
	eq(Rules.hotbarCount(s), Config.HOTBAR_SLOTS)
	eq(Rules.hasWeapon(s, "Extra"), false)
	eq(Rules.add(s, "weapon", "Extra", nil, nil, 3).swapSlot, 3)
	eq(Rules.add(s, "weapon", "Extra", nil, nil, 99).swapSlot, 1)
end)

test("swapIn replaces the slot and returns the displaced weapon", function()
	local s = fullHotbar()
	local ok, old = Rules.swapIn(s, 2, "Extra")
	eq(ok, true)
	eq(old, "W2")
	eq(s.hotbar[2], "Extra")
	eq(Rules.hotbarCount(s), 4)
	eq((Rules.swapIn(s, 9, "Z")), false)
	eq((Rules.swapIn(s, 1, "Extra")), false) -- already owned
end)

test("duplicate weapon is refused", function()
	local s = Rules.newState()
	Rules.add(s, "weapon", "Pistol")
	local r = Rules.add(s, "weapon", "Pistol")
	eq(r.ok, false)
	eq(r.reason, "duplicate")
	eq(Rules.hotbarCount(s), 1)
end)

test("items stack up to their max and spill into a new slot", function()
	local s = Rules.newState()
	local max = Rules.stackMax("Medkit")
	eq(max, 3)
	eq(Rules.add(s, "item", "Medkit", 2).status, "added")
	local r = Rules.add(s, "item", "Medkit", 2)
	eq(r.status, "added")
	eq(s.backpack[1].qty, 3)
	eq(s.backpack[2].qty, 1)
	eq(Rules.countOf(s, "Medkit"), 4)
	eq(Rules.stackMax("Unknown"), Config.DEFAULT_STACK)
end)

test("full backpack: partial then full, never beyond 8 slots", function()
	local s = Rules.newState()
	local cap = Config.BACKPACK_SLOTS * Rules.stackMax("Medkit")
	local r = Rules.add(s, "item", "Medkit", cap + 5)
	eq(r.status, "partial")
	eq(r.added, cap)
	eq(r.left, 5)
	eq(Rules.backpackCount(s), Config.BACKPACK_SLOTS)
	local r2 = Rules.add(s, "item", "Bandage", 1)
	eq(r2.status, "full")
	eq(r2.ok, false)
	eq(Rules.backpackCount(s), Config.BACKPACK_SLOTS)
	eq(Rules.canAdd(s, "item", "Bandage", 1), false)
	eq(Rules.canAdd(s, "item", "Medkit", 1), false)
end)

test("a full backpack still tops up an existing partial stack", function()
	local s = Rules.newState()
	for i = 1, 7 do
		Rules.add(s, "item", "Medkit", 3)
	end
	Rules.add(s, "item", "Bandage", 2)
	eq(Rules.backpackCount(s), 8)
	eq(Rules.canAdd(s, "item", "Bandage", 3), true)
	eq(Rules.add(s, "item", "Bandage", 3).status, "added")
	eq(Rules.countOf(s, "Bandage"), 5)
	eq(Rules.add(s, "item", "Bandage", 1).status, "full")
end)

test("invalid input is rejected without changing state", function()
	local s = Rules.newState()
	eq(Rules.add(s, "item", "Medkit", 0).status, "invalid")
	eq(Rules.add(s, "item", "Medkit", -2).status, "invalid")
	eq(Rules.add(s, "item", "Medkit", 1.5).status, "invalid")
	eq(Rules.add(s, "item", "Medkit", 0 / 0).status, "invalid")
	eq(Rules.add(s, "item", "", 1).status, "invalid")
	eq(Rules.add(s, "gizmo", "X", 1).status, "invalid")
	eq(Rules.backpackCount(s), 0)
end)

test("move: into empty slot, swap, and merge stacks", function()
	local s = Rules.newState()
	Rules.add(s, "weapon", "A")
	Rules.add(s, "weapon", "B")
	eq(Rules.move(s, "hotbar", 1, 4), true)
	eq(s.hotbar[4], "A")
	eq(s.hotbar[1], nil)
	eq(Rules.move(s, "hotbar", 2, 4), true) -- swap
	eq(s.hotbar[2], "A")
	eq(s.hotbar[4], "B")
	eq(Rules.move(s, "hotbar", 1, 2), false) -- empty source
	eq(Rules.move(s, "hotbar", 1, 5), false) -- out of range
	eq(Rules.move(s, "pocket", 1, 2), false)
	s.backpack[1] = { id = "Medkit", qty = 2 }
	s.backpack[3] = { id = "Medkit", qty = 2 }
	eq(Rules.move(s, "backpack", 1, 3), true)
	eq(s.backpack[3].qty, 3)
	eq(s.backpack[1].qty, 1)
	eq(Rules.countOf(s, "Medkit"), 4)
end)

test("drop: weapon, part of a stack, whole stack, empty/invalid", function()
	local s = Rules.newState()
	Rules.add(s, "weapon", "Pistol")
	Rules.add(s, "item", "PistolAmmo", 100)
	local w = Rules.drop(s, "hotbar", 1)
	eq(w.kind, "weapon")
	eq(w.id, "Pistol")
	eq(s.hotbar[1], nil)
	eq(Rules.drop(s, "hotbar", 1), nil)
	local d = Rules.drop(s, "backpack", 1, 30)
	eq(d.qty, 30)
	eq(s.backpack[1].qty, 70)
	eq(Rules.drop(s, "backpack", 1, 500).qty, 70) -- clamped
	eq(s.backpack[1], nil)
	eq(Rules.drop(s, "backpack", 9), nil)
	eq(Rules.drop(s, "backpack", 1, -1), nil)
end)

test("a drop frees room for a pickup that was full", function()
	local s = fullHotbar()
	eq(Rules.add(s, "weapon", "Extra").status, "full")
	Rules.drop(s, "hotbar", 3)
	local r = Rules.add(s, "weapon", "Extra")
	eq(r.status, "added")
	eq(r.slot, 3)
end)

test("consume removes across stacks", function()
	local s = Rules.newState()
	Rules.add(s, "item", "Bandage", 7)
	eq(Rules.consume(s, "Bandage", 6), 6)
	eq(Rules.countOf(s, "Bandage"), 1)
	eq(Rules.consume(s, "Bandage", 5), 1)
	eq(Rules.backpackCount(s), 0)
end)

test("ammoLabel formats mag / reserve and is safe", function()
	eq(Rules.ammoLabel(12, 90), "12 / 90")
	eq(Rules.ammoLabel(0, 0), "0 / 0")
	eq(Rules.ammoLabel(nil, 5), "")
	eq(Rules.ammoLabel(-3, 0 / 0), "0 / 0")
	eq(Rules.ammoLabel(7, nil), "7 / 0")
end)

test("every tier has a distinct colour through WeaponTiers.colorOf", function()
	local seen = {}
	eq(#Tiers.TIERS, 6)
	for _, tier in Tiers.TIERS do
		local c = Tiers.colorOf(tier)
		assert(c ~= nil, tier .. " has no colour")
		local key = ("%d,%d,%d"):format(c.r, c.g, c.b)
		eq(seen[key], nil)
		seen[key] = tier
	end
end)

test("every config stack size is a positive integer", function()
	for id, n in Config.STACK_SIZES do
		assert(type(n) == "number" and n >= 1 and n == math.floor(n), id)
	end
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then
	error("Inventory spec failed")
end
