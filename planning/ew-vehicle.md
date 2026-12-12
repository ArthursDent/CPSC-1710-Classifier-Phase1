# EW vehicle emission controls

Design accepted and implemented 2026-12-11.

## Rules and controls

- Select an EW vehicle and click **EW ON / EW OFF**. New vehicles start on, preserving the existing automatic interception behavior. Both player factions use the same control.
- While on, retain the existing configured interception range, small-drone shootdowns, one-second engagement cadence, GPS resistance and fiber-FPV immunity. Off vehicles cannot intercept or contribute to the existing paired UAV launch reports; previous reports expire normally. Airborne jammers and infantry jammer controls are unchanged.
- Other EW vehicles detect an emitting enemy through fog, terrain and smoke within twice the receiver's base sight range. Detection updates normal contacts and the emitter's position; it does not reveal nearby units or terrain. Switching off removes the emission contact immediately unless ordinary observation still sees the vehicle. Existing last-seen markers remain.
- Passive reception of enemy EW emissions works while the receiver's own emission is off.
- A selected EW vehicle always shows its current field range, labeled ON or OFF, without requiring Shift. A compact, gently pulsing ring marks emitting vehicles that the player knows about. Hidden enemy vehicles never produce a visible pulse.
- The existing workbook range remains authoritative; no new tuning values or workbook edits. Emission state persists in the unit dictionaries. Save version 146 introduced it; the shared checkout is now version 147 after concurrent site-timer work. Older development saves are rejected without migration.

## Verification

Acceptance: use the normal factory and selection/HUD paths to build and switch EW vehicles; verify interception and signal detection turn off/on, exact detection limits and faction parity, selected range/pulse rendering, and save/load of both states.

Five focused suites pass: `test_ew_reports`, `test_range_rings`, `test_uas_progression`, `test_drones`, `test_world_save`. Added coverage in the existing EW suite includes the normal production/HUD path, both factions' detection and toggling, twice-sight boundaries, smoke bypass, active launch-report receivers, off/on shootdowns, pulse lifecycle, and off/on save restoration. Full regression and balance playtesting were not run for this slice.

Rendered `test_ew_reports` passes on OpenGL / GTX 1650. Inspected [on](../outputs/ew-emission-20261211/on.png), [off](../outputs/ew-emission-20261211/off.png) and [close](../outputs/ew-emission-20261211/on-close.png) screenshots. Logs: `outputs/regression/selected/`.

Next: user playtest of emission controls and clarity in a normal match.
