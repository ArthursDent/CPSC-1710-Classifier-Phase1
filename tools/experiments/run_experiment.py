"""Run a matched model experiment plan (experiments/<name>/plan.json) headlessly.

Every model plays every condition x side x repetition against the plan's scripted opponent. Runs that share a
condition and repetition share a seed (the matched group). Results append to experiments/<name>/results.jsonl
and recordings land in data/matches/<match_id>/; finished match ids are skipped, so an interrupted plan resumes.

  py tools/experiments/run_experiment.py experiments/model-variance/plan.json --list
  py tools/experiments/run_experiment.py experiments/model-variance/plan.json --dry-run [--limit 2 --time-limit 120]
  py tools/experiments/run_experiment.py experiments/model-variance/plan.json --pilot
  py tools/experiments/run_experiment.py experiments/model-variance/plan.json --paid [--jobs 4]

--dry-run uses the free mock helper (no network). --pilot is a paid check: one short match per model (plan "pilot").
--paid calls real models through OpenRouter: it needs
OPENROUTER_API_KEY, runs the read-only preflight (key and pricing), and caps each model's helper with the plan's
max cost and call count. Nothing is charged without --paid.
--jobs N plays N matches at once against the same helpers; each helper's budget reserves before every request, so the
caps hold. A reached cap stops new matches; ones already running finish.
"""
import argparse, hashlib, json, os, shutil, socket, subprocess, sys, threading, time, urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
HELPER = ROOT / "tools" / "commander_helper" / "helper.py"
DOTNET_GODOT = Path(os.environ.get("LOCALAPPDATA", "")) / "Programs/GodotMono/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64_console.exe"


def godot_path():
    for candidate in (os.environ.get("GODOT"), str(DOTNET_GODOT)):
        if candidate and Path(candidate).exists():
            subprocess.run(["dotnet", "build", str(ROOT / "Modern Drone RTS.csproj"), "-nologo", "-v", "q"], check=True)
            return candidate
    raise SystemExit("Godot 4.7.2 console executable not found; set GODOT")


def short(model):
    return model.split("/")[-1].replace(".", "-")


def runs_of(plan):
    """Interleaved order (repetition, condition, side, model) so a partial run still covers every cell evenly."""
    out = []
    for rep in range(1, int(plan["repetitions"]) + 1):
        for c_index, condition in enumerate(plan["conditions"]):
            seed = int(plan["seed_base"]) + 10 * c_index + rep
            for side in plan["model_sides"]:
                for model in plan["models"]:
                    out.append({"match_id": "%s-%s-r%d-%s-%s" % (plan["name"], condition, rep, short(model), side),
                                "model": model, "condition": condition, "model_side": side, "repetition": rep, "seed": seed,
                                "group": "%s-r%d" % (condition, rep)})
    return out


def rules_text(plan, side):
    seconds = float(plan["time_limit_s"])
    return ("You command the %s side. Win by destroying the enemy Construction Center; you lose if yours is destroyed. "
            "The match ends after %g seconds of game time; if both Construction Centers still stand it is a draw. "
            "The simulation pauses while you decide, and you are asked for orders every %d seconds of game time."
            % (side, seconds, int(plan["decision_interval_s"])))


def git_revision():
    try:
        head = subprocess.run(["git", "rev-parse", "HEAD"], cwd=ROOT, capture_output=True, text=True).stdout.strip()
        dirty = bool(subprocess.run(["git", "status", "--porcelain", "--untracked-files=no"], cwd=ROOT, capture_output=True, text=True).stdout.strip())
        return head + ("+dirty" if dirty else "")
    except OSError:
        return "unknown"


def collection_manifest(plan, revision):
    paths = [p for name in ("campaign", "shared", "tools/commander_helper", "tools/experiments")
             for p in (ROOT/name).rglob("*") if p.suffix in (".gd", ".py", ".md")]
    paths += [ROOT/"balance/RTS Buildout.xlsx", ROOT/"planning/two-site-placement-draft.json",
              ROOT/"world/world_save.gd", ROOT/"tools/theatre_physics_forces.gd", ROOT/"project.godot"]
    files = {p.relative_to(ROOT).as_posix(): hashlib.sha256(p.read_bytes()).hexdigest()
             for p in sorted(paths) if p.is_file()}
    result = {"version": "commander-collection-v2", "revision": revision, "plan": plan, "source_sha256": files}
    result["sha256"] = hashlib.sha256(json.dumps(result, sort_keys=True).encode()).hexdigest()
    return result


