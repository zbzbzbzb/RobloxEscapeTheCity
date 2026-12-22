# M2 · Cosmetics shop: summary

Fixed items only. There are no crates, no random rewards and no timers. No cosmetic gives a gameplay advantage.
Nothing here has run in Roblox Studio. The tests ran on luau-web (see `output/test-run.txt`).
Every `productId` is 0 for now, so **no item can be bought with Robux yet**.

## Items and prices
All of this is in `ReplicatedStorage/Configs/Economy/CosmeticsConfig.luau`. Prices are in config, so they are easy to change.

| Category | Items | Robux | Scrap |
|---|---|---|---|
| Weapon skins (Neon / Camo / Gold) | 11 non-super weapons: Bat, Knife (49/79/149); Pistol, Revolver (49/99/199); Rifle, SMG, Shotgun (79/129/249); Sniper (79/149/299); LMG, Flamethrower, GrenadeLauncher (99/149/299) | 49–299 | Neon only: **300** |
| Bike colours (Crimson / Cobalt / Lime) | Bicycle and Motorbike, 3 each | 49 | **250** |
| Vehicle kits, car | Matte black paint 99, Flame decals 149, Armour-plating look 249 | 99–249 | none |
| Vehicle kits, ArmouredTruck | Desert paint 99, Hazard decals 149 | 99–149 | none |
| Outfits | Hazmat 199, Riot gear 399, Ranger 249 | 199–399 | Ranger only: **600** |

Super weapons (Daybreaker, Minigun, PlasmaCannon, Railgun, TeslaRifle) have no skins. `CosmeticRules.validate` and a test check this.
The 5 older Scrap cosmetics in `ScrapConfig.COSMETICS` are unchanged. Scrap is never sold in this task (that is M4).

## Items that cost Scrap
- Neon skins (11 items): 300.
- Bike colours (6 items): 250.
- Ranger outfit: 600.
- Everything else is Robux only.
- `ScrapService.buyCosmetic` takes the price from config. It does one atomic debit plus grant, and refuses unknown, owned, Robux-only or unaffordable items.

## PurchaseService API (for M3 and M4)
`ServerScriptService/Systems/PurchaseService.luau` holds the **only** `MarketplaceService.ProcessReceipt` assignment in the repo.
- `PurchaseService.start()` is called once from `Main.server.luau`.
- `PurchaseService.registerProduct(productId, grantFn)` takes `grantFn(player, profile) -> boolean`. Return true after changing the profile.
  - M4 adds its products this way. Do not assign `ProcessReceipt` anywhere else.
- Receipts are idempotent on `PurchaseId`. Processed ids go in `profile.purchases` (capped at 500) and are saved together with the grant. A repeated receipt does not grant twice.
- It returns `NotProcessedYet` when the player has left, the profile isn't loaded, the product isn't registered, the grant fails or the save fails. Roblox retries, and a retry doesn't grant twice.
- `PurchaseService.new(deps)` is the testable core (mocked MarketplaceService and save).
- No Game Passes were created and there is no GamePassService. M3 builds those on top of this layer.
- Robux cosmetics are one-time Developer Products saved in the profile's `cosmetics` list. `CosmeticsService` registers every item with `productId ~= 0`.
- `CosmeticRules.requestPrompt` runs before any `PromptProductPurchase`. It refuses id 0 and owned items.

## Equipping and replication
- Equip and unequip run on the server, and ownership is checked with `canEquip`. There is one item per slot.
- The equipped ids are saved in `profile.equipped` and re-checked against ownership on load. There is no schema bump.
- Replication: `Player` attribute `Equip_<slot>`, weapon `Tool` attribute `SkinId`, vehicle attribute `KitId`, and a tagged `OutfitPlaceholder` plate on the torso.
- The shop UI is `UI/CosmeticsShop.client.luau`. It shows every price before purchase, and rows with id 0 say "not on sale yet".

## Left out (the feature doesn't exist yet, and this task builds no new systems)
- **Sprint trails:** the game has no sprint feature.
- **Flashlight colours:** the game has no flashlight feature.
- **Finishing-blow effects:** the game has no finishing-blow feature.
- **Safehouse decorations:** this needs a new placement system.
- **Escape celebration animation at the Gate:** this needs a new Gate animation system.

Add these once their features exist. They fit the same `CosmeticsConfig` plus `canEquip` pattern.
The ranges the task asked for are 29–149 for the first group, 25–199 for decorations and 99–199 for the celebration.

## Known gaps
- `CosmeticsService` and `ScrapService.buyCosmetic` need Roblox services, so they have no unit tests. Their rules (`CosmeticRules`, prices, visuals, the save round trip) are tested.
- `selene` and `stylua` aren't installed, so they weren't run.

## [HUMAN] steps
1. In Creator Hub, create one Developer Product per Robux cosmetic you want to sell, at the Robux price in the table.
2. Put each product id in `productId` in `CosmeticsConfig.luau`. Items left at 0 stay unbuyable.
3. Play-test in Studio with two players.
   - Check that skins, bike colours, car kits and outfits replicate to the other player.
   - Check that vehicle kits reset when the driver gets out.
   - Check that a duplicate receipt does not grant twice.
   - Check that an owned item never opens a prompt.
4. Run `selene` and `stylua` locally.
5. Decide whether to build the deferred features, then add their cosmetics.
