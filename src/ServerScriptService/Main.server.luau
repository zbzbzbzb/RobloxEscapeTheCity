--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Constants = require(ReplicatedStorage.Shared.Constants)
require(ReplicatedStorage.Remotes)

print(("[%s] server started with %d zones"):format(Constants.GAME_NAME, #Constants.ZONES))

local MapBuilder = require(script.Parent.Systems.MapBuilder)
MapBuilder.build()

-- Save data first: the services below register their apply/export hooks with it.
local SaveService = require(script.Parent.Systems.SaveService)
SaveService.start()

local ZoneService = require(script.Parent.Systems.ZoneService)
ZoneService.start()

local DayNightService = require(script.Parent.Systems.DayNightService)
DayNightService.start()

local HealthService = require(script.Parent.Systems.HealthService)
HealthService.start()

local WeaponService = require(script.Parent.Systems.WeaponService)
WeaponService.start()

local InventoryService = require(script.Parent.Systems.InventoryService)
InventoryService.start()

local LootService = require(script.Parent.Systems.LootService)
LootService.start()

local SuperWeaponService = require(script.Parent.Systems.SuperWeaponService)
SuperWeaponService.start()

local ZoneGateService = require(script.Parent.Systems.ZoneGateService)
ZoneGateService.start()

local SafehouseService = require(script.Parent.Systems.SafehouseService)
SafehouseService.start()

local PartyService = require(script.Parent.Systems.PartyService)
PartyService.start()

local MonsterAiService = require(script.Parent.Systems.MonsterAiService)
MonsterAiService.start()

local MonsterSpawnerService = require(script.Parent.Systems.MonsterSpawnerService)
MonsterSpawnerService.start()

local WardenService = require(script.Parent.Systems.WardenService)
WardenService.start()

local VehicleService = require(script.Parent.Systems.VehicleService)
VehicleService.start()

local CarService = require(script.Parent.Systems.CarService)
CarService.start()

local VehicleSpawnerService = require(script.Parent.Systems.VehicleSpawnerService)
VehicleSpawnerService.start()

-- Last: the tutorial watches pickups, the day phase and bikes started above.
local TutorialService = require(script.Parent.Systems.TutorialService)
TutorialService.start()
