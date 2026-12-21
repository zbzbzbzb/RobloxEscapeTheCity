# Task 26 - Main menu, tutorial and onboarding

## Added
- `TutorialConfig`, `TutorialRules` (pure), `TutorialService`, `TitleScreen`, `TutorialHud`, `ControlTooltips`; `Main.server.luau` calls `TutorialService.start()`.
- Remotes (all four in `Remotes/init.luau`): `TutorialUpdate` (server to client), `RequestSkipTutorial`, `TutorialSkip`, `TutorialStart` (client to server).
- `tutorialDone` in the save record; old saves without it load as not done (tested). Completion or skip is saved at once.
- Gamepad/touch bindings that did not exist: fire (R2/tap), reload (L1/button), heal (D-pad/buttons), bag (Y), cycle weapons (D-pad).
- Key clash fixed: keyboard equip is now keys 1-3 (slot 4 by click, tap or D-pad); 4 = bandage, 5 = medkit. The spec checks that no keyboard key is shared.

## Verified (real Luau VM; output/test-run.txt)
- All 25 specs: 0 failed; `tests/Tutorial.spec.luau` has 28 tests. All src files compile.
- `TutorialRules.luau` has no `game:`, `workspace` or `Instance.new`.

## Run vs compiled only
- **Run (real Luau VM):** pure logic only: TutorialRules, TutorialConfig tooltips vs the hand-written key list, SaveRules old-save default, other specs.
- **Compiled only:** TutorialService, TitleScreen, TutorialHud, ControlTooltips, LootService.spawnFixedPickup, VehicleSpawnerService.spawnTutorialBike, WeaponController/HealthHud/InventoryHud binding changes.
- **Not verified:** anything in Roblox Studio or on devices. See the README [HUMAN] checklist.

## TutorialService wiring
- Sets Player attribute `TutorialStep` (FindWeapon / SurviveNight / FindBike / Done).
- While a player is on FindWeapon or FindBike it keeps one Common Pistol pickup (`LootService.spawnFixedPickup`) and one Bicycle (`VehicleSpawnerService.spawnTutorialBike`) at the step markers. The bicycle is guaranteed.
- `SaveConfig.DEFAULT_TUTORIAL_DONE = false` for old records; no version bump.

## Client UI
- TitleScreen: Play, Tutorial/Replay, Controls, Skip; gamepad focus; other ScreenGuis hidden until Play/Skip.
- TutorialHud: objective panel, Skip, waypoint beam to the marker.
- ControlTooltips (ModuleScript) follows the last input type.

## Limits
- The spec's list of bound keys is hand-written; the VM cannot read controller scripts.
- Server has no tutorial reset, so Replay only re-requests state and shows controls.
- [HUMAN] Studio checks: see the README section "Main menu, tutorial and onboarding".
