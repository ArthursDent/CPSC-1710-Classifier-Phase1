# Model-test execution handover — 2026-11-29

## Later coached-trial handover

The subsequent user-authorized OSS planning-prompt trial has also been stopped at the user's request. See [current handover](../model-coached-oss-20261129.md): 55 completed decisions through 540 s, interrupted rather than a competitive outcome; no economic structure orders or model captures. Current combined retained ledger is $4.23593642725 / $5, including uncertain reservations. Historical totals below describe the earlier completed tests. No paid restart is authorized.

## User's latest instruction

**Stop after the current GPT-5.4-mini match, prepare handover, then evaluate
together. No further paid attempt is authorized by the unused allowance.**
The earlier aim was a model win against a viable scripted opponent; it has not
yet been achieved. Do not weaken the opponent or alter the factual interface
to manufacture a win.

## Current execution

**All model-test processes are stopped.** Final match
`fronts-winseek-20261129-phase-2-match-2` finished normally; tool session **21077**
is closed. Process checks confirmed runner **42220**, helper **24480**, Godot
console **32872** and child **11820** all absent. Ordinary editor Godot **38168**
is unrelated and was left alone. There is no active regression or scripted batch.

The two remaining queued slots (`match-3`, `match-4`) have explicit `user_stop`
config marker files. The wrapper skipped these existing config paths and
terminated its helper after the current match.
Markers are not matches and have no recordings; `outputs/.../assess.py` excludes
them. Neither slot has a recording. Do not remove the markers or relaunch
`--paid --resume`; a relaunch can make paid probes even with no remaining slot.

Final mini result: **time limit at 1800.05 s**, both home outposts Blue-owned,
both enemy outposts Red-owned. **No model win was obtained.** Mini's recording
and unchanged-source checks passed: 181 decisions, 167 accepted / 2 rejected
orders, zero model errors. Two dropped/timed-out API requests succeeded on their
single bounded retries; uncertain costs remain conservatively reserved.
The wrapper exited 1 because its aggregate results retain the original failed
GPT-OSS attempt; the final mini suite itself passed and recording is complete.

## Fixed experiment and completed attempts

- Normal Fronts, model Blue versus **infantry_rush Red**, same authored start,
  workbook and factual v5 interface for both models. Medium effort, 8192 output
  token limit, 10-second decisions, synchronous paused replies, 1800-second match
  ceiling. No grants, tactical coaching or opponent tuning.
- Opponent selected before model outcomes: it beat helicopter flank in both
  orientations on all three maps in the targeted follow-up. It also genuinely
  defeated GPT-OSS-20B, purchasing units and attacking/capturing outposts.
  This is evidence of an active viable opponent, not global balance certification.
- GPT-OSS-20B/Darkbloom first attempt failed at t=90 on a game validator bug:
  model order `{"type":null}` crashed typed String assignment and was incorrectly
  recorded as accepted. Failed infrastructure attempt, not a loss.
- The original wrapper then prematurely began GPT-5.4-mini/OpenAI. It was
  explicitly interrupted around t=100 to inspect the bug; its incomplete
  recording is labelled interrupted, not a loss. An uncertain reservation is
  retained in its ledger. Wrapper now stops on incomplete execution.
- After the repair, GPT-OSS-20B completed a **loss at 664.65 s**: 67 decisions,
  77 accepted / 3 rejected orders, zero model errors, recording/source checks
  passed. Rejections: two wrong Breaching Vehicle selections and one purchase
  without 50g. It captured red_north at 233.85 s; Red captured blue_north at
  351.15 s, retook red_north at 395.1 s, and took blue_south at 664.65 s.
- GPT-5.4-mini recovery completed at the time limit. It never captured an enemy
  outpost, but recovered its own: blue_north lost 343.7 / retaken 618.1 s;
  blue_south lost 654.35 / retaken 850.05 / lost 1387.95 / retaken 1446.8 s.
  Rejections: one unavailable unit and one unknown own-outpost target in a
  defend order. No follow-up match started.

## Budget and evidence

