"""Turn recorded commander matches (data/matches/<id>/decisions.jsonl) into classifier inputs.

Outputs (default outputs/classifier-data/):
  decisions.csv  one row per eligible decision: identifiers, label, group, then numeric features
  windows.csv    fixed-length windows of consecutive decisions from one commander in one run (mean features)
  runs.csv       one row per commander-run: label, group, decision counts, exclusions
  features.md    what every feature column means, and what was deliberately left out

Label = the commanding model (provider.model) for external commanders, or "scripted:<personality>" for the
scripted commander. Group = the match folder, or for matched experiments (manifest "condition") the condition and seed, so every
model/side run of one matched set shares it; a train/test split by group never puts related runs on both sides.

Leakage controls (planning/school-project.md): no model/provider fields, cost, latency, token counts,
annotations or other free text, unit/building/order ids, faction/side or absolute map coordinates. Positions
only enter as side-neutral ratios (distance from own home / distance between the two bases).
Eligibility: API failures and budget sentinels (provider.error set) are dropped and counted; genuine empty
order lists from a working model are kept as behaviour.

Standard library only:  py tools/classifier_data/build_dataset.py [--window 6] [--stride 3] [--out DIR]
"""
import argparse, csv, json, math, os
from collections import Counter

ROOT = os.path.join(os.path.dirname(__file__), "..", "..")
ORDER_TYPES = ["scout_area", "attack_objective", "defend_position", "withdraw", "hold", "build_unit", "build_work",
               "trade", "launch_uav", "return_to_base", "land", "board", "unload", "build_structure",
               "set_economy", "allocate_uav", "upgrade_uav_factory", "subsidize_birthrate", "lay_guns", "recover_guns", "fire_mission", "breach", "build_pipeline",
               "upgrade_vehicle_factory", "paradrop", "flank", "select_research", "equip_unit", "attach_sniper", "suppress", "resupply", "drone_drop"]
TARGETS = ["enemy_base", "home", "contact", "site", "launch_line", "expansion", "point"]
UAV_ROLES = ["isr", "attack"]
UAV_SIZES = ["small", "medium", "large"]
UAV_CAPACITY = {"small": 10.0, "medium": 3.0, "large": 1.0}  # default UAVs per minute per role pool (observation overrides)
# Product groups instead of product names keep the feature list short and stable across game versions.
PRODUCT_GROUPS = {
    "infantry": "infantry", "engineer": "engineer", "drone_infantry": "drone", "uas_team_medium": "drone", "uas_team_large": "drone",
    "technical": "light_vehicle", "anti_armor": "light_vehicle", "engineer_technical": "engineer", "ew_vehicle": "light_vehicle",
    "bmp2": "armor", "bradley": "armor", "abrams": "armor", "apc": "armor", "s300": "air_defense",
    "artillery_105": "artillery", "artillery_155": "artillery", "miner": "economy", "bulldozer": "economy",
    "chinook": "aircraft", "apache": "aircraft", "f18": "aircraft",
}
GROUPS = sorted(set(PRODUCT_GROUPS.values()))
ROLES = ["combat", "miner", "engineer", "builder", "artillery", "support", "truck"]
EVENT_KINDS = ["first_contact", "unit_lost", "building_lost", "unit_built", "trade", "order_completed", "order_interrupted",
               "order_accepted", "order_rejected", "order_auto_withdraw", "expansion_open", "expansion_captured", "expansion_lost", "raid_launched"]


def dist(a, b):
    return math.hypot(a[0] - b[0], a[1] - b[1])


def coordinate_target(target):
    if not isinstance(target, str) or not target.startswith("point:"):
        return None
    try:
        point = [float(v) for v in target[6:].split(",")]
    except ValueError:
        return None
    return point if len(point) == 2 and all(math.isfinite(v) for v in point) else None


