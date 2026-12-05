# Exploratory model win-seeking test

User authorized a **new $5 total API budget** on 2026-11-29, starting with
GPT-OSS-20B and then a stronger model. This is exploratory development evidence,
kept separate from formal collection. Record every attempt, including losses,
timeouts and errors. A selected first win does not estimate model win rate.

## Fixed experiment

- Normal Fronts start, model Blue versus existing Red `infantry_rush`.
- Opponent chosen before model outcomes: it beat helicopter flank in both
  orientations on all three maps in the completed 16-match post-fix follow-up.
  That establishes active competitive pressure, not full balance certification.
- Normal resources and victory rule: capture both enemy outposts; defeat if
  both home outposts are captured. Up to 1800 simulated seconds, decisions every
  10 seconds, simulation paused for replies. Existing factual v5 interface;
  no model-specific coaching or opponent/gameplay adjustments between attempts.
- Phase 1: `openai/gpt-oss-20b`, Darkbloom, medium effort, one match, $0.50 cap.
- Phase 2 if needed: `openai/gpt-5.4-mini`, OpenAI, medium effort, up to three
  fresh matches sharing one $4.50 ledger. Live endpoint validation precedes
  model requests. No transfer/reset of an exhausted phase allowance.
- Probes, retries and uncertain requests consume those persistent ledgers;
  combined limits equal $5. Stop at first verified win, exhausted planned
  attempts or inability to continue within the limits. Inspect model errors
  before more calls to that model.

## Runner and evidence

`tools/fronts_pilot/winseek.py --paid` creates the fixed session
`outputs/fronts-winseek-20261129/` and refuses an existing session. **Do not
relaunch it or rename the session to obtain a new allowance.** There is no
automatic interrupted-match resume. Inspect existing ledgers and recordings
before any recovery.

The runner reuses the helper's preflight, bounded-request budgets, normal Godot
test runner and Fronts recorder. Per-match recording verification checks model
decision times, own-side observations, factual prompt fields/schema, execution
records, final outcome and unchanged source hashes. A win also requires both
Red outposts recorded as Blue-owned. Each recording is training-ineligible.

Free mock passed through the normal entry point: three decisions at 0/10/20 s,
three accepted orders, zero rejects/errors; opponent and normal-grants manifest
checks passed. Evidence:
`outputs/fronts-winseek-20261129-mock-1795997538797483000/`.
An earlier free check failed because the suite name was incorrectly used as a
match ID; its evidence remains. Corrected before paid launch.

The first paid session was stopped for a validation bug. GPT-OSS-20B issued
`{"type":null}` at t=90; `Orders.validate` crashed on its typed String assignment
and produced an incorrect accepted execution row. This attempt is failed,
not a competitive loss. The wrapper incorrectly advanced on infrastructure
failure and began GPT-5.4-mini; that match was explicitly stopped around t=100
pending the repair. Its recording is marked interrupted, not a loss. Conservative
retained charges are $0.002657797 and $0.372412875, total **$0.375070672**;
the second includes an uncertain in-flight reservation and is not all confirmed
billing. Original evidence and `interruption.json` are retained.

Recovery now requires explicit `--paid --resume`, checks the existing
authorization and plans, requires existing phase ledgers, preserves old source
snapshots and match files, and uses fresh match IDs/memory. Incomplete execution
now stops the entire wrapper before another paid phase. Do not recover until the
normal execution regression rejects malformed types cleanly and the free mock
passes. No victory claimed yet. The prior $1 pilot ledger is untouched.

Recovery checks now passed: handed-over full regression **236/236**, completed
before the validation edit; targeted malformed-type/fire-mission suites **2/2**,
normal commander parity/helper checks passed, and free mock
`outputs/fronts-winseek-20261129-mock-1795999858236257800/` passed all recording
checks after the repair. `Orders.validate` now rejects non-string types; the
fire-mission pre-validation branch is guarded too. There is no order correction,
prompt/schema change, gameplay balance change or save-format change.

Same-ledger paid recovery has been launched with `--paid --resume`; new attempts
use suffix `match-2`. Original source snapshots remain under `collection.json`;
recovery fingerprints are stored separately. No win claimed yet.

GPT-OSS-20B recovery completed with a genuine loss at **664.65 s**: 67
decisions, 77 accepted orders and three rejections (two invalid Breaching Vehicle
selections, one insufficient-gold purchase), zero model errors. It captured
`red_north` at 233.85 s, lost `blue_north` at 351.15 s, lost `red_north` again
at 395.1 s, then lost `blue_south` at 664.65 s. Recording and unchanged-source
checks passed. Phase-1 retained ledger total **$0.024793004**, including the
initial failed attempt and probes. GPT-5.4-mini then ran against the same fixed
opponent; no model coaching or game/opponent tuning applied.

## Final stop and handover

User requested finishing this mini match, then stopping for evaluation and
handover. **All paid processes are stopped; queued matches 3/4 did not run.**
Mini reached the **1800.05 s time limit**, holding both home outposts, with no
enemy outpost captures. Recording/source checks passed: 181 decisions, 167
accepted / 2 rejected orders, zero model errors. Two network failures succeeded
on bounded retries; their uncertain costs remain reserved.

Final retained phase charges: $0.024793004 + $4.187614875 = **$4.212407879 / $5**.
This is conservative ledger spending, including probes, interrupted requests and
unknown outcomes, rather than all confirmed billing. No model win obtained.
Do not treat the unused allowance as authorization to restart.

[Final handover](archive/handoff-20261129-model-tests.md) records all outcomes, changes,
checks, evidence and one next action: evaluate the completed recordings with
the user before selecting another experiment. Nothing staged or committed.
