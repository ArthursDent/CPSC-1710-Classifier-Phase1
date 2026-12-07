# Drone research: agreed rules (user, 2026-12-06)

Answers to the open points in [version-2-technology-tree.md](version-2-technology-tree.md). Implemented and playable (save v130): rules in `campaign/drone_tech.gd`, art from [tech-tree-art.md](tech-tree-art.md) #10-15. Workbook Global Settings rows 112-121 hold the research costs; effect numbers are constants in `drone_tech.gd`.

Research points by tier are 60 / 90 / 120 / 180, with the infantry combat-score gates (0 / 500 / 1500 / 3000). New "Drones" tab in the research panel; costs go in the balance workbook.

| Tier | Node (needs) | Rule |
| --- | --- | --- |
| 1 | Yo-Yo Ops | When a searching ISR drone is nearly out of flight time, another stopped drone unit in range launches one to take over the same area. |
| 2 | Eyes Everywhere (Yo-Yo) | Every drone unit can keep two ISR drones up. Each uses one from stock. |
| 2 | GPS-Hardened (Yo-Yo) | Each EW Vehicle shot at the drone has a 25% chance to do nothing. Infantry Jammer unchanged; no 5-second jam. |
| 3 | Mobile Ground Control (Eyes) | Drone units move at 50% speed with drones up. They still stop to launch. |
| 3 | Improved Thermals (Eyes) | ISR drones see infantry in woodland within 50% of their normal sight. |
| 3 | Radio Relay (GPS) | Attack drone within 150 map units of a friendly ISR drone gets +50% range. Lose the relay beyond normal range and it flies home. |
| 3 | Thermobaric (GPS) | Small attack drones only: +50% damage against troops in trenches and bunkers, and the works where drones can hit them. |
| 4 | Airborne Jammer (Relay) | Medium and large ISR drop a jammer drone: hovers 30 s, shoots down enemy small drones like an EW Vehicle. One per flight, uses one small ISR from stock. |
| 4 | Fiber-FPV (Relay) | Separate small attack launch button: immune to EW Vehicle and Jammer, 25% shorter range, same stock cost. Anti-air fire still hits it. |
| 4 | Marsupial (Thermobaric) | Large ISR drops two attack drones at once, if two small attack drones are in stock. One drop per carrier flight. |

Choices made while building, for playtest review:

- The dropped jammer uses the EW Vehicle's range and does not need to see its target.
- Marsupial attack drones measure range from where they were released.
- Bradley/Abrams scout formations get none of Eyes Everywhere, Ground Control or Yo-Yo relief.
- Drones cannot damage trench or bunker structures today, so Thermobaric only affects the troops inside.
- Scripted commanders do not choose research or use the new drops.
