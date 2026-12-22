# Game Passes (M3)
- Config (7 passes, placeholder ids, price ranges) and pure `GamePassRules`.
- `GamePassService` (server ownership, cache, purchase-finished handler) and `PassPerksService` (starter kit).
- Per-player backpack and stash sizes, fast travel, garage, VIP room and tag.
- Tests: `tests/GamePasses.spec.luau` plus stash-limit and garageKind checks in `SaveData.spec`. Full run: `output/test-run-gamepasses.txt` (0 failures).
- Not tested: real MarketplaceService, Studio purchases, VIP door collision and garage prompts. There is no fake-Marketplace spec, because the service needs Roblox services.
- The Scrap hook is inert because the game has no currency.
