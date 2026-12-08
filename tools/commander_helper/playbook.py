"""Lightweight Playbook + Rejection-Hint RAG for the commander helper.

Retrieves at most MAX_CARDS concise, situation-specific tactical/economic/repair
hints from the current observation, legal actions, last-turn execution results,
and recent decision history. Opt-in via --playbook so the raw factual v10
interface remains untouched when disabled.
"""

import math

MAX_CARDS = 4
THREAT_RADIUS = 220.0  # map units (~900 m) around a friendly outpost or home
GARRISON_RADIUS = 140.0  # matches helper.STAGING_RADIUS


def _prefixed(prefix, value):
    return value if value.startswith(prefix) else prefix + value


def _dist(a, b):
    if not (isinstance(a, list) and isinstance(b, list) and len(a) >= 2 and len(b) >= 2):
        return float("inf")
    return math.hypot(a[0] - b[0], a[1] - b[1])


def _can_construct_kinds(observation, actions):
    kinds = set()
    econ = (observation or {}).get("own", {}).get("economy", {})
    for s in econ.get("structures", []):
        if s.get("error", "") == "":
            kinds.add(s.get("kind", ""))
    for entry in (actions or {}).get("orders", []):
        if entry.get("type") == "build_structure":
            for s in entry.get("structures", []):
                if isinstance(s, dict) and s.get("kind"):
                    kinds.add(s["kind"])
    return kinds


def _can_build_products(observation, actions):
    products = set()
    econ = (observation or {}).get("own", {}).get("economy", {})
    for c in econ.get("catalogue", []):
        if c.get("error", "") == "":
            products.add(c.get("product", ""))
    for entry in (actions or {}).get("orders", []):
        if entry.get("type") == "build_unit":
            for p in entry.get("products", []):
                if isinstance(p, dict) and p.get("product"):
                    products.add(p["product"])
    return products


