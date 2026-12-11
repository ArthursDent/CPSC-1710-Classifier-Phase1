# Commander helper

Lets an AI model command red in headless commander matches
([enemy-commander.md](../../planning/enemy-commander.md), slice 3). Godot posts
red's observation, legal orders and the results of its last orders to this local
server; the model replies with structured orders; Godot validates, executes and
records them. Replays use the recorded orders and never call the model.

Prompt v11 exposes typed UAS imports through the existing `product` field,
role-specific UAV manufacturing sizes, and explicit shared-queue budgeting.
These interface fixes change collection fingerprints; start a new collection
rather than resuming one frozen with the v10 sources.

## Keys (environment only, never in the repository)

- `OPENROUTER_API_KEY`: OpenRouter, model `anthropic/claude-haiku-5.5`. Tried first.
- `OPENROUTER_API_KEY_BACKUP`: optional second OpenRouter key. On HTTP 402 (or a
  403 explicitly identifying an exhausted key limit), switch to this key for the
  same model and verified host. Both keys share the existing local budget ledger;
  switching never resets spending or call limits. The paid preflight validates
  both keys without inference. Keys on the same account share its account credits.
- `ANTHROPIC_API_KEY`: Anthropic's own API, model `claude-haiku-5-5`, through the
  `anthropic` Python package (`py -m pip install anthropic`). Used when no OpenRouter
  key is set, or for the rest of the run once OpenRouter reports its credits are
  used up (HTTP 402).

To set a key for your Windows account (new terminals pick it up):

```
setx OPENROUTER_API_KEY "sk-or-..."
```

Optional: `COMMANDER_EFFORT` (default `medium`), `COMMANDER_OPENROUTER_MODEL`,
`COMMANDER_ANTHROPIC_MODEL`.

## Run

To spectate the real matchup, use `PlayRealModelDuel.cmd` from the repository root,
or `py tools/commander_helper/launch_duel.py --real --budget 3`. This pins red to
`anthropic/claude-haiku-5.5` and blue to `openai/gpt-5.4-mini` through OpenRouter.
The $3 total local guard is split equally. Each helper permits at most 200 outbound
attempts, 4096 output tokens and 60000 request-body bytes per call, using low
reasoning effort. Provider model/key/catalogue checks make no model calls.
`--real --budget 3 --prepare-only` checks both live helper identities and limits
without opening the game or making model calls. `--smoke-test` remains mock-only.

Before sending each capped request, the helper reserves a conservative cost using
UTF-8 body size plus token overhead, a 2x completion allowance, verified maximum
prompt/completion/cache-write prices and a 25% margin. It also sends provider price
ceilings. A successful reported cost replaces that reservation; missing usage and
network failures retain it. Every retry is a separately counted request, and one
decision stops retrying after 2 x the request timeout + 20 s. JSON
repair attempts are separately counted and charged. Unexpected pricing stops new
requests. Reservations and attempts are written before sending and restored if a
helper restarts with the same ledger. This is a local conservative guard, not an
account-level billing cap; provider-side limits are unchanged.

Both limits and paid logs are under the run directory identified by
`outputs/current-real-duel.json`. A limit pauses the battle and is shown explicitly;
no alternate model or script takes over. Pausing permits existing replies to finish,
but does not schedule more requests. Closing the game stops its own helpers.
Restarting the test inside the game shares the existing helper allowance; a new
launcher invocation creates a new run and allowance.

The original headless workflow is also available:

```
py tools/commander_helper/helper.py            # leave running; prints each call's tokens and cost
godot --headless --path . --script res://tools/commander_match.gd -- provider=external personality=free seeds=1 limit=900
godot --headless --path . --script res://tools/commander_match.gd -- replay=<match id>
```

`personality` is `free` (the model chooses), `rush`, `turtle` or `balanced` (a style
brief added to the prompt). `--backend mock` answers without a model (tests).

Files: `helper.py` (server, prompt, backends), `primer.md` (the rules the model reads).
The model also gets its own notes and its last five decisions at every call.

## Standard commander prompt v4

The isolated two-site review adds site-local resources, hauled-material limits,
construction/queue progress, changing map coordinates and execution-status
interpretation. It does not prescribe a strategy or introduce new order types.

Prompt v4 preserves every battery/ammunition/target offer as a separate entry,
shows numeric gun ranges and UAV launch errors, and retains production-completion
events. Updated-map review observations also include public capture objectives,
ownership and own-site income; hidden contestants are not supplied. Offers are
valid at request time. Subsequent changes or conflicting orders can still fail.

Every backend uses `helper.build_system()` and `helper.build_user()`: mission,
scenario rules, the shared `primer.md`, optional style, then recent decisions,
execution results, events, retained notes, observation, and legal orders. The
primer asks the commander to assess reconnaissance and fire support while choosing
its own tactics. Waiting is valid. Prices, targets, and availability come from the
current request rather than a fixed opening or balance table.

