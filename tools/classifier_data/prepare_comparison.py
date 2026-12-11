"""Export synchronized structured inputs, tactical PNGs, and logistic-regression windows.

Offline only. Choose explicit recording folders; output must be new or empty.
"""
import argparse
from collections import Counter
import csv
import hashlib
import json
import math
from pathlib import Path

from PIL import Image, ImageDraw

from build_dataset import ORDER_TYPES, coordinate_target, features, label_of

VERSION = "commander-comparison-v6"
SIZE = 512  # v5: was 256; Two-site units crowded into a few pixels.
MAP_WIDTH = SIZE - 32  # Right-hand action-count panel stays 32 px.
# Fixed normalized viewport (low_x, high_x, low_y, high_y) for Two-site (bases sit near south border y=+0.442;
# paired with mirror_y=True so Blue and Red share identical North-up framing with no asymmetric border void).
TWO_SITE_VIEWPORT = (-0.65, 1.65, -1.65, 0.45)
COLORS = {"friendly": "#5ab9ff", "visible": "#ff6262", "remembered": "#e6ad51"}
# Model 1 logistic regression, 2 causal self-attention, 3 CNN with order parameters (drawn + vector), 4 CNN image only.
MODELS = {"1": "logistic_regression", "2": "structured_attention", "3": "cnn_with_order_parameters", "4": "cnn_image_only"}
# Order-parameter columns from build_dataset.features (what was chosen and how), the exact side input of model 3.
PARAM_PREFIXES = ("order_", "orders", "target_", "build_", "sent_", "mission_", "route_", "priority_", "stance_",
                  "withdraw_at_", "set_share_", "alloc_", "launch_", "units_per_move_order", "move_groups", "attack_hp_committed_share")
UAV_SIZE_PX = {"small": 3, "medium": 5, "large": 7}


def param_vector(numeric, orders):
    """Exact order parameters for model 3: the build_dataset order columns plus ones it has no column for."""
    vector = {k: v for k, v in numeric.items() if k.startswith(PARAM_PREFIXES)}
    vector["trade_quantity"] = float(sum(o.get("quantity", 0) or 0 for o in orders if o.get("type") == "trade"))
    for size in UAV_SIZE_PX:
        vector["launch_size_" + size] = float(sum(1 for o in orders if o.get("type") == "launch_uav" and o.get("size") == size))
    vector["lay_guns_automatic"] = float(sum(1 for o in orders if o.get("type") == "lay_guns" and o.get("automatic")))
    return vector


def dump(path, value):
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def map_anchor(obs, side=None):
    """Return a static (home, primary_enemy) anchor pair for image projection.

    On multi-outpost Fronts maps, obs['home'] and obs['objectives'][0] shift when an outpost
    is captured; use the fixed midpoint of starting own vs enemy outposts from obs['outposts'].
    """
    outposts = obs.get("outposts") or []
    s = side or obs.get("side")
    if outposts and s in ("blue", "red"):
        other = "red" if s == "blue" else "blue"
        own_pts = [o["position"] for o in outposts if o.get("id", "").startswith("outpost:" + s + "_") and "position" in o]
        enemy_pts = [o["position"] for o in outposts if o.get("id", "").startswith("outpost:" + other + "_") and "position" in o]
        if own_pts and enemy_pts:
            home = [sum(p[0] for p in own_pts) / len(own_pts), sum(p[1] for p in own_pts) / len(own_pts)]
            enemy = [sum(p[0] for p in enemy_pts) / len(enemy_pts), sum(p[1] for p in enemy_pts) / len(enemy_pts)]
            return home, enemy
    if not obs.get("objectives"):
        raise ValueError("Primary objective required for image orientation")
    return obs["home"], obs["objectives"][0]["position"]


