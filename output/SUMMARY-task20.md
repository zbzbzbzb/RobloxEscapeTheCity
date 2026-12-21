# Task 20 - Inventory and hotbar UI

Added `InventoryConfig` (4 hotbar / 8 backpack), pure `InventoryRules`, server `InventoryService` (authoritative, remotes EquipSlot/MoveSlot/DropSlot/InventoryChanged), `InventoryHud.client.luau`, rerouted `LootService`/`SuperWeaponService` grants, removed the duplicate ammo label from `WeaponController`, and a README "Inventory and hotbar" section.

## Verified
- Real Luau VM (`output/luau_run.mjs`, results in `output/test-run.txt`): all 19 specs, 266 PASS lines, 0 failed, including 16 Inventory tests (slot limits, full/swap result, stacking, drop, move, consume, ammoLabel, distinct tier colours via `WeaponTiers.colorOf`).
- Every file under `src/` compiles (syntax only) in that run: `luau_run.mjs` defines every `src` file in one bundle, so a syntax error anywhere fails the whole run. The run passed (re-run after the review fix). See the line at the end of `test-run.txt`.
- No-bypass check by grep: `Parent = backpack` for weapon Tools appears only in `InventoryService`.

## NOT verified
- Nothing ran in Roblox Studio: InventoryService, LootService/SuperWeaponService wiring, remotes, rate limits, respawn restore, attribute mirroring and prompt text are untested.
- InventoryHud was never rendered: tier colours, layout, CoreGui Backpack disabling, key input are unchecked.
- Mobile behaviour (phone/tablet, thumbstick/jump overlap, 44 px tap targets, device emulator) is not verified.
- `--!strict` types are not checked (no luau-analyze/selene/stylua). Co-op prompt "Swap" text follows the nearest player only.
- Review fix: `refreshPromptText` and `PROMPT_REFRESH_SECONDS` were declared after `LootService.start()` (nil globals, so the loop would have errored). They are now declared before `start`. A scripted check of top-level local use-before-declare over `src/` finds no more in LootService. It is a regex check, not luau-analyze. The Swap prompt itself has NOT been run in Roblox ([HUMAN] item still open).
- That check also flags `spitAt` in `MonsterAiService.luau` (used at line 404, declared at 429). It is the same kind of bug, outside this task, and not fixed here. Inventory is not saved.
- See the [HUMAN] checklist in README "Inventory and hotbar".
