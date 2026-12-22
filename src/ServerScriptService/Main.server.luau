--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Constants = require(ReplicatedStorage.Shared.Constants)
require(ReplicatedStorage.Remotes)

print(("[%s] server started with %d zones"):format(Constants.GAME_NAME, #Constants.ZONES))

local SliceConfig = require(ReplicatedStorage.Configs.VerticalSliceConfig)
local SliceRules = require(ReplicatedStorage.Shared.SliceRules)
local sliceOn = SliceRules.isEnabled(SliceConfig)
if sliceOn then
	print(("[%s] VERTICAL SLICE MODE ON: zones %s only; Industrial and outer zones, super weapons and the Warden are skipped"):format(Constants.GAME_NAME, table.concat(SliceConfig.ZONES, "+")))
end

local MapBuilder = require(script.Parent.Systems.MapBuilder)
MapBuilder.build()

-- Save data first: the services below register their apply/export hooks with it.
local SaveService = require(script.Parent.Systems.SaveService)
SaveService.start()

local PurchaseService = require(script.Parent.Systems.PurchaseService)
PurchaseService.start()
-- Game Pass ownership (server only); later services read GamePassService.owns.
local GamePassService = require(script.Parent.Systems.GamePassService)
GamePassService.start()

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

if not sliceOn then
	local SuperWeaponService = require(script.Parent.Systems.SuperWeaponService)
	SuperWeaponService.start()
end

local ZoneGateService = require(script.Parent.Systems.ZoneGateService)
ZoneGateService.start()

local ScrapService = require(script.Parent.Systems.ScrapService)
ScrapService.start()
local SafehouseService = require(script.Parent.Systems.SafehouseService)
SafehouseService.start()

local CosmeticsService = require(script.Parent.Systems.CosmeticsService)
CosmeticsService.start()

local PartyService = require(script.Parent.Systems.PartyService)
PartyService.start()

local MonsterAiService = require(script.Parent.Systems.MonsterAiService)
MonsterAiService.start()

local MonsterSpawnerService = require(script.Parent.Systems.MonsterSpawnerService)
MonsterSpawnerService.start()

if not sliceOn then
	local WardenService = require(script.Parent.Systems.WardenService)
	WardenService.start()
end

local VehicleService = require(script.Parent.Systems.VehicleService)
VehicleService.start()

local CarService = require(script.Parent.Systems.CarService)
CarService.start()

local VehicleSpawnerService = require(script.Parent.Systems.VehicleSpawnerService)
VehicleSpawnerService.start()

-- Game Pass effects that touch the world: starter kit, fast travel, garage, VIP rooms (needs inventory, safehouses, vehicles).
local PassPerksService = require(script.Parent.Systems.PassPerksService)
PassPerksService.start()

-- Last: the tutorial watches pickups, the day phase and bikes started above.
local TutorialService = require(script.Parent.Systems.TutorialService)
TutorialService.start()

-- After the tutorial: the start kit reads its pistol and bike; navigation reads gates, safehouses, cars and parties.
local StartKitService = require(script.Parent.Systems.StartKitService)
StartKitService.start()

local NavService = require(script.Parent.Systems.NavService)
NavService.start()