Preview a fresh-run request without any model calls or API charges:

```
python tools/commander_helper/preview_prompt.py request.json --out outputs/commander-prompt.json
```

The input is the same JSON object Godot posts to the helper (`observation`,
`actions`, `context`, optional `mission`, `rules`, `personality`, and `results`).
The export contains both messages and the response schema. It starts with empty
memory; ongoing matches additionally receive that match's history and notes.
Restart running helpers to load an edited primer. For a model comparison, keep
mission, rules, primer revision, style, history policy, and schema matched across
models. A prompt change defines a new collection version; do not silently pool it
with older recordings.

The shared factual interface is frozen as **v5** in
`planning/model-interface-v5-freeze.json`; rationale and verification are in
`planning/model-interface-audit-20261129.md`. Source hashes identify this baseline;
later edits require a new comparison version. Collection runners also fingerprint
the sources. This freezes the interface, not an authorized collection matrix.
Leaderless `flank` support updates the helper to version 0.2 / prompt v13 and
aligns the existing `paradrop` game order with the model schema. This interface is
not covered by the v5 freeze or existing recordings. Assign and freeze a distinct
collection revision before collecting, and do not pool its rows with older
interfaces. This implementation made no model calls and collected no data.
All models receive the same mechanics, state fields, five-decision history and
1,500-character notes allowance. No tactical examples or automatic order repair
are added. Default movement offers list eligible unit IDs, not just a count.
Fronts supplies public outpost ownership and only the observer's capture timer.
Named waypoints, holds, breaches, public works, production limits, queue remaining
times, product build times and construction placements survive compaction.

The prompt supports 24 order types, including `flank`, `paradrop`, `breach` and `fire_mission`: ready artillery,
named target, `ammo` HE/smoke, and `quantity` of 1-10 salvos per battery. HE accepts
stale contacts and freezes the original request-time location; `attack_objective`
retains its observed-target automatic-fire behavior. Smoke can use any listed
named target. Friendly-blast safety is rechecked for each HE salvo. Completing the
quota holds fire; movement, hold, or a gun-stance order cancels a mission.

When enabled by the match, compact observations retain the synchronized public
terrain and faction detection grids. The primer explains their RLE encoding and
cell-centre sampling limitations. Successful responses attach exact system/user
messages and the schema, with a hash, under `usage.prompt`; the game records this
as provenance, outside classifier inputs. Larger spatial prompts still pass
through existing budget/request limits; check the new prompt size in a free
preview and collection-quality pilot before a full paid run.

Measured 2026-11-14: Claude Haiku 5.5 through OpenRouter, about 5 s and $0.001 per
decision; a 180 s match (36 decisions) cost $0.033.

Vehicle Factory levels add `upgrade_vehicle_factory` in helper 0.3 / prompt v14 (25 order labels). Gameplay only; do not pool this interface with frozen experiments or collect model runs without a separately approved collection revision.

Helper 0.4 / prompt v15 (31 order labels, approved by the user 2026-12-06) adds `select_research`, `equip_unit`, `attach_sniper`, `suppress`, `resupply`, `drone_drop`, fiber and carried UAV launches, vehicle airlift, radar firing positions and suppression/terrain facts. It is a new interface: do not pool it with earlier recordings, and `tools/classifier_data` still describes the older labels. No model calls were made for this change.

Helper 0.5 / prompt v16 compacts the JSON order schema from 24 to 11 nullable fields (unblocking Anthropic/Claude structured outputs), moves static `spatial` terrain grids (`terrain_types`, `hills`) into `Scenario reference`, deduplicates list-valued offers (`suppress`, `launch_uav`, `fire_mission`), attaches OpenRouter `cache_control` for Anthropic models, and updates `state_summary`, `playbook.py` and `launch_duel.py`. Do not pool v16 recordings with v15 or earlier interfaces.

Helper **0.6 / prompt v17** adds exact positioning to `scout_area`, `attack_objective` and `defend_position`: use the existing string target slot, e.g. `"target":"point:320.5,180"`. `LEGAL ORDERS.position_targets` gives the supported types and current `[x,y,width,height]` map bounds (minimum edges included, maximum edges excluded). This uses map units, matching observed unit positions. Named targets and route/combat parameters remain available. Artillery sent to a coordinate moves to that point, without the named-attack standoff; ordinary attack-move/contact stopping still applies.

The game rejects malformed, non-finite, out-of-bounds or unreachable coordinates. It preflights every selected unit before changing assignments; a failed group order leaves ongoing movement intact and never substitutes a nearby destination. Other orders, including UAV launches and fire missions, retain their offered named-target restrictions. Recorded inputs, replay, live observations and saves retain the coordinate target string through the existing order format; no save format changed. Option totals count discrete choices only; `continuous_target_types` identifies the uncountable coordinate choices separately.

