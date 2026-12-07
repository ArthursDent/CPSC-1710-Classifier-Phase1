# Two-site theatre: layout and implementation plan

Approved design and implementation plan, updated 2026-11-25. Slice 2a now implements a gated development map in the existing main scene; ordinary new-game and Commander-test launches retain the legacy theatre. Simultaneous four-site economies, capture rewards and rail remain future work. Current verification and next action are at the top of [M1.md](M1.md). Dimensions, feature positions and implementation choices below are provisional unless identified as approved. Do not silently turn unresolved choices into gameplay defaults.

Acceptance for this planning pass: a scaled layout proposal, source-grounded dependencies, a normal-world acceptance check per implementation slice, and explicit gates for measurements and design decisions.

## Agreed map layout (planning session, 2026-11-24)

![Six-kilometre square map](media/two-site-layout-proposal.png)

[Central-area detail](media/two-site-center-detail.png) · [Vector overview](media/two-site-layout-proposal.svg) · [Coordinate data](two-site-layout.json). These are planning artifacts, not game configuration. **The 6 × 6 km square, four-quadrant arrangement and central objective concept/rules are approved.** Hill offsets/size/rise, six resource bundles, fixed territory extents and friendly corridor widths are now also approved. The eight woodland patches and open north/south approaches shown in the detail drawing are also approved. Individual resource positions and mountain-edge placements are approved (2026-11-25). Hill slope/crest profiles and trees within patches still need detail. This supersedes the earlier 8.03 × 5.90 km proposal and its two capture points.

Keep the existing 4000/960 metre conversion per simulation unit. The measured post-slowdown Technical pace is **7 map units/s = 29.1667 m/s**, so the approved 120-second friendly-site drive gives **3,500 m** north/south spacing. Do not multiply the already-slowed pace by 0.8 again. Opposing north/south pairs remain approximately **2.83 km** apart. All four starting clearings are roughly **600 × 600 m**, mostly level, with starting buildings near their Centers and space for factories, storage and a future rail terminal.

The diagram uses x eastward and y southward, with Blue north Center at `(0,0)`. Coordinates express the agreed dimensions in one consistent frame; implementation can translate the origin.

| Feature | Layout coordinates/extents (metres) | Status |
| --- | --- | --- |
| Square bounds | x `-1585..4415`, y `-1250..4750` | Approved **6,000 × 6,000 m**, 36 km² |
| Blue north / south Centers | `(0,0)` / `(0,3500)` | Four-quadrant arrangement; approved 3,500 m friendly spacing |
| Red north / south Centers | `(2830,0)` / `(2830,3500)` | Approximately 2.8 km opposing spacing retained |
| Central capture point | **`(1415,1750)`** | One point at the map center, equally distant from all four Centers |
| Capture/build exclusion area | **50 m radius** around the central flag | Approved; open ground with no buildings or defensive works |
| Fixed economic territory outlines | **1,000 × 1,000** centered on each Center | **Approved**; 200 m border beyond the 600 m clearing, not a new remote-building restriction |
| Friendly open corridors | **300 m-wide** bands centered on x=0 / x=2830 | **Approved**, mostly open with additional countryside routes; retain clear 120-second reference drives |
| Rear reserves | Blue x `-1585..-700`; Red x `3530..4415` | Proposed reserve strip extents inside approved square; undeveloped, no extra starting sites |
| Six neutral resource areas | x `-600,1415,3430`, each at y `1167,2333` | **Approved as sketched**: equal bundles, each one gold/iron/rare-earth deposit and one oil reservoir, existing sizes/yields |
| Left/right high ground | Hill centers `(1215,1750)` / `(1615,1750)` | **Approved**: 200 m left/right of flag, **15 m rise**, each **240 m E/W × 360 m N/S**, gentle vehicle-passable slopes |

Clear gaps between 600 m starting areas are **2,900 m** north/south and **2,230 m** east/west. The square leaves **1,285 m** behind the outer edges of the western/eastern clearings (the approximately 1.3 km rear space approved in chat), and 950 m beyond the northern/southern clearings. The reserve strip extents remain proposed at 885 m deep; future site templates still need a fit check. The six approved resource-area anchors reflect about x=1415 and y=1750 and remain outside the approved starting territories. The twenty-four individual resource-node positions are approved in the placement coordinate file.

