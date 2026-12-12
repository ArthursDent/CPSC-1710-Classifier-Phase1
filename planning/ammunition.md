# Ammunition System Design

Agreed design specification and implementation record (2026-12-12, save **v150**). Keeps `Advanced Munitions` separate for specialist/high-tech ordnance (grenades, Javelin, Stinger, AA batteries, UAVs). Remaining: human balance playtest and dedicated 3D building models for Basic Munitions Facility and Ammo Cache (procedural architectural boxes and 40px icons are live).

## 1. Core Resource Model

Basic ammunition is split into three separate stockpiles:

- **Bullets** (`ammo_bullets`): Small arms, machine guns, and aircraft cannons.
- **Shells** (`ammo_shells`): Mortars and artillery pieces.
- **Rockets** (`ammo_rockets`): Anti-armor weapons, armored vehicles, and missile launchers.

Units track **individual rounds** in combat (matching `campaign/combat.gd`, which resolves discrete projectiles per living member per volley). Dual-weapon units track **two separate ammo pools** (one per weapon); if one weapon runs dry, only that weapon holds fire while the other can keep firing.

### Logistics Batching (Provisional)

While units track individual rounds, factories, Cargo Trucks, railcars, and Embassy imports can move ammunition in fixed-size crates so hauling and trade stay readable (exact crate sizes to be tuned during balance):

| Type | Provisional Crate Size |
| --- | --- |
| Bullets | 500 bullets / crate |
| Shells | 10 shells / crate |
| Rockets | 10 rockets / crate |

## 2. Supply Chain: Production & Import

### Basic Munitions Facility (New Building)
- **Inputs / Construction:** Built with **Gold + Personnel** only (no Steel, Chips, or Fuel prerequisites), making it an early-game facility.
- **Starting Maps:** Starting map templates will eventually begin with basic ammunition production already in place (plus a starting stockpile buffer so early engagements work immediately).
- **Automatic 3-Type Output with Sliders:** Produces **Bullets, Shells, and Rockets automatically** according to per-facility allocation sliders.
  - **Default split:** **50% Bullets / 25% Shells / 25% Rockets** (adjustable by the player at any time; total = 100%).
- **Hauling Integration:** Follows `campaign/hauling.gd` — facility output is collected by Cargo Trucks into the Logistics Center / site stockpile.

### Embassy Import
- Basic ammunition (**Bullets**, **Shells**, **Rockets**) can be imported through the **Embassy** (normal one-off orders and standing orders, by truck or rail), separate from `Advanced Munitions`.

## 3. Unit Ammo Mapping & 2-Minute Baseline

Every armed unit spawns with a full ammo load sized for **2 minutes (120 s) of sustained fighting** at its effective fire rate (`effective_shots_per_second × 120` per firing member/gun; note that `forces_core.gd` scales theatre volleys by `attack_scale`, so actual capacity should match live effective volley rate).

| Unit | Primary Weapon (Ammo Type) | Secondary Weapon (Ammo Type) | Provisional 2-Min Load (per member / total) |
| --- | --- | --- | --- |
| Infantry (12) | Rifle (**Bullets**) | — | ~150 / 1,800 bullets |
| Sniper Team (3) | Sniper rifle (**Bullets**) | — | ~150 / 450 bullets |
| Engineer Infantry (6) | Rifle (**Bullets**) | — | ~150 / 900 bullets |
| Technical (4) | Machine gun (**Bullets**) | — | ~150 / 600 bullets |
| Engineer Technical (4) | Machine gun (**Bullets**) | — | ~120 / 480 bullets |
| APC (4) | Machine gun (**Bullets**) | — | ~150 / 600 bullets |
| Anti-Armor Technical (4) | Anti-armor (**Rockets**) | — | ~120 / 480 rockets |
| BMP-2 (4) | Armored weapon (**Rockets**) | — | ~120 / 480 rockets |
| Bradley (4) | Rocket (**Rockets**) | — | ~120 / 480 rockets |
| Abrams Tank (4) | Main weapon (**Rockets**) | Machine gun (**Bullets**) | ~120 / 480 rockets + ~120 / 480 bullets |
| 60 mm Mortar (3) | 60 mm mortar (**Shells**) | — | 20 salvos |
| 81 mm Mortar (6) | 81 mm mortar (**Shells**) | — | 15 salvos |
| 120 mm Mortar (6) | 120 mm mortar (**Shells**) | — | 10 salvos |
| 105 mm Artillery (4) | 105 mm cannon (**Shells**) | Smoke (existing rule) | 18 / 72 shells |
| 155 mm Artillery (4) | 155 mm cannon (**Shells**) | Smoke (existing rule) | 24 / 96 shells |
| S-300 (4) | SAM (**Rockets**) | — | 30 / 120 rockets *(confirm vs. Advanced Munitions)* |
| Apache (1) | Chain gun (**Bullets**) | Hellfire (**Rockets**) | ~150 bullets + 8 Hellfires *(existing)* |
| F/A-18 (1) | Cannon (**Bullets**) | Bombs *(existing)* | ~480 bullets + 2 (+2) bombs *(existing)* |

*Unarmed units (Commander, Bulldozer, Breacher, Cargo Truck, Miner, EW Vehicle, Mobile Radar, Chinook, Little Bird, C-130) carry no combat ammo. Drone Infantry and UAS teams continue using drone stocks.*