def project(position, home, enemy, bounds=None, viewport=None, mirror_y=False):
    """Own home at (0,0), primary objective at (1,0); same scale and orientation per run.

    When mirror_y=True and dx < 0 (Red looking west), reflect horizontally instead of rotating 180 deg
    so world North (-y) stays up for both sides on vertically asymmetric maps like Two-site."""
    dx, dy = enemy[0] - home[0], enemy[1] - home[1]
    span2 = dx * dx + dy * dy
    if span2 <= 0:
        raise ValueError("Home and primary objective must differ")
    y_sign = -1.0 if (mirror_y and dx < 0) else 1.0
    px, py = position[0] - home[0], position[1] - home[1]
    x, y = (px * dx + py * dy) / span2, y_sign * (-px * dy + py * dx) / span2
    if viewport is not None:
        low_x, high_x, low_y, high_y = viewport
        scale = min((MAP_WIDTH - 1) / (high_x - low_x), (SIZE - 1) / (high_y - low_y))
        return round((x - (low_x + high_x) / 2) * scale + (MAP_WIDTH - 1) / 2), round((y - (low_y + high_y) / 2) * scale + (SIZE - 1) / 2)
    if bounds is not None:
        bx, by, width, height = bounds
        corners = []
        for cx, cy in ((bx, by), (bx+width, by), (bx, by+height), (bx+width, by+height)):
            corners.append((((cx-home[0])*dx+(cy-home[1])*dy)/span2,
                            y_sign*(-(cx-home[0])*dy+(cy-home[1])*dx)/span2))
        low_x, high_x = min(p[0] for p in corners), max(p[0] for p in corners)
        low_y, high_y = min(p[1] for p in corners), max(p[1] for p in corners)
        scale = min((MAP_WIDTH-1)/(high_x-low_x), (SIZE-1)/(high_y-low_y))
        return round((x-(low_x+high_x)/2)*scale+(MAP_WIDTH-1)/2), round((y-(low_y+high_y)/2)*scale+(SIZE-1)/2)
    # Legacy records use a fixed normalized extent, never an auto-zoom on units.
    return round((x + 0.25) / 1.5 * (MAP_WIDTH - 1)), round((y + 0.75) / 1.5 * (SIZE - 1))


def spatial_layers(record):
    grid = record["observation"].get("spatial")
    if grid is None:
        return None
    if grid["version"] != "spatial-v1" or grid["encoding"] != "row-major-rle-value-count":
        raise ValueError("Unsupported spatial capture version/encoding")
    if abs(grid["time"]-record["context"]["time"]) > 0.001:
        raise ValueError("Spatial capture is not synchronized with the decision")
    if "tick" in record["context"] and grid["tick"] != record["context"]["tick"]:
        raise ValueError("Spatial capture tick mismatch")
    grid = dict(grid)
    if any(not isinstance(grid[k], (int, float)) or not math.isfinite(grid[k]) or grid[k] != int(grid[k]) for k in ("columns", "rows")):
        raise ValueError("Invalid spatial dimensions")
    grid["columns"], grid["rows"] = int(grid["columns"]), int(grid["rows"])
    if grid["columns"] < 1 or grid["rows"] < 1 or grid["columns"]*grid["rows"] > 65536:
        raise ValueError("Invalid spatial dimensions")
    if len(grid["bounds"]) != 4 or not all(math.isfinite(v) for v in grid["bounds"]) or min(grid["bounds"][2:]) <= 0:
        raise ValueError("Invalid spatial bounds")
    layers = {}
    for name in ("terrain", "hills", "infantry_visible", "vehicle_visible"):
        values = []
        for value, count in grid[name]:
            maximum = len(grid["terrain_types"])-1 if name == "terrain" else 1
            if any(not isinstance(v, (int, float)) or not math.isfinite(v) or v != int(v) for v in (value, count)) or not 0 <= value <= maximum or count < 1 or len(values)+count > grid["columns"]*grid["rows"]:
                raise ValueError("Invalid spatial run: " + name)
            values.extend([int(value)]*int(count))
        if len(values) != grid["columns"]*grid["rows"]:
            raise ValueError("Incomplete spatial layer: " + name)
        layers[name] = values
    return grid, layers


def target_positions(observation):
    targets = {"home": observation["home"]}
    targets.update({o["id"]: o["position"] for o in observation["objectives"]})
    for field, prefix in (("reports", "contact:"), ("expansions", "expansion:")):
        targets.update({prefix + r["id"]: r["position"] for r in observation.get(field, [])})
    targets.update({"site:" + s["id"]: s["position"] for s in observation["own"].get("sites", [])
                    if "position" in s})
    return targets


