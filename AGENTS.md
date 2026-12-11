# Modern Drone RTS team

## Experiment 2 isolated source freeze (gameplay development released 2026-12-11)

The user explicitly lifted the checkout gameplay freeze on 2026-12-11 and approved main collection with $55 API + $20 EC2 maximum. Game development may resume in the main checkout. Experiment sources, plans, recordings and budget ledgers remain isolated and immutable; checkout changes must never enter the running experiment.

Experiment matches must use the previously approved v19 snapshot in `outputs/experiment2-freeze-20261210/`, identified by `experiments/experiment-2-v19/freeze-candidate.json`. Preserve existing checkout edits; later development changes are excluded from this experiment. Never overwrite a freeze, paid recording or budget ledger. See `planning/experiment-2-gameplay-freeze.json` for the release record.

The main chat is the principal. Start with the current handoff at the top of [the milestone](planning/M1.md). Open historical notes and source files as the task requires.

## Default workflow

1. Work solo on one playable change or one requested deliverable. Define an observable acceptance check before editing. On a general request to continue, use the next task in the handoff. If none is selected, pick one small backlog item and state the assumption.
2. Keep new ideas in the milestone backlog unless the user changes the priority. During a design interview, discuss the choices and record agreed decisions together at the end.
3. Run the focused checks that exercise the change through its normal entry point. At a milestone boundary, run the full regression suite and use an independent playtest for the integrated build when appropriate.
4. Stop when the agreed check passes. Update the handoff in place with the current state, verification result, open issues and one next action. In a fresh chat, resume from that handoff. If blocked, record the missing prerequisite.

## Integrated theatre checklist

When a feature reaches the merged world, finish its campaign rules, world UI/rendering/input, balance-workbook data where applicable, and save/load state together. Keep saves development-only: bump the version and do not migrate old saves. Add focused tests for the rules and the normal world entry point. Append new checks to the existing domain `tests/test_*.gd` suite (`test_commander_*`, `test_world_*`, the subsystem's rule suite) instead of adding a new test file per slice; keep each suite under about 45 s, reset shared state between sub-tests, and put any multi-minute full-match play-out in `SOAK` in `tools/run_regression.py` (run with `--soak` at milestones).

## Optional specialists

Delegate when a substantial independent task justifies the extra context and coordination, or when the user requests delegation. Give the specialist a short self-contained [assignment](planning/assignment.md), relevant file paths, exclusive write scope and an acceptance check. Start it with only the context needed for that assignment. The principal owns shared interfaces, integration and review. A specialist reports changed paths, checks actually run and remaining issues.

Choose a role to suit the assignment: simulation, terrain, production and economy, infantry, vehicles, reconnaissance, diplomacy, player experience or playtest.
