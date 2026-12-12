# Independent Phase 0 review

Specialist: license_audit, follow-up review. Read AGENTS.md and commercial plan.
Read-only scope: export_presets.cfg, tools/export_windows.py, tools/export_notices.gd,
Phase 0 changes in campaign/production_data.gd, campaign/commander/{live_commander,
match,recorder}.gd, world/world.gd, tests/test_balance_sheet.gd,
tests/test_commander_replay.gd. Existing unrelated edits are present.

Build: outputs/commercial-builds/20261212T045848Z/ (report, packed-file list,
logs, windows release). Do not edit it. Full regression is running elsewhere;
do not run editor/export or heavy tests concurrently.

Acceptance: identify export/research-isolation, runtime packaging, license-notice
or balance-parity correctness gaps. In particular, read actual pack list against
plan exclusions and inspect bundled runtime notices. No paid calls or experiment
changes. Only write planning/commercial-phase0-review.md; report actual checks.