def features(record):
    obs, ctx, dec = record["observation"], record["context"], record["decision"]
    home = obs["home"]
    enemy = obs["objectives"][0]["position"] if obs.get("objectives") else home
    span = max(dist(home, enemy), 1.0)
    own = obs["own"]
    units = [u for u in own["units"] if u.get("role") != "truck"]
    f = {"time_min": ctx.get("time", obs.get("time", 0.0)) / 60.0, "trigger_event": 1.0 if ctx.get("trigger") == "event" else 0.0}
    events = Counter(e.get("kind", e.get("type", "")) for e in ctx.get("events", []))
    for kind in EVENT_KINDS:
        f["event_" + kind] = float(events.get(kind, 0))
    # State the commander saw.
    roles = Counter(u.get("role", "") for u in units)
    for role in ROLES:
        f["own_" + role] = float(roles.get(role, 0))
    groups = Counter(PRODUCT_GROUPS.get(u.get("product", ""), "other") for u in units)
    for g in GROUPS:
        f["own_group_" + g] = float(groups.get(g, 0))
    hp = sum(u.get("hp", 0.0) for u in units)
    max_hp = sum(u.get("max_hp", 0.0) for u in units)
    f["own_units"] = float(len(units))
    f["own_hp_total"] = hp
    f["own_hp_fraction"] = hp / max_hp if max_hp else 0.0
    f["own_moving_share"] = sum(1 for u in units if u.get("moving")) / len(units) if units else 0.0
    f["own_idle_share"] = sum(1 for u in units if not u.get("order")) / len(units) if units else 0.0
    f["own_suppressed_share"] = sum(1 for u in units if u.get("suppression", 0.0) > 0.0) / len(units) if units else 0.0
    combat = [u for u in units if u.get("role") in ("combat", "artillery")]
    advance = [dist(u["position"], home) / span for u in combat]
    f["combat_advance_mean"] = sum(advance) / len(advance) if advance else 0.0
    f["combat_advance_max"] = max(advance) if advance else 0.0
    economy = own.get("economy") or {}
    f["gold"] = float(economy.get("gold", 0.0))
    stock = economy.get("stockpiles", {})
    f["steel"] = float(stock.get("steel", 0))
    f["fuel"] = float(stock.get("fuel", 0))
    f["uav_stock"] = float(sum(v for k, v in stock.items() if k.startswith("uas_")))
    buildings = economy.get("buildings", [])
    f["buildings"] = float(len(buildings))
    f["queued_units"] = float(sum(len(b.get("queue", [])) for b in buildings))
    f["buildable_products"] = float(sum(1 for c in economy.get("catalogue", []) if c.get("error", "x") == ""))
    sites = own.get("sites", [])
    f["sites_built"] = float(sum(1 for s in sites if s.get("state") == "built"))
    reports = obs.get("reports", [])
    f["contacts_visible"] = float(len(obs.get("contacts", [])))
    f["reports_known"] = float(len(reports))
    f["reports_buildings"] = float(sum(1 for r in reports if r.get("type") != "unit"))
    near = [dist(r["position"], home) / span for r in reports if r.get("type") == "unit"]
    f["nearest_threat_to_home"] = min(near) if near else 1.5
    f["report_age_mean"] = sum(r.get("age", 0.0) for r in reports) / len(reports) if reports else 0.0
    # Fresh enemy units close to home (a raid the commander has seen) and how much it has looked.
    f["threats_near_home"] = float(sum(1 for r in reports if r.get("type") == "unit" and r.get("age", 99) <= 15
                                       and dist(r["position"], home) / span < 0.35))
    # Economy policy state: the population split and UAV manufacturing.
    population = economy.get("population") or {}
    f["economy_share_pct"] = 100.0 * population.get("economy_share", 0.0)
    f["recruitable_population"] = float(population.get("war", 0))
    factories = economy.get("uav_factories", [])
    factory = next((x for x in factories if x.get("operational", True)), factories[0] if factories else None)
    capacity = dict(UAV_CAPACITY, **{k: float(v) for k, v in (factory or {}).get("capacity", {}).items()})
    f["uav_factory_level"] = float(factory["level"]) if factory else 0.0
    current = {}
    for role in UAV_ROLES:
        allocation = (factory or {}).get("allocation", {}).get(role, {})
        for size in UAV_SIZES:
            current[(role, size)] = float(allocation.get(size, 0)) / capacity[size]
            f["uav_%s_%s_share" % (role, size)] = current[(role, size)]
    # Expansion sites, as this side knows them.
    sites = obs.get("expansions", [])
    f["expansions_open"] = float(sum(1 for x in sites if x.get("open")))
    f["expansions_owned"] = float(sum(1 for x in sites if x.get("owner") == "you"))
    f["expansions_enemy_known"] = float(sum(1 for x in sites if x.get("owner") == "enemy"))
    ages = [x.get("owner_seen_ago", 0.0) for x in sites if x.get("open") and x.get("owner") != "you"]
    f["expansion_info_age_mean"] = sum(ages) / len(ages) if ages else 0.0
    # How many choices the commander had (Orders.option_count; absent in recordings made before it existed).
    options = record.get("options") or {}
    f["options_total"] = float(options.get("total", 0))
    f["options_non_move"] = float(options.get("non_move", 0))
    f["options_log"] = math.log1p(f["options_total"])
    # The decision itself.
    orders = dec.get("orders", [])
    types = Counter(o.get("type", "") for o in orders)
    f["orders"] = float(len(orders))
    f["no_orders"] = 1.0 if not orders else 0.0
    for t in ORDER_TYPES:
        f["order_" + t] = float(types.get(t, 0))
    for ammo in ("HE", "smoke"):
        missions = [o for o in orders if o.get("type") == "fire_mission" and o.get("ammo") == ammo]
        f["mission_" + ammo + "_count"] = float(len(missions))
        f["mission_" + ammo + "_salvos"] = float(sum(o.get("quantity", 1) for o in missions))
    targets = Counter()
    ordered_units = set()
    for o in orders:
        target = str(o.get("target", ""))
        targets[next((t for t in TARGETS if target.startswith(t)), "none" if not target else "other")] += 1
        ordered_units.update(o.get("units", []))
    for t in TARGETS:
        f["target_" + t] = float(targets.get(t, 0))
    points = [p for o in orders if (p := coordinate_target(o.get("target"))) is not None]
    f["target_point_distance_home_mean"] = sum(dist(p, home) / span for p in points) / len(points) if points else 0.0
    f["units_ordered_share"] = len(ordered_units) / len(units) if units else 0.0
    builds = Counter(PRODUCT_GROUPS.get(o.get("product", ""), "other") for o in orders if o.get("type") == "build_unit")
    for g in GROUPS:
        f["build_" + g] = float(builds.get(g, 0))
    # Order parameters, so different allocations do not look identical (CODEX note, 2026-11-19).
    shares = [float(o["share"]) for o in orders if o.get("type") == "set_economy" and isinstance(o.get("share"), (int, float))]
    f["set_share_pct"] = shares[-1] if shares else 0.0
    f["set_share_change"] = shares[-1] - f["economy_share_pct"] if shares else 0.0
    for role in UAV_ROLES:
        chosen = [o for o in orders if o.get("type") == "allocate_uav" and o.get("role") == role and isinstance(o.get("allocation"), dict)]
        change = 0.0
        for size in UAV_SIZES:
            value = float(chosen[-1]["allocation"].get(size, 0) or 0) / capacity[size] if chosen else 0.0
            f["alloc_%s_%s_share" % (role, size)] = value
            if chosen:
                change += abs(value - current[(role, size)])
        f["alloc_%s_change" % role] = change
    f["launch_isr"] = float(sum(1 for o in orders if o.get("type") == "launch_uav" and o.get("role") == "isr"))
    f["launch_fpv"] = float(sum(1 for o in orders if o.get("type") == "launch_uav" and o.get("role") == "fpv"))
    f["orders_per_option"] = len(orders) / f["options_total"] if f["options_total"] else 0.0
    f.update(combat_features(obs, orders, units, home, span))
    status = Counter(e.get("status", "") for e in dec.get("executions", []))
    f["executions_rejected"] = float(status.get("rejected", 0))
    f["rejected_share"] = status.get("rejected", 0) / len(orders) if orders else 0.0
    return f


