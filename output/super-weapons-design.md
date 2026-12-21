# Super weapons (endgame) - design

Why: Dead Zone elites have armour class 6 and 50% resistance; only penetration >= 6 (tier Super) does full damage. Legendary weapons do at most 5% of raw damage to them. So progress to the Gate needs at least one super weapon. Each is a reward for exploring and uses a different mechanic and source. All numbers: `Configs/Weapons/*Config.luau` and `SuperWeaponSources.luau`.

| Weapon | Role / feel | Key numbers | Source | Why it feels earned |
|---|---|---|---|---|
| Railgun | Anti-armour sniper; pierces lines of monsters | 900 dmg, 0.5/s, 4 rounds, pierce 4 x0.75 | Hidden bunker (Wastes), needs WastesKeycard | Find the card in the Wastes, then find an unmarked manhole |
| Minigun | Sustained suppression | 45 dmg, 20/s, 300 rounds | Foundry bunker (Industrial), FoundryKeycard | Two-step errand; heavy ammo |
| Tesla Rifle | Crowd control, chains between monsters | 120 dmg, 4/s, 4 jumps x0.7 within 25 studs | Substation puzzle (Industrial) | Escape-room: order of 4 breakers from a wall note |
| Daybreaker | UV beam; specialist vs night monsters | 60 dmg, 12/s, x2.5 vs `NightMonster` | Boss drop: Wastes_Broodmother | Fight the boss; co-op share rule |
| Plasma Cannon | Explosive heavy hitter | 450 dmg, 0.7/s, 14-stud splash | Crafting at the Salvage Workbench | Collect 4 rare parts across Suburbs, Industrial, Wastes |

Rocket Launcher (idea list) is left out: the Grenade Launcher already fills that role; the Plasma Cannon is the endgame splash weapon.

## Rules
- Super is never in `ROLLABLE`, zone weights or `LootService` rolls.
- Server decides everything: prompts are re-checked for alive, not downed, in range, not already owned; keys, parts and puzzle progress are per player, so co-op players do not steal from each other. The boss drop goes to everyone with >= 15% of damage dealt.
- Obtaining is idempotent: you cannot hold two copies; if you lose the Tool on respawn you can obtain it again (keys and parts stay as Player attributes until the player leaves; saving comes with the DataStore task).
- Effects are data-driven: `pierce`, `chain`, `nightMultiplier`, `splashRadius`. Maths in `Shared/SuperWeaponMath.luau`; `WeaponService` only wires it.

## Balance check (spec)
Effective DPS on an elite (after 50% resistance) is at least 10x the best Legendary for every super weapon; with these numbers an elite (1200 HP) dies in roughly 3 Railgun shots, ~5 s of Tesla, ~3 s of Minigun.

## Open items
Boss/monster spawner and `NightMonster` tagging, ammo pickups for the new ammo types, real models/sounds/rooms, DataStore saving of keys/parts/unlocks, tuning of coordinates on the real map.
