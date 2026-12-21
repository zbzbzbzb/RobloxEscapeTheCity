# Task 35 step 1: places that depend on map size (audit only, no code changed)
Old sizes: 300/700/1100/1500/1800, wall 1800-1830. New: 150/350/550/750/900.

## Size definitions
- Configs/Zones/{Downtown,Suburbs,Industrial,Wastes,DeadZone}Config (inner/outerHalfSize)
- Shared/ZoneMap: WALL_INNER=1800, WALL_OUTER=1830, road/gate widths
- Shared/HudRules.GATE_X=1800 (should read ZoneMap.WALL_INNER)
- default.project.json + Configs/PerformanceConfig: streaming 1024/256; IDLE_DESPAWN_DISTANCE 170; maxDistance LOD bands 120/220; RemoteGuard reach 650
- Configs/VerticalSliceConfig + Shared/SliceRules (derives max half size from zone configs; slice tiling spec needed)

## Fixed positions (x,z typed as numbers)
- Configs/Vehicles/VehicleSpawnConfig: per-zone slots, fuel spots, keys (places Garage/House); ABANDON_MIN_PLAYER_DIST=150
- Configs/Zones/ZoneGatesConfig: 4 gates: halfSize, barrier, control, keyPickup, code notes (Suburbs), 3 fuses (Industrial), lever + key (Wastes)
- Configs/Zones/SafehouseConfig: x=150/500/900/1300/1650, z=60 (mid-ring; MapBuilder also places checkpoints)
- Configs/Weapons/SuperWeaponSources: 5 bunker/puzzle spots, WastesKeycard, FoundryKeycard, PlasmaCore, CoolantCell x2, FocusLens
- Configs/Tutorial/TutorialConfig markers (bike marker -100,120; weapon marker 50,55 near spawn 40,40)
- Configs/Monsters/WardenConfig: ARENA_CENTER_X=1650, ARENA_RADIUS=110, TRIGGER_RADIUS=130 (used by Shared/Warden, WardenService, MapBuilder:370)
- MapBuilder: DowntownSpawn (40,40), checkpoints, LAMP_SPACING=120, ROAD_CLEARANCE=20, building placement, Regions
- Gate: Barrier z = zone halfSize, hard-coded in ZoneGatesConfig; Gate opening in +X wall

## Distances that depend on map scale
- SpawnConfig: MIN 45, MAX 110, DESPAWN 260; SpawnRules; SafehouseRules (no-spawn radius check needed)
- MonsterAiConfig ACTIVE_RADIUS 220, giveUpDistance 130-300, sight/hearing; PerformanceConfig PerfRules
- VehicleSpawnConfig ABANDON_MIN_PLAYER_DIST 150; CarConfig EXPLODE radius
- MapBuilder LAMP_SPACING, ROAD_CLEARANCE; MapDetailRules spacing/props

## Other users (read zone sizes, probably no edits)
ZoneService, ZoneHud/compass, LootService (Regions), SaveService (stores checkpoint name only: grep found no saved position; old saves still load but verify), HealthService respawn, MonsterSpawnerService, VehicleSpawnerService, ZoneGateService, TutorialService/TutorialHud, SuperWeaponService.
Tests with size-bound numbers: MonsterSpawner, Safehouses, Performance, LootTables, MapDetail, VehicleSpawn, ZoneGates, Warden, VerticalSlice, DeadZoneRoster, WastesRoster, Hud, Coop.