MOVE_TYPES = ("scout_area", "attack_objective", "defend_position", "withdraw", "hold")
PRIORITIES = ["nearest", "weakest", "armor", "infantry", "buildings", "artillery"]
ARMOR_KINDS = ("bmp2", "bradley", "abrams", "apc", "armored_car", "tank", "ifv")


def combat_features(obs, orders, units, home, span):
    """Battlefield choices: what was committed, against what, how, and when it pulls back."""
    f = {}
    by_id = {u["id"]: u for u in units}
    combat = [u for u in units if u.get("role") in ("combat", "artillery")]
    reports = {r["id"]: r for r in obs.get("reports", [])}
    visible = set(obs.get("contacts", []))
    moves = [o for o in orders if o.get("type") in MOVE_TYPES]
    # Commitment and concentration.
    attackers = {uid for o in orders if o.get("type") == "attack_objective" for uid in o.get("units") or [] if uid in by_id}
    pool = {u["id"] for u in combat} | attackers  # Old recordings may lack roles: never exceed 1.
    f["attack_hp_committed_share"] = sum(by_id[u].get("hp", 0.0) for u in attackers) / (sum(by_id[u].get("hp", 0.0) for u in pool) or 1.0)
    f["move_groups"] = float(len({(o.get("type"), str(o.get("target"))) for o in moves}))
    f["units_per_move_order"] = (sum(len(o.get("units") or []) for o in moves) / len(moves)) if moves else 0.0
    # Composition of what is sent forward (attack and scout orders).
    forward = [by_id[uid] for o in orders if o.get("type") in ("attack_objective", "scout_area") for uid in o.get("units") or [] if uid in by_id]
    groups = Counter(PRODUCT_GROUPS.get(u.get("product", ""), "other") for u in forward)
    for g in GROUPS:
        f["sent_" + g + "_share"] = groups.get(g, 0) / len(forward) if forward else 0.0
    # Target selection among dated reports.
    picked = [reports[str(o.get("target"))[8:]] for o in moves if str(o.get("target", "")).startswith("contact:")
              and str(o.get("target"))[8:] in reports]
    centre = home
    if combat:
        centre = [sum(u["position"][0] for u in combat) / len(combat), sum(u["position"][1] for u in combat) / len(combat)]
    unit_reports = [r for r in reports.values()]
    nearest_id = min(unit_reports, key=lambda r: dist(r["position"], centre))["id"] if unit_reports else None
    f["contact_targets"] = float(len(picked))
    f["contact_target_building_share"] = sum(1 for r in picked if r.get("type") != "unit") / len(picked) if picked else 0.0
    f["contact_target_armor_share"] = sum(1 for r in picked if any(k in str(r.get("kind", "")) for k in ARMOR_KINDS)) / len(picked) if picked else 0.0
    f["contact_target_age_mean"] = sum(r.get("age", 0.0) for r in picked) / len(picked) if picked else 0.0
    f["contact_target_hp_mean"] = sum(r.get("hp_fraction", 1.0) for r in picked) / len(picked) if picked else 0.0
    f["contact_target_depth_mean"] = sum(dist(r["position"], home) / span for r in picked) / len(picked) if picked else 0.0
    f["contact_target_visible_share"] = sum(1 for r in picked if r["id"] in visible) / len(picked) if picked else 0.0
    f["contact_target_nearest_share"] = sum(1 for r in picked if r["id"] == nearest_id) / len(picked) if picked else 0.0
    # Retreats: how hurt the withdrawn units were, and whether enemies were close.
    withdrawn = [by_id[uid] for o in orders if o.get("type") == "withdraw" for uid in o.get("units") or [] if uid in by_id]
    f["withdraw_hp_mean"] = sum(u["hp"] / max(u.get("max_hp", 1.0), 0.001) for u in withdrawn) / len(withdrawn) if withdrawn else 0.0
    fresh = [r for r in reports.values() if r.get("type") == "unit" and r.get("age", 99) <= 15]
    f["withdraw_under_fire"] = float(sum(1 for u in withdrawn if any(dist(u["position"], r["position"]) <= 0.15 * span for r in fresh)))
    # Churn: units given a new order while the previous one is still being carried out.
    ordered = [by_id[uid] for o in moves for uid in o.get("units") or [] if uid in by_id]
    f["reorder_share"] = sum(1 for u in ordered if (u.get("order") or {}).get("status") == "accepted") / len(ordered) if ordered else 0.0
    # Combat parameters (orders "route", "priority", "stance", "withdraw_at").
    for lane in ("north", "south", "woods"):
        f["route_" + lane] = float(sum(1 for o in moves if o.get("route") == lane))
    for p in PRIORITIES[1:]:
        f["priority_" + p] = float(sum(1 for o in moves if o.get("priority") == p))
    f["stance_cautious"] = float(sum(1 for o in moves if o.get("stance") == "cautious"))
    thresholds = [float(o["withdraw_at"]) for o in moves if isinstance(o.get("withdraw_at"), (int, float))]
    f["withdraw_at_set"] = float(len(thresholds))
    f["withdraw_at_mean"] = sum(thresholds) / len(thresholds) if thresholds else 0.0
    # Responses to a threat at home (used for the reaction-lag feature across decisions).
    f["defends_home"] = 1.0 if any(o.get("type") in ("defend_position", "attack_objective") and
                                   (o.get("target") == "home" or str(o.get("target", "")).startswith("contact:")) for o in orders) else 0.0
    return f


