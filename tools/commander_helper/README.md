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
