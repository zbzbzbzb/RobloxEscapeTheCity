# Map 4 summary: finding guns, vehicles and the way out

## What changed
- Pure rules (`NavRules`, `StartKitRules`, `HintRules`, `NavSnapshot`, `NavView`, `NavConfig`): nearest target with tie-break, goal stages (keycard, none), start pistol and car rules (no duplication of TutorialService), hint stop rules.
- Server: `StartKitService`, `NavService` (throttled `NavUpdate` pushes), `VehicleSpawnerService.spawnStartCar`, TutorialService position getters. Safehouse pads are blue with a "Safehouse" sign; containers have a 30-stud "Search" label.
- Client: compass icons and distances in `ZoneHud`, `MapHud.client` (M, touch button, R1), `PickupHint.client`.
- Remotes: `RequestNavMap` and `HintShown` go through RemoteGuard with limits in `PerformanceConfig.REMOTES`. Snapshots copy a fixed field list, so no code notes reach clients (spec-checked).
- README: controls and a [HUMAN] checklist for PC, phone and gamepad.

## Results
`output/test-run-map4.txt`: ends with `exit 0`; 42 specs ran, 672 PASS, 0 FAIL/ERROR, "All 146 src files compiled" (baseline 136).

## Not done
- Nothing was run in Studio. Services, GUI layout and overlaps at phone sizes are only compile-checked.
- The map shows every discovered safehouse. No marker points at the gate to the next section.
- NavConfig offsets (start pistol/car, `KEY_ID`, 80-stud cover radius) are not checked against the real map.
- Start pistols are now one per unarmed player (own spot, max 2 per player per session, none while the player has a live one), so no shared respawning pistol.