## 4. Reloading Rules

- **Valid Reload Points:**
  1. The unit's **original recruiting facility type** (e.g., Barracks for infantry/mortars, Vehicle Factory for vehicles, Artillery Facility for artillery, Helo/Air Factory or Airstrip for aircraft).
  2. Any friendly **Logistics Center**.
  3. Any friendly **Ammo Cache** containing the needed ammo type(s).
- **Automatic Reload:** Units automatically begin reloading when **stopped** within depot/cache reach (existing **100 map-unit** reach for ground depots/caches; aircraft keep landed pad/airstrip rearm).
- **Reload Duration:** Short reload timer (provisional **5–10 s** for a full refill, or proportional to missing rounds) so units must pause briefly rather than kite-reloading mid-fight.
- **Stockpile Draw Order:** Draws from the **local building/cache store first**, then falls back to the **faction total** at base depots (recruiting facilities / Logistics Centers). Field Ammo Caches only supply what is physically stored inside them.

## 5. Field Ammo Caches

- **Construction:** **Any ground unit** can construct an Ammo Cache on passable ground.
  - **Cost:** **25 Gold**
  - **Build time:** **30 seconds** (unit must remain stationary while building).
- **Stocking (Starts Empty):** A newly built Ammo Cache holds `0` ammunition. It can be stocked in two ways:
  1. **Cargo Trucks:** Automatically haul Bullets, Shells, and Rockets from a Logistics Center using the existing `haul_priority` (`Off / Low / Normal / High`) system in `campaign/hauling.gd`.
  2. **Field Deposit by Nearby Units:** Any nearby friendly unit (within cache reach) can transfer/place some or all of its own carried ammo into the cache after construction (allowing forward units to pool or leave spare ammo for others).
- **Capture:** Enemy ground units can **capture** an uncontested Ammo Cache (same capture rule as outposts), taking ownership of the cache and whatever ammunition remains inside.
- **Destruction & Secondary Explosion:** Ammo Caches have low-to-moderate HP and can be destroyed by enemy fire. When destroyed, stored ammunition triggers a **secondary explosion** whose damage and blast radius scale with the amount of ammo inside (an empty cache does not explode).

## 6. Out-of-Ammo, Warnings & Auto-Resupply

- **At 0 Ammo:** The affected weapon **holds fire completely** (does not fire or deal damage).
- **Low-Ammo Warning:** Displayed on the unit's world badge/HUD when a weapon drops below a warning threshold (provisional **20%**).
- **Auto-Resupply:** Units support an **auto-resupply** behavior (toggleable per unit/selection, default state to be confirmed) that sends a depleted unit to the nearest staffed recruiting facility, Logistics Center, or stocked Ammo Cache to reload, then optionally returns it to its previous position.

## 7. Tech Tree Interaction: Vehicle Ammunition Cache

- The existing draft node **Vehicle Ammunition Cache** in [version-2-technology-tree.md](version-2-technology-tree.md#L82) remains **separate** from field Ammo Caches.
- **Role:** Allows eligible vehicles to **carry a spare reload onboard** (1 extra full ammo load that reloads in the field after a brief pause, then refills alongside the main load at a depot/cache).

## 8. Implemented Defaults & Verification (2026-12-12)

- **Basic Munitions Facility:** 150 Gold, 30 s build, 600 HP, 24×10×18 m, normal staffing; 100% rates: 3,600 Bullets/min, 120 Shells/min, 240 Rockets/min (default 50/25/25 yields 1,800 Bullets/min, 30 Shells/min, 60 Rockets/min).
- **Starting Stockpiles:** 9,000 Bullets, 300 Shells, 1,200 Rockets seeded on new world, two-site/Fronts, and commander `Match` starts.
- **Embassy Basic Ammo Supplier:** 50 Gold meeting fee; Bullets 0.05g/round (groups of 100), Shells 1.0g/round (groups of 10), Rockets 0.5g/round (groups of 10), supporting truck, rail Export Hub, and standing orders.
- **Boxcar / Hauling & Store Caps:** Boxcar capacities 500 Bullets / 20 Shells / 20 Rockets; local depot & Ammo Cache store caps 3,600 Bullets / 150 Shells / 600 Rockets (producer held cap 2×).
- **Ammo Cache:** 25 Gold, 30 s build, 200 HP, 10×4×10 m, `anywhere: true`, `unstaffed: true` (0 civilian workers); any ground unit can build and deposit 50% carried ammo; 5 s uncontested capture within 25 map units; secondary HE explosion up to 35 m / 200 damage scaled by stored rounds.
- **Reload, Auto-Resupply & Vehicle Ammunition Cache:** 6 s depot/cache reload (`ammo_reload_seconds`), 20% low-ammo warning (`ammo_low_ratio`), default `auto_resupply = true` for ground combat units (routes to nearest stocked reload point at 0 ammo and returns; manual player orders override), and Tier 3 `vehicle_ammo_cache` research (120 RP after Active Drone Defense) granting +1 carried spare reload (3 s field reload).
- **Workbook & Save:** `Buildings` rows 82–83 and `Global Settings` rows 136–150 in `balance/RTS Buildout.xlsx`; world save bumped to **v150** (dev-only, no migration).
