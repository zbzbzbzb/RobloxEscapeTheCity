# Task 31 – Launch runbook (every step is [HUMAN])

Nothing here was done by automation. No request was sent to Roblox. Every item needs a Roblox account, Studio or Creator Hub. Tick boxes as you go.

Related files: `task31-description.md`, `task31-maturity-questionnaire.md`, `task31-icon-thumbnail-brief.md`, `task31-prelaunch-bugs.md`, `test-run.txt`.

## 0. Before anything
- [ ] [HUMAN] Fresh `node output/luau_run.mjs` shows 0 failed specs and all src files compiled (see `output/test-run.txt`).
- [ ] [HUMAN] Resolve the open items in `task31-prelaunch-bugs.md`: upload real assets for the `rbxassetid://0` placeholders (two `TODO[HUMAN]` configs).
- [ ] [HUMAN] Decide the PvP question flagged in the questionnaire: add a friendly-fire filter, or answer "PvP possible".

## 1. Private playtests
Experience stays **Private** (Creator Hub > Experience > Settings > Permissions/Privacy).
- [ ] [HUMAN] Publish the place once (Studio: File > Publish to Roblox) while still Private.
- [ ] [HUMAN] Add friends as collaborators (Team Create / Permissions), or run a private server (Experience > Servers) and share the link.
- [ ] [HUMAN] Run sessions of 2-4 players (Studio: Test > Clients and Servers for local multi-client first), at least one full day/night cycle each.
- [ ] [HUMAN] Cover every zone (Downtown to Gate) and the Warden boss over the sessions; try bikes, cars, trucks, saving and rejoin.
- [ ] [HUMAN] Collect bugs with the template below; fix, re-run the suite, repeat until no blocker or major remains for two sessions in a row.

### Bug-report template
```
Title:
Zone (Downtown/Suburbs/Industrial/Wastes/Dead Zone/Gate):
Phase (day/dusk/night/dawn) and time in session:
Players in server / my role:
Severity (blocker / major / minor / cosmetic):
Repro steps:
 1.
 2.
Expected:
Actual:
Output/error text or screenshot:
Device (PC/phone/console):
```

## 2. Pre-publish gate
All must be ticked before section 3.
- [ ] [HUMAN] Studio checklists in `README.md` done and recorded (map greybox, zone detection, day/night, health, weapons, tiers, monster scaling, super weapons, monster AI, spawner, loot, night monsters, Wastes, Dead Zone, Warden, bikes, cars/trucks, vehicle spawns, inventory, gates/puzzles, safehouses, saving, HUD, audio, menu/tutorial, co-op, vertical slice, performance/anti-exploit, Balance play-through).
- [ ] [HUMAN] Multi-client checklist (README "Multiplayer co-op") run with 2-4 clients, and one 8-player session if you can gather them.
- [ ] [HUMAN] Performance checked on a low-end phone/device (frame rate, memory, streaming).
- [ ] [HUMAN] Saving verified: rejoin keeps progress; no DataStore errors in the Output.
- [ ] [HUMAN] Questionnaire answers reviewed against the **current** Roblox guidelines (the draft is from training knowledge).

## 3. Publish
- [ ] [HUMAN] Upload the icon (512x512) and thumbnails (1920x1080) per `task31-icon-thumbnail-brief.md` (Creator Hub > Experience > Associated Items / Thumbnails). No Roblox logo or fake UI.
- [ ] [HUMAN] Paste the description block from `task31-description.md` (check <= 1000 characters), title and tagline.
- [ ] [HUMAN] Complete the maturity/compliance questionnaire (Creator Hub > Experience > Settings > Maturity & Compliance) using `task31-maturity-questionnaire.md`; note the resulting rating.
- [ ] [HUMAN] Game Settings > Players: **MaxPlayers = 8**, matching `CoopConfig.MAX_PLAYERS` (`src/ReplicatedStorage/Configs/Coop/CoopConfig.luau`). If you change one, change both.
- [ ] [HUMAN] Set genre (Adventure/Survival or closest), supported devices (PC/phone/tablet/console as tested), and any chat/voice settings.
- [ ] [HUMAN] Game Settings > Security: enable **Studio Access to API Services** (DataStores) and confirm saving still works in the published place.
- [ ] [HUMAN] Publish the final build (File > Publish to Roblox) and smoke-test it once as Private.

## 4. Go Public
- [ ] [HUMAN] Final smoke test on the published build with a friend.
- [ ] [HUMAN] Set the experience to **Public** (Settings > Permissions/Privacy > Public, then Save).
- [ ] [HUMAN] Join from the website as a normal player; confirm icon, thumbnails, description and max players show correctly.

## 5. Post-launch analytics (Creator Hub > Analytics)
Check daily for week 1, then weekly. Thresholds are starting points, not Roblox figures; adjust after you see your baseline.

| Dashboard | What to watch | Trigger for a fix |
|---|---|---|
| Retention | D1, D7 | D1 < 20% or D7 < 5%: review tutorial/early Downtown and difficulty |
| Engagement | Average session length | < 8 min: onboarding or pacing problem; > 60 min with low D1 is fine |
| Concurrent users / Acquisition | CCU, impressions, click-through | Low click-through: rework icon/thumbnail; low CCU: share links, test descriptions |
| Performance | Crash rate, client/server errors, memory, frame rate, ping | Crash rate > 2% or recurring script errors: hotfix before content |
| Custom funnel by zone | Players reaching each ring and the Gate (add via `AnalyticsService` events, if you decide to add them) | A > 40% drop between two zones: tune that zone (see `balance-report.md`) |
| Servers | Average players per server | Many near-empty servers: consider lowering MaxPlayers; a full 8 with lag: check performance |

- [ ] [HUMAN] Review comments/reports daily; moderate as needed.
- [ ] [HUMAN] Ship hotfixes through the same publish path; re-run `node output/luau_run.mjs` first.
- [ ] [HUMAN] Re-check the maturity answers whenever content changes (new weapons, gore, paid items).
