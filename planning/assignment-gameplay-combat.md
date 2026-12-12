# Combat fixes — 2026-12-12

Own infantry running in place between shots; vehicles sliding while attacking; ghost target firing after F5 save/load; enemy artillery advancing alone. Read AGENTS.md/current handoff, preserve pre-existing edits and immutable experiment outputs.

Exclusive write scope: combat/attack/step functions in campaign/forces_core.gd (movement agent owns routing and trench movement; coordinate boundaries), campaign/combat.gd, prototype3d/rifle_visual.gd, world/vehicle_visual.gd, commander artillery logic in campaign/commander/scripted_commander.gd and fronts_commander.gd; combat/commander tests. Principal owns world/world.gd and world/world_save.gd; send exact requested fixes there to principal. Respect existing uncommitted commander/core edits.

Acceptance: stopped firing units do not walk/slide, moving infantry animation matches displacement, absent or stale target cannot generate direct-fire shots on reload, artillery keeps suitable stand-off/escort rather than independently rushing objectives. Add focused existing-suite checks, run. Report changed paths/checks/remaining limits. Do not commit/edit M1.

Followup: after combat checks, own only balance workbook, campaign/balance.gd and tests/test_balance_sheet.gd to add UAV Production Scale = 0.5 in Global Settings, with setting label map and parity. Follow spreadsheets skill; preserve all existing workbook edits and unrelated ZIP parts. Principal owns production UI; logistics owns Data setting and effective rates.
