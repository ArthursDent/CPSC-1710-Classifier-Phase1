"""Run and summarize an ordered, side-swapped two-map scripted commander matrix."""

from collections import Counter
from concurrent.futures import ThreadPoolExecutor, as_completed
from itertools import product
from pathlib import Path
import argparse
import json
import os
import random
import subprocess
import time


ROOT = Path(__file__).resolve().parents[2]
MAPS = ("ridge_pass", "fronts")
DIFFICULTIES = ("easy", "medium", "hard")
PERSONALITIES = ("balanced", "infantry_technical", "armor", "air", "turtle", "infantry_rush",
                 "helicopter_flank", "drone_raid")
CONFIGS = tuple(product(PERSONALITIES, DIFFICULTIES))
RESULTS = ("red", "blue", "time_limit")
FATAL = ("SCRIPT ERROR:", "Parse Error:", "Compile Error:", "ERROR: Failed to load", "FATAL:")


def games(seeds, smoke):
    if smoke:
        pairings = [(("balanced", "easy"), ("balanced", "easy")),
                    (("armor", "hard"), ("infantry_rush", "medium")),
                    (("infantry_rush", "medium"), ("armor", "hard")),
                    (("helicopter_flank", "hard"), ("air", "hard"))]
    else:
        pairings = list(product(CONFIGS, repeat=2))
    tasks = [dict(map=map_, red=red, blue=blue, seed=seed)
             for seed, map_, (red, blue) in product(seeds, MAPS, pairings)]
    random.Random(416).shuffle(tasks)
    for task in tasks:
        task["id"] = "-".join((task["map"], str(task["seed"]), *task["red"], "vs", *task["blue"]))
    return tasks


def save_json(path, data):
    temporary = path.with_suffix(path.suffix + ".tmp")
    temporary.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
    temporary.replace(path)


def validate(row, task, config):
    assert row["result"] in RESULTS, row["result"]
    assert (row["map"], row["seed"]) == (task["map"], task["seed"]), "map or seed mismatch"
    for side in ("red", "blue"):
        assert (row[side], row["difficulty"][side]) == tuple(task[side]), f"{side} mismatch"
    assert row["start_preset"] == config["start"] and row["limit"] == config["limit"], "start or limit mismatch"
    assert row["start_audit"]["ok"], row["start_audit"]["errors"]
    assert len(row["outposts"]) == (2 if row["map"] == "ridge_pass" else 4), "wrong outpost count"
    assert ("ridge_center" in row["capture_points"]) == (row["map"] == "ridge_pass"), "wrong central capture point"
    assert row["result"] != "time_limit" or abs(row["time"] - config["limit"]) <= 0.1, "premature time limit"


def run_game(task, config, folder, godot, timeout):
    stem = task["id"]
    out = folder / f"{stem}.json"
    raw = folder / f"{stem}.raw"
    log = folder / f"{stem}.log"
    if out.exists():
        prior = json.loads(out.read_text(encoding="utf-8"))
        if prior["result"] in RESULTS:
            validate(prior, task, config)
            return prior
    for path in (log, raw):
        if path.exists():
            path.rename(path.with_suffix(path.suffix + f".retry-{time.time_ns()}"))
    red, rd = task["red"]
    blue, bd = task["blue"]
    command = [godot, "--headless", "--path", str(ROOT), "--log-file", str(log.with_suffix(".godot")),
               "--script", "res://tools/fronts_match.gd", "--", f"map={task['map']}", f"seed={task['seed']}",
               f"red={red}", f"blue={blue}", f"red_difficulty={rd}", f"blue_difficulty={bd}",
               f"start={config['start']}", f"limit={config['limit']}", f"out={raw.as_posix()}", "progress=300"]
    started = time.monotonic()
    try:
        with log.open("w", encoding="utf-8") as handle:
            subprocess.run(command, cwd=ROOT, stdout=handle, stderr=subprocess.STDOUT, timeout=timeout, check=True)
        body = log.read_text(encoding="utf-8", errors="replace")
        if any(marker in body for marker in FATAL):
            raise ValueError("fatal Godot log marker")
        row = json.loads(raw.read_text(encoding="utf-8"))
        validate(row, task, config)
        raw.unlink()
    except (subprocess.SubprocessError, OSError, ValueError, KeyError, AssertionError) as error:
        row = dict(match=task, result="error", error=str(error))
    row["wall_seconds"] = round(time.monotonic() - started, 2)
    save_json(out, row)
    return row