def snapshot(record, home, enemy, path, parameters=False, viewport=None, mirror_y=False):
    """Draw only request-time knowledge plus chosen orders, never evaluation/world state.

    parameters=True (model 3) also draws the spatial order parameters: route bends, priority end markers,
    fire-mission blast discs (ring width = salvos), UAV launch rings (size, role) and withdraw thresholds."""
    obs, orders = record["observation"], record["decision"]["orders"]
    image = Image.new("RGB", (SIZE, SIZE), "#101923")
    draw = ImageDraw.Draw(image)
    clipped, unresolved = 0, 0
    spatial = spatial_layers(record)
    bounds = spatial[0]["bounds"] if spatial else None
    if spatial:
        grid, layers = spatial
        palette = {"Open": (82, 91, 62), "Road": (132, 117, 89), "Woods": (35, 103, 55),
                   "River": (37, 99, 145), "Mountain": (110, 106, 103), "Town": (128, 115, 111), "Hills": (132, 122, 68)}
        bx, by, width, height = bounds
        for y in range(grid["rows"]):
            for x in range(grid["columns"]):
                i = y*grid["columns"]+x
                color = palette.get(grid["terrain_types"][layers["terrain"][i]], (16, 25, 35))
                light = 1 if layers["infantry_visible"][i] else 0.65 if layers["vehicle_visible"][i] else 0.3
                color = tuple(min(255, round(c*light+(10 if layers["hills"][i] else 0))) for c in color)
                corners = [project([bx+(x+cx)*width/grid["columns"], by+(y+cy)*height/grid["rows"]], home, enemy, bounds, viewport, mirror_y)
                           for cx, cy in ((0, 0), (1, 0), (1, 1), (0, 1))]
                draw.polygon(corners, fill=color)

    def point(position):
        nonlocal clipped
        p = project(position, home, enemy, bounds, viewport, mirror_y)
        if not (0 <= p[0] < MAP_WIDTH and 0 <= p[1] < SIZE):
            clipped += 1
            return None
        return p

    def symbol(position, color, kind="unit", hp=None):
        p = point(position)
        if p is None:
            return
        x, y = p
        if kind == "building":
            draw.rectangle((x-4, y-4, x+4, y+4), outline=color, width=2)
        elif "artillery" in kind or kind in ("105mm", "155mm"):
            draw.polygon([(x, y-4), (x-4, y+3), (x+4, y+3)], fill=color)
        else:
            draw.ellipse((x-3, y-3, x+3, y+3), fill=color)
        if hp is not None:
            draw.line((x-3, y+5, x-3+round(6*max(0, min(1, hp))), y+5), fill=color)

    # Public objectives use neutral outlines; enemy objects still come only from reports.
    for objective in obs["objectives"]:
        symbol(objective["position"], "#dddddd", "building")
    units = {u["id"]: u for u in obs["own"]["units"]}
    for unit in sorted(units.values(), key=lambda u: tuple(u["position"])):
        symbol(unit["position"], COLORS["friendly"], unit.get("role", "unit"),
               unit.get("hp", 0) / max(unit.get("max_hp", 1), 0.001))
    for building in obs["own"].get("economy", {}).get("buildings", []):
        if "position" in building:
            symbol(building["position"], COLORS["friendly"], "building")
    for report in sorted(obs.get("reports", []), key=lambda r: tuple(r["position"])):
        visible = report["id"] in obs.get("contacts", [])
        symbol(report["position"], COLORS["visible" if visible else "remembered"],
               "building" if report.get("type") != "unit" else report.get("kind", "unit"),
               report.get("hp_fraction"))
    def end_marker(end, order, line_color):
        x, y = end
        kind = order.get("type")
        if kind == "fire_mission":
            radius_m = max([units[u].get("blast_radius", 0) or 0 for u in order.get("units") or [] if u in units] or [0])
            edge = point([destination_of(order)[0] + radius_m, destination_of(order)[1]]) if radius_m else None
            r = max(3, round(math.dist(end, edge))) if edge else 3
            draw.ellipse((x-r, y-r, x+r, y+r), outline=line_color, width=max(1, min(int(order.get("quantity", 1) or 1), 5)))
        elif kind == "launch_uav":
            r = UAV_SIZE_PX.get(order.get("size"), 3)
            draw.ellipse((x-r, y-r, x+r, y+r), outline="#ff8a4c" if order.get("role") in ("attack", "fpv") else "#6fe3e0", width=2)
        elif order.get("priority") == "weakest":
            draw.polygon([(x, y-4), (x+4, y), (x, y+4), (x-4, y)], outline=line_color)
        elif order.get("priority") == "armor":
            draw.rectangle((x-3, y-3, x+3, y+3), fill=line_color)
        elif order.get("priority") == "infantry":
            draw.ellipse((x-3, y-3, x+3, y+3), fill=line_color)
        elif order.get("priority") == "artillery":
            draw.polygon([(x, y-4), (x-4, y+3), (x+4, y+3)], outline=line_color)
        else:
            draw.rectangle((x-2, y-2, x+2, y+2), outline=line_color)

    def destination_of(order):
        return coordinate_target(order.get("target")) or targets.get(order.get("target"))

    targets = target_positions(obs)
    for order in orders:
        line_color = ("#ffca60" if order.get("ammo") == "HE" else "#d8e8eb") if order.get("type") == "fire_mission" else "#cf82ff"
        destination = destination_of(order)
        if parameters and order.get("route") == "woods":
            line_color = "#5fcf7a"  # Concealed route: green, not lane-bent.
        if order.get("target") and destination is None:
            unresolved += 1
        if destination is not None:
            end = point(destination)
            for uid in order.get("units") or []:
                if uid in units:
                    start = point(units[uid]["position"])
                    if start and end:
                        if parameters and order.get("route") in ("north", "south"):
                            # Bend through a lane point: north is world -y, offset 20% of the home-objective span.
                            span = math.dist(home, enemy) * 0.2 * (-1 if order["route"] == "north" else 1)
                            middle = [(units[uid]["position"][0]+destination[0])/2, (units[uid]["position"][1]+destination[1])/2 + span]
                            bend = project(middle, home, enemy, bounds, viewport, mirror_y)
                            draw.line((start, bend, end), fill=line_color, width=1)
                        else:
                            draw.line((start, end), fill=line_color, width=1)
                        if not parameters:
                            draw.rectangle((end[0]-2, end[1]-2, end[0]+2, end[1]+2), outline=line_color)
                        if parameters and isinstance(order.get("withdraw_at"), (int, float)):
                            r = 3 + round(6 * max(0.0, min(1.0, float(order["withdraw_at"]))))
                            draw.ellipse((start[0]-r, start[1]-r, start[0]+r, start[1]+r), outline="#f2f2f2")
                if parameters and end:
                    end_marker(end, order, line_color)

    # A fixed action-count panel makes non-movement decisions and waiting visible.
    draw.rectangle((MAP_WIDTH, 0, SIZE-1, SIZE-1), fill="#202a35")
    counts = Counter(o["type"] for o in orders)
    for row, kind in enumerate(ORDER_TYPES):
        width = min(counts[kind], 10) * 2
        if width:
            draw.rectangle((MAP_WIDTH+4, row*11+4, MAP_WIDTH+4+width, row*11+9), fill="#cf82ff")
    if not orders:
        draw.rectangle((MAP_WIDTH+4, SIZE-10, SIZE-5, SIZE-5), fill="#eeeeee")
    image.save(path)
    return {"clipped_position_occurrences": clipped, "unresolved_order_targets": unresolved}


