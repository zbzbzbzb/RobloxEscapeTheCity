# Task 30 step 3 – tuning (numbers model only, no Roblox Studio play-through)
Targets: Configs/Balance/BalanceTargetsConfig.luau. Best-weapon rows, 1 player (before -> after):

| Zone/phase | ttk s | pressure /s | danger dps | survival s |
|---|---|---|---|---|
| Downtown night | 0.7 -> 0.55 | 0.100 -> 0.067 | 2.0 -> 0.9 | 61 -> 132 |
| Suburbs night | 0.8 -> 1.0 | 0.188 -> 0.125 | 9.2 -> 3.6 | 15 -> 38 |
| Industrial night | 2.6 -> 2.0 | 0.308 -> 0.200 | 24 -> 8.1 | 6.2 -> 18.5 |
| Wastes day | 2.2 -> 2.4 | 0.300 -> 0.167 | 44 -> 9.6 | 3.7 -> 17 |
| Wastes night | 4.5 -> 3.8 | 0.600 -> 0.250 | 197 -> 24.5 | 0.8 -> 6.7 |
| Dead Zone night | 47.7 -> 24.2 | 0.625 -> 0.375 | 380 -> 61.8 | 0.5 -> 3.1 |
| Warden, Super only (1p / 4p) | 42 / 40 s -> 124 / 102 s | | | |
| Warden, Legendary-assisted (1p) | 508 s -> 1692 s (4p: cannot kill) | | | |
| Warden phase survival 1/2/3 | 10.1 / 1.1 / 6.8 -> 10.1 / 3.6 / 6.8 s | | | |

Changed: SpawnConfig (intervals, night mults, HP/DAMAGE_PER_LEVEL, MAX_PER_PLAYER 8->5), MonsterAiConfig attackDamage,
CombatBalanceConfig hp (Suburbs/Wastes up, Warden 6000->20000), MonsterRosterConfig nightBuff (Wastes), WardenConfig SUMMON_MAX_LIVE 4->3.
Day has no spawns in Downtown/Suburbs/Industrial by design, so strict rise per phase applies to zones that spawn in it.
All 28 specs pass on the real Luau VM; no existing spec needed changing.