User explicitly authorized a **new $5 total**, starting GPT-OSS-20B then a stronger
model. Persistent phase caps: $0.50 GPT-OSS-20B, $4.50 GPT-5.4-mini. Probes,
retries and uncertain requests consume those caps; no reset on recovery.
Original historical $1 pilot ledger was untouched. Phase 1 final retained charge:
**$0.024793004**, including its failed attempt and probes. Phase 2 final retained
charge: **$4.187614875**. Combined: **$4.212407879 / $5**, with 79 + 196 outbound
attempts in the persistent ledgers. This includes probes, interrupted requests
and two retained network-failure reservations; it is not all confirmed billing.
Unused allowance is **not authorization to restart**, per the user's latest stop.

- Session: `outputs/fronts-winseek-20261129/`.
- Each `phase-*`: plan, original/recovery source fingerprints, preflight,
  persistent `budget-*.json`, helper log, per-match config/result/log.
- Recordings: `data/matches/fronts-winseek-20261129-phase-*/`, with exact prompts,
  decisions, execution feedback, captures, terminal outcomes and status.
- `interruption.json` records the explicit initial mini stop.
- `assess.py` writes `assessment.json` and `assessment.md`, including every actual
  attempt and excluding user-stop markers. Regenerated after the final match.
- Exploratory recordings remain training-ineligible. Selected wins/losses do not
  estimate general model win rates or clear formal collection.

## Changes and verification

Own implementation paths:

- `campaign/commander/orders.gd`: reject non-string order types; guard the
  fire-mission branch before validation. Invalid orders receive feedback;
  no automatic correction or tactics were added.
- `tests/test_commander_invalid_type.gd`: reproduces the original crash and now
  verifies rejection of null/int/object/array types through normal execute,
  without changing assignments.
- `tools/fronts_pilot/match.gd`: optional opponent config (default balanced)
  and explicit opponent manifest field.
- `tools/fronts_pilot/winseek.py`: bounded phases, recording/terminal win checks,
  fresh-match recovery using existing ledgers, preserved evidence/fingerprints.
- Planning updates: M1, model-winseek report, strategy follow-up and collection
  readiness; output-only assessment/interruption scripts and evidence.

The handed-over full regression finished **236/236 passed in 2358.1 s**, before
the malformed-type guard. The exact 16-match post-fix batch also finished with
unchanged source hashes, zero errors/rejections; its assessment is generated.
Three of six selected Fronts matches timed out; full balance is still open.

Post-repair focused checks: malformed-type and fire-mission **2/2** passed;
normal commander parity/helper checks passed. Free mock through the normal
recorded entry passed: `outputs/fronts-winseek-20261129-mock-1795999858236257800/`.
The original crash reproduction and earlier failed mock were retained. No full
regression was rerun after the narrow type guard. Workbook unchanged; save 101,
no save-format change. Known headless shutdown resource warnings remain.

Nothing staged/committed. Preserve the large pre-existing dirty tree, including
interface/helper changes, earlier execution fixes, model-variance data/configs,
Version 2 design and generated `.uid`/`.import` files. Do not bulk-stage or revert.

## Evaluation follow-up

The requested [offline recording evaluation](../model-recording-evaluation-20261129.md) is now complete. All 249 issued Blue orders reconciled; production, capture events and sampled movement reviewed. It identifies an ownership-dependent public-outpost target inconsistency as a proposed free follow-up, alongside tactical allocation findings. No game/interface change or paid restart was performed.

## Target fix follow-up

User requested the fix after the evaluation. Public outpost IDs now remain offered
and resolvable across ownership changes; legacy hold aliases remain. Focused
5/5 checks passed in 63 s, including both-side normal-world transitions and the
existing Blue commander combat/save-load check. Evidence is preserved under
`outputs/outpost-targets-20261129/`; a fresh interface v6 snapshot records current
hashes without replacing v5. No paid call, prompt coaching, workbook edit or
save-format change. Full regression was not repeated.

## One next action

Agree a shared model-planning treatment and outcome criteria for better economic
and combat play; the user's clarification and proposal are recorded in the
milestone backlog. No further paid experiment is authorized. Preserve the
completed and failed/interrupted recordings as historical evidence.