def add_reaction_lag(rows):
    """Per commander-run: consecutive decisions so far with fresh enemies near home and no defensive response."""
    waiting = 0
    for row in rows:
        if row["threats_near_home"] > 0 and not row["defends_home"]:
            waiting += 1
        elif row["defends_home"] or row["threats_near_home"] == 0:
            waiting = 0
        row["threat_unanswered_decisions"] = float(waiting)


def label_of(record, manifest_commander, side):
    provider = record.get("provider") or {}
    if provider.get("model"):
        return provider["model"], "model"
    commander = manifest_commander.get(side, {}) if isinstance(manifest_commander, dict) else {}
    if commander.get("id") == "scripted-commander" or str(commander.get("id", "")).startswith("scripted"):
        personality = commander.get("personality", {})
        name = personality.get("name", "") if isinstance(personality, dict) else str(personality)
        return "scripted:" + (name or "default"), "scripted"
    return "", "unknown"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--matches", default=os.path.join(ROOT, "data", "matches"))
    parser.add_argument("--out", default=os.path.join(ROOT, "outputs", "classifier-data"))
    parser.add_argument("--window", type=int, default=6, help="decisions per window")
    parser.add_argument("--stride", type=int, default=3, help="decisions between window starts")
    parser.add_argument("--min-decisions", type=int, default=6, help="skip commander-runs with fewer eligible decisions")
    args = parser.parse_args()
    os.makedirs(args.out, exist_ok=True)
    decision_rows, run_rows = [], []
    for match in sorted(os.listdir(args.matches)):
        folder = os.path.join(args.matches, match)
        path = os.path.join(folder, "decisions.jsonl")
        if match.endswith("-replay") or match.startswith(("dry-", "pilot-")) or not os.path.exists(path):
            continue  # Replays repeat another run's decisions; dry- runs are mock-model plumbing checks.
        try:
            manifest = json.load(open(os.path.join(folder, "manifest.json"), encoding="utf-8"))
        except (OSError, ValueError):
            continue
        if manifest.get("pilot", False):
            continue
        status_path = os.path.join(folder, "recording-status.json")
        if os.path.exists(status_path):
            try:
                with open(status_path, encoding="utf-8") as status_file:
                    if json.load(status_file).get("recording_status") != "complete":
                        continue
            except (OSError, ValueError):
                continue
        commanders = {"red": manifest.get("commander", {}), "blue": manifest.get("blue", {})}
        # Matched experiments: every run sharing a starting condition and seed is one group (one split side).
        group = "%s-seed%s" % (manifest["condition"], manifest.get("seed")) if manifest.get("condition") else match
        per_side = {}
        broken = 0
        for line in open(path, encoding="utf-8"):
            try:
                record = json.loads(line)
            except ValueError:
                broken += 1  # A live session closed mid-write leaves a truncated last line.
                continue
            side = record.get("side", record.get("context", {}).get("side", "red"))
            per_side.setdefault(side, []).append(record)
        for side, records in per_side.items():
            excluded = Counter({"truncated_line": broken} if broken else {})
            broken = 0
            kept = []
            for record in records:
                provider = record.get("provider") or {}
                if provider.get("error"):
                    excluded["api_failure_or_budget"] += 1
                    continue
                if provider.get("backend") == "mock" or provider.get("model") == "mock":
                    excluded["test_mock"] += 1  # Test fixture backend, not a model.
                    continue
                label, kind = label_of(record, commanders, side)
                if not label:
                    excluded["unknown_commander"] += 1
                    continue
                kept.append((record, label, kind))
            run_id = "%s/%s" % (match, side)
            labels = sorted(set(l for _, l, _ in kept))
            run_rows.append({"run_id": run_id, "group": group, "label": ";".join(labels), "source": kept[0][2] if kept else "",
                             "scenario": manifest.get("scenario", ""), "mode": manifest.get("mode", ""), "decisions_recorded": len(records),
                             "decisions_kept": len(kept), "excluded": ";".join("%s=%d" % kv for kv in sorted(excluded.items())),
                             "used": len(kept) >= args.min_decisions})
            if len(kept) < args.min_decisions:
                continue
            run_rows_here = []
            for step, (record, label, kind) in enumerate(kept):
                row = {"run_id": run_id, "group": group, "label": label, "source": kind, "step": step}
                row.update(features(record))
                run_rows_here.append(row)
            add_reaction_lag(run_rows_here)
            decision_rows.extend(run_rows_here)
    if not decision_rows:
        raise SystemExit("No eligible decisions found under " + args.matches)
    feature_names = [k for k in decision_rows[0] if k not in ("run_id", "group", "label", "source", "step")]
    write(os.path.join(args.out, "decisions.csv"), decision_rows)
    write(os.path.join(args.out, "runs.csv"), run_rows)
    windows = []
    by_run = {}
    for row in decision_rows:
        by_run.setdefault(row["run_id"], []).append(row)
    for run_id, rows in by_run.items():
        for start in range(0, len(rows) - args.window + 1, args.stride):
            chunk = rows[start:start + args.window]
            window = {"run_id": run_id, "group": chunk[0]["group"], "label": chunk[0]["label"], "source": chunk[0]["source"],
                      "first_step": start, "start_min": chunk[0]["time_min"], "end_min": chunk[-1]["time_min"]}
            for name in feature_names:
                window[name] = sum(r[name] for r in chunk) / len(chunk)
            windows.append(window)
    write(os.path.join(args.out, "windows.csv"), windows)
    with open(os.path.join(args.out, "features.md"), "w", encoding="utf-8") as out:
        out.write(FEATURE_NOTES % {"window": args.window, "stride": args.stride, "count": len(feature_names),
                                   "names": "\n".join("- `%s`" % n for n in feature_names)})
    summary = Counter((r["label"]) for r in decision_rows)
    print("decisions: %d  windows: %d  commander-runs used: %d  groups: %d" % (
        len(decision_rows), len(windows), len(by_run), len(set(r["group"] for r in decision_rows))))
    for label, count in sorted(summary.items()):
        runs = len(set(r["run_id"] for r in decision_rows if r["label"] == label))
        groups = len(set(r["group"] for r in decision_rows if r["label"] == label))
        print("  %-34s %4d decisions  %2d runs  %2d groups" % (label, count, runs, groups))
    print("written to", os.path.abspath(args.out))