def retrieve_hints(observation, actions, results=None, history=None, max_cards=MAX_CARDS):
    """Return up to max_cards (card_id, text) hints ordered by urgency."""
    candidates = []  # (priority, card_id, text) — lower priority number = more urgent
    results = results or []
    history = history or []
    observation = observation or {}
    actions = actions or {}
    side = observation.get("side", "red")
    enemy_prefix = "red_" if side == "blue" else "blue_"
    own_prefix = side + "_"

    # ------------------------------------------------------------------ 1. Rejection-repair cards
    live_unit_ids = {u.get("id") for u in observation.get("own", {}).get("units", []) if isinstance(u, dict)}
    seen_repairs = set()
    dead_unit_ids = []
    for order, res in results:
        if not isinstance(res, dict) or res.get("status") == "accepted":
            continue
        reason = (res.get("reason") or "").lower()
        otype = (order or {}).get("type", "")
        if ("no building can queue" in reason or "queue" in reason or "full" in reason) and otype == "build_unit":
            if "reject_queue_full" not in seen_repairs:
                seen_repairs.add("reject_queue_full")
                candidates.append((
                    10, "reject_queue_full",
                    "Your building queue is full (max 5 per building). Do not repeat `build_unit` into a full Barracks; "
                    "queue vehicles at `vehicle_factory` (`technical`, `anti_armor`, `breacher`), build a 2nd `barracks`/`vehicle_factory` "
                    "(up to 2 allowed) or `gold_mine`/`uav_factory`, or wait."
                ))
        elif ("rejoin" in reason or "unfinished" in reason or ((order or {}).get("rejoin") and otype == "build_structure")):
            if "reject_rejoin_id" not in seen_repairs:
                seen_repairs.add("reject_rejoin_id")
                candidates.append((
                    10, "reject_rejoin_id",
                    "`build_structure` `option` (rejoin) must be an unfinished BUILDING ID from `economy.buildings` "
                    "(with `under_construction_s > 0`), never a Bulldozer ID. Use `option: null` for a new building."
                ))
        elif otype == "suppress":
            if "reject_suppress" not in seen_repairs:
                seen_repairs.add("reject_suppress")
                candidates.append((
                    10, "reject_suppress",
                    "`suppress` failed (%s). Pick units and target together from one current `LEGAL ORDERS.suppress` entry; "
                    "if blocked by terrain or range, advance closer or use `attack_objective`." % (res.get("reason") or "rejected")
                ))
        elif otype == "flank":
            if "reject_flank" not in seen_repairs:
                seen_repairs.add("reject_flank")
                candidates.append((
                    10, "reject_flank",
                    "`flank` needs >=2 eligible ground combat units from `LEGAL ORDERS.flank.units`, a currently visible "
                    "ground `contact:<id>` from `LEGAL ORDERS.flank.targets`, and `item` (`\"left\"` or `\"right\"`)."
                ))
        elif otype in ("equip_unit", "select_research", "resupply"):
            if "reject_tech_equip" not in seen_repairs:
                seen_repairs.add("reject_tech_equip")
                candidates.append((
                    11, "reject_tech_equip",
                    "`%s` failed (%s). Select only IDs and items currently listed in `LEGAL ORDERS.%s`."
                    % (otype, res.get("reason") or "rejected", otype)
                ))
        elif "is not available" in reason and "unit" in reason:
            for uid in (order or {}).get("units") or []:
                if isinstance(uid, str) and uid not in live_unit_ids and uid not in dead_unit_ids:
                    dead_unit_ids.append(uid)
            seen_repairs.add("reject_dead_unit_id")
        elif "no units assigned" in reason:
            if "reject_no_units" not in seen_repairs:
                seen_repairs.add("reject_no_units")
                candidates.append((
                    11, "reject_no_units",
                    "Combat/move orders require a non-empty `units` array of live unit IDs from `LEGAL ORDERS` (or omit the order)."
                ))
        elif otype == "fire_mission":
            if "reject_fire_mission" not in seen_repairs:
                seen_repairs.add("reject_fire_mission")
                if "he needs a known contact" in reason:
                    text = (
                        "HE `fire_mission` requires a `contact:<id>` or `radar:<id>` target from `LEGAL ORDERS.fire_mission`; "
                        "scout a contact first, or use `item: \"smoke\"` on `outpost:`/`capture:`/`waypoint:` targets."
                    )
                elif "out of range" in reason:
                    text = (
                        "Target exceeds the battery's `fire_range`. Advance closer, stop and `lay_guns`, "
                        "or pick an in-range target."
                    )
                elif "reloading" in reason:
                    text = (
                        "Battery is reloading between salvos. Do not re-issue `fire_mission` every turn "
                        "while reloading or while an active mission is firing."
                    )
                elif any(tok in reason for tok in ("packed", "laying", "recovering")):
                    text = (
                        "Battery is not yet deployed (`gun_deployment < 1`). Stop and issue `lay_guns`, "
                        "then wait until laid before `fire_mission`."
                    )
                elif "friendly troops inside blast" in reason:
                    text = (
                        "Friendly ground units are inside the HE blast radius. Retarget, wait for friendlies "
                        "to clear, or use `ammo: \"smoke\"`."
                    )
                else:
                    text = (
                        "Check `LEGAL ORDERS` for `fire_mission`: live artillery `units`, `item` HE/smoke, "
                        "`quantity` 1-10, a laid/in-range battery, and `contact:<id>` or `radar:<id>` for HE."
                    )
                candidates.append((10, "reject_fire_mission", text))
        elif "gold" in reason or "afford" in reason or "cost" in reason:
            if "reject_gold" not in seen_repairs:
                seen_repairs.add("reject_gold")
                candidates.append((
                    12, "reject_gold",
                    "Account for the combined gold cost of all orders in one turn; do not queue more than current gold."
                ))
        elif any(tok in reason for tok in ("steel", "fuel", "material", "prerequisite", "requires")):
            if "reject_materials" not in seen_repairs:
                seen_repairs.add("reject_materials")
                candidates.append((
                    14, "reject_materials",
                    "Rejected for missing materials or prerequisite structure; check `production_limits` and `cannot_build` before queueing."
                ))
        elif any(tok in reason for tok in ("unknown", "target", "unit", "legal", "invalid")):
            if "reject_invalid_id" not in seen_repairs:
                seen_repairs.add("reject_invalid_id")
                candidates.append((
                    15, "reject_invalid_id",
                    "Use only exact unit IDs and target IDs offered in LEGAL ORDERS (expand `@G1`/`@T1` groups to actual IDs)."
                ))

    if "reject_dead_unit_id" in seen_repairs:
        sample = ", ".join(dead_unit_ids[:4]) if dead_unit_ids else "referenced unit(s)"
        candidates.append((
            11, "reject_dead_unit_id",
            "Dead/unavailable unit IDs (%s). Never copy unit IDs from `YOUR NOTES` or `YOUR RECENT NON-EMPTY DECISIONS`; "
            "select only live IDs currently listed in `OBSERVATION.units` / `LEGAL ORDERS` (expand `@G1` groups)."
            % sample
        ))

    # ------------------------------------------------------------------ 2. Defense & victory cards
    outposts = observation.get("outposts") or []
    def _bare(oid):
        return oid.split(":", 1)[1] if ":" in oid else oid
    lost_home = [op["id"] for op in outposts if _bare(op.get("id", "")).startswith(own_prefix) and op.get("owner") != side]
    owned_home = [op for op in outposts if _bare(op.get("id", "")).startswith(own_prefix) and op.get("owner") == side]
    remaining_enemy = [op["id"] for op in outposts if _bare(op.get("id", "")).startswith(enemy_prefix) and op.get("owner") != side]
    captured_enemy = [op["id"] for op in outposts if _bare(op.get("id", "")).startswith(enemy_prefix) and op.get("owner") == side]

    if lost_home:
        candidates.append((
            20, "defense_recapture_home",
            "CRITICAL: Home outpost lost (%s). Losing both home outposts loses the match immediately. "
            "Secure your remaining home outpost and mass a force to recapture %s before over-extending."
            % (", ".join(lost_home), lost_home[0])
        ))

    contacts = observation.get("contacts") or []
    units = observation.get("own", {}).get("units", [])
    home_pos = observation.get("home")
    home_threatened = bool(
        isinstance(home_pos, list) and len(home_pos) >= 2
        and any(_dist(home_pos, c.get("position")) <= THREAT_RADIUS for c in contacts if isinstance(c, dict))
    )
    if home_threatened:
        far_combat = [
            u["id"] for u in units
            if u.get("role") in ("combat", "artillery") and _dist(home_pos, u.get("position")) > 300.0
        ]
        if far_combat or not outposts:
            candidates.append((
                21, "defense_recall_home",
                "CRITICAL: Enemy contacts spotted near your home base / Construction Center. "
                "Recall forward combat units (`withdraw` to `home` or `defend_position` at `hold:home`) immediately to defend home."
            ))

    threatened = []
    for op in owned_home:
        pos = op.get("position")
        if any(_dist(pos, c.get("position")) <= THREAT_RADIUS for c in contacts if isinstance(c, dict)):
            threatened.append(op["id"])
    if threatened:
        candidates.append((
            22, "defense_reinforce_threat",
            "Enemy contacts spotted near your outpost (%s). Order nearby combat units to `defend_position` "
            "at `%s` so infantry occupy bunkers/trenches (roughly 2x defensive strength)."
            % (", ".join(threatened), _prefixed("outpost:", threatened[0]))
        ))
        quiet_surplus = []
        for op in owned_home:
            if op["id"] in threatened:
                continue
            pos = op.get("position")
            parked = sum(
                1 for u in units
                if u.get("role") in ("combat", "artillery") and _dist(pos, u.get("position")) <= GARRISON_RADIUS
            )
            if parked >= 3:
                quiet_surplus.append((parked, op["id"]))
        if quiet_surplus:
            quiet_surplus.sort(reverse=True)
            parked_n, qid = quiet_surplus[0]
            candidates.append((
                23, "defense_shift_cross_lane",
                "Shift surplus defenders (%d parked at quiet `%s`) to reinforce threatened `%s` "
                "(leave 1-2 infantry in works at `%s`)."
                % (parked_n, qid, _prefixed("outpost:", threatened[0]), qid)
            ))

    if captured_enemy and len(remaining_enemy) == 1 and not lost_home:
        candidates.append((
            25, "offense_finish_win",
            "You hold 3 outposts and need only `%s` to win. Hold your home outposts (<=2 defenders each) and mass "
            "one combined wave (6+ infantry + vehicles) to assault `%s` together rather than trickling; hold uncontested 30 s."
            % (remaining_enemy[0], _prefixed("outpost:", remaining_enemy[0]))
        ))

    # ------------------------------------------------------------------ 3. Economy & production cards
    econ = observation.get("own", {}).get("economy", {})
    if econ:
        gold = round(econ.get("gold", 0))
        buildings = econ.get("buildings", [])
        can_construct = _can_construct_kinds(observation, actions)
        can_build = _can_build_products(observation, actions)
        pop = econ.get("population") or {}
        working_age = pop.get("working_age")

        idle_bulldozers = [u["id"] for u in units if (u.get("product") or u.get("kind")) == "bulldozer" and not u.get("order")]
        unfinished = [b for b in buildings if b.get("build_remaining", 0) > 0]
        if unfinished and idle_bulldozers:
            bid = unfinished[0]["id"]
            candidates.append((
                28, "econ_rejoin_unfinished",
                "Unfinished building `%s` needs a Bulldozer to complete. Send `%s` with `build_structure` "
                "and `option: \"%s\"` (the unfinished building ID)."
                % (bid, idle_bulldozers[0], bid)
            ))

        pipes = econ.get("hard_oil", {}).get("pipes", [])
        if pipes and idle_bulldozers:
            cheapest = min(pipes, key=lambda p: float(p.get("cost", 0.0)))
            if gold >= float(cheapest.get("cost", 0.0)):
                candidates.append((
                    29, "econ_connect_pipeline",
                    "Completed Oil Well `%s` is unconnected. Send Bulldozer `%s` with `build_pipeline` "
                    "and `target: \"%s\"` (%dg) to start refining fuel."
                    % (cheapest.get("well", ""), idle_bulldozers[0], cheapest["id"], round(float(cheapest.get("cost", 0.0))))
                ))

        research = econ.get("research") or {}
        has_research_fac = bool(research.get("operational")) or any(b.get("kind") == "research_facility" for b in buildings)
        select_res_offer = next((e for e in actions.get("orders", []) if e.get("type") == "select_research"), None)
        if select_res_offer and not research.get("active"):
            candidates.append((
                29, "research_pick_project",
                "Research Facility is idle. Issue `select_research` (`item`: project ID from `LEGAL ORDERS.select_research`) "
                "so research points accumulate."
            ))
        elif not has_research_fac and idle_bulldozers:
            if "research_facility" in can_construct:
                candidates.append((
                    31, "econ_research_facility",
                    "`research_facility` is available in `LEGAL ORDERS.build_structure`. Build it with `%s` "
                    "(`item: \"research_facility\"`) to unlock squad equipment, drone tech, and unit upgrades."
                    % idle_bulldozers[0]
                ))
            elif gold >= 180 and (working_age is None or working_age >= 20) and observation.get("time", 0) >= 60:
                candidates.append((
                    33, "econ_save_research_facility",
                    "You have %dg and worker headroom. Pause one infantry queue to bank 250g and build `research_facility` "
                    "so tech and equipment unlock." % gold
                ))

        free_gold = [d for d in econ.get("deposits", [])
                     if d.get("owner") in ("none", "neutral", "", None) and "gold" in d.get("id", "").lower()]
        gold_mine_building = any(b.get("kind") == "gold_mine" and b.get("build_remaining", 0) > 0 for b in buildings)
        if free_gold and "gold_mine" in can_construct and not gold_mine_building and idle_bulldozers:
            candidates.append((
                30, "econ_gold_mine",
                "Free gold deposit available (`%s`) and `gold_mine` is affordable. Building a `gold_mine` "
                "(includes a free Miner + passive gold) scales income faster than an early iron mine."
                % _prefixed("deposit:", free_gold[0]["id"])
            ))

        barracks = [b for b in buildings if b.get("kind") == "barracks" and b.get("build_remaining", 0) <= 0]
        veh_factories = [b for b in buildings if b.get("kind") == "vehicle_factory" and b.get("build_remaining", 0) <= 0]
        second_prod_kind = None
        if gold >= 600 and idle_bulldozers and (working_age is None or working_age >= 40):
            if len(barracks) == 1 and all(len(b.get("queue", [])) >= 3 for b in barracks) and "barracks" in can_construct:
                second_prod_kind = "barracks"
            elif len(veh_factories) == 1 and all(len(b.get("queue", [])) >= 3 for b in veh_factories) and "vehicle_factory" in can_construct:
                second_prod_kind = "vehicle_factory"
        if second_prod_kind:
            candidates.append((
                31, "econ_second_producer",
                "You have %dg and a full `%s` queue with worker headroom. Build a 2nd `%s` with `%s` "
                "(up to 2 allowed) to double production throughput."
                % (gold, second_prod_kind, second_prod_kind, idle_bulldozers[0])
            ))

        full_or_busy_barracks = barracks and all(len(b.get("queue", [])) >= 2 for b in barracks)
        idle_veh = veh_factories and any(len(b.get("queue", [])) == 0 for b in veh_factories)
        if gold >= 400 and full_or_busy_barracks and idle_veh and "technical" in can_build:
            candidates.append((
                32, "econ_use_vehicle_factory",
                "You have %dg and a busy Barracks while `vehicle_factory` is idle. Queue vehicles from `LEGAL ORDERS.build_unit` "
                "(e.g. `technical` or `anti_armor`) in parallel with infantry so gold converts into combat power faster."
                % gold
            ))
        elif gold >= 200 and barracks and any(len(b.get("queue", [])) == 0 for b in barracks) and "infantry" in can_build:
            candidates.append((
                35, "econ_spend_gold",
                "You have %dg and an idle Barracks queue. Keep queueing `infantry` (or a `miner` if under 2 Miners) "
                "so gold converts continuously into forces."
                % gold
            ))

        worker_blocked = any(
            "worker" in str(s.get("error", "")).lower()
            for s in econ.get("structures", [])
        )
        if working_age is not None and gold >= 250 and (worker_blocked or working_age < 20):
            candidates.append((
                34, "econ_worker_headroom",
                "Low `working_age` population (%d). Avoid draining workers to 0 with continuous unit recruiting; "
                "reserve >=20 `working_age` workers (or use `subsidize_birthrate`) so planned buildings can start."
                % working_age
            ))

    # ------------------------------------------------------------------ 4. Force concentration, garrison cap, recon & tempo
    safe_overgarrison = []
    for op in owned_home:
        if op["id"] in threatened:
            continue
        pos = op.get("position")
        parked = sum(
            1 for u in units
            if u.get("role") in ("combat", "artillery") and _dist(pos, u.get("position")) <= GARRISON_RADIUS
        )
        if parked >= 4:
            safe_overgarrison.append((parked, op["id"]))
    if safe_overgarrison:
        safe_overgarrison.sort(reverse=True)
        parked_n, oid = safe_overgarrison[0]
        candidates.append((
            36, "defense_cap_garrison",
            "You have %d combat units parked at quiet home outpost `%s`. Once fortified with a bunker/trench, "
            "1-2 defenders suffice to hold a quiet outpost; release the surplus to a concentrated attack wave."
            % (parked_n, oid)
        ))

    idle_air = [
        u for u in units
        if (u.get("product") or u.get("kind")) in ("apache", "f18", "chinook") and not u.get("order")
    ]
    if idle_air and (contacts or remaining_enemy or not outposts):
        sample_air = ", ".join(u["id"] for u in idle_air[:3])
        candidates.append((
            37, "combat_use_air_assets",
            "Idle air/lift asset(s) available (%s). Commit Apache/F-18 to strike enemy contacts or objectives, "
            "or `board` infantry onto a Chinook and `unload` on a quiet flank coordinated with a ground wave."
            % sample_air
        ))

    guns = [u for u in units if u.get("role") == "artillery"]
    if guns and (contacts or remaining_enemy or not outposts):
        gun_range = round(float(guns[0].get("fire_range", 200.0)))
        standoff = round(gun_range * 0.8)
        candidates.append((
            38, "combat_artillery_standoff",
            "Keep artillery (~%d units standoff) screened behind your main combat force; "
            "use infantry, radar or an ISR drone to spot, lay guns for preparatory `fire_mission` salvos, and never send guns into close assault."
            % standoff
        ))

    radar_fire = observation.get("radar_fire") or []
    if radar_fire:
        radar_ids = {r.get("id") for r in radar_fire if isinstance(r, dict)}
        cb_offer = next((e for e in actions.get("orders", [])
                         if e.get("type") in ("fire_mission", "suppress") and any(t in radar_ids for t in e.get("targets", []))), None)
        if cb_offer:
            candidates.append((
                26, "combat_radar_counterbattery",
                "Radar detected enemy artillery/mortar fire (`%s`). Counter-battery immediately with `%s` before the marker expires."
                % (next(t for t in cb_offer["targets"] if t in radar_ids), cb_offer["type"])
            ))

    resupply_offer = next((e for e in actions.get("orders", []) if e.get("type") == "resupply"), None)
    sniper_offer = next((e for e in actions.get("orders", []) if e.get("type") == "attach_sniper"), None)
    if resupply_offer:
        candidates.append((
            34, "combat_resupply_squads",
            "Squad(s) %s are out of consumable munitions near a depot; issue `resupply` to refill grenades/missiles."
            % ", ".join(resupply_offer["units"][:3])
        ))
    elif sniper_offer:
        candidates.append((
            35, "combat_attach_sniper",
            "Free sniper team(s) %s can join a nearby infantry squad via `attach_sniper`."
            % ", ".join(sniper_offer["units"][:3])
        ))

    if not lost_home:
        build_work_entries = [e for e in actions.get("orders", []) if e.get("type") == "build_work"]
        idle_work_builders = [
            u["id"] for u in units
            if u.get("role") in ("engineer", "builder") and not u.get("order")
        ]
        if build_work_entries and idle_work_builders:
            bw_sites = build_work_entries[0].get("sites") or []
            bw_units = set(build_work_entries[0].get("units") or [])
            chosen_builder = next((uid for uid in idle_work_builders if uid in bw_units), None)
            if chosen_builder and bw_sites:
                for site in bw_sites:
                    works = site.get("works") or []
                    preferred = "trench" if "trench" in works else ("bunker" if "bunker" in works else "")
                    if not preferred:
                        continue
                    cost_item = next((c for c in (site.get("cost") or []) if c.get("work") == preferred), None)
                    cost_g = float(cost_item.get("gold", 0.0)) if isinstance(cost_item, dict) else 0.0
                    if econ and round(econ.get("gold", 0)) >= cost_g:
                        candidates.append((
                            39, "defense_fortify_outpost",
                            "Open defensive site `%s` can build a `%s` (%dg) with `%s`. Fortifying outposts gives "
                            "infantry ~2x defensive strength before committing to technology."
                            % (site.get("site", ""), preferred, round(cost_g), chosen_builder)
                        ))
                        break

    idle_combat = sum(1 for u in units if u.get("role") in ("combat", "artillery") and not u.get("order") and not u.get("moving"))
    if idle_combat >= 5:
        candidates.append((
            40, "combat_mass_push",
            "You have %d idle combat units. Group them into one concentrated wave rather than trickling 1-2 units "
            "into dug-in works (defenders in bunkers/trenches have ~2x strength; mass 4+ infantry or flank an undefended outpost)."
            % idle_combat
        ))

    drone_ops = [
        u for u in units
        if "drone" in str(u.get("product") or u.get("kind") or "").lower()
        or "uav" in str(u.get("product") or u.get("kind") or "").lower()
    ]
    if drone_ops and not lost_home and observation.get("time", 0) >= 60:
        candidates.append((
            41, "combat_woods_route",
            "Route drone operators and flanking infantry with `route: \"woods\"` to use woodland concealment "
            "when moving into launch or assault range."
        ))

    reports = observation.get("reports") or []
    recent_reports = sum(1 for r in reports if isinstance(r, dict) and r.get("age", 9999) <= 60)
    has_scout_order = any(e.get("type") == "scout_area" for e in actions.get("orders", []))
    if observation.get("time", 0) >= 40 and not contacts and recent_reports == 0 and has_scout_order:
        candidates.append((
            42, "recon_blind_map",
            "No recent enemy intel. Send 1 fast unit with `scout_area` toward an enemy outpost or waypoint to "
            "measure defender strength before committing your main wave."
        ))

    if len(history) >= 3:
        recent_moves = [
            sum(1 for o in h.get("orders", []) if o.get("type") in ("attack_objective", "defend_position", "hold", "scout_area"))
            for h in history[-3:]
        ]
        if all(m >= 3 for m in recent_moves):
            candidates.append((
                45, "tempo_avoid_overmicro",
                "You issued movement orders on 3 consecutive turns. Avoid re-ordering units already advancing on their "
                "target (new orders interrupt momentum); let waves arrive and use `[]` wait turns when orders are on track."
            ))

    candidates.sort(key=lambda item: (item[0], item[1]))
    return [(cid, text) for _, cid, text in candidates[:max_cards]]


def format_hints(hints):
    if not hints:
        return ""
    lines = ["TACTICAL HINTS (retrieved for current state):"]
    for cid, text in hints:
        lines.append("- [%s] %s" % (cid, text))
    return "\n".join(lines)
