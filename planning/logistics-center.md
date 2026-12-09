# Logistics Center

Requested and agreed with the user on 2026-11-26, from playthrough feedback. All three steps are built.

## Agreed

- **Logistics Center:** 350g, 30 s, a large building. The centre point for loading and unloading Cargo Trucks and rail goods. Its storage has no limit.
- **Trucks:** arrives with 2 free Cargo Trucks; builds and sells more.
- **Hauling:** automatic, with player-set priorities. Trucks collect from the Steel Mill, Chip Factory, Munitions Foundry, UAV Factory and Embassy, and supply the factories.
- **Factory stores:** a factory holds at most 10 of each material it uses and stops when it runs out.
- **Producer output:** Steel Mill, Chip Factory and Munitions Foundry hold 20 uncollected, then pause. The UAV Factory holds 10 of each UAV type, then pauses.
- **Foundry inputs** are hauled to it like any factory's.
- **Other uses** (rail track, Anti-Air Batteries, rearming, drone launches) draw from the Center's stock.
- **No Center** (not built or destroyed): factories can use only what they already hold.
- **Rail:** trains still load at Rail Stations. Center trucks ferry goods between the Center and a station, set per material.
- **Embassy:** delivery trucks drive to and from the Embassy. Cargo Trucks collect imports there and bring export goods to it.

## Assumed (change before building if wrong)

- Gold and Fuel stay instant and site-wide.
- One Center per site, placed by a Bulldozer, no prerequisite, 1,200 HP, about 50 x 40 m, placeholder art.
- Extra trucks keep today's price and time (100g + 2 Steel, 30 s). The Vehicle Factory stops making them.
- Any building whose products use materials counts as a factory, including Barracks (SA-7) and UAV Factory team upgrades.
- The enemy commander keeps today's instant stock until slice 8, so the two sides' rules differ until then.

## Agreed later the same day

- Prepared two-site starts include a finished Center. The ordinary start has none.
- Freight sizes per boxcar for UAVs: 20 small, 10 medium or 5 large.
- Cargo Trucks carry 5 boxcars for now.
- The assumptions above are accepted. The enemy commander keeps instant stock until the game is evened out.

## Build order

1. **Built:** the building, truck purchase and free trucks; Cargo Trucks load at the Center instead of the Construction Center. Factories unchanged.
2. **Built:** producer limits (except UAVs, moved to step 3), factory stores, automatic hauling and priorities.
3. **Built:** Embassy pickup and drop-off, station ferrying, UAV freight and the UAV Factory limit.

Each step finishes with world input and display, workbook values, save version and focused tests.

- Only the first Logistics Center at a site brings 2 free Cargo Trucks; a rebuilt one does not (user, 2026-11-26).

## Step 2 as built (choices made while building; change if wrong)

- Stores and producer output apply to the player's sites only. The enemy commander and spectator games keep instant stock.
- Priority is set per building: High, Normal (default), Low or Off. Within a priority, the emptier factory or fuller producer goes first, then the nearer.
- Any player order (move, stop, pickup, delivery, trip, shuttle) turns a truck's hauling off. "Haul" on the truck panel turns it back on. A truck switched on with cargo returns it to the Center first.
- Imports still arrive straight into the Center's stock (the Embassy pickup is step 3). Stock stays usable if the Center is lost; only hauling stops.
- Decommissioning a building returns its store and output to stock; a destroyed building loses them.
- The UAV Factory limit of 10 per type waits for step 3: nothing can carry UAVs until then.

## Step 2 status (2026-11-26)

- Merged into the main folder as save version 71, uncommitted. Full regression results are in [the handoff](M1.md).
- Tests of other systems set `game.auto_haul = false` to keep trucks still.

## Step 3 as built (choices made while building; change if wrong)

- The Embassy holds one pool: imports wait there for collection, and goods for unloaded export orders are brought there. Cancelled export goods are collected back.
- Fuel stays instant: fuel imports and exports go straight to and from site stock. With no Embassy standing, trade works as before.
- UAVs are cargo (20 / 10 / 5 per boxcar). Trucks and trains loading "Auto" can take them; the manual amount rows do not list them.
- Station ferrying is set per station and per good (Steel, Chips, Munitions, Fuel, Gold, all UAVs): not ferried, to station, or to Center. It has no target amount, and runs after factories and producers of the same priority.
- Factories and the Embassy of equal priority are served by need, then distance, so an export can wait behind a factory. Raise the Embassy to High to put it first.

## Export Hub (playtest item 19, 2026-11-26)

Agreed: every Embassy export is hauled to the hub by the player's idle Cargo Trucks. It counts on arrival, waits if no truck is free, and is lost if the truck is destroyed. The hub is a train station that accepts Cargo Trucks, on the ground the map marks as `export_hubs`.

As built (choices made while building; change if wrong):

- Every two-site start gets one finished Rail Station per site, track east-west. It needs no staff, cannot be decommissioned or destroyed, and earns no capture reward. Single-site maps without a marked hub keep the old delivery-truck exports.
- Goods leave from the Logistics Center's stock, so without a Center exports wait. Fuel exports are hauled too.
- "Idle" means hauling on and no job. Exports rank by the Embassy's haul priority (Off stops them) and, within it, like a half-full producer.
- Payment is per truckload on arrival. A destroyed truck loses its load. A truck given other orders keeps its goods and the amount waits again. Cancel drops only what no truck carries.
- Only automatic hauling counts as an export. Goods a train or a manually ordered truck unloads at the hub stay in its inventory like at any station.
- Delivery trucks still bring imports.

## Automatic station ferrying (user, 2026-12-09)

Station ferry buttons now default to **Auto** (setting 0). Auto brings Steel/Chips/Munitions/Fuel/Gold/UAVs to a station only for trains about to load there (their explicit manifest, less what the station holds), and returns to the Center any stock no train here needs. A train loading "everything available" keeps the station stock in place; staged train exports at the hub's linked station are protected; the Export Hub is left to the trade system. "To station" and "To Center" remain as manual overrides. Limit: delivery is just in time, so a train ordered at a station that holds nothing may load part of its manifest. `Hauling.auto_plan`, `test_logistics_step3`.