Natural resource deposits remain evenly distributed, with equal quantities and comparable access; the central objective reward below is a separate, explicitly approved incentive. Each of the six approved equal bundles contains **one gold deposit, one iron deposit, one rare-earth deposit and one oil reservoir**, using their **existing sizes and yields**: **24 neutral resource nodes in total**, additional to copied starting-site resources. Do not make the central natural-resource bundles richer. Use the audited existing values and approved individual placement offsets; verify route-based access rather than relying only on geometric symmetry. Keep mountain-required Rare Earth on suitable outcrops away from through corridors with direct Open-ground edge access and no constructed approach road.

Duplicate each team's southern starting template northward by translation, including terrain, deposits/amounts, ownership, buildings, units and starting stock. Use stable site-prefixed IDs. Check full-chain/terminal fit inside 600 m clearings and prevent accidental cross-site oil connections. Clearings are usable terrain areas, not hard construction boundaries. Units and remote assets retain permanent home sites when crossing fixed territory boundaries.

The middle has **high ground on the left and right**, mostly open hilltops, woods along the hills' sides/rear and **broken surrounding woodland with several approach gaps**. Keep the flag area open. Approved hill geometry: each hilltop is **200 m left/right of the flag**, **15 m above it**, with a **240 m east–west × 360 m north–south footprint** and gentle slopes accessible to vehicles. The **eight woodland patches as drawn are approved**, leaving the north/south approaches open. Exact crest flatness/slope profiles, sightlines and individual tree placement inside those patches remain to be validated; the inner hill contour remains illustrative. Terrain elsewhere follows the accepted rolling countryside, scattered woods and low hills. Friendly travel must offer several broad truck/rail-suitable routes without mandatory river crossings or mountain cuts. Corridor shading is clearance intent, not starting roads or rail. **No rail starts built.**

For a straight 3,500 m reference track, the approved 30-second train journey implies 116.667 m/s, separate from handling and vehicle slowdown. This remains a planning calculation; acceleration/reference calibration is unresolved. Longer custom routes take longer. The handling-inclusive reference round trip remains 100 seconds.

## Approved starting fit and Rare-Earth access (2026-11-25)

- Compact the prepared Red Refinery into its 600 m clearing at the audited option `(-208.333,+125)` m relative to its Center. Preserve the starting building count, stock, stats and resources; restore its prepared oil connection.
- Move the starting Rare-Earth pairs to the audited rear outcrops, keeping counts, existing yields and initial ownership/knowledge.
- **Every Rare-Earth deposit, starting and neutral, sits at a mountain edge with direct access from Open ground. No constructed approach road is required.** The existing mine foundation/pad can meet the Open approach; do not require a road order or spend gold on approach road pieces.
- This **supersedes the earlier two-cells-deep / road-spur placement proposal**. The current game's `Mining.rare_earth_cells` still generates deep deposits; new-map implementation must supply edge candidates and demonstrate Miner loading/hauling without any road construction. Do not weaken the user's rule to fit the old generator.
- Draft outcrop bodies are approximately 250 m square, with deposits at most 5 m inside an accessible edge and the mountain mass extending away from the approach. Individual node positions and these mountain-edge placements are approved; exact rendered contours remain an implementation detail. Current source behavior stays unchanged until implementation.

## Three matching capture areas (agreed 2026-11-25)

Keep the central point and add the two opposing-pair points: **north `(1415,0)`**, **center `(1415,1750)`**, **south `(1415,3500)`**. North/south points are each 1,415 m from their adjacent Blue/Red Centers. All three have the same capture, contesting, gold/population reward and 50 m no-building/defensive-works rules below.

Repeat the complete approved central terrain arrangement at each point: two mostly open, vehicle-accessible hilltops, 200 m left/right, 15 m above the flag area, each 240 m E/W × 360 m N/S, plus the same eight broken woodland patches and open north/south approaches. **Totals: six hills and twenty-four woodland patches.** Translate the template north/south without changing its dimensions. There is no additional natural resource bundle or different hill reward at the new points.

**Bonuses stack per credited home site.** For B eligible completed operational home-site buildings and K points credited to that site (K=0..3), the additional rate is **10BK gold/min, BK total population/min and 0.5BK Working-Age/min**. Ten buildings with two points give **200 gold + 20 total population + 10 Working-Age per minute**; three points give **300 gold + 30 total population + 15 Working-Age per minute**. Different sites count their own buildings and credited points independently; no faction-wide pooling. Income continues while contested and changes hands only at completed enemy capture, separately for each point.

## Common capture-point rules