def prepare(matches, match_ids, out, window=6, stride=3, review_only=False, scripted_only=False):
    if window < 1 or stride < 1:
        raise ValueError("Window and stride must be positive")
    if len(set(match_ids)) != len(match_ids):
        raise ValueError("Select each match only once")
    if out.exists() and any(out.iterdir()):
        raise ValueError("Output directory must be new or empty")
    # Validate sources before creating outputs; empty experiment folders are an error.
    sources, source_hashes = [], {}
    for match_id in match_ids:
        if Path(match_id).name != match_id or match_id in (".", ".."):
            raise ValueError("Match IDs must be folder names")
        folder = matches / match_id
        manifest = json.loads((folder / "manifest.json").read_text(encoding="utf-8"))
        status_path = folder / "recording-status.json"
        if status_path.exists() and not review_only:
            status = json.loads(status_path.read_text(encoding="utf-8"))
            if status.get("recording_status") != "complete":
                raise ValueError("Select completed recordings; recording is " + str(status.get("recording_status")) + ": " + match_id)
        raw = (folder / "decisions.jsonl").read_bytes()
        records = [json.loads(line) for line in raw.decode("utf-8").splitlines() if line.strip()]
        source_hashes[match_id] = hashlib.sha256(raw).hexdigest()
        pilot = manifest.get("pilot", False) or match_id.startswith("pilot-")
        if not records or manifest.get("replay_of") or match_id.startswith("dry-") or (pilot and not review_only):
            raise ValueError("Select nonempty, non-replay research recordings: " + match_id)
        # Keep only the path: holding every match's parsed records exhausts RAM on large collections.
        sources.append((match_id, manifest, folder / "decisions.jsonl"))
        del raw, records
    versions = {manifest.get("collection", {}).get("sha256", "") for _, manifest, _ in sources}
    if len(versions) > 1:
        raise ValueError("Selected runs have different or missing collection fingerprints; export versions separately")
    out.mkdir(parents=True, exist_ok=True)
    (out / "samples").mkdir()
    (out / "provenance").mkdir()
    (out / "provenance/prompts").mkdir()
    index, windows, exclusions, run_segments = [], [], Counter(), []
    baseline, params = [], []
    for match_id, manifest, decisions_path in sources:
        raw = decisions_path.read_bytes()
        if hashlib.sha256(raw).hexdigest() != source_hashes[match_id]:
            raise ValueError("Source changed during export: " + match_id)
        records = [json.loads(line) for line in raw.decode("utf-8").splitlines() if line.strip()]
        del raw
        dump(out / "provenance" / (match_id + ".json"), manifest)
        group = ("%s-seed%s" % (manifest["condition"], manifest["seed"])) if manifest.get("condition") else match_id
        by_side = {}
        for line_number, record in enumerate(records, 1):
            side = record.get("side", record["context"].get("side", "red"))
            by_side.setdefault(side, []).append((line_number, record))
        for side, rows in by_side.items():
            segment, previous, anchor, label = [], None, None, None
            run_id = match_id + "/" + side
            seen_decisions = set()
            for line_number, record in rows:
                provider = record.get("provider") or {}
                if provider.get("error") or provider.get("backend") == "mock" or provider.get("model") == "mock":
                    exclusions["failed_or_mock"] += 1
                    if segment:
                        run_segments.append(segment)
                    segment, previous = [], None
                    continue
                current_label = provider.get("model")
                if scripted_only:
                    # Pretraining set: scripted opponents only, labelled by personality; model decisions stay out.
                    if current_label:
                        exclusions["model_decision"] += 1
                        continue
                    current_label = label_of(record, {"red": manifest.get("commander", {}), "blue": manifest.get("blue", {})}, side)[0]
                    if not current_label and manifest.get("opponent"):
                        current_label = "scripted:" + manifest["opponent"]  # Fronts manifests list the scripted side as "human"
                elif not current_label and review_only:
                    # Scripted stand-ins exercise the pipeline in inspection exports only; never training data.
                    current_label = label_of(record, {"red": manifest.get("commander", {}), "blue": manifest.get("blue", {})}, side)[0]
                if not current_label:
                    exclusions["not_model_labelled"] += 1
                    continue
                if label is not None and label != current_label:
                    raise ValueError("Model changed within run: " + run_id)
                label = current_label
                obs, ctx = record["observation"], record["context"]
                step, time = int(ctx["decision"]), float(ctx["time"])
                if not math.isfinite(time) or step in seen_decisions or (previous and (step <= previous[0] or time <= previous[1])):
                    raise ValueError("Invalid decision chronology: " + run_id)
                seen_decisions.add(step)
                cadence = manifest.get("decision_seconds", 0)
                if previous and (step != previous[0]+1 or (cadence and time-previous[1] > 1.5*cadence)):
                    if segment:
                        run_segments.append(segment)
                    segment = []
                    exclusions["sequence_gap"] += 1
                geometry = map_anchor(obs, side)
                if anchor is not None and geometry != anchor:
                    raise ValueError("Map anchor changed within run: " + run_id)
                anchor = geometry
                sample_id = hashlib.sha256((run_id + ":" + str(step)).encode()).hexdigest()[:20]
                stem = "samples/" + sample_id
                # Link IDs are retained for entity/order joins, not as trainable categories.
                inputs = {"observation": obs, "available_actions": record["available_actions"],
                          "context": {"time": time, "decision": step, "events": ctx.get("events", [])},
                          "options": record.get("options", {}), "orders": record["decision"]["orders"]}
                dump(out / (stem + ".json"), inputs)
                is_two_site = manifest.get("map") == "two_site"
                viewport = TWO_SITE_VIEWPORT if is_two_site else None
                visual = snapshot(record, *anchor, out / (stem + ".png"), viewport=viewport, mirror_y=is_two_site)
                snapshot(record, *anchor, out / (stem + "-params.png"), parameters=True, viewport=viewport, mirror_y=is_two_site)
                row = {"sample_id": sample_id, "run_id": run_id, "group": group, "label": label,
                       "decision": step, "time_s": time, "structured_path": stem+".json", "image_path": stem+".png",
                       "param_image_path": stem+"-params.png",
                       "source_line": line_number, **visual}
                prompt = provider.get("usage", {}).get("prompt")
                row["prompt_sha256"] = ""
                if prompt:
                    content = {k: v for k, v in prompt.items() if k != "sha256"}
                    digest = hashlib.sha256(json.dumps(content, sort_keys=True, separators=(",", ":")).encode()).hexdigest()
                    if digest != prompt.get("sha256"):
                        raise ValueError("Prompt provenance hash mismatch")
                    dump(out / "provenance/prompts" / (digest+".json"), prompt)
                    row["prompt_sha256"] = digest
                index.append(row)
                # Current execution outcomes are not known at decision time.
                safe = {**record, "decision": {"orders": record["decision"]["orders"]}}
                numeric = features(safe)
                spatial = spatial_layers(record)
                numeric["spatial_available"] = float(spatial is not None)
                for key in ("infantry_visible", "vehicle_visible", "hills"):
                    numeric["spatial_"+key+"_share"] = sum(spatial[1][key])/len(spatial[1][key]) if spatial else 0.0
                for key in ("executions_rejected", "rejected_share"):
                    numeric.pop(key)
                params.append({"sample_id": sample_id, **param_vector(numeric, record["decision"]["orders"])})
                segment.append((row, numeric))
                previous = (step, time)
            if segment:
                run_segments.append(segment)
    for segment in run_segments:
        for start in range(0, len(segment)-window+1, stride):
            chunk = segment[start:start+window]
            first = chunk[0][0]
            window_id = "w%06d" % len(windows)
            windows.append({"window_id": window_id, "run_id": first["run_id"], "group": first["group"],
                            "label": first["label"], "sample_ids": [r["sample_id"] for r, _ in chunk],
                            "times_s": [r["time_s"] for r, _ in chunk]})
            baseline.append({"window_id": window_id, "run_id": first["run_id"], "group": first["group"], "label": first["label"],
                             **{key: sum(f[key] for _, f in chunk)/window for key in chunk[0][1]}})
    if not index:
        raise ValueError("No eligible model decisions; no training dataset exported")
    for name, rows in (("index.jsonl", index), ("windows.jsonl", windows)):
        (out / name).write_text("".join(json.dumps(r)+"\n" for r in rows), encoding="utf-8")
    if baseline:
        with (out / "baseline.csv").open("w", newline="", encoding="utf-8") as stream:
            writer = csv.DictWriter(stream, fieldnames=list(baseline[0]))
            writer.writeheader()
            writer.writerows(baseline)
    with (out / "params.csv").open("w", newline="", encoding="utf-8") as stream:
        writer = csv.DictWriter(stream, fieldnames=list(params[0]))
        writer.writeheader()
        writer.writerows(params)
    summary = {"version": VERSION, "models": MODELS,
               "model_inputs": {"1": "baseline.csv", "2": "samples/*.json via windows.jsonl", "3": "samples/*-params.png + params.csv",
                                "4": "samples/*.png"},
               "param_columns": [k for k in params[0] if k != "sample_id"], "review_only": review_only, "training_eligible": not review_only, "scripted_only": scripted_only,
               "window": window, "stride": stride, "samples": len(index), "windows": len(windows),
               "groups": len({r["group"] for r in index}), "runs": len({r["run_id"] for r in index}),
               "labels": dict(Counter(r["label"] for r in index)), "exclusions": dict(exclusions),
               "image_size": SIZE, "action_panel_rows": ORDER_TYPES,
               "feature_columns": list(run_segments[0][0][1]),
               "source_sha256": source_hashes,
               "exporter_sha256": hashlib.sha256(Path(__file__).read_bytes()).hexdigest(),
               "features_sha256": hashlib.sha256(Path(__file__).with_name("build_dataset.py").read_bytes()).hexdigest()}
    dump(out / "dataset.json", summary)
    return summary


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--matches", type=Path, default=Path("data/matches"))
    parser.add_argument("--match-id", action="append", required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--window", type=int, default=6)
    parser.add_argument("--stride", type=int, default=3)
    parser.add_argument("--review-only", action="store_true", help="allow pilot inspection exports; mark dataset ineligible for training")
    parser.add_argument("--scripted-only", action="store_true", help="export only scripted-commander decisions, labelled by personality (pretraining data)")
    args = parser.parse_args()
    try:
        summary = prepare(args.matches, args.match_id, args.out, args.window, args.stride, args.review_only, args.scripted_only)
    except (OSError, ValueError, KeyError, TypeError) as error:
        parser.error(str(error))
    print(json.dumps(summary, indent=2))


if __name__ == "__main__":
    main()
