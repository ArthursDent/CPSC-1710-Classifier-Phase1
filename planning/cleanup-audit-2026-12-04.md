# Cleanup audit, 2026-12-04 (read-only; nothing fixed yet)

**2026-12-12 Phase 0 follow-up:** the heading and findings below are the historical
snapshot. S-300 damage, Drone Infantry strike damage and suppression rates were
already aligned in the current workbook/defaults. The commercial transition now
aligns built-in unit speeds and observation ranges with current workbook play;
spawn-path parity checks are in `test_balance_sheet`. See
[Phase 0 implementation and verification](commercial-phase0.md). Other findings
below are not claimed fixed by this follow-up.

Four audits: regression suite, campaign rules, world view, combat damage with the workbook. **V** = I read the code at both ends. **A** = reported by an agent, not re-checked by me. **P** = the code is as described but the effect was not seen in play. All of these were found on `cleanup` with the uncommitted refund and work_cost diff in place (see the M1.md handoff).

## Fix first (small, rule bugs)

1. **V — The commander gets a free Advanced Munition with each Anti-Air Battery.** The player path `production.gd:315` spends the munition. The AI path `orders.gd:848-853` (`_structure`) charges only gold and workers. Fix: spend `{"advanced_munitions":1}` in `_structure` for `antiair_battery`. Test: `test_commander_parity`.
2. **V — The Embassy Import button is disabled when there are no trucks, even for rail imports.** `production_view.gd:3323` checks trucks only, but `diplomacy.gd:441-443` accepts a `by_rail` order without trucks. Fix: skip the truck check when the order goes by rail.
3. **V — A dead lead unit can stay selected.** `world.gd:1901-1913` `selected_units()` returns or pushes `selected_id` without checking `player_units()`. `capture_at_screen` (`world.gd:3304`) then indexes a missing key, which is a script error. Fix: return `[]` or drop the id when it is not in `mine`.
4. **A — `scripted_commander.gd:518` budgets a whole-cell work cost** (a wall at 25g instead of 1.5g), so the economy-scenario wall plans stall. `difficulty_strategy.gd:280` has the same raw lookup, latent today. Fix: use `Production.work_cost`.
5. **A — Commander mountain mines skip `Battlefield.pave_pad` and `credited_site_id`.** These are `orders.gd:856-860` and `match.gd:844-848`. The player path is `production.gd:302-313`. P: Red's Miner may not be able to reach a rare-earth mine.
6. **A — Hard-coded values that drift from the shared rule:**
   - `difficulty_strategy.gd:391` uses `working_age - 20`; the shared rule is `staff_required()`.
   - `orders.gd:585` hard-codes drone reach as 270; the shared value is `FPV_LAUNCH_RANGE`, or the real 300 × training.

## Regression suite

7. **V — `production` is in SOAK**, so the new refund rule checks (`test_production.gd:106-110`) never run by default. Only `_world()` is slow. Fix: move `_rules()` into a fast suite, or take it out of SOAK.
8. **V — The "Commander cannot attack" check in `test_commander_unit.gd:32` always passes.** `can_attack_error` no longer exists. Replace the check or delete it.
9. **A — Untested:**
   - the no-room-to-deploy refund (`match.gd:389/407`, `world.gd:2172`);
   - in `refund`: the `free` branch, the split between site store and stockpile, and the `refund_population` fallback;
   - `work_seconds`.

   Three tests hand-copy the `work_cost` formula: `test_roads:61`, `test_trench_lines:100` and `test_dozer_walls:99`.
10. **A — Object leaks in two-site tests.** `close_game()` in `test_two_site_fronts.gd:42-46` and `test_two_site_take.gd:42-46` only calls `game.free()`, leaking 39 and 27 objects. Copy the teardown from `test_two_site_review_fixes.gd:40-47`.
11. **A — Order dependency:** `Map.configure(true)` is never reset in `test_train.gd:41/265` or `test_rail.gd:127`.
12. **A — Nine default suites run 46-59 s:**
    - commander_decisions
    - two_site_review_fixes
    - two_site_take
    - train
    - start_parity
    - fronts_blue_commander
    - aircraft
    - world_relaunch
    - commander_mines

    `fronts_blue_commander` plays a full 300 s match, so move it to SOAK.
13. **V — Stray comment at `production.gd:60`.** It belongs above `refund_materials`.

## Combat damage and the workbook (needs a user balance decision, not a code fix)

The direct-fire maths is sound: delta use, health clamping, skipping rounds at dead targets, and thinning damage by alive members all check out. Commander matches use the built-in values, and the player world uses the workbook. These gaps make AI-vs-AI results unreliable for player balance:

14. **V/A — S300 attack.** The workbook has 25 (Vehicle sheet F37); the built-in value is 500 (`production_data.gd:85`). `anti_air.gd:56` multiplies it by 4 launchers, so a workbook shot does 100 damage instead of 2000. 25 looks like a typo (the EW row keeps 500).
15. **A — Drone Infantry strike attack.** The workbook has 125 (Infantry sheet F6); the built-in value is 25. `forces_core.gd:1261` reads the value live.
16. **A — Suppression build rates.** The workbook has 10/5/3 per second; the built-in values are 20/10/6 (`production_data.gd:263`, `combat.gd:37-39`).
17. **A — Observation ranges.** The workbook gives Abrams, BMP and Bradley 500; the built-in values are 1000, 800 and 800. Infantry is 500 against 600.
18. **A, P — Movement speeds.** Workbook infantry is 25 (6.25 map units) against the built-in `UNIT_SPEED.rifle` of 48. The Abrams is 60 against 140 and 105 mm artillery is 40 against 100.
19. **A — Workbook cells that combat never reads:**
    - the Drone Infantry penetration and range (the strike uses `FPV_PENETRATION` and `DRONE_SIZE_SPECS`);
    - the anti-air launcher count (hard-coded 4);
    - EW attack and rate;
    - the Javelin Upgrade row (not in `UNIT_TITLES`);
    - artillery area of effect and smoke range;
    - Global "Sheet units per map unit" and "Drone reach from squad" (not in `SETTING_LABELS`).
20. **A — F6 leaves units in a mixed state.** `add_product` copies dps, range, armour, penetration and other stats onto the unit when it spawns. `attack_scale`, the flank multipliers, the Combat settings, the drone strike and all anti-air values are read live. So after F6, existing units fire their old dps at the new rate.
21. **A, P — Training bonuses compound.** Both `damage_per_hit` and `hit_chance` multiply by (1+t), so expected DPS rises by (1+t)², plus extra range.
22. **A — Small issues:**
    - Units without dps from `add_unit`, such as special_forces, ignore armour and target type (`forces_core.gd:4636-4648`).
    - Sheet units are converted at 4.0 per map unit, but metres use 4.1667 per map unit, about 4% apart.
    - Aircraft HP is not clamped at 0.
    - `_he_salvo` returns NaN if the blast and the distance are both 0.
    - `Balance.number()` drops minus signs.

## World view

23. **A — Save gaps:**
    - `duel_paused` is saved only for spectators.
    - `pending_order`, `targeting_smoke`, `search_from`, `formation` and `formation_speed` are neither saved nor reset on F9.

    `live_commander.gd:89` does not save `_boarding`, `_sent_home`, `_expander` or `_held`. Saves are development-only, so bump the version.
24. **A — Display:**
    - The cancel-site refund label shows the current cost, not `paid_cost`; they differ only after F6 (`production_view.gd:2709/2729`).
    - Build times shown on buttons ignore staff speed (`:3402`, `:4626`).
25. **A — Per-frame waste:**
    - `production_view.sync` rewrites every building's material, merges `all_buildings()` and scans `build_order_of`, at up to 30 Hz (`:2279-2337`).
    - `_sync_works` calls `structures.hash()` on every sync (`:2032`).
    - `_sync_pads` builds string keys (`:1933`).
    - Moving jammer rings and Shift range rings rebuild every sync (`ew_reports.gd:36`, `range_rings.gd:104`).
    - For a Red player, `player_units()` rebuilds a dictionary on every call, O(n²) per frame (`world.gd:231`).
26. **A — Rule drift, probably deliberate:**
    - The AI is capped at 2 Barracks or Factories and 1 of every other kind; the player is not. The cap is also duplicated in `orders.gd:831` and `match.gd:577`.
    - AI placement skips `placement_error`: pipes, the airfield rectangle and capture-area spacing.
    - AI works skip the building-overlap check.
    - Headless Blue population is not reduced when a building is lost.
    - A `build_work` order stays open if its site is demolished.

## Dead code (delete)

- The armoured-car import pipeline: `campaign/supplier.gd`, `Economy.import_vehicle`, `economy.orders`, the `advance_imports` poll at `world.gd:2137`, and the `test_trade.gd` cases that use it.
- `Economy.war_population`, `spend_population` and `refund_population`, and the `has_method` fallbacks that call them (`production.gd:579,585,684`). `output_factor()` always returns 1.0.
- `world.gd:64` `DEPOSIT_COLORS`, `world.gd:125` `TREE_CULL`, and `aircraft_visual.gd:18` `add_rotor()` together with its unused `rotors` loop.
- The thin forwarders `Orders.work_cost` and `production_view.work_cost/work_seconds`. `test_commander_trenches.gd:31` uses the first.

Housekeeping: the world audit agent left a scratch file at `C:/Users/Andrew/AppData/Local/once.txt`, outside the repo, safe to delete.