| Rule | Approved decision |
| --- | --- |
| Initial ownership | Neutral, consistent with the neutral middle |
| Who captures | **Infantry only** |
| Capture area and time | **50 m radius**, **30 uninterrupted seconds** |
| Contesting | Enemy infantry and **enemy combat vehicles** can block capture, although vehicles cannot capture it |
| Existing owner's income | Continues while contested; ownership/credit changes when the enemy **completes** capture |
| Site credited | The **capturing unit's permanent home site**, not team-wide pooled stock |
| Building count | Only **completed, operational buildings belonging to that home site** |
| Gold rate | **10 gold per minute per counted building** |
| Population rate | **1 total population per minute per counted building** |
| Working-Age share | **50%** of that population growth also enters the Working-Age pool, following the existing approved growth split |
| Construction in the area | **No buildings or defensive works within the 50 m radius**; fortifications allowed outside it, subject to normal placement rules |

Per point, for B counted buildings, the owning home site gains **10B gold/min**, **B total population/min** and **0.5B Working-Age/min**, in addition to its ordinary growth/income. Example: 10 completed operational buildings yield **100 gold + 10 total population + 5 Working-Age per minute**. Working-Age is a subset, not an additional 5 total population. Use live eligible building counts; unfinished/non-operational buildings contribute nothing. Previously earned stock/population remain normal site state after ownership changes; this is an ongoing growth reward, not an ownership-dependent population-cap bonus.

Capture implementation must respect the agreed uninterrupted requirement when presence is lost or enemies contest, and retain the owner's income until successful enemy capture. Reuse the approved capture-completing-unit attribution for mixed-home groups; choose deterministic completion/tie handling before coding.

**Confirmed capture decisions (user, 2026-11-25):**
- **Capturers & contesters:** Only `infantry` captures (`variant == "infantry"`); all foot infantry (`infantry`, `engineer`, `drone_infantry`, excluding standalone Commander) plus all ground combat vehicles (`technical`, `anti_armor`, `engineer_technical`, `bmp2`, `apc`, `bradley`, `abrams`, `s300`, `ew_vehicle`, `artillery_105`, `artillery_155`; excluding Bulldozer, Miner, Delivery Trucks, UAVs/UAS Teams, Aircraft) contest.
- **Unoccupied held point & interruption:** Once captured, a point stays owned and continues paying even with no friendly occupants until enemy `infantry` completes `30 s` uninterrupted; partial enemy progress resets to `0` on interruption or departure. Mixed-home capturing groups keep the initiating unit's `home_site_id` while it stays inside (deterministic ID order fallback).
- **Counted building families `B`:** All completed operational buildings of the credited home site **except defensive works** (`antiair_battery` excluded; remote rail stations decided with rail).
- **Population reward before `population.md`:** Add `10B gold/min` and `B economy.population/min` now; the `50%` Working-Age pool split applies once [population.md](population.md) is implemented.

This interview does not add a new victory condition or transfer research.

The feature belongs with site-local economies/population: central bonuses must never flow into a global pool. Include ownership, credited site, capture progress, fractional gold/population growth and build exclusion in save/load, HUD/rate breakdowns and commander observations/orders. Acceptance should exercise both factions and sites, neutral/enemy capture, vehicle contest without capture, continued contested income, completion-time handover, unfinished/non-operational buildings, exact 10-building rates, no-build placements, population split and mid-capture save replay through normal world input.

## Remaining map implementation verification

Current architecture evidence (historical measurements below do not supersede the current handoff):

- `shared/world.gd` bounds are 4 km × 6.75 km. It stitches three 960×540 districts and routes their seams through x=120. `campaign/battlefield.gd` separately has single-district bounds and a 20-unit coarse grid. Replace these assumptions together; changing one rectangle is insufficient.
- `campaign/forces.gd::_advance` combines live per-terrain speed, movement scale, suppression, formation caps and fuel state. Workbook sheet units divide by 4, while rendering converts map units by 4000/960. Reading a movement cell alone does not establish real travel speed.
- `world/world.gd` sizes fog from the full world bounds. Terrain baking, scenery, camera limits, minimap, picking, district lookups and seeded/headless scenarios also need a bounds audit.
- Historical `outputs/visibility-paired.log`: headless normal-world stress fixture, 82 friendly units, 40 enemies, 31 buildings; filtered median 72.68 ms, p95 83.519 ms. It used instrumented output scripts and an earlier working state. This is neither a fresh baseline nor rendered FPS and does not predict enlarged-map performance.

