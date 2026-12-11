# Experiment 2 source freeze

**2026-12-11 update:** the user approved the main launch at $55 API + $20 EC2
maximum and explicitly lifted the checkout gameplay freeze. Development may
resume in the main checkout; the experiment snapshot remains immutable.
The approved v19 snapshot remains the experiment build. The paid pilot is audited
and Nemotron/Kimi suitability screens are complete. See [LAUNCH.md](LAUNCH.md) for
the prepared 256-match schedule, proposed numerical limits and launch safeguards.

Approved by the user on 2026-12-10: preserve the **current v19 paid pilot's
snapshot** for the main experiment. This is a new collection using the current
pilot build, not the earlier experiment's build. The source revision is
`82fac8a79b1a3b30fc617aa198ced9b7171d8e99+experiment2-pilot-snapshot`;
the captured uncommitted files are identified by their hashes, not HEAD alone.

The independent archive is `outputs/experiment2-freeze-20261210/build.tar.gz`.
[freeze-candidate.json](freeze-candidate.json) records artifact hashes and checks.
All 2,138 source files and every archive member passed verification. The archive
also contains 12 .NET build-cache files, separately hashed in that manifest.
The frozen runner's normal `--list` command passed for the copied main plan:
256 matches, 32 groups, three maps, 128 per side and Playbook condition.

## Continue development

The user released the temporary 2026-12-11 gameplay lock. Development may
continue normally in the main checkout. Do not edit either the pilot tree or
`outputs/experiment2-freeze-20261210/`. New game changes will not enter the
experiment. At preparation time, the checkout already differed in
`campaign/{battlefield,diplomacy,forces_core,production}.gd` and the observer
shortlist test; those later edits were deliberately excluded.

The freeze includes game rules, balance data, scripted opponents, helper/prompt,
recording and exporter code. The external model IDs/providers are pinned in
`main-plan.candidate.json`; hosted provider weights cannot be frozen locally.
No classifier training or checkpoint selection is part of this freeze.

## Main-run handoff

1. Finish and audit the existing paid pilot. Preserve its ledgers; never restart
   it or reset its budget as part of main preparation.
2. Main collection is approved: 256 cells, $55 API + $20 EC2 maximum, eight
   jobs and a 48-hour shutdown fallback. Authorization and operational receipts
   are in `outputs/experiment2-main-20261211/`. Nemotron/Kimi final held-out
   collection follows classifier/preprocessing/threshold freeze.
3. Verify hashes from `freeze-candidate.json`, then unpack the preserved archive
   into a **fresh experiment directory**, never over the development checkout.
   Rebuild .NET and import Godot 4.7.2 .NET there. Verify all source hashes from
   `snapshot.json` before and after the run.
4. Use that extracted build's `launch.py` with the external
   `main-plan.candidate.json` path. The archive's embedded `plan.json` is the
   pilot plan and must not be used for main collection. Keep any approved main
   plan/budget revision separate, hash it, and use fresh main evidence/ledgers.
   Run a free mock smoke through this entry point before a paid main launch.

Preparation used no network or inference and changed no game code. Verification
was source/archive integrity and normal runner plan expansion; no new gameplay
regression was needed. The preserved archive is local and git-ignored; retain it
with the experiment evidence. Final main readiness still depends on the pilot
audit and approved collection design/budgets.
