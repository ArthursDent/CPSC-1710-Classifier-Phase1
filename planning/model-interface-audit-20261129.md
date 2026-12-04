# Shared model interface audit — 2026-11-29

Research purpose: compare models against scripted commanders using the same
factual interface. This work changes the information contract, not the model's
tactics. No model-specific coaching, worked tactical examples, opening policy,
automatic order repair, training or paid inference was added.

## Saved-pilot findings

Audited all 31 Blue model decisions in
`data/matches/fronts-pilot-gptoss-20261129/decisions.jsonl`, including the exact
system/user messages saved under `provider.usage.prompt`.

- Every decision supplied purchasable products, retained notes and the rule that
  a new unit order replaces its old order. At t=0, 80 and 120, Infantry cost 50
  gold and nine products were offered. Zero production cannot be attributed to
  a missing purchase interface. Conflicting scout assignments remain measured
  model behaviour; no repair policy was added.
- Generic movement/hold legal offers reduced eligible unit IDs to a count.
  IDs were still in the observation, but the legal offer did not identify its
  eligible subset. Offers now retain the actual eligible IDs and constraints.
- Raw Fronts observations included holds, pickup/flank waypoints, breach targets,
  objective works and production limits; compaction discarded them. They now
  survive. Breaching-in-progress state also survives.
- The game offered `breach`, but the response schema and field cleaner could not
  express it. Both now support it and the primer explains its fields.
- Queues exposed product names but discarded remaining production time. Product
  build times and construction placement/times were also discarded. They now
  survive alongside current costs and prerequisite errors.
- Fronts did not supply a complete ownership/capture report in its raw observation.
  The normal observation entry point now reports all four public outpost owners
  and positions, and only the observing faction's capture timer. It never exposes
  opposing capture timers or hidden contestants. Ownership is current; old pilot
  recordings have not been backfilled with invented state.
- Capture mechanics were described in the old scenario rules; the later factual
  map briefing was not part of the paid pilot. The current briefing's opening-plan
  instruction was replaced with a factual description of retained memory.

Machine-readable historical findings and a recompacted opening are in
`outputs/model-interface-audit/`. The opening retains the original system prompt
for historical context; it is not a new-world preview or a new model decision.
The local `audit.py` script reproduces the historical checks and freeze artifact.

## Frozen comparison baseline

[Interface v5 manifest](archive/model-interface-v5-freeze.json) records source SHA256s,
the shared base system prompt, complete response schema and memory policy:
five recent decisions, 1,500 retained note characters and at most 20 events per
decision. Scenario mission/rules/style remain matched within each comparison
condition. The exact rendered prompt is recorded for every model call, and
existing collection manifests fingerprint source files.

The baseline is identified by hashes; it is not a runtime prohibition on later
development. Any interface edit defines a new comparison version. Do not pool
v5 results with the old pilot as if their prompts were identical. Freeze the
scenario matrix, inference settings, development/evaluation split and opponent
sources separately before collection. Model-dependent unsupported settings must
be recorded explicitly rather than silently substituted.

## Verification and limits

- `test_commander_helper`: passed, 30 Python checks, including factual fields,
  eligible IDs, queue times, notes and schema/cleaning support for breach.
- `test_fronts_blue_commander`: passed through normal world observations, for
  both factions, including public ownership and withholding opposing timers;
  existing combat and mid-match save/load checks also passed.
- `test_fronts_pilot`: passed, free end-to-end mock; verifies factual fields and breach
  schema in every recorded model prompt. The stricter recording check initially
  failed on different JSON float precision between HTTP and recorder output;
  comparison now normalizes coordinates to six decimal places.

The initial three-suite run passed in 62 seconds; the strengthened pilot check
was then rerun separately and passed in 18.62 seconds. Final evidence:
`outputs/fronts-pilot-gptoss-20261129-mock-1795990030344884700/` and its complete
recording under `data/matches/` with the same name. See
`outputs/regression/selected/` for suite logs.
No full regression or paid match was run. These checks establish delivery of
facts, not improved win rate or production choices. Paid prompt token counts
and latency for v5 remain unmeasured. Formal collection is not cleared; existing
opponent execution/balance defects and collection-runner gaps remain open.

Next action: fix the confirmed Two-site scripted construction integration defect
before validating that opponent for model comparisons. Keep v5 as the documented
interface baseline and version any further changes.
