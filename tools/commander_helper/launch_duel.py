"""Launch a visible, zero-cost two-mock spectator game. Never uses API keys.

Real-model helpers can later be started separately and selected through
Godot's --model-duel --blue-port=... --red-port=... arguments.
"""
import argparse
import json
import os
from pathlib import Path
import shutil
import socket
import subprocess
import sys
import time
import urllib.request
import uuid

ROOT = Path(__file__).resolve().parents[2]


def find_godot():
    """Build the C# assembly and return the Godot .NET executable."""
    godot = Path(os.environ["LOCALAPPDATA"]) / "Programs/GodotMono/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64.exe"
    if not godot.exists():
        raise RuntimeError(f"Godot 4.7.2 .NET not found at {godot}")
    subprocess.run(["dotnet", "build", str(ROOT / "Modern Drone RTS.csproj"), "-nologo", "-v", "q"], check=True)
    return str(godot)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--smoke-test", action="store_true", help="check the visible launcher, then close after 240 frames")
    parser.add_argument("--real", action="store_true", help="run pinned Haiku versus GPT mini using OpenRouter")
    parser.add_argument("--budget", type=float, help="total local USD guard, split equally across both helpers")
    parser.add_argument("--prepare-only", action="store_true", help="verify helper identities and limits without starting the game or making model calls")
    parser.add_argument("--fronts", action="store_true", help="run on the Fronts map instead of the single-site duel map")
    parser.add_argument("--template", choices=["fronts", "ridge_pass"], default="", help="map template (implies fronts duel mode)")
    parser.add_argument("--use-backup-key", action="store_true", help="use OPENROUTER_API_KEY_BACKUP instead of OPENROUTER_API_KEY")
    parser.add_argument("--capture-dir", default="", help="directory to save sim-synced JPG frames and summary.json")
    parser.add_argument("--capture-interval", type=float, default=0.2, help="simulated seconds between captured frames")
    parser.add_argument("--movie", default="", help="capture silky-smooth fixed-FPS AVI via Godot MovieWriter (disables per-frame JPG stall)")
    parser.add_argument("--movie-fps", type=int, default=30, help="fixed FPS for --movie capture (default 30)")
    parser.add_argument("--auto-quit", action="store_true", help="exit automatically when the match ends")
    parser.add_argument("--speed", type=float, default=1.0, help="spectator simulation speed multiplier")
    parser.add_argument("--resolution", default="", help="window resolution WxH (defaults to 1280x720 when capturing)")
    parser.add_argument("--record-match", action="store_true", help="record the single-site duel and its checkpoints")
    parser.add_argument("--start", default="", help="Fronts starting preset (e.g. combined_arms, start_4)")
    parser.add_argument("--brief", default="", help="custom mission brief passed to both model commanders on Fronts")
    parser.add_argument("--time-limit", type=float, default=0, help="Fronts match length in simulated seconds (0 = no limit)")
    parser.add_argument("--blue-port", type=int, default=8766, help="local port for Blue helper")
    parser.add_argument("--red-port", type=int, default=8765, help="local port for Red helper")
    parser.add_argument("--red-model", default="", help="override Red OpenRouter model ID for --real")
    parser.add_argument("--blue-model", default="", help="override Blue OpenRouter model ID for --real")
    parser.add_argument("--effort", choices=["off", "low", "medium", "high"], default="low", help="reasoning effort for --real")
    parser.add_argument("--max-tokens", type=int, default=4096, help="output token limit per call for --real")
    parser.add_argument("--playbook", action="store_true", help="enable situational playbook hints on both helpers")
    args = parser.parse_args()
    if args.real and (args.budget is None or not 0 < args.budget < float("inf")):
        parser.error("--real requires a positive finite --budget")
    if args.real and args.smoke_test:
        parser.error("Use --prepare-only for a free real-provider configuration check")
    if args.template:
        args.fronts = True
    template = args.template or "fronts"
    if args.fronts and args.record_match:
        parser.error("--record-match is available for single-site duels")
    if args.use_backup_key:
        backup = os.environ.get("OPENROUTER_API_KEY_BACKUP", "").strip()
        if not backup:
            raise RuntimeError("OPENROUTER_API_KEY_BACKUP is not set")
        os.environ["OPENROUTER_API_KEY"] = backup
    godot = find_godot()
    ports = {"blue": args.blue_port, "red": args.red_port}
    # Fail before launching anything if another helper owns either port.
    for port in ports.values():
        with socket.socket() as probe:
            probe.bind(("127.0.0.1", port))
    processes = []
    logs = []
    (ROOT / "outputs").mkdir(exist_ok=True)
    models = {side: side + "-mock" for side in ports}
    run_dir = ROOT / "outputs"
    pricing_file = None
    if args.real:
        from preflight import preflight, MODELS
        selected = dict(MODELS)
        if args.red_model:
            selected["red"] = args.red_model
        if args.blue_model:
            selected["blue"] = args.blue_model
        verified = preflight(selected)
        if verified["key_limit_remaining"] is not None and verified["key_limit_remaining"] < args.budget:
            raise RuntimeError("Remaining key allowance is below the requested budget")
        models = selected
        run_dir = ROOT / "outputs" / ("real-duel-" + uuid.uuid4().hex[:10])
        run_dir.mkdir()
        pricing_file = run_dir / "preflight.json"
        pricing_file.write_text(json.dumps(verified, indent=2), encoding="utf-8")
        prompt_cap = 100000 if args.fronts else 60000
        (ROOT / "outputs/current-real-duel.json").write_text(json.dumps({"run_dir": str(run_dir),
            "models": models, "budget_total": args.budget, "budget_per_side": args.budget / 2,
            "max_calls_per_side": 200, "max_output_tokens": args.max_tokens, "max_prompt_bytes": prompt_cap,
            "effort": args.effort, "playbook": args.playbook}, indent=2), encoding="utf-8")
    try:
        for side, port in ports.items():
            log = (run_dir / ("duel-%s-helper.log" % side)).open("w", encoding="utf-8")
            logs.append(log)
            helper_args = ["--backend", "mock", "--port", str(port), "--mock-delay", "0.4", "--mock-name", models[side]]
            if args.real:
                helper_args = ["--backend", "openrouter", "--model", models[side], "--port", str(port),
                    "--max-cost", str(args.budget / 2), "--max-calls", "200", "--max-tokens", str(args.max_tokens),
                    "--max-prompt-bytes", str(prompt_cap), "--effort", args.effort,
                    "--pricing-file", str(pricing_file), "--ledger", str(run_dir / (side + "-budget.json"))]
            if args.playbook:
                helper_args.append("--playbook")
            process = subprocess.Popen(
                [sys.executable, str(Path(__file__).with_name("helper.py"))] + helper_args,
                cwd=ROOT, stdout=log, stderr=subprocess.STDOUT,
                creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
            processes.append(process)
            deadline = time.monotonic() + 10
            while True:
                if process.poll() is not None:
                    raise RuntimeError("%s helper exited; see outputs/duel-%s-helper.log" % (side, side))
                try:
                    with urllib.request.urlopen("http://127.0.0.1:%d/info" % port, timeout=0.5) as response:
                        info = json.load(response)
                    if info.get("backend") != ("openrouter" if args.real else "mock") or info.get("model") != models[side]:
                        raise RuntimeError("Unexpected helper identity; refusing to launch")
                    if args.real and info.get("budget", {}).get("limit") != args.budget / 2:
                        raise RuntimeError("Helper budget guard does not match requested limit")
                    break
                except OSError:
                    if time.monotonic() >= deadline:
                        raise RuntimeError("Timed out waiting for %s mock helper" % side)
                    time.sleep(0.05)
        if args.prepare_only:
            print("READY: both helper identities and limits verified; no model calls made")
            return 0
        print("Watching BLUE %s versus RED %s. %s" % (models["blue"], models["red"],
            ("Local total budget guard $%.2f ($%.2f per side)." % (args.budget, args.budget / 2)) if args.real else "No model calls or charges."), flush=True)
        print("Space pauses; WASD / middle drag / wheel move the camera. Close the game to stop helpers.")
        command = [godot, "--path", str(ROOT)]
        res = args.resolution or ("1280x720" if (args.capture_dir or args.movie) else "")
        if res:
            command += ["--windowed", "--resolution", res]
        if args.movie:
            movie_path = Path(args.movie).resolve()
            movie_path.parent.mkdir(parents=True, exist_ok=True)
            command += ["--write-movie", str(movie_path), "--fixed-fps", str(args.movie_fps)]
        game_log = run_dir / "duel-launcher.log"
        command += ["--log-file", str(game_log)]
        if args.smoke_test:
            command += ["--quit-after", "240"]
        command += ["--"]
        if args.fronts:
            command += ["--two-site-map-dev", "--site=blue_north", "--template=" + template]
            if args.start:
                command += ["--start=" + args.start]
            if args.brief:
                command += ["--brief=" + args.brief]
            if args.time_limit > 0:
                command += ["--time-limit=%g" % args.time_limit]
            if args.capture_dir:
                cap_path = Path(args.capture_dir).resolve()
                cap_path.mkdir(parents=True, exist_ok=True)
                command += ["--capture-dir=" + str(cap_path), "--capture-interval=%g" % args.capture_interval]
                if args.movie:
                    command.append("--no-jpg-frames")
            if args.auto_quit:
                command.append("--auto-quit")
            if args.speed != 1.0:
                command += ["--speed=%g" % args.speed]
        command += ["--model-duel", "--blue-port=%d" % ports["blue"], "--red-port=%d" % ports["red"]]
        if args.record_match:
            command.append("--record-match")
        result = subprocess.call(command, cwd=ROOT)
        if args.capture_dir and args.real:
            cap_path = Path(args.capture_dir).resolve()
            for side in ("blue", "red"):
                ledger = run_dir / (side + "-budget.json")
                if ledger.exists():
                    shutil.copy2(ledger, cap_path / (side + "-budget.json"))
        if args.smoke_test and result == 0:
            text = game_log.read_text(encoding="utf-8")
            if "SCRIPT ERROR:" in text or "ERROR:" in text:
                raise RuntimeError("Game reported an error; see outputs/duel-launcher.log")
            for side in ports:
                text = (ROOT / "outputs" / ("duel-%s-helper.log" % side)).read_text(encoding="utf-8")
                if " orders " not in text:
                    raise RuntimeError("%s helper did not complete a decision" % side)
            print("PASS: visible launcher started both mocks and both completed decisions; zero paid calls")
        return result
    finally:
        for process in processes:
            if process.poll() is None:
                process.terminate()
                try:
                    process.wait(timeout=3)
                except subprocess.TimeoutExpired:
                    process.kill()
                    process.wait()
        for log in logs:
            log.close()


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, RuntimeError) as error:
        print("Cannot start model duel: %s" % error, file=sys.stderr)
        sys.exit(1)
