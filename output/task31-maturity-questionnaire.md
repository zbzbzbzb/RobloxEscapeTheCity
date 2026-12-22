# Task 31 · Maturity & compliance questionnaire (draft)

> ⚠️ **Drafted from training knowledge, NOT checked against the current Roblox Experience Guidelines. A human must verify every answer against the live Creator Hub questionnaire and guidelines before submitting.** Category names and answer scales below are approximate. No Roblox page was fetched.

## Important finding: players CAN damage each other
The earlier draft said "no PvP". The code says otherwise:
- `src/ServerScriptService/Systems/WeaponService.luau`: `applyToTarget` has a branch `Players:GetPlayerFromCharacter(targetModel)` that calls `HealthService.damage(targetPlayer, ...)`.
- `onFire` accepts any Model the client names as target. The only checks are `targetModel ~= character` and a HitValidator that rejects `shooterId == targetId`. I found no team or friendly-fire filter.
- `fireSplash` (grenade launcher and other splash weapons) hits every humanoid in the blast except the shooter, players included (`WeaponSplash.plan`).
- Only the chain, pierce and Tesla paths skip players explicitly.

So friendly fire and PvP damage exist, probably by accident. The README describes co-op only. **Human decision:** (a) add a server-side friendly-fire filter, which is a code change outside this step, then answer PvP "No"; or (b) leave it and answer PvP honestly as "Yes / possible". Until then, answer (b). The store description does not claim "no PvP".

## Answers by area

| Area | Draft answer | Evidence |
|---|---|---|
| Violence | Moderate: guns and melee kill fantasy monsters. Players can also hurt each other (see above). | 16 weapon configs in `Configs/Weapons/` (Bat, Knife, Pistol, Revolver, SMG, Shotgun, Rifle, Sniper, LMG, GrenadeLauncher, Flamethrower, plus super: Daybreaker, Minigun, PlasmaCannon, Railgun, TeslaRifle); `WeaponService.luau` |
| Blood / gore | None. Grep for `blood\|gore` in `src/` finds nothing. | Damage feedback is HP bars and numbers (`UI/Hud.client.luau`, `BossHud.client.luau`). Re-check monster models once real assets replace `rbxassetid://0` placeholders. |
| Fear / horror | Mild to moderate: night waves, howls, dark Dead Zone, elite monsters. No torture, no realistic human victims. | `MonsterSpawnerService.luau`, `Configs/Monsters/MonsterRosterConfig.luau`, `WardenConfig.luau`, `AtmosphereController.client.luau` (audio ids are placeholders) |
| Crude humour | None. | No joke or toilet-humour content in `src/`; NPC text is limited to trader and tutorial prompts (`SafehouseConfig.luau`, `TutorialService.luau`) |
| Language | None authored. Player chat is Roblox's own filtered chat. | No custom chat or text-input code found in `src/` |
| Social hangouts | No. It is a co-op game with a party and revive, not a hangout. | `Configs/Coop/CoopConfig.luau` |
| Paid random items | None. | No `MarketplaceService`, game pass, developer product or Robux references in `src/`; Scrap is earned in play and spent at the safehouse trader; it is never sold for Robux. Loot rolls (`LootService`, `LootTablesConfig`) are earned in play, not bought. |
| Gambling | None. | Same grep; no wagering or casino mechanic. The trader sells fixed items for Scrap at fixed, shown prices; nothing random can be bought. |
| Alcohol / drugs | None. | Healing items are bandages and medkits only (`HealthService`); I found no alcohol or drug items. |

## Expected rating
Likely **Moderate** (about 13+). Reasons: realistic firearms used lethally and player-vs-player damage push it past Mild. Fantasy monsters, no blood and no real-world violence argue against anything higher. If friendly fire is removed and Roblox treats fantasy-monster combat leniently, **Mild** may be defensible. Roblox decides the final rating from the answers; verify.

## [HUMAN]
1. Decide the PvP/friendly-fire question above (and file a code task if you want it removed).
2. Open Creator Hub, complete the questionnaire against the current wording, and record the rating Roblox assigns.
3. Re-check answers if any pass, product, chat or UGC feature is added before launch.