This changes the decision space and prompt: freeze a fresh collection revision and keep v17 separate from v16 and earlier recordings. No model calls or collection were authorized by this interface change. Existing trained classifiers have not been updated for coordinate choices.

Helper **0.6.1** keeps prompt v17 and fixes an offer-compaction bug found by the 2026-12-09 Qwen diagnostic: deduplicating UAV target lists mutated the original launch offers, so the subsequent shared filter could reject legal launches. Compaction now copies the offer dictionaries before replacing target lists with group references. A focused test checks both input immutability and unchanged launch acceptance. Earlier affected diagnostic recordings remain separate.

Helper **0.7 / prompt v18 / offers-v2** adds the four requested decision-support features for every model and both playbook settings:

- **Structured feedback:** prior game results are indexed JSON with the original order, status and reason. Rejections include the relevant current offers and an identifiable field when possible. Helper blocks include indexed `field`, `code`, `reason` and available `legal_values`; no target or order is substituted.
- **Batch preflight:** checks current order types, offered units/targets/products/sites, conflicting persistent unit assignments, shared queue slots, gold, recruitment population, materials and per-producer local stores. Known recruitment costs, including rising Miner prices, are reserved in response order. Rejected orders reserve nothing. Valid orders proceed in their original order. The recorded `provider.batch_validation` contains checks, issues and remaining budgets; original proposals remain under `order_filter`.
- **Ongoing orders:** each own unit retains structured target/status, intended point, its own goal and optional route, priority, stance and withdrawal threshold; `destination` shows its current movement goal. Saves use the existing order state; no save format changed.
- **Spatial facts:** observations include public terrain landmarks derived from the existing spatial grid, bounds and cell size, plus own-unit base and maximum downhill weapon ranges where supplied. Each terrain type contributes up to four largest connected regions, represented by a sampled cell centre. This adds no enemy knowledge, tactical ranking or passability/line-of-fire guarantee. Landmark labels are not legal named targets: use `point:x,y`.

Free local dry-run API: `POST /validate` with `{"orders":[...],"observation":{...},"actions":{...}}`, using the same request-time observation/actions as `/decide`. Orders may use compact schema slots or canonical game keys. Returns `{valid,checks,issues,remaining,scope}` without changing memory, offers or simulation and without calling a model. The normal model path automatically runs this preflight once on the final response; this release adds no paid correction turn or model tool-call loop.

Preflight is a snapshot check, not a shadow simulation. The game still checks actual paths/range, transport capacity, research/equipment details, building placement/staffing, resource deliveries, repeated upgrades and changes while a reply is pending. Producer-level prerequisites beyond the supplied aggregate offers are not simulated. Trade income/deliveries are not credited within a batch. Keep v18 recordings separate and freeze the new contract before collection; prior classifier exports/features still need updating.

Helper **0.8 / prompt v19 / offers-v3** addresses the opportunity pilot's ignored-field and position-grounding failures:

- Raw proposals are checked **before** schema-slot normalization. `hold` with a non-null target blocks the whole order with indexed `unused_field` feedback explaining that hold stops in place and naming the three movement order types; it never silently becomes a targetless hold or a movement order. Conflicting slot/canonical aliases are blocked as `conflicting_alias`. Other unused fields are omitted with grouped indexed `warnings` (type and field names), recorded in `batch_validation` and fed back next turn. These warnings preserve valid purchases even when a model fills unrelated schema slots; the offers still determine actual costs. Null unused slots and equivalent aliases remain valid. Invalid proposals reserve no money, queues or unit assignments; valid later proposals retain their order. `/validate` and `/decide` share this policy. Raw blocked proposals remain in feedback and recordings.
- Every compact own-unit row includes `position_status`: observed stopped status, artillery deployment when known, and distances to its actual destination and per-unit order goal. Distances use unrounded positions. Stopped status does not assert arrival; a completed order does not prove a different mission goal.
- For scenarios with explicit public circular sectors, put `position_regions` in the **observation**, e.g. `[{"id":"A","centre":[292,241],"radius":25},{"id":"B","centre":[292,401],"radius":25}]`. The external provider already forwards the complete observation. The helper emits `POSITION REGIONS (current own-unit snapshot)` before retained notes, with own-unit distances, exact radius membership, stopped status and known artillery deployment. Region IDs are descriptive, not legal named targets. The helper does not parse mission prose, choose sectors/units, inspect evaluation or hidden enemies, or infer continuous hold duration/success. Scenarios without this field still receive per-unit movement facts; existing capture/outpost progress stays authoritative.

No save-state shape or order schema changes. These shared rules apply with either playbook setting and every model. Keep v19 separate from the completed v18 pilots; the existing v18 collection draft needs a new frozen revision before collection. No paid model calls were made to verify this change.
