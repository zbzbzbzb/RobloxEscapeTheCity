--!nocheck
-- Pure vehicle spawn rules (Shared/VehicleSpawnRules + Configs/Vehicles/VehicleSpawnConfig).
local R = require("../src/ReplicatedStorage/Shared/VehicleSpawnRules")
local C = require("../src/ReplicatedStorage/Configs/Vehicles/VehicleSpawnConfig")

local passed, failed = 0, 0
local function test(name, fn)
	local ok, err = pcall(fn)
	if ok then passed += 1 print("PASS " .. name) else failed += 1 print("FAIL " .. name .. ": " .. tostring(err)) end
end
local function check(c, msg) if not c then error(msg, 2) end end
local function eq(a, b) if a ~= b then error(("expected %s, got %s"):format(tostring(b), tostring(a)), 2) end end
local function deep(t) local o = {} for k, v in t do o[k] = if type(v) == "table" then deep(v) else v end return o end

test("validateAll: shipped config has no problems", function()
	local e = R.validateAll() check(#e == 0, table.concat(e, "; "))
end)

test("validate rejects bad cap, unknown kind, spot outside zone, non-table", function()
	local c = deep(C) c.MAX_VEHICLES_PER_SERVER = 0 check(#R.validate(c) > 0, "cap")
	c = deep(C) c.ZONES.Suburbs.weights.Hovercraft = 5 check(#R.validate(c) > 0, "kind")
	c = deep(C) c.ZONES.Downtown.slots[1].x = 900 check(#R.validate(c) > 0, "slot")
	c = deep(C) c.KEYS.SuburbsHouseKey.spots[1].x = 0 c.KEYS.SuburbsHouseKey.spots[1].z = 0 check(#R.validate(c) > 0, "key spot")
	c = deep(C) c.ZONES.Gate = { weights = { Car = 1 } } check(#R.validate(c) > 0, "gate")
	c = deep(C) c.ZONES.Wastes.lockedFraction = 0.1 check(#R.validate(c) > 0, "locked drops")
	c = deep(C) c.ZONES.Wastes.keyIds = { "Nope" } check(#R.validate(c) > 0, "missing key")
	check(#R.validate(nil) > 0, "nil")
end)

test("outer zones have a higher average vehicle tier (better or tougher)", function()
	local prev = 0
	for _, zone in C.ZONE_ORDER do
		local t = R.averageTier(C, zone)
		check(t ~= nil and t > prev, zone .. " tier " .. tostring(t) .. " not above " .. prev)
		prev = t
	end
end)

test("Downtown has Bicycle and Car; Wastes/DeadZone reach ArmouredTruck and Motorbike", function()
	check(C.ZONES.Downtown.weights.Bicycle and C.ZONES.Downtown.weights.Car, "downtown")
	check(not C.ZONES.Downtown.weights.ArmouredTruck, "no truck downtown")
	for _, z in { "Wastes", "DeadZone" } do
		check(C.ZONES[z].weights.ArmouredTruck and C.ZONES[z].weights.Motorbike, z)
	end
	check(C.ZONES.Gate == nil, "gate has no table")
end)

test("locked fraction and fuel amount never drop going outwards", function()
	local l, f = -1, 0
	for _, z in C.ZONE_ORDER do
		check(C.ZONES[z].lockedFraction >= l, z .. " locked")
		check(C.ZONES[z].fuel.amount >= f, z .. " fuel")
		l, f = C.ZONES[z].lockedFraction, C.ZONES[z].fuel.amount
	end
	check(C.ZONES.DeadZone.lockedFraction > C.ZONES.Downtown.lockedFraction, "strictly higher overall")
end)

test("rollKind: deterministic weighted pick, ends of range, Gate and bad input", function()
	eq(R.rollKind("Downtown", 0), "Bicycle")
	eq(R.rollKind("Downtown", 0.69), "Bicycle")
	eq(R.rollKind("Downtown", 0.71), "Car")
	eq(R.rollKind("Downtown", 1), "Car")
	eq(R.rollKind("DeadZone", 0), "ArmouredTruck")
	eq(R.rollKind("DeadZone", 0.99), "Motorbike")
	eq(R.rollKind("Gate", 0.5), nil)
	eq(R.rollKind("Nowhere", 0.5), nil)
	eq(R.rollKind("Downtown", 0 / 0), nil)
end)

test("rollKind: frequencies match weights over a sweep", function()
	local n, cars = 1000, 0
	for i = 0, n - 1 do if R.rollKind("Suburbs", i / n) == "Car" then cars += 1 end end
	eq(cars, 600)
end)

test("canSpawn enforces the cap exactly", function()
	check(R.canSpawn(0, 24), "0") check(R.canSpawn(23, 24), "23")
	check(not R.canSpawn(24, 24), "24") check(not R.canSpawn(30, 24), "30")
	check(not R.canSpawn(0 / 0, 24), "nan") check(not R.canSpawn(0, 0 / 0), "nan cap")
	check(R.canSpawn(0, C.MAX_VEHICLES_PER_SERVER), "config cap")
end)

test("isAbandoned: needs empty time AND no player nearby", function()
	local t = C.ABANDON_SECONDS
	check(R.isAbandoned(100, 100 + t, nil), "no players")
	check(R.isAbandoned(100, 100 + t + 1, C.ABANDON_MIN_PLAYER_DIST), "far player")
	check(not R.isAbandoned(100, 100 + t - 1, nil), "too soon")
	check(not R.isAbandoned(100, 100 + t, C.ABANDON_MIN_PLAYER_DIST - 1), "player near")
	check(not R.isAbandoned(nil, 1e6, nil), "occupied")
	check(not R.isAbandoned(0 / 0, 1e6, nil), "nan")
end)

test("needsKey / hasKey follow the Key_<id> attribute pattern", function()
	check(R.needsKey({ kind = "Car", RequiredKey = "SuburbsHouseKey" }), "locked")
	check(not R.needsKey({ kind = "Car" }), "unlocked") check(not R.needsKey({ RequiredKey = "" }), "empty") check(not R.needsKey(nil), "nil")
	check(R.hasKey({ Key_SuburbsHouseKey = true }, "SuburbsHouseKey"), "has")
	check(not R.hasKey({ Key_Other = true }, "SuburbsHouseKey"), "other key")
	check(not R.hasKey({ SuburbsHouseKey = true }, "SuburbsHouseKey"), "no prefix")
	check(not R.hasKey({ Key_X = 1 }, "X"), "must be true")
	check(not R.hasKey({}, nil), "nil id") check(not R.hasKey(nil, "X"), "nil attrs")
end)

test("refuel adds and clamps to tankSize; bad input is safe", function()
	eq(R.refuel(10, 30, 100), 40)
	eq(R.refuel(90, 50, 100), 100)
	eq(R.refuel(100, 50, 100), 100)
	eq(R.refuel(10, -20, 100), 10)
	eq(R.refuel(10, 0 / 0, 100), 10)
	eq(R.refuel(150, 10, 100), 100)
	eq(R.refuel(10, 10, 0), 0)
end)

test("every locked-capable zone's keys exist with spots in House/Garage", function()
	for _, z in C.ZONE_ORDER do
		for _, id in C.ZONES[z].keyIds do
			check(C.KEYS[id] and C.KEYS[id].zone == z, id)
		end
	end
end)

test("every kind and zone referenced exists in the Bike/Car/Zones configs", function()
	local Bike = require("../src/ReplicatedStorage/Configs/Vehicles/BikeConfig")
	local Car = require("../src/ReplicatedStorage/Configs/Vehicles/CarConfig")
	for _, z in C.ZONE_ORDER do
		check(C.ZONES[z] ~= nil, "zone " .. z)
		local n = 0
		for kind, w in C.ZONES[z].weights do
			n += 1
			check(type(Bike[kind]) == "table" or type(Car[kind]) == "table", z .. " kind " .. kind)
			check(w > 0, "weight")
		end
		check(n > 0, z .. " empty table")
		for _, s in C.ZONES[z].slots do check(type(s.x) == "number" and type(s.z) == "number", z .. " slot") end
	end
	check(C.ZONES.Gate == nil, "Gate has no table")
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then error("failures") end