def wait_for(port, seconds=20):
    deadline = time.time() + seconds
    while time.time() < deadline:
        try:
            with urllib.request.urlopen("http://127.0.0.1:%d/info" % port, timeout=2) as response:
                return json.load(response)
        except OSError:
            time.sleep(0.3)
    raise SystemExit("helper on port %d did not start" % port)


def start_helpers(plan, folder, paid):
    helpers, processes = {}, []
    pricing_file = None
    if paid:
        if not os.environ.get("OPENROUTER_API_KEY"):
            raise SystemExit("--paid needs OPENROUTER_API_KEY in the environment")
        sys.path.insert(0, str(HELPER.parent))
        import preflight
        preflight.MODELS = {"m%d" % i: model for i, model in enumerate(plan["models"])}
        verified = preflight.preflight()
        # A pinned host has its own price: budget against that host's endpoint pricing, not the model's listing.
        for entry in verified["models"].values():
            host = plan.get("providers", {}).get(entry["id"])
            if host:
                with urllib.request.urlopen("https://openrouter.ai/api/v1/models/%s/endpoints" % entry["id"], timeout=30) as response:
                    endpoints = json.load(response)["data"]["endpoints"]
                # The host's endpoints this request can reach: structured outputs, and not an opt-in tier row (e.g.
                # DeepInfra's "/flex": the 2026-11-19 Nemo pilot priced its cap from that cheaper row, so the cap
                # excluded the normal DeepInfra endpoint and every request failed with 404).
                hosts = host if isinstance(host, list) else [host]
                # A host may also be an exact endpoint tag (e.g. "primeintellect/flex"), the only way to reach an opt-in tier row.
                usable = [e for e in endpoints if (e.get("provider_name") in hosts or e.get("tag") in hosts) and "structured_outputs" in e.get("supported_parameters", [])
                          and ("/flex" not in str(e.get("tag", "")) or e.get("tag") in hosts)]
                if any(not any(h in (e.get("provider_name"), e.get("tag")) for e in usable) for h in hosts):
                    raise SystemExit("%s is not served with structured outputs by %s" % (entry["id"], host))
                pinned = max(usable, key=lambda e: float(e["pricing"]["prompt"]) + float(e["pricing"]["completion"]))
                entry["pricing"] = dict(pinned["pricing"], overrides=[e["pricing"] for e in usable])
                for key in ("prompt", "completion", "request"):
                    entry["pricing"][key] = str(max(float(e["pricing"].get(key, 0)) for e in usable))
                entry["provider"] = host
                entry["endpoint_parameters"] = sorted(set.intersection(*(set(e.get("supported_parameters", [])) for e in usable)))
        pricing_file = folder / "preflight.json"
        pricing_file.write_text(json.dumps(verified, indent=2), encoding="utf-8")
        print("preflight ok; key limit remaining:", verified.get("key_limit_remaining"))
    try:
        launch(plan, folder, paid, pricing_file, helpers, processes)
    except BaseException:
        for process in processes:
            process.terminate()
        raise
    return helpers, processes


def check_helper(info, model, paid, max_cost):
    """Refuse a helper that is not the one just started: its replies would be recorded under the wrong model."""
    expected = ("openrouter", model) if paid else ("mock", "mock-" + short(model))
    if (info.get("backend"), info.get("model")) != expected:
        raise SystemExit("unexpected helper for %s: %s" % (model, info))
    if paid and info.get("budget", {}).get("limit") != float(max_cost):
        raise SystemExit("helper budget limit for %s does not match the plan: %s" % (model, info.get("budget")))


