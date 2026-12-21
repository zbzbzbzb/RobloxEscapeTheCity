# Task 31 · Roblox store listing

**Title:** Escape the City

**Tagline:** Six zones. One wall. Get out together.

## Description (paste into Creator Hub)

```text
The city is walled off and you spawn in its centre. The only way out is through.

Escape the City is a co-op survival escape game. Loot weapons, keys and vehicles, survive the night, unlock the next zone and push outwards: Downtown, Suburbs, Industrial, the Wastes, the Dead Zone and finally the Gate.

- Co-op for up to 8 players: revive downed friends, share cars, take on the final boss together
- Six zones, each more dangerous than the last, with key-locked zone gates
- Day/night cycle: the streets are calm by day and full of monsters after dark
- Weapon tiers from Common to Legendary, plus super weapons for the Dead Zone
- Bikes, cars and armoured trucks (find the key, keep the tank full)
- Safehouses to rest, trade and save your progress

Fight fantasy monsters, not people. Gather your squad, survive the night and open the Gate.
```

## Checks
- Character count of the block, by `wc -m`: **844** (≤ 1000).
- Co-op up to 8 matches `CoopConfig.MAX_PLAYERS = 8` (`src/ReplicatedStorage/Configs/Coop/CoopConfig.luau`).
- No gore claim and no real-world violence claim. It does NOT claim "no PvP": see the PvP finding in the questionnaire. Do not add that claim unless the code is changed.
- Facts come from the repo: six zones (`Configs/Zones/`), tiers (`Shared/WeaponTiers.luau`), bikes, cars and armoured trucks (`Configs/Vehicles/`, `CarService.luau`), key-locked gates (`ZoneGatesConfig.luau`), safehouses with saves.

## Genre tags (suggest 5-8)
Survival, Co-op, Shooter, Adventure, Horror (mild), Open World, Escape, Zombies/Monsters

## [HUMAN]
Pasting into Creator Hub and choosing the genre are manual, online steps.
