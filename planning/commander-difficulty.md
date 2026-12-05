# Scripted commander difficulty

Design interview, 2026-11-30. Agreed behavior tiers for varying opponents in model runs. The isolated Fronts prototype's 36-match free batch is complete; Hard underperformed. See [handover and next action](archive/handoff-20261130-commander-difficulty.md) and [implementation status](../outputs/difficulty-work/README.md).

Follow-up 2026-11-30: user authorized all four policy recommendations. They are implemented in a new [isolated revision](../outputs/difficulty-policy-20261130/README.md). Seven focused checks, eight revised matched fixtures, two exact baseline replays and an independent firing replay passed. Six original Hard losses became timeouts; all eight revised fixtures end 2-2 with no Hard win. Scouting and attack availability improve, but hub raids and naturally executed additional/contested expansion remain unproven. The original snapshots and main game are preserved; full regression and visual playtest remain required before integration.

## Agreed design

Additional user-approved Hard behavior (2026-11-30): prefer woodland concealment for infantry movement, especially early raids; buy the first two additional Miners at the economic hub; expand discovered Oil Wells with paid connections within refinery capacity; export refined Fuel only above a military reserve; use ISR drones for scouting with Technical fallback. Implemented in the [isolated fieldcraft revision](../outputs/difficulty-hard-fieldcraft-20261130/README.md), save v105. Fuel reserve covers current motorized movement, queued vehicles and extra aircraft/raid endurance, with a 40-unit floor. These are behavioral additions with unchanged prices and starting resources; capability checks do not establish improved win rates.

Difficulty remains separate from strategy preference. Easy preserves the current scripted opponent exactly; it is not a weakened version. Medium and Hard add capabilities cumulatively.

| Axis | Easy | Medium | Hard |
|---|---|---|---|
| Aggression | Preserve current behavior exactly. | Add deep raids against the enemy's main economic hub alongside outpost attacks. | Add reconnaissance-supported, coordinated ground and air attacks. |
| Economic development | Preserve current behavior exactly. | Expand mining only at deposits behind held outposts; develop production for better equipment. | Also secure contested deposits with troops and expand mining there; export surplus resources to fund growth and equipment. |
| Defensive expansion | Preserve current behavior exactly. | Fortify held outposts. Additional mining-site fortification is outside this tier. | Also advance trenches toward enemy outposts in secured, occupied stages. |

Easy's baseline is the existing opponent for the selected strategy and map. Do not replace it with one generic easy personality. Preserve a source/settings snapshot and matched baseline traces before implementation so exact preservation can be checked.

## Proposed implementation checks

These checks and policy details are recommendations, not additional interview decisions. Define timing, force sizes, budget reserves and map geometry rules during implementation review.

- Easy: identical orders and outcomes for unchanged map/strategy/seed/settings before and after difficulty wiring.
- Medium aggression: a paid-in-game force reaches and attacks the main economic hub, using faction knowledge; ordering a raid alone does not pass.
- Medium economy: complete an additional mine behind a held outpost and deliver its resources; exercise the better-equipment production chain.
- Medium defence: complete and occupy new works at a held outpost.
- Hard aggression: reconnaissance informs an attack with ground and air support participating in the same operation; define a bounded fallback if air support cannot become ready.
- Hard economy: troops secure a contested deposit, a mine completes and delivers resources, and an export completes for income. Reserve military production inputs before selling surplus.
- Hard defence: complete and occupy a forward trench stage before extending the next stage; stop expansion when the position is unsafe or cannot be occupied.

Use the normal world entry point for focused acceptance. Integrate rules, world orders/input/rendering as needed, workbook values where applicable, recordings and development-only save/load state together. Bump the save version if state changes; do not migrate old saves.

Difficulty is intended to change commander behavior with the same starting resources, prices, combat rules and fog of war. Record difficulty independently of strategy, map and seed. Validate the expected strength ordering with free scripted comparisons before relying on the tiers in model experiments; capability additions alone do not prove Hard is stronger.

## Next action

User authorized implementing and running free comparisons concurrently with their paid tests. User further specified that trench construction must be wired for all commanders, including model providers. This changes shared capabilities; it does not require Easy to start choosing trench construction.

The user subsequently requested all five attack-lifecycle recommendations. They and a local-defender correction are implemented in [the latest isolated revision](../outputs/commander-lifecycle-defence-20261130/README.md), save 106. Five focused suites, exact Easy parity, normal-world capture/counterattack and four matched games pass execution checks. Infantry regroup waits are bounded and both armor sides launch, but Hard records two losses/two timeouts, with both Red fixtures regressing. No enemy-outpost capture. Keep isolated; next inspect Red defensive allocation and attack preparation before integration. See the current handoff for evidence and limits.
