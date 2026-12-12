# Modern Drone RTS

A real-time strategy prototype in Godot 4.7.2 (GDScript, GL Compatibility renderer). One continuous 3D theatre where you build a base, produce company-scale units and fight town garrisons and raids. The camera zooms from individual soldiers to the whole map.

## Play

Double-click **Play.cmd**, or run `godot --path .` from this folder. To edit, import `project.godot` in the Godot 4.7.2 project manager. In VS Code, **Ctrl+Shift+B** plays the world ([VS Code guide](planning/VSCODE.md)).

**Watch two commanders:** double-click **PlayModelDuel.cmd**. This starts two local mock helpers and the normal visible world in spectator mode, with no API calls or charges. Both mocks produce infantry and issue attacks; they are plumbing opponents, not AI models. Close the game to stop the helpers. The launch fails clearly if its ports (8765/8766) are already in use.

The spectator HUD identifies both helpers, decision counts, request/error state and reported cost. Use **Space / Pause**, the **0.5x–4x** selector, WASD / middle-drag / wheel, Ctrl+middle-drag and the minimap. Army input is disabled. **Restart test** retains the two endpoints. Save/load preserves both commanders (development saves only; older saves are rejected).

For separately configured external helpers, run `godot --path . -- --model-duel --blue-port=8766 --red-port=8765`, or use **Model duel** in the world. That button connects to existing helpers; it does not start or configure them. Real-model use still requires verified model IDs, provider configuration and an agreed budget. The initial theatre/bases and some faction combat behavior are asymmetric; asynchronous model latency also affects play, so a single match is not a controlled model benchmark.

**Paid matchup:** `PlayRealModelDuel.cmd` starts Haiku 5.5 (red) versus GPT-5.4 mini (blue) through OpenRouter, with a new $3 total local budget guard per launch ($1.50 per helper). The user authorized this amount on 2026-11-16. The free `PlayModelDuel.cmd` remains available. The real launcher verifies the key, catalogue, model identities and configured limits before opening the game. It requires `OPENROUTER_API_KEY` in the environment.

Helpers accept `--backend openrouter --model <verified-model-id> --pricing-file <preflight.json> --max-cost <usd> --port <port>`, or `--backend mock`. A paid helper refuses to start without `--max-cost`, and never switches to another provider. Keys stay in environment variables. Capped OpenRouter runs reserve a conservative request cost before sending, enforce provider price ceilings, limit prompt size/output/attempts, and persist uncertain charges to a run ledger. This is a local guard based on verified pricing, not a change to the account's provider-side credit limit. The duel automatically pauses when either helper reaches a limit. Closing the game stops its helpers. Restarting inside the same game retains the helper budgets; launching again creates a new allowance.

### Controls

| Action | Input |
| --- | --- |
| Select a unit or building | Left-click |
| Move the selected unit | Right-click ground (works across district seams, at any zoom) |
| Inspect a selected group | Icons above the command bar show each selected unit and its health; click an icon to select one, Shift-click to remove it, scroll for more |
| Select all infantry / armor / drones / artillery / aviation | Ctrl+I / Ctrl+C / Ctrl+D / Ctrl+R / Ctrl+H, across the theatre. Infantry includes foot engineers and Drone Infantry; drones includes operators and deployed UAVs; armor excludes support vehicles |
| Zoom toward the cursor | Mouse wheel |
| Pan | Middle-drag or WASD |
| Tilt | Ctrl+middle-drag |
| Selected weapon / UAV operating ranges | Hold Shift; gold ground weapons, cyan anti-air/EW, green UAV control around its operator |
| Whole map | **Whole theatre** |
| Build | Select a Bulldozer, pick a card, click valid ground; Ctrl+click queues more |
| Unit orders | M Move / T Attack / F Suppress / C Capture / G Call for Fire, then click a target |
| Rally point | Select a building, right-click ground |
| Cancel placement/targeting | Right-click or Esc |
| Save / load | **Save (F5)** / **Load (F9)** |
| Test the defenses | **Test raid** |
| Fog of war | **Fog** toggle |
| Reload balance numbers | **F6** after saving `balance/RTS Buildout.xlsx` |

### How it plays