def report(tasks, rows):
    text = ["# Scripted commander balance parity", "",
            "Time limits remain separate from wins. The two maps use different victory rules.", "",
            "| Map | Scheduled | Red | Blue | Time limit | Error | Missing |",
            "|---|---:|---:|---:|---:|---:|---:|"]
    for map_ in MAPS:
        group = [rows.get(task["id"], {}).get("result", "missing") for task in tasks if task["map"] == map_]
        counts = Counter(group)
        text.append(f"| {map_} | {len(group)} | " + " | ".join(str(counts[k]) for k in (*RESULTS, "error", "missing")) + " |")
    text += ["", "| Map | Commander | Difficulty | Wins | Losses | Time limits | Red wins / games | Blue wins / games |",
             "|---|---|---|---:|---:|---:|---:|---:|"]
    for map_, config in product(MAPS, CONFIGS):
        tally = Counter()
        for task in tasks:
            if task["map"] != map_ or task["red"] == task["blue"]:
                continue
            result = rows.get(task["id"], {}).get("result")
            if result not in RESULTS:
                continue
            for side in ("red", "blue"):
                if tuple(task[side]) == config:
                    tally[side] += 1
                    tally["wins" if result == side else "time_limit" if result == "time_limit" else "losses"] += 1
                    tally[f"{side}_wins"] += result == side
        text.append(f"| {map_} | {config[0]} | {config[1]} | {tally['wins']} | {tally['losses']} | {tally['time_limit']} | "
                    f"{tally['red_wins']} / {tally['red']} | {tally['blue_wins']} / {tally['blue']} |")
    text += ["", "| Map | Matched colors | Matchups split by color | Matchups won by same configuration twice | Both time limits |",
             "|---|---:|---:|---:|---:|"]
    for map_ in MAPS:
        index = {(tuple(t["red"]), tuple(t["blue"]), t["seed"]): rows.get(t["id"], {}).get("result")
                 for t in tasks if t["map"] == map_}
        tally = Counter()
        for (red, blue, seed), a in index.items():
            b = index.get((blue, red, seed))
            if red >= blue or a not in RESULTS or b not in RESULTS:
                continue
            tally["complete"] += 1
            tally["color"] += a == b and a in ("red", "blue")
            tally["configuration"] += {a, b} == {"red", "blue"}
            tally["limit"] += a == b == "time_limit"
        text.append(f"| {map_} | {tally['complete']} | {tally['color']} | {tally['configuration']} | {tally['limit']} |")
    return "\n".join(text) + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("out", type=Path)
    parser.add_argument("--godot", default=os.environ.get("GODOT", "godot"))
    parser.add_argument("--jobs", type=int, default=8)
    parser.add_argument("--limit", type=int, default=1800)
    parser.add_argument("--seeds", type=int, nargs="+", default=[1])
    parser.add_argument("--start", default="start_2")
    parser.add_argument("--wall-timeout", type=int, default=2700)
    parser.add_argument("--smoke", action="store_true")
    parser.add_argument("--plan", action="store_true")
    args = parser.parse_args()
    tasks = games(sorted(set(args.seeds)), args.smoke)
    assert len({task["id"] for task in tasks}) == len(tasks) == len(set(args.seeds)) * (8 if args.smoke else 1152)
    args.out.mkdir(parents=True, exist_ok=True)
    plan = dict(limit=args.limit, start=args.start, smoke=args.smoke, games=tasks)
    plan = json.loads(json.dumps(plan))
    manifest = args.out / "plan.json"
    if manifest.exists() and json.loads(manifest.read_text(encoding="utf-8")) != plan:
        parser.error("output directory contains a different plan")
    save_json(manifest, plan)
    print(f"{len(tasks)} games, {args.jobs} parallel workers, {args.limit}s simulation cap", flush=True)
    if args.plan:
        return 0
    folder = args.out.resolve() / "games"
    folder.mkdir(exist_ok=True)
    rows = {}
    with ThreadPoolExecutor(max_workers=args.jobs) as executor:
        futures = {executor.submit(run_game, task, plan, folder, args.godot, args.wall_timeout): task for task in tasks}
        for job in as_completed(futures):
            task = futures[job]
            row = job.result()
            rows[task["id"]] = row
            print(f"[{len(rows)}/{len(tasks)}] {task['id']}: {row['result']} {row['wall_seconds']}s "
                  f"{row.get('error', '')}", flush=True)
            if len(rows) % args.jobs == 0:
                (args.out / "summary.md").write_text(report(tasks, rows), encoding="utf-8")
    (args.out / "summary.md").write_text(report(tasks, rows), encoding="utf-8")
    save_json(args.out / "complete.json", dict(scheduled=len(tasks), results=dict(Counter(r["result"] for r in rows.values()))))
    return int(any(row["result"] == "error" for row in rows.values()))


if __name__ == "__main__":
    raise SystemExit(main())