def launch(plan, folder, paid, pricing_file, helpers, processes):
    budget = plan.get("budget", {})
    ports = [int(plan.get("helper_port_base", 8771)) + i for i in range(len(plan["models"]))]
    for port in ports:  # Fail before starting anything if another process already owns a port.
        with socket.socket() as probe:
            try:
                probe.bind(("127.0.0.1", port))
            except OSError:
                raise SystemExit("port %d is already in use (a leftover helper?)" % port)
    for i, model in enumerate(plan["models"]):
        port = int(plan.get("helper_port_base", 8771)) + i
        if paid:
            command = [sys.executable, str(HELPER), "--port", str(port), "--backend", "openrouter", "--model", model,
                       "--max-cost", str(budget["per_model_max_cost_usd"][model]), "--max-calls", str(budget["per_model_max_calls"]),
                       "--max-tokens", str(budget.get("max_tokens_by_model", {}).get(model, budget.get("max_tokens", 4096))), "--effort", budget.get("effort_by_model", {}).get(model, budget.get("effort", "medium")),
                       "--pricing-file", str(pricing_file), "--ledger", str(folder / ("budget-%s.json" % short(model)))]
            host = plan.get("providers", {}).get(model)
            if host:
                command += ["--provider", ",".join(host) if isinstance(host, list) else host]
            timeout = budget.get("request_timeout_s", {}).get(model)
            if timeout:
                command += ["--request-timeout", str(timeout)]
        else:
            command = [sys.executable, str(HELPER), "--port", str(port), "--backend", "mock", "--mock-name", "mock-" + short(model)]
        if plan.get("playbook"):
            command += ["--playbook"]
        log = open(folder / ("helper-%s.log" % short(model)), "a", encoding="utf-8")
        processes.append(subprocess.Popen(command, cwd=ROOT, stdout=log, stderr=subprocess.STDOUT))
        helpers[model] = {"port": port, "info": wait_for(port)}
        check_helper(helpers[model]["info"], model, paid, budget["per_model_max_cost_usd"][model] if paid else None)
        if paid:
            # One real call per model before any match: catches a host refusing the request (the Nemo 404s) for ~$0.0001.
            with urllib.request.urlopen("http://127.0.0.1:%d/probe" % port, timeout=200) as response:
                probe = json.load(response)
            print("probe %s: %s" % (model, probe), flush=True)
            if not probe.get("ok"):
                raise SystemExit("probe failed for %s: %s" % (model, probe.get("error")))


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("plan")
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--list", action="store_true", help="print the run matrix and exit")
    mode.add_argument("--dry-run", action="store_true", help="free mock helpers; results go to a separate dry-run file")
    mode.add_argument("--paid", action="store_true", help="real models through OpenRouter, within the plan's caps")
    mode.add_argument("--pilot", action="store_true", help="paid: one short match per model (plan 'pilot') to check order quality")
    parser.add_argument("--limit", type=int, help="run at most this many matches")
    parser.add_argument("--time-limit", type=float, help="override the plan's game-time limit (smoke tests)")
    parser.add_argument("--jobs", type=int, default=1, help="matches played at once (each its own Godot process; helpers are shared)")
    parser.add_argument("--rerun-errors-over", type=float, help="rerun completed matches above this model-error fraction; archive originals")
    args = parser.parse_args()
    if args.rerun_errors_over is not None and not 0 <= args.rerun_errors_over <= 1:
        parser.error("--rerun-errors-over must be between 0 and 1")
    if args.paid and args.time_limit is not None:
        parser.error("--time-limit would record short matches as finished paid results; use --pilot or --dry-run")
    if args.jobs < 1:
        parser.error("--jobs must be at least 1")
    if args.limit is not None and args.limit < 1:
        parser.error("--limit must be at least 1")
    plan_path = Path(args.plan).resolve()
    plan = json.loads(plan_path.read_text(encoding="utf-8"))
    folder = plan_path.parent
    runs = runs_of(plan)
    if args.pilot:
        pilot = plan["pilot"]
        runs = [r for r in runs if r["repetition"] == 1 and r["condition"] == pilot["condition"] and r["model_side"] == pilot["model_side"]]
        args.paid = True
        args.time_limit = args.time_limit or pilot["time_limit_s"]
    if args.list:
        for run in runs:
            print(run["match_id"], "seed", run["seed"], "group", run["group"])
        print("%d runs (%d models x %d conditions x %d sides x %d repetitions)" % (len(runs), len(plan["models"]),
              len(plan["conditions"]), len(plan["model_sides"]), int(plan["repetitions"])))
        return
    results_path = folder / ("pilot-results.jsonl" if args.pilot else "results.jsonl" if args.paid else "dry-run-results.jsonl")
    done = set()
    latest = {}
    if results_path.exists():
        text = results_path.read_text(encoding="utf-8")
        if text and not text.endswith("\n"):
            with open(results_path, "a", encoding="utf-8") as out:
                out.write("\n")  # Keep the next row off a half-written one.
        for line in text.splitlines():
            try:
                row = json.loads(line)
            except json.JSONDecodeError:
                continue  # A run killed mid-write: that match has no result and runs again.
            if row.get("result") and not row.get("error"):
                done.add(row["match_id"])
                latest[row["match_id"]] = row
    prefix = "pilot-" if args.pilot else "" if args.paid else "dry-"
    reruns = set()
    if args.rerun_errors_over is not None:
        for run in runs:
            row = latest.get(prefix + run["match_id"], {})
            decisions = row.get("decisions", {})
            count = decisions.get(run["model_side"], 0) if isinstance(decisions, dict) else decisions
            if count and row.get("model_errors", 0) / count > args.rerun_errors_over:
                reruns.add(prefix + run["match_id"])
        done -= reruns
    todo = [r for r in runs if prefix + r["match_id"] not in done][: args.limit]
    if not todo:
        print("nothing to run: every match in the plan has a result in", results_path.name)
        return
    (folder / "configs").mkdir(exist_ok=True)
    godot = godot_path()
    revision = git_revision()
    manifest = collection_manifest(plan, revision)  # Once: every match of this invocation runs the same source.
    helpers, processes = start_helpers(plan, folder, args.paid)
    try:
        archive = folder / "reruns" / time.strftime("%Y%m%d-%H%M%S")
        if reruns:
            archive.mkdir(parents=True, exist_ok=False)
            shutil.copy2(results_path, archive / results_path.name)
        write_lock = threading.Lock()
        stop = threading.Event()  # Set when a helper's budget cap is reached: no new matches start.

        def play(n, run):
            if stop.is_set():
                return
            match_id = prefix + run["match_id"]
            if match_id in reruns:
                recording = ROOT / "data" / "matches" / match_id
                if recording.exists():
                    shutil.copytree(recording, archive / match_id)
            config = dict(run, match_id=match_id, port=helpers[run["model"]]["port"], mission=plan["mission"],
                          rules=rules_text(plan, run["model_side"]), opponent=plan["opponent"]["personality"],
                          schedule=bool(plan.get("schedule", False)), terrain=plan.get("terrain") == "seeded",
                          time_limit_s=args.time_limit or plan["time_limit_s"])
            config["collection"] = manifest
            config["fire_support_start"] = bool(plan.get("fire_support_start", False))
            config["workbook"] = bool(plan.get("workbook", True))  # The game's balance workbook; false only for built-in values.
            config["rules"] = rules_text({**plan, "time_limit_s": config["time_limit_s"]}, run["model_side"])
            # The game must outlast the helper's worst case for one decision: two requests plus a rate-limit wait each.
            # Waiting less loses a reply already paid for and lets the next decision overlap the old one.
            request_timeout = float(plan.get("budget", {}).get("request_timeout_s", {}).get(run["model"], 180))
            config["timeout_ms"] = int((2 * request_timeout + 35) * 1000)
            # A Godot script error never quits a --script run: stop the match after every decision could have timed out.
            decisions = float(config["time_limit_s"]) / float(plan["decision_interval_s"])
            match_timeout = 600 + 4 * float(config["time_limit_s"]) + decisions * config["timeout_ms"] / 1000
            config_path = folder / "configs" / (match_id + ".json")
            config_path.write_text(json.dumps(config, indent=2), encoding="utf-8")
            print("[%d/%d] %s started" % (n, len(todo), match_id), flush=True)
            started = time.time()
            try:
                completed = subprocess.run([godot, "--headless", "--path", str(ROOT), "--script", "res://tools/experiments/run_match.gd",
                                            "--", "--config", str(config_path)], cwd=ROOT, capture_output=True, text=True, encoding="utf-8",
                                           errors="replace", timeout=match_timeout)
            except subprocess.TimeoutExpired:
                completed = subprocess.CompletedProcess([], -1, "", "match stopped after %.0f s (hung?)" % match_timeout)
            result = next((json.loads(line.split(" ", 1)[1]) for line in completed.stdout.splitlines() if line.startswith("RESULT_JSON ")),
                          {"error": "no result (exit %d): %s" % (completed.returncode, (completed.stderr or completed.stdout)[-400:])})
            row = dict(run)
            row.update({k: v for k, v in result.items() if k != "match_id"})
            row.update(match_id=match_id, mode="pilot" if args.pilot else "paid" if args.paid else "dry-run", revision=revision,
                       helper=result.get("helper") or helpers[run["model"]]["info"],
                       wall_seconds=round(time.time() - started, 1), time_limit_s=config["time_limit_s"], jobs=args.jobs)
            with write_lock:  # One whole line per row, never interleaved with another match's.
                with open(results_path, "a", encoding="utf-8") as out:
                    out.write(json.dumps(row) + "\n")
                print("[%d/%d] %s -> %s decisions %s model errors %s (%.0f s)" % (n, len(todo), match_id, row.get("result", row.get("error")),
                      row.get("decisions"), row.get("model_errors"), row["wall_seconds"]), flush=True)
            if "budget limit" in str(row.get("last_error", "")) and not stop.is_set():
                stop.set()
                print("budget cap reached; no new matches start (running ones finish). Raise the cap in plan.json to continue.", flush=True)

        with ThreadPoolExecutor(max_workers=args.jobs) as pool:
            for future in [pool.submit(play, n, run) for n, run in enumerate(todo, 1)]:
                future.result()  # Re-raise a runner error instead of losing it.
    finally:
        for process in processes:
            process.terminate()


if __name__ == "__main__":
    main()