- **Projectile visual trial:** direct-fire rounds, fallback tracers and AA missiles travel at half their previous visual speed. Combat still resolves on its original clock, so damage or destruction can occur before the round arrives; dust and sparks follow visual arrival. Artillery blasts and actual aircraft/UAV movement are unchanged. Loading/restarting clears transient projectile effects; the save format is unchanged.
- **Vehicle pace:** ground vehicles (including utility vehicles and trade trucks) and manned aircraft move 20% slower. Infantry and UAV speeds are unchanged. The additional multiplier is `Vehicle and aircraft speed scale` on the balance workbook's Global Settings tab (0.8); F6 applies it to existing vehicles. Formation speed uses the reduced vehicle pace. Development saves reject older versions.
- **Fuel rates:** APC/BMP/Bradley use 1.5× a Technical's Fuel, Abrams 2×, Chinook 6×, Apache 8× and F/A-18 15× on both factions. Technical/Miner/Bulldozer rates stay unchanged. Multipliers apply to moving and stationary use; landed aircraft use none. Recruitment tooltips show the rates. Edit multipliers in the workbook's Vehicle Information Sheet; F6 applies them to new recruitment.
- **Ground weapon ranges:** infantry (including Javelins), Technical variants, APCs, BMPs, Bradleys and tanks have 40% shorter weapon ranges, including bunker extensions. Sight, artillery, anti-air, EW, aircraft and UAV control ranges are unchanged. `Ground weapon range scale` in Global Settings is 0.6, applied after the shared range/observation scale. F6 reloads it for newly recruited units and newly equipped Javelins; existing units retain their built weapon stats.
- **Health:** units, aircraft, flying UAVs, buildings, anti-air defences, trade trucks and starting garrisons have twice their previous health. Member counts are unchanged. Building repair keeps the same time and Gold cost for the same percentage of damage. The workbook contains the new totals directly; its per-member HP cells calculate formation health divided by member count. F6 affects new recruitment/construction and preserves existing units' damage.
- **Ground weapon damage:** infantry and ground combat vehicles deal 20% less primary/secondary damage, including Javelins, garrison fire and suppression fire. Artillery, anti-air, aircraft, UAVs and mines retain their damage. Global Settings has `Ground weapon damage scale` = 0.8; F6 reloads it for new recruitment and Javelin upgrades. Existing formations keep their built weapon stats; projectiles already in flight keep their stored damage.

- **Artillery stance:** newly recruited guns are packed. Select artillery and click **Lay Guns** to deploy (8 seconds); stopping or arriving never deploys automatically. **Recover Guns** packs them (5 seconds), and a move order waits for recovery before travel. HE, smoke and Call for Fire require fully laid guns. The barrel rises and ground braces spread/lower during deployment; the status line shows each phase's countdown. Timings are editable under Global Settings in the balance workbook.
- **Call for Fire:** select infantry, press **G** or its command card, then click an enemy ground unit the company can see. The forward observer assigns the nearest ready artillery against infantry, a ready airborne F/A-18 against armor, or one of each against a visible mixed group within 100 m. If the preferred type is unavailable, the other can support. Existing range, reload, ammunition and artillery friendly-blast rules apply; landed or returning jets are unavailable. Supporting units receive normal attack orders, which persist in saves.
- **Base:** start with 500g, 100 Fuel, one Construction Center, Infantry and a Bulldozer. The command bar follows the selection. Operational buildings offer recruitment and a five-order queue; click a queued order to cancel and refund it.
- **Units:** Barracks train infantry variants with mutually exclusive Javelin or SA-7 equipment. Vehicle Factory makes vehicles, EW and S300; Artillery Facility makes both artillery types. Construction Center makes Bulldozers; resource mines include and recruit Miners. UAV Factory upgrades unlock Medium and Long Range teams and UAV stock progression.
- **UAV manufacturing:** select a UAV Factory and use **− / +** to set each unlocked size's output per minute. ISR and Attack run independently, each with capacity for 10 Small, 3 Medium or 1 Long Range UAV/minute. Mix sizes or leave capacity idle; partial progress stays with each size. New factories default to 10 Small ISR and 10 Small Attack/minute.
- **Anti-air:** SA-7 Infantry, moving S300 formations and fixed Anti-Air Batteries engage all UAV sizes, preferring the largest observed target in range. SA-7 rearm and battery construction each consume one Advanced Munition. Batteries require a Bulldozer. See [production rules](planning/production.md) for prices, reloads and targeting.
- **Training:** 5/15 player kills unlock Barracks upgrades. Choose longer recruitment for accuracy, damage and range bonuses; stopped squads can pay to retrain near a suitable Barracks.
- **EW:** two separated, stopped EW vehicles estimate an observed UAV's launch area. Purple uncertainty rings preserve the pilot's fog and targeting rules; Small-UAV interception remains automatic.
- **Construction:** a stopped Bulldozer works only on its assigned project, one at a time. Ctrl+click queues sites. Repair explicitly assigns one damaged building. Cancelled sites refund their cost.
- **Engineer works:** Engineer Infantry and Engineer Technicals build walls, trenches, bunkers and minefields in Stonecross; walls, trenches and minefields are placed in 5 m pieces (Wall: click start then end; Trench: Ctrl-click start then end; R rotates a single piece). Choose **Trench**, then click ground to build a reusable emplacement (provisional 25g/10s). Stopped infantry of either side in its cell gain dug-in-equivalent hit/suppression protection; moving removes it. Trenches persist after departure, admit vehicles without protecting them, and cannot be dug in river/mountain terrain. For walls, choose **Wall**, click a start and an end; the preview snaps east–west or north–south and quotes the whole line. The engineer builds each section in order. Esc/right-click cancels the preview; moving the engineer away pauses paid sites, which can be rejoined without paying again. Walls are thin sections, roads narrow strips, and bunkers/trenches compact models; placement footprints fit the visible models. Infantry can also dig their own temporary positions; Bulldozers build mountain roads. Reservations and trench protection still use the full field cell.
- **Combat:** sheet-driven weapons use armor, penetration, accuracy, cover, suppression and experience. Recruited units on both sides earn kill XP and use the same experience bonuses and suppression profiles. Enemies show while observed, with last-seen markers. UAV controllers offer launch, recall and Go to UAV controls.
- **Economy:** Gold mining and passive income fund construction. Local chains produce Steel, Chips, Fuel and Advanced Munitions. Embassy trade offers separate 100g import / 200g export agreements per commodity and shipments of at least 10 units. Imports cost 10g/unit (Munitions 30g); choose export prices of 6/7/8g (Munitions 25g). Half-Technical-speed trucks carry both directions: exports remove stock at pickup and pay at the map edge; destroyed cargo is lost. Fuel now matches Steel/Chip capacity at 6/min. [Current production rules](planning/production.md) list numbers and prerequisites.
- **Population:** each side's pool starts at 300 and grows 20/min. Recruiting spends the unit's Personnel from the War share (cancel refunds it; casualties are lost). The slider under the top bar sets the Economy share at any time (default 25%); economy workers raise every resource output by +1% per 10, up to +50%. Red uses the same rules with the default split. [Population design](planning/population.md).
- **Oil supply:** explore to discover seeded reservoirs, place Wells on them, then use a Bulldozer's Pipeline card to connect Refineries. Click start/endpoints for instant 5g sections; Shift-click removes without refund. Disconnected tanks receive no crude.

