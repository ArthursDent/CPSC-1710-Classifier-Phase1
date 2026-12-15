# Fire and Maneuver — Agreed Design (2026-12-14)

Design interview decisions for improving fire superiority, infantry cover/posture, bounding advance, unit spacing, and AI parity.

## 1. Fire Superiority & Suppression

- **Suppression penalties:** Keep existing accuracy loss (up to `-50%`) and tunnel vision (`360° → 60°` toward the primary suppression source), and add:
  - **Fire rate reduction** scaling with suppression.
  - **Movement speed reduction** scaling with suppression.
  - **Pinned threshold** (high suppression, e.g. `>= 75%` of cap): steep fire-rate drop and heavy movement slow, but **never a complete 0-speed halt** so pinned units can still crawl/disengage.
- **Suppression momentum:** When a unit is outgunned (incoming suppression weight meaningfully exceeds its own outgoing fire), suppression stacks faster and recovery is delayed while fire superiority is maintained.
- **Suppression on the move:** Moving infantry accumulate suppression faster than stationary or covered infantry, rewarding fire superiority before bounding.
- **Flanking / Crossfire:** Fire from *outside* a suppressed unit's narrowed tunnel-vision cone deals bonus suppression and bypasses directional cover.

## 2. Prone Posture

- **Cover & transition:** Infantry gain **15% cover** after **1.5 s** to go prone, plus a modest concealment/harder-to-spot bonus.
- **Movement:** Stationary while prone. Issuing a Move, Attack Move, or Bounding Advance order automatically stands the squad up (**1.5 s**) before moving.
- **Auto-prone:** Idle infantry in the open automatically drop prone when suddenly taken under fire. Only triggers after being idle for ~1–2 s with no recent order, and `Fall Back (V)` / urgent disengage stays responsive.
- **No cover stacking:** Keep the existing "best single cover wins" rule (`cover_of`), so Prone never stacks with Bunker/Trench/Woods/etc.

## 3. Get Cover (`C`), Vehicle Cover & Selection (`Ctrl+I`)

- **Hotkeys & selection:**
  - **Capture** becomes **right-click only**, freeing `C` for **Get Cover**.
  - **Get Cover (`C` + HUD button):** infantry seek the best cover within **25 m** in priority order:
    `Bunker (75%) > Trench / Building / Wall / Dug-in (50%) > Woodline (30%) > High Ground (20%) > Behind a Vehicle (~18%) > Prone (15%)`.
  - If no better cover is within 25 m, the squad automatically drops **Prone**.
  - **High Ground search:** check nearby elevation/hill cells rather than only coarse terrain tags, avoiding walking down a slope.
  - **`Ctrl+I`:** filters the current selection to infantry when a mixed group is selected; selects all site infantry otherwise.
- **Behind a Vehicle (~18% cover):**
  - **Armored vehicles only** (tanks, IFVs, APCs).
  - **Directional:** protects against fire from the opposite side of the hull.
  - If the vehicle moves away, infantry lose the cover (optional auto-follow toggle can be considered during tuning).
- **Cover effect:** Continues to reduce both enemy hit chance and suppression buildup rate.

## 4. Bounding Advance (`Ctrl+Right-click`)

- **Alternating bounds (mirrors `Fall Back`):** Splits a multi-unit group into two alternating halves — one half holds and fires/suppresses (overwatch) while the other bounds forward, then they swap. A single unit bounds solo (move leg → stop/cover/fire → next leg).
- **Player command** starts immediately and continues to the selected destination. Its range is unchanged.
- **Scripted AI** keeps long journeys on Attack Move. Each participant needs a currently visible ground contact within three configured leg lengths (150 m by default). At least two eligible units must qualify. The commander checks again during the march, issues a short bound toward the wave objective, then resumes Attack Move after the local order ends. A fresh order such as withdrawal takes precedence. The distance limit applies to the formation centre. Spacing and final cover can shift individual endpoints.
- **Cover snapping** uses a 25 m search on intermediate legs. On the final leg, each squad seeks cover within 10 m of its assigned formation slot. If no cover is available, it goes prone at the slot.
- **Deadlock guard** limits leg time and retries without progress. A blocked order gives a player notice and an interrupted commander result. Replacement orders release the affected units.

## 5. Unit Spacing (No Clumping)

- **No occupying the same space:** Ground units must bypass each other rather than stacking onto the same position (including when multiple squads press `C` near the same cover feature or vehicle).

## 6. Visual/HUD Feedback, Balance, Saves & AI Parity

- **Visuals & HUD:** Distinct stance visuals, icons, and tags for **Prone**, **Pinned**, **Behind Vehicle** cover, and **Bounding Advance** orders.
- **AI parity (all commanders):** Every AI commander (scripted, Fronts/difficulty strategies, duel/live/external/LLM commanders on both sides) can issue and use **Prone**, **Get Cover**, and **Bounding Advance** via the shared order interface.
- **Integration checklist:**
  - Expose all new tuning constants in the balance workbook (`balance/`) with built-in defaults in `campaign/production_data.gd` / `campaign/combat.gd`.
  - Bump save version in `world/world_save.gd` (dev-only, no migration) for new unit/drill state.
  - Add focused checks to existing domain `tests/test_*.gd` suites (`test_combat_rules`, `test_movement`, `test_fall_back`, `test_world_selection`, `test_world_save`, `test_commander_*`, etc.).

## 7. Agreed rollout, 2026-12-14

Keep player-directed orders and the existing automatic prone response. Move is direct relocation, Attack Move engages contacts, and Bounding Advance trades speed for alternating movement and overwatch. Get Cover picks a nearby position, Prone holds the current spot and Fall Back disengages.

1. Verify arrival, obstruction, replacement, shared cover, spacing and high ground through the campaign and world, including save/load and full regression.
2. Show Ridge Pass AI results first. Keep the current balance for the initial playtest. Compare identical starts, record order outcomes, travel time, pinned time, posture changes, losses, repeated orders and simulation cost. Follow with human playtesting after reviewing AI results.
3. Use the results to tune the workbook.
4. Inspect rendered infantry transitions, moving and overwatching halves, and the HUD. Vehicle cover feedback should communicate direction and disappear when protection is lost. Verify save/load, AI parity, regression and soak before release.