Existing travel/current-world harnesses are available. Remaining verification for the map implementation, after layout review:

1. Record revision/dirty state, Godot version, renderer, viewport, hardware and power conditions. Use normal game speed, workbook-loaded values and sufficient fuel. Keep player saves and active playtest windows untouched.
2. Spawn a Technical through `add_product`, issue a normal world move over verified open terrain, and measure displacement and arrival simulation time at fixed ticks. Record the effective speed and raw loaded settings. Repeat for both factions. After the approved slowdown, verify 0.8× baseline and a 120-second reference drive. Choose tolerances from movement step/arrival tolerance and report them.
3. Measure current-map new-game and developed-battle scenes. Record median/p95 physics update and rendered frame times, load time, memory, path-request cost and fog cost. Include close battle, whole map and camera-away cases. Use the same deterministic fixture for comparisons.
4. Prototype only terrain/bounds/routing on the candidate extent, then repeat with two and four total starting sites and with a developed force. Separate map-area cost from simulation-population cost. Never infer four-site performance by multiplying FPS.
5. Inspect route freedom across former seams and both rear reserves. Check terrain sampling/fog texture limits before baking final art. If performance regresses materially, profile and address the dominant cost before accepting final dimensions. User performance expectations remain unset; report results rather than claim an FPS guarantee.

The 2026-11-23 pre-slowdown baseline remains historical in [the measurement report](theatre-baseline-2026-11-23.md); reproduce its setup with [the harness instructions](../tools/theatre-baseline.md). The current slowdown and speed measurement are verified, and the rebalance batch has passed all 154 suites plus a native controls/integration smoke playtest. The candidate terrain, four-site developed combat, full 3,500 m drive and detailed resource/territory approval gates remain open; the overall 6 km square is now approved. No additional performance optimization is selected by this planning pass.

## State and ownership proposal

Introduce a site registry with stable IDs `blue_south`, `blue_north`, `red_south`, `red_north`, faction, Center anchor, fixed territory definition and local simulation services. Keep simulation coordinates global. The selected UI site is a view onto the registry, never the owner of world state.

Move site-local economy, production, research, trade and resource processing behind explicit site lookup. Audit population, training, fuel, oil/pipelines, drone stock, supply/rearm/repair and commander building prerequisites: locality for fields beyond the approved gold/materials/production/research rules must be decided explicitly. Keep the calendar global and advance every site once each world tick; selecting a site must not advance or suspend it.

Use explicit permanent `home_site_id` on mobile units/builders and `credited_site_id` on assets, works and stations. Approved: construction is paid from the builder's home; captured assets inherit the site of the unit completing the capture, including mixed-site groups. Geographic territory and economic credit are distinct. Station inventory is separate from site spendable stock. Crossing a boundary never reassigns a unit. Passengers retain home sites on unloading; preserve embedded cargo/Commander identity when implementing transfers.

Use one global rail graph and world movement system. Keep station inventory, train cargo and cargo-truck cargo explicit. Record transfers as conserved transactions: debit once on pickup, credit once on unloading, never expose loaded or station goods as construction funds. A train stores the departure site's ID for fuel charging; remote-station site credit supplies that ID. Keep existing import/export delivery trucks distinct from the new player cargo truck.

Save all site IDs, inventories, local research, queues, home assignments, routes, manifests, handling timers and cargo passengers. Reconstruct transient route reservations deterministically on load or persist them with validation; choose one policy before the rail slice. Follow the existing development-save policy: bump version whenever schema changes, reject older saves, no migration. Current version is 55; allocate actual new versions when slices land.

## Implementation slices and acceptance

Work solo, one playable slice at a time. Each slice includes rules, normal world UI/input/rendering, applicable balance-workbook data, save state and focused tests. The table is ordered by dependency; the large economy and rail changes may need further subdivision after the baseline.