def write(path, rows):
    names = list(rows[0].keys())
    with open(path, "w", newline="", encoding="utf-8") as out:
        writer = csv.DictWriter(out, fieldnames=names)
        writer.writeheader()
        for row in rows:
            writer.writerow({k: (round(v, 6) if isinstance(v, float) else v) for k, v in row.items()})


FEATURE_NOTES = """# Classifier features

Built by `tools/classifier_data/build_dataset.py`. Window = %(window)s consecutive eligible decisions, stride %(stride)s;
window features are the mean of the decision features. %(count)s numeric features per row.

Columns before the features are identifiers, not inputs: `run_id` (match/side), `group` (match: split by this),
`label` (target), `source` (model or scripted), `step` / `first_step`, and window times.

Left out on purpose: provider/model fields, cost, tokens, latency, budget, annotations and notes (free text), unit,
building and order ids, side/faction, absolute coordinates. Positions appear only as ratios of the distance between
the two bases (0 = own home, 1 = enemy base), so red and blue are measured the same way.

Order parameters are features, not just order types: the economy share a commander sets (`set_share_pct`, and its
change from the current share), and each UAV allocation as the share of a role pool's capacity per size
(`alloc_<role>_<size>_share`, and `alloc_<role>_change`, the total change from the current allocation). Two models making
different allocation choices therefore produce different rows. `options_*` is the number of distinct legal choices at
the decision (`Orders.option_count`), so a decision with nothing useful to do can be told apart from a passive one.

Battlefield choices: commitment (`attack_hp_committed_share`, `move_groups`, `units_per_move_order`), what is sent forward
(`sent_<group>_share`), which reported enemy is chosen as a target (`contact_target_*`: buildings or armour, report age,
health, depth, visible now, nearest), retreats (`withdraw_hp_mean`, `withdraw_under_fire`), re-ordering units mid-order
(`reorder_share`), reaction to a threat at home (`threat_unanswered_decisions`, counted across a run's decisions), and the
optional combat parameters (`route_*`, `priority_*`, `stance_cautious`, `withdraw_at_set`, `withdraw_at_mean`).

## Feature list

%(names)s
"""

if __name__ == "__main__":
    main()
