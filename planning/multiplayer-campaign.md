# Multiplayer front campaign

Agreed design from user interview, 2026-12-15 (updated 2026-12-16). Stays in the [backlog](backlog.md) behind active milestone work unless reprioritized. Exact grid size, Elo cutoffs, transit minutes and territory point values are provisional tuning placeholders.

## Core rules

- **Two-faction persistent front:** Players fight for one of two factions across a shared campaign front of contested sectors. Campaign territory shifts come strictly from **PvP matches only**.
- **Matches affect the campaign; the campaign never handicaps matches:** Every tactical match uses symmetrical, fair starts (a standard fictional Brigade starting force and standard starting positions on mirrored map sides drawn roughly from the sector's terrain type plus RNG terrain features). Matchmaking competitive parity is preserved regardless of campaign state.
- **Sectors, chokepoints and match slots:** Open-front sectors support up to **10 concurrent matches** based on terrain; **chokepoint sectors** (e.g. mountains/rivers) have fewer match slots and/or higher net flip thresholds so commanders can anchor a flank with fewer divisions while concentrating elsewhere.
- **Division tokens and Exposed Distance Stakes (replaces flat Breakthrough multiplier):** Only **Division tokens** move across the campaign map for v1. Each arrived, supplied Division backs **1 match slot** in its sector (a campaign-map stakes rule only—never an in-match buff):
  - **Backed vs. Backed:** Standard incremental territory shift (`+1` to the winner, placeholder).
  - **Backed vs. Unbacked (no ready friendly unit at the battle location, or cut off):** The tactical match remains 100% equal in-game, *but* on the campaign map the unbacked faction **risks the entire distance between the battle site and its nearest friendly unit—including the live map position of divisions in transit**. For now, this exposed gap is ceded proportionally across the sector's matches / rolled up to the nearest friendly unit when the undefended site flips (rather than snapping multi-sector depth on a single match loss). An Unbacked win scores a **Holding Action** (`0` or `+0.5` territory, stalling the push while moving relief shrinks the exposed distance).
  - **Unbacked vs. Unbacked:** Minor skirmish shift (`+0.5` to the winner).
- **Matchmaking routing:** Lower-Elo players queue normally and pair by Elo first with no campaign transit wait. Once paired, the match is assigned to an open sector slot weighted by where both factions' Divisions are concentrated (up to the sector's match cap).

## Operational transit and Elo command

- **Transit time & anticipating enemy pushes:** Moving Division tokens across sectors takes real-time transit. Leaving a sector unbacked exposes the full distance back to your nearest friendly unit; dispatching relief early shrinks that exposed distance minute by minute as the division approaches.
- **Forward Line Transit (anticipating your own wins):** When enough territory shifts to flip a sector and advance the front, local divisions take consolidation/move-up transit time before backing slots on the new forward sector—unless a commander pre-ordered follow-on reserve divisions to advance through that sector early so their transit completes as the line moves.
- **Elo tiers & offline-safe Command Budget:**
  - Playing ranked matches earns a capped, decaying **Command Budget** spent asynchronously on division movements, preventing offline commanders from stalling a faction.
  - Operational reach scales with Elo: lower-Elo players only matchmake; mid-high Elo commanders move divisions within a local sector radius; top-Elo commanders issue wider front transfers.
- **Order precedence & anti-thrash:**
  - **Transit Lock:** Once a division begins moving, its order is locked until arrival.
  - **Settle Cooldown + Elo Precedence:** Arrived divisions enter a settle cooldown against equal-or-lower Elo redirects, and **higher-Elo commanders outrank lower-Elo commanders** on contested orders or settle overrides.

## Strategic map features and feedback

- **Rail hubs:** Holding a rail hub cuts friendly division transit time in adjacent sectors and slows enemy transit there.
- **Encirclements (pockets):** Cutting a sector off from friendly rear supply links traps enemy divisions inside (no transfer out) and strips their **Backed bonus** while cut off. Tactical matches inside the pocket remain 100% fair and mirrored, but besiegers fight against an Unbacked defender with no rear backing inside the pocket (risking the pocket's full collapse across its matches while defender wins score Holding Actions to buy time for a relief corridor). If the sector flips while still cut off, trapped divisions enter a long rear-rebuild cooldown instead of retreating normally.
- **Campaign Fog of War:** Each faction sees enemy divisions **on the front** and enemy divisions **within 2 minutes of arriving at the front**; rear movements farther out stay hidden.
- **Match-end operational impact:** Post-match screens show each player the direct campaign ripple of their match (e.g. stalling a Breakthrough while friendly divisions finish transit, tipping a sector, or holding an encircled pocket).
- **Operational reads alongside Tactical Elo:** Track commander operational stats and attribution (e.g. pushes anticipated, breakthroughs exploited, encirclements closed) separately from Tactical Elo.

## Open tuning for later slices

- Front dimensions (sector width × depth), chokepoint slot counts, points required to flip a sector, exact exposed-distance scaling vs. on-flip collapse formula, Holding Action value (`0` vs. `+0.5`), and war reset / victory conditions.
- Exact transit durations, rail hub speed modifiers, pocket rebuild cooldowns, settle cooldowns, Command Budget earn/decay rates, and Elo tier cutoffs.
- Queue overflow handling when one faction has more players online (e.g., non-campaign ranked skirmish fallback).
