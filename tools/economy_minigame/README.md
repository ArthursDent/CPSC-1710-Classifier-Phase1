# Economic Minigame Prototype

Standalone testing prototype on master. It is not enabled in the main game.

The provisional HUD map shows the local economic hub: rear base, Logistics Center,
resource and industry sites, roads, Export Hub, and the outbound front route.
Its geography is schematic; trade partners are selected separately in the sidebar.
NPCs use a deterministic monthly commander: prioritized reserve gaps are matched
to preferred suppliers, and sellers retain their authored reserve stock.
Blue's provisional scripted commander sells available Hub stock to the best
current buyer and only imports goods with a positive projected resale margin,
while keeping 250g in reserve. Use the Blue Commander HUD button to place its
orders, then advance the month to settle them. A headless twelve-month simulation
is covered by `test_economy_minigame`.

Run headless:

```
python tools/run_regression.py economy_minigame
```

Launch the prototype window:

```
tools/economy_minigame/Play.cmd
```

## Handoff

- Current branch: `master`; standalone testing only, copied from econ-v2-minigame.
- Prototype: local economic Hub HUD, monthly NPC reserve trading, manual trade controls,
  and Blue's deterministic profit-seeking trader.
- Verification: `python tools/run_regression.py economy_minigame` passes. The scripted
  12-month scenario grows the shared treasury from 5,000g to 49,223g (96 accepted
  orders); this includes exports of the opening Hub stock.
- Open: the local map is schematic; Hub stock is not yet connected to actual RTS
  producers/trucks; NPC-to-NPC transfers have no money or negotiation; random events
  and Namar's conditional export permissions are not simulated.
- Partial RTS integration: `EconomyModel.sync_rts_state(economy, production, forces, side)`
  snapshots live Gold, stockpiles, producer output/stores/held goods and Cargo Truck
  roster/freight. The prototype HUD calls `attach_rts_world(world)` and
  `sync_rts_world()` when attached.
- RTS dispatch: `EconomyModel.dispatch_rts_contract(contract)` routes spot and
  standing prototype contracts through real `Diplomacy` agreement, import/export,
  minimum-size and standing-order APIs. Real delivery trucks and hauling remain
  the execution authority; `cancel_rts_contract(contract)` removes standing orders
  or waiting exports.
- Monthly events: `advance_month()` rolls one seeded 25% chance event from the
  stable-branch seed, with deterministic `apply_random_event(id)` checks for fuel
  shortages, steel surges, market booms and Namar relationship shifts.
- Namar permissions: industrial exports require relationship 40; military exports
  require relationship 55. Namar trade status appears in the selected-partner HUD,
  and industrial exports to Namar improve its relationship.
- Main-game integration is disabled: no Economy HUD button or overlay is installed.
- Next action: playtest the standalone prototype and monthly settlement using Play.cmd.