| Slice | Work and source touchpoints | Observable acceptance through normal entry point |
| --- | --- | --- |
| 0. Baseline and layout feasibility | Measurement gate above; output harness, existing main scene, movement/path/fog profiling | Measured Technical speed and current/candidate cost table; reproducible fixture; candidate route map and final sizing recommendation |
| 1. Approved combat/mobility/fuel rebalance — COMPLETE, save 55; 154/154 integrated suites | `campaign/production_data.gd`, balance loader/workbook, forces/combat/fuel, aircraft/drone/building/defence health paths, projectile presentation | Both factions get specified speed/range/damage/health/fuel changes once; exclusions hold; F6 reload does not compound multipliers; representative normal-world combat, travel, destruction and save/load pass |
| 2. Continuous map and four starting sites | `shared/world.gd`, atlas/landforms, battlefield routing, terrain bake, world initialization, camera/minimap/fog/scenery | Approved 6 km square and four 600 m site clearings fit; central flag/hills/woods and 50 m no-build area agree with input/rendering; four starts match same-team templates; 120-second open drive, ~2.83 km opposing Centers; arbitrary cross-seam and rear-area moves work; no starting rail; terrain/picking/fog agree; saved map state restores |
| 3. Local economies, ownership and Tab | Site registry; economy/production/diplomacy/mining/fuel/training; production view/world HUD; commander observations/orders; world save | Central point applies approved capture/contest/credited-site rates and population split with mid-capture save replay; spend/research at one site leaves the other unchanged; both run while viewed elsewhere; a home-assigned dozer pays correctly away from home; capture credit is explicit; Tab focuses the destination Center and shows its stock; all four sites save/load |
| 4. Station and track construction | New rail graph/build rules; dozer orders, placement preview, world visuals/picking; workbook and save | Start with no rail; build a station anywhere suitable for 250g; free-route legal track costs 15g+1 steel per 25 m; remote builds debit builder home; illegal slope/water/mountain cuts fail without spending; damage separates graph connectivity; station goods cannot fund production |
| 5. Cargo truck and manual goods transfer | Vehicle Factory product, unit visual/input; cargo capacity and transfer transactions; station/site pickup UI; fuel and save | 100g+2 steel and 30 s yields truck; Technical speed/fuel rules hold; mixed two-boxcar-equivalent capacity enforced; manual pickup/delivery works both ways; no unit cargo; no goods duplication on cancellation, destruction or mid-transfer load |
| 6. Train purchase and manual shipment | Completed-station purchase, 20-car capacity, embark/disembark, graph movement and damage; fuel accounting; world controls and save | 200g+20 steel purchase; mixed goods/eligible units load; one selectable ground element costs two cars; aircraft rejected; 10 s load/unload; reference trip ~30 s; departure site pays 5× current Technical fuel; train destruction/derailment loses all cargo/passengers |
| 7. Automatic routes and shared track | Per-direction manifests for train/truck, route editing/stopping; reservations/junctions; AI integration; saved automation | Default train shuttle works with independent directional manifests and partial available loads after 10 s; truck auto route works; conflicting trains wait without overlap/deadlock in accepted junction layouts; broken track does not cause automatic damage braking; player stop can prevent derailment; load resumes without duplicate cargo or reservations |
| 8. Integrated acceptance | Both-site commander play, performance comparison, full regression, independent playtest when appropriate | Player builds factory/truck/rail, transfers supplies and a ground element, spends delivered stock at the other site, fights across the countryside and restores mid-route save; opponent uses site-local state; full suite passes and measured performance/remaining limits are reported |

Slice 2 establishes site identities/templates; slice 3 makes their economic behaviour complete. They form one feature boundary: do not present the four-site mode as finished while it still pools stock or research. Keep intermediate development work isolated until slice 3 passes. Slice 1 may proceed after baseline measurements without waiting for rail decisions.

For slice 1, enumerate catalogue entries and exceptions by product/capability, not broad simulation kind: Technical-based anti-air vehicles must keep excluded ranges/damage, and utility vehicles still slow down. Double maximum and initial health consistently for every relevant entity; decide repair/construction health-progress treatment. Include drone health and clarify whether the aircraft slowdown includes drones. The projectile trial must halve visual flight speed while keeping authoritative impact timing, accuracy and damage; account for visual rounds still in flight after damage resolves. Record this deliberate presentation timing difference for playtest review.

## Decision status before dependent work

The interview preserved in the [2026-11-25 handoff history](archive/M1-history-20261125.md) is authoritative. Read [M1.md](M1.md) for current implementation status and selected work. These decisions are already approved and must not be reopened as missing prerequisites:

- Permanent home sites; builder-home payment/asset credit; capture-completing unit determines mixed-group credit; boundary overlays and home labels.
- Per-site population/working-age pools and birthrate subsidies, with no transfer ([population.md](population.md)); gold/materials, production and research remain local.
- Destroyed Centers remain in the Tab cycle at the saved anchor; surviving economy/stock continue; deliveries use the saved point until a replacement completes.
- Stations commission empty on completion; 30-second build, 800 HP. Track: 5 seconds and 200 HP per 25 m; trains: 30-second purchase, 1,000 HP; cargo trucks: 200 HP. These are final HP values, already doubled.
- Truck and train handling: 10 seconds load/unload, directional manifests, priority order, whole goods, shared capacity and partial departures; site handoff at the Center and station handoff at local inventory.
- Ground passengers board stopped trains at stations, occupy two cars per selectable group and unload awaiting orders with home sites retained. Aircraft are excluded.
- Train fuel shortage stops the train in place with cargo/passengers and track occupation retained; it resumes when departure-site fuel returns. Moving fuel is 5× Technical. Broken track instead retains the approved derailment behavior.
- Junctions/branches/crossings, shortest connected routing, reservation through a junction to clear stopping space, first-request priority, player-built sidings; mutual blockage shows Route blocked with no automatic reversing. Manual reversing requires a clear rear path.
- Vehicle/aircraft slowdown, unchanged UAV speed, health, damage, range and fuel exclusions are implemented and verified; unspecified existing fuel rates are preserved.

Remaining choices are narrower:

| Decision or implementation check | Proposed direction / unresolved detail | Needed by |
| --- | --- | --- |
| Exact layout and territories | Square, central point, hill offsets/size/rise, 1 km territories, 300 m friendly corridors and six equal resource bundles approved; eight woodland patches/open approaches also approved; resource-node positions approved; validate slope profile and individual trees | Slices 2–3 |
| Resource contents and terrain detail | Use approved one-of-each gold/iron/rare-earth/oil bundle at existing sizes/yields; values audited, individual node offsets approved, starting-chain capacity checked; validate live placement and route-based fairness | Slice 2 |
| Local service audit | Map fuel, oil, trade endpoints, supply/rearm/repair, training and unlocks explicitly to permanent sites; apply approved locality without accidental pooling | Slice 3 |
| Population implementation details | Exact vehicle Personnel, worker deduction timing and demolish/staff return remain in the separate population plan | Slice 3 when scheduled |
| Rail geometry and repair | **Agreed with the user (2026-11-26):** maximum slope 4% (track goes round hills too steep for it); tightest curve 120 m radius; each started 25 m section costs the full 15g + 1 steel; new track snaps to a station's track line or an existing end or section, and connected crossings form junctions; a Bulldozer rebuilds a destroyed section for the same cost and 5 s (surviving damaged sections are not repairable yet); remote stations do not count towards the site's building total for capture rewards. Approved costs/build times/HP stay fixed | Slice 4 |
| Transfer transaction edge cases | Cancellation/mid-transfer saves, selectable handoff points and passenger order/cargo/Commander retention; no duplicate goods or capacity | Slices 5–6 |
| Transferable resource scope | Approved boxcar goods are gold, fuel, steel, chips and advanced munitions; explicitly decide any extension to raw ore/personnel | Slice 5 |
| Reference train travel | Acceleration and reference-track calibration for the approved 30 seconds; precise fuel exhaustion and paid restart accounting | Slice 6 |
| Reservation implementation | Block geometry and deterministic save reconstruction; preserve the approved traffic/deadlock/damaged-track rules | Slice 7 |

## Next action

Slice 2a is implemented and accepted under [its contract](two-site-first-slice.md): a development-only continuous map in the normal main scene with one active template per run, all four reference anchors and approved resources. **20 focused suites PASS**, plus rendered inspection and native controls smoke. All six starts exercise actual Gold/Iron/Steel/Rare-Earth/Chip/Oil/Fuel chains; all fourteen Rare-Earth nodes complete no-road loading/return delivery. Both factions' open 3,500 m drives take 120.0167 seconds at 60 Hz. Save **56** restores exact simulation and switches legacy/development terrain from saved metadata; older versions are rejected. Workbook unchanged. [Evidence](../outputs/two-site-map/verification.json). The source establishes normal Blue and prepared Blue/Red templates; normal Red's economic start remains unspecified. **Next: implement a site-local economy/production registry slice for simultaneous prepared starts, with home-site spending/credit, independent queues and save replay.** Keep the scenario gated until the remaining local services, normal-mode starting state and capture integration pass. Individual resource positions remain approved; capacity examples/terminal lot remain illustrative. No full integrated regression, four-site performance benchmark, rail implementation or commit in 2a.
