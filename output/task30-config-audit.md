# Task 30, step 1: tuning numbers moved into Configs (no value changed)
Moved: SpawnRules HP/DAMAGE_PER_LEVEL, spawner TICK/DESPAWN_CHECK/corpse delay/Howler min radius -> SpawnConfig;
WeaponDamage falloff/splash edge, STARTING_RESERVE_MAGS -> CombatBalanceConfig; Warden RESET_AFTER -> WardenConfig;
pickup respawn/per-region/per-zone/drop lifetime -> LootTablesConfig.PICKUPS; WeaponTiers.ZONE_TIER_WEIGHTS (a second, disagreeing rarity table)
now derived from LootTablesConfig.ZONES.*.weaponTiers; Shared/HealthConfig -> Configs/Health, Shared/DayNightConfig -> Configs/Atmosphere.
Leftovers (not balance): Roblox geometry/UI/prompt ranges, poll intervals (ZoneService, Safehouse, DayNight update, Warden broadcast),
HitValidator lag tolerances (anti-exploit), WalkSpeed 16 default, MapBuilder sizes, cosmetic transparencies.
Only value-changing edits: WeaponTiers.spec expectations now follow LootTablesConfig (Downtown Common/Uncommon only, Dead Zone Epic/Legendary only).

Update after review: ground-pickup tier weights were put back to their values from before task 30. They now live in `LootTablesConfig.PICKUPS.TIER_WEIGHTS`, separate from the container weights in `ZONES`, and the WeaponTiers.spec expectations were restored.
