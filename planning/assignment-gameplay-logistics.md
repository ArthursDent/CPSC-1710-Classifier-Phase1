# Production and hauling fixes — 2026-12-12

Own roads/pipelines/minefields/trenches construction three sections at a time, dozer exits to building front after completion, halve UAV production rate, UAV recruitment after factory completion, hauling improvements based on concrete reproduction. Read AGENTS/current handoff; preserve existing production edits and immutable experiment outputs.

Exclusive write: campaign/forces.gd, campaign/hauling.gd, campaign/production.gd, campaign/production_data.gd; construction completion functions of forces_core.gd ONLY after coordinate with combat/movement agents; production/logistics/multi_build tests. Principal owns workbook (send exact value change), world UI/save. Send necessary UI/state/version changes to principal. Avoid wholesale file rewrites.

Acceptance: normal construction ticks complete three nearby sections in parallel per builder with correct payment/timing, final dozer moves to legal front point; UAV output interval doubles and recruitment can consume eligible factory stock; reproduce/fix hauling job stalls or unfairness with tests. Run focused existing suites. Report paths/checks/limits. Do not commit/edit M1.