Values come from the design sheets in [planning/production.md](planning/production.md). Art includes original work, CC0 assets, approved paid packs and Mixamo motion; see the [commercial license audit](planning/commercial-license-audit.md).

## Develop

Commercial Windows export: install Godot 4.7.2 **.NET**, .NET 8 SDK and matching
Windows x64 mono export templates, then run `py tools/export_windows.py`.
Distribute its complete `windows/` folder; the player needs no Python or Godot
editor. It launches a Fronts skirmish against scripted Red. Build and isolation
checks, license evidence and current limitations: [Phase 0](planning/commercial-phase0.md).

- The continuous-map development scenario uses the main scene with `godot --path . -- --two-site-map-dev --site=blue_north --template=prepared`. Supported sites are `blue_north`, `blue_south`, `red_north`, `red_south`; templates are `normal` (Blue only) or `prepared`. It activates one site at a time; the other anchors are references. Simultaneous site-local economies and capture rewards remain gated. See [slice 2a and its acceptance checks](planning/two-site-first-slice.md).
- [Current handoff, open issues and backlog](planning/M1.md). Start here.
- [Current production and economy rules](planning/production.md)
- [External assets, licenses and budget](planning/assets.md)
- [Team workflow](AGENTS.md) and [specialist assignment template](planning/assignment.md)
- [Historical world handoffs](planning/archive/world-handoffs-20261115.md), [production decisions](planning/archive/production-history.md), and [completed merge plan](planning/merge.md)

### Layout

| Folder | Contents |
| --- | --- |
| `world/` | Main scene, camera, HUD, command bar, save, baked Terrain3D data |
| `campaign/` | Simulation rules: forces and combat, production, economy, supplier, obstacle field |
| `shared/` | World frame and district atlas (terrain lookup, routes, towns) |
| `prototype3d/` | Render-only visuals used by the world: soldiers, vehicles, drones, buildings, fog, projectiles |
| `tools/` | Bake scripts for the theatre map image and Terrain3D regions (run deliberately; they overwrite) |
| `tests/` | Headless checks |
| `assets/third_party/` | External assets, each with `SOURCE.md` and license |

### Checks

Each test prints `PASS:` on success. Always run headless suites (even a single focused test) through `tools/run_regression.py` so script errors and timeouts terminate cleanly instead of hanging:

```powershell
python tools/run_regression.py test_world_theatre
```

Use `python tools/run_regression.py` for all suites, `--smoke` for the quick set, or `--fail-fast` to stop early on `FAIL:`. Tests with a render mode accept `-- render` (without `--headless`) to save screenshots to `planning/media`.

| Area | Tests |
| --- | --- |
| World | `test_world_frame`, `test_world_theatre`, `test_world_terrain`, `test_world_combat`, `test_projectile_visuals` |
| Production and save | `test_production`, `test_world_save`, `test_world_relaunch` |
| Simulation rules | `test_forces`, `test_battlefield`, `test_movement`, `test_woodline`, `test_landforms`, `test_campaign_atlas`, `test_economy`, `test_trade`, `test_defense`, `test_engineers`, `test_fire_support` |

The table lists entry points; all suites are in `tests/test_*.gd`. Economy/UAV checks include `test_fuel`, `test_mining`, `test_iron_steel`, `test_rare_earth`, `test_uas_progression`, `test_uas_teams` and `test_review_fixes`. Commander entry points include `test_commander_live`, `test_commander_async` and `test_commander_duel`; external tests start free local mocks. See the handoff for the laptop Godot path and current regression status. The balance harness overwrites user-owned `planning/balance-data.md`, so run it only for an intentional balance task.
