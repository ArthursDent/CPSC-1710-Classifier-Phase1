"""Gate 2 / Collection v2: unified plan-driven model runner over Original, Two-site and Fronts.

Supports both Cartesian plans (maps x models x sides x opponents x difficulties x starts) and
group-scheduled plans (plan["groups"] with per-group map, seed, start, opponent, difficulty,
playbook, partition, and time_limit_s).

  python tools/model_runner/run.py plan.json --list
  python tools/model_runner/run.py plan.json --dry-run [--limit N] [--time-limit S] [--jobs N]
  python tools/model_runner/run.py plan.json --paid --out <dir> [--stage pilot|main] [--jobs N]
"""
import argparse, hashlib, itertools, json, os, subprocess, sys, threading, time, urllib.request
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'tools/experiments'))
import run_experiment as exp
sys.path.insert(0, str(ROOT / 'tools/fronts_pilot'))
import run as fronts  # RULES, inspect_recording for Fronts recordings


sys.path.insert(0, str(ROOT / 'tools/commander_helper'))
from budget import replace_with_retry


class BudgetLedger:
    """Thread-safe persistent cumulative spend ledger enforcing per-model, per-stage, and total caps."""

    def __init__(self, path: Path, budget_spec: dict):
        self.path = Path(path)
        self.spec = dict(budget_spec or {})
        self._lock = threading.Lock()
        self.data = {
            'total_spent_usd': 0.0,
            'spent_by_model': {},
            'spent_by_stage': {},
            'entries': [],
        }
        if self.path.exists():
            self.data = json.loads(self.path.read_text(encoding='utf-8'))

    def _save_unlocked(self):
        self.path.parent.mkdir(parents=True, exist_ok=True)
        pending = self.path.with_suffix('.tmp')
        pending.write_text(json.dumps(self.data, indent=2) + '\n', encoding='utf-8')
        replace_with_retry(pending, self.path)

    def save(self):
        with self._lock:
            self._save_unlocked()

    def check_can_launch(self, model: str, stage: str):
        with self._lock:
            total_cap = self.spec.get('total_max_cost_usd')
            if total_cap is not None and self.data['total_spent_usd'] >= float(total_cap):
                raise ValueError(f"Total budget cap reached: ${self.data['total_spent_usd']:.4f} >= ${float(total_cap):.4f}")
            stage_caps = self.spec.get('stage_max_cost_usd') or {}
            if stage in stage_caps:
                spent_s = float(self.data['spent_by_stage'].get(stage, 0.0))
                if spent_s >= float(stage_caps[stage]):
                    raise ValueError(f"Stage '{stage}' budget cap reached: ${spent_s:.4f} >= ${float(stage_caps[stage]):.4f}")
            model_caps = self.spec.get('per_model_max_cost_usd') or {}
            if model in model_caps:
                spent_m = float(self.data['spent_by_model'].get(model, 0.0))
                if spent_m >= float(model_caps[model]):
                    raise ValueError(f"Model '{model}' budget cap reached: ${spent_m:.4f} >= ${float(model_caps[model]):.4f}")

    def record(self, match_id: str, model: str, stage: str, spent_usd: float):
        spent = max(0.0, float(spent_usd or 0.0))
        with self._lock:
            self.data['total_spent_usd'] = round(float(self.data['total_spent_usd']) + spent, 6)
            self.data['spent_by_model'][model] = round(float(self.data['spent_by_model'].get(model, 0.0)) + spent, 6)
            self.data['spent_by_stage'][stage] = round(float(self.data['spent_by_stage'].get(stage, 0.0)) + spent, 6)
            self.data['entries'].append({'match_id': match_id, 'model': model, 'stage': stage, 'spent_usd': round(spent, 6)})
            self._save_unlocked()


def fingerprint(plan):
    """Collection manifest plus the sources this runner and its map adapters run from."""
    frozen = exp.collection_manifest(plan, exp.git_revision())
    for folder in ['world', 'tools/fronts_pilot', 'tools/model_runner', 'tools/strategy_maps']:
        for path in (ROOT / folder).rglob('*'):
            if path.suffix in ['.gd', '.py', '.tscn', '.json']:
                frozen['source_sha256'][path.relative_to(ROOT).as_posix()] = hashlib.sha256(path.read_bytes()).hexdigest()
    frozen.pop('sha256')
    frozen['sha256'] = hashlib.sha256(json.dumps(frozen, sort_keys=True).encode()).hexdigest()
    return frozen


def inspect(cell, row):
    """Recording provenance: manifest matches the cell, model decisions are 10 s apart and match the result."""
    folder = ROOT / 'data/matches' / cell['match_id']
    manifest = json.loads((folder / 'manifest.json').read_text(encoding='utf-8'))
    for key, want in [('model_side', cell['model_side']), ('opponent', cell['opponent']), ('start_preset', cell['start'])]:
        if manifest.get(key) != want:
            raise ValueError('manifest %s is %r, expected %r' % (key, manifest.get(key), want))
    if manifest['collection']['sha256'] != row['collection_sha256']:
        raise ValueError('manifest collection fingerprint differs from the frozen one')
    if cell['map'] == 'fronts':
        return fronts.inspect_recording(folder, row, model_side=cell['model_side'])
    rows = [json.loads(l) for l in (folder / 'decisions.jsonl').read_text(encoding='utf-8').splitlines()]
    mine = [r for r in rows if r.get('side') == cell['model_side']]
    if len(mine) != row['decisions'][cell['model_side']] or not mine:
        raise ValueError('model decision count does not match the result')
    times = [r['context']['time'] for r in mine]
    if any(abs(b - a - 10) > 0.06 for a, b in zip(times, times[1:])):
        raise ValueError('model cadence is not 10 simulated seconds')
    if any(r['observation']['side'] != cell['model_side'] for r in mine):
        raise ValueError('model observation has the wrong faction')
    if manifest.get('capture_spatial') and any(not r['observation'].get('spatial') for r in mine):
        raise ValueError('Missing spatial-v1 capture on model decision')
    return dict(model_decisions=len(mine))


def cells(plan, stage=None):
    lineup = json.loads((Path(__file__).parent / 'lineup.json').read_text(encoding='utf-8'))['models']
    unknown = [m for m in plan['models'] if m not in lineup and not m.startswith('scripted:')]
    if unknown:
        raise SystemExit('Models missing from tools/model_runner/lineup.json: %s' % unknown)

    if 'groups' in plan:
        sides = plan.get('model_sides', ['blue', 'red'])
        for grp in plan['groups']:
            partition = grp.get('partition', 'pilot')
            grp_stage = 'pilot' if partition == 'pilot' else 'main'
            if stage and grp_stage != stage:
                continue
            for model, side in itertools.product(plan['models'], sides):
                if grp['map'] == 'fronts' and model.startswith('scripted:'):
                    continue  # fronts_pilot/match.gd only takes a helper-backed model.
                cell = {
                    'group': grp['group'],
                    'partition': partition,
                    'stage': grp_stage,
                    'pilot': partition == 'pilot',
                    'map': grp['map'],
                    'model': model,
                    'model_side': side,
                    'opponent': grp['opponent'],
                    'difficulty': grp['difficulty'],
                    'start': grp['start'],
                    'seed': int(grp['seed']),
                    'playbook': bool(grp.get('playbook', False)),
                    'time_limit_s': float(grp.get('time_limit_s', plan.get('time_limit_s', 900))),
                }
                cell['match_id'] = '-'.join([plan['name'], grp['group'], exp.short(model).replace(':', '-'), side])
                yield cell
        return

    keys = ['map', 'model', 'model_side', 'opponent', 'difficulty', 'start']
    plural = dict(map='maps', model='models', model_side='model_sides', opponent='opponents', difficulty='difficulties', start='starts')
    for values in itertools.product(*[plan[plural[k]] for k in keys]):
        cell = dict(zip(keys, values))
        if cell['map'] == 'fronts' and cell['model'].startswith('scripted:'):
            continue  # fronts_pilot/match.gd only takes a helper-backed model.
        cell['seed'] = int(plan.get('seed', 2711))
        cell['playbook'] = bool(plan.get('playbook', False))
        cell['time_limit_s'] = float(plan.get('time_limit_s', 900))
        cell['group'] = cell.get('group', '')
        cell['partition'] = 'pilot'
        cell['stage'] = 'pilot'
        cell['pilot'] = True
        cell['match_id'] = '-'.join([plan['name'], cell['map'], exp.short(cell['model']).replace(':', '-'), cell['model_side'],
                                     cell['opponent'], cell['difficulty'], cell['start']])
        yield cell


def _fronts_rules(side: str, seconds: float) -> tuple[str, str]:
    if side == 'red':
        mission = 'Command Red to capture both enemy outposts while defending your own.'
        rules = (fronts.RULES
                 .replace('You command Blue', 'You command Red')
                 .replace('you lose if Red holds both of yours.', 'you lose if Blue holds both of yours.')
                 .replace('300 simulated seconds', '%g simulated seconds' % seconds))
        return mission, rules
    mission = 'Command Blue to capture both enemy outposts while defending your own.'
    rules = fronts.RULES.replace('300 simulated seconds', '%g simulated seconds' % seconds)
    return mission, rules


def play(plan, cell, helpers, folder, frozen, paid=False):
    recording = ROOT / 'data/matches' / cell['match_id']
    if recording.exists():
        raise SystemExit('Refusing to overwrite recording %s' % recording)
    seconds = float(cell.get('time_limit_s', plan.get('time_limit_s', 900)))
    playbook = bool(cell.get('playbook', False))
    helper_key = (cell['model'], playbook)
    port = helpers.get(helper_key, helpers.get(cell['model'], {})).get('port', 0)
    is_pilot = bool(cell.get('pilot', True)) or not paid
    training_eligible = bool(paid and not cell.get('pilot', True))
    config = dict(
        cell,
        port=port,
        seed=int(cell.get('seed', plan.get('seed', 2711))),
        time_limit_s=seconds,
        seconds=seconds,
        pilot=is_pilot,
        training_eligible=training_eligible,
        capture_spatial=True,
        mission=plan.get('mission', 'Defeat the enemy commander.'),
        rules=exp.rules_text({"decision_interval_s": 10, **plan, "time_limit_s": seconds}, cell['model_side']) if cell['map'] != 'fronts' else '',
        timeout_ms=395000,
        collection=frozen,
    )
    env = dict(os.environ)
    if cell['map'] == 'fronts':
        mission, rules = _fronts_rules(cell['model_side'], seconds)
        config.update(opponent_difficulty=cell['difficulty'], mission=mission, rules=rules)
    path = folder / 'configs' / (cell['match_id'] + '.json')
    path.parent.mkdir(exist_ok=True)
    path.write_text(json.dumps(config, indent=2), encoding='utf-8')
    if cell['map'] == 'fronts':
        env['FRONTS_PILOT_CONFIG'] = str(path)
        command = ['--script', 'res://tools/fronts_pilot/match.gd']
    else:
        command = ['--script', 'res://tools/model_runner/match.gd', '--', '--config', str(path)]
    if fingerprint(plan)['sha256'] != frozen['sha256']:
        raise SystemExit('Sources changed before match launch')
    timeout_s = (1800 if paid else 180) + 4 * int(seconds)
    try:
        done = subprocess.run([exp.godot_path(), '--headless', '--path', str(ROOT)] + command, cwd=ROOT, env=env, capture_output=True,
                              text=True, encoding='utf-8', errors='replace', timeout=timeout_s)
    except subprocess.TimeoutExpired:
        return dict(cell, error='match wall timeout (%ds)' % timeout_s, timed_out=True,
                    collection_sha256=frozen['sha256'], match_id=cell['match_id'])
    row = next((json.loads(l.split(' ', 1)[1]) for l in done.stdout.splitlines() if l.startswith('RESULT_JSON ')),
               dict(error='no result (exit %d): %s' % (done.returncode, (done.stderr or done.stdout)[-300:])))
    row = dict(cell, **row, collection_sha256=frozen['sha256'])
    if 'error' not in row:
        try:
            row['execution'] = inspect(cell, row)
            if fingerprint(plan)['sha256'] != frozen['sha256']:
                raise ValueError('Sources changed during match')
        except (OSError, ValueError, KeyError) as error:
            row['recording_error'] = str(error)
    row['match_id'] = cell['match_id']
    return row


def split_budget(plan, todo, live_models, regimes):
    """Per-regime budgets whose per-model caps sum to at most the plan's cap (cells-in-todo proportional)."""
    budget = plan.get('budget') or {}
    costs = budget.get('per_model_max_cost_usd')
    if len(regimes) < 2 or not costs:
        return {}
    calls = budget.get('per_model_max_calls')
    out = {pb: dict(budget, per_model_max_cost_usd={}) for pb in regimes}
    pool_calls = {pb: [] for pb in regimes}
    for m in live_models:
        counts = [sum(1 for c in todo if c['model'] == m and bool(c.get('playbook', False)) == pb) for pb in regimes]
        total = sum(counts)
        if not total or m not in costs:
            continue
        micro = round(float(costs[m]) * 1e6)
        left_usd, left_calls = micro, (int(calls) if calls is not None else None)
        active = [i for i, n in enumerate(counts) if n]
        for i in active:
            last = i == active[-1]  # exact remainder on the last regime, so shares never sum past the cap
            usd = left_usd if last else micro * counts[i] // total
            n_calls = None if calls is None else left_calls if last else int(calls) * counts[i] // total
            left_usd -= usd
            if calls is not None:
                left_calls -= n_calls
                pool_calls[regimes[i]].append(n_calls)
            out[regimes[i]]['per_model_max_cost_usd'][m] = usd / 1e6
    for pb in regimes:  # launch() takes one per-model call cap for the pool: use the smallest share
        if calls is not None and pool_calls[pb]:
            out[pb]['per_model_max_calls'] = min(pool_calls[pb])
    return out


def start_helper_pools(plan, todo, folder, paid):
    """Start separate helper pools for playbook=False and playbook=True regimes present in todo."""
    live_models = [m for m in plan['models'] if not m.startswith('scripted:')]
    if not live_models:
        return {}, []
    regimes = sorted({bool(c.get('playbook', False)) for c in todo})
    base_port = int(plan.get('helper_port_base', 19071))
    helpers, processes = {}, []
    budgets = split_budget(plan, todo, live_models, regimes)
    for idx, pb in enumerate(regimes):
        pool_models = [m for m in live_models if any(c['model'] == m and bool(c.get('playbook', False)) == pb for c in todo)]
        if not pool_models:
            continue
        sub_plan = dict(plan, models=pool_models, playbook=pb, helper_port_base=base_port + idx * 20)
        if budgets:
            sub_plan['budget'] = budgets[pb]
        sub_folder = folder / ('helpers-pb-' + ('on' if pb else 'off'))
        sub_folder.mkdir(exist_ok=True)
        h_map, procs = exp.start_helpers(sub_plan, sub_folder, paid)
        processes.extend(procs)
        for m, info in h_map.items():
            helpers[(m, pb)] = info
    return helpers, processes


def run_cells(plan, todo, helpers, folder, frozen, ledger, paid=False, jobs=1):
    """Run cells sequentially (jobs=1) or concurrently (jobs>1) with thread-safe ledger and JSONL output."""
    jobs = max(1, int(jobs))
    (folder / 'configs').mkdir(parents=True, exist_ok=True)
    results_lock = threading.Lock()
    stop_event = threading.Event()
    stop_errors = []

    charged_seen = {}

    def _helper_charged(cell):
        info = helpers.get((cell['model'], bool(cell.get('playbook', False))))
        if not info:
            return None
        try:
            with urllib.request.urlopen('http://127.0.0.1:%d/info' % info['port'], timeout=5) as reply:
                return float(json.load(reply)['budget']['charged'])
        except (OSError, ValueError, KeyError, TypeError):
            return None

    def _spent_since(cell, row):
        """Spend from the helper's own reservation ledger, so timeouts and crashed matches still count."""
        charged = _helper_charged(cell)
        if charged is None:
            return row.get('model_spent', 0.0)
        key = (cell['model'], bool(cell.get('playbook', False)))
        with results_lock:
            delta = max(0.0, charged - charged_seen.get(key, charged))
            charged_seen[key] = charged
        return delta

    if paid:
        for cell in todo:
            key = (cell['model'], bool(cell.get('playbook', False)))
            if key not in charged_seen:
                charged_seen[key] = _helper_charged(cell) or 0.0

    def _run_one(cell):
        if (ROOT / 'data/matches' / cell['match_id']).exists():
            with results_lock:
                print(cell['match_id'], 'skipped (already recorded)', flush=True)
            return 0
        if stop_event.is_set():
            return 0
        if paid:
            try:
                ledger.check_can_launch(cell['model'], cell.get('stage', 'pilot'))
            except ValueError as err:
                stop_event.set()
                with results_lock:
                    stop_errors.append(str(err))
                    print(cell['match_id'], 'stopped:', err, flush=True)
                return 1
        try:
            row = play(plan, cell, helpers, folder, frozen, paid=paid)
        except SystemExit:
            raise
        except Exception as error:  # the match may already have spent money: still book it
            row = dict(cell, error='runner exception: %s: %s' % (type(error).__name__, error), match_id=cell['match_id'])
        ledger.record(cell['match_id'], cell['model'], cell.get('stage', 'pilot'), _spent_since(cell, row))
        is_err = int('error' in row or 'recording_error' in row)
        with results_lock:
            with open(folder / 'results.jsonl', 'a', encoding='utf-8') as out:
                out.write(json.dumps(row) + '\n')
            print(row['match_id'], row.get('result', row.get('error')), row.get('recording_error', 'recording ok'),
                  'decisions', row.get('decisions'), flush=True)
        return is_err

    failed = 0
    if jobs == 1:
        for cell in todo:
            failed += _run_one(cell)
            if stop_event.is_set():
                break
    else:
        with ThreadPoolExecutor(max_workers=jobs) as pool:
            futures = [pool.submit(_run_one, cell) for cell in todo]
            for fut in as_completed(futures):
                failed += fut.result()
    return failed, stop_errors


def main():
    parser = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    parser.add_argument('plan')
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument('--list', action='store_true')
    mode.add_argument('--dry-run', action='store_true')
    mode.add_argument('--paid', action='store_true')
    parser.add_argument('--stage', choices=('pilot', 'main'), default=None)
    parser.add_argument('--out', type=Path, default=None, help='Persistent output/ledger directory (required for --paid)')
    parser.add_argument('--limit', type=int)
    parser.add_argument('--time-limit', type=float)
    parser.add_argument('--jobs', type=int, default=1, help='Number of concurrent matches (default: 1)')
    args = parser.parse_args()
    if args.jobs < 1:
        parser.error('--jobs must be at least 1')
    plan_path = Path(args.plan).resolve()
    plan = json.loads(plan_path.read_text(encoding='utf-8'))
    todo = list(cells(plan, stage=args.stage))[:args.limit]
    if args.list:
        print('\n'.join(c['match_id'] for c in todo), '\n%d cells' % len(todo), sep='')
        return 0
    if args.time_limit:
        for c in todo:
            c['time_limit_s'] = float(args.time_limit)
        plan['time_limit_s'] = float(args.time_limit)
    if args.paid:
        if args.out is None:
            raise SystemExit('--paid requires --out <dir> for a persistent cumulative budget ledger')
        budget = plan.get('budget') or {}
        if not budget.get('total_max_cost_usd') or not budget.get('per_model_max_cost_usd'):
            raise SystemExit('--paid requires budget.total_max_cost_usd and budget.per_model_max_cost_usd in the plan')
        folder = args.out.resolve()
        folder.mkdir(parents=True, exist_ok=True)
    else:
        folder = args.out.resolve() if args.out else (plan_path.parent / ('dry-' + str(time.time_ns())))
        folder.mkdir(parents=True, exist_ok=True)

    ledger = BudgetLedger(folder / 'budget-ledger.json', plan.get('budget') or {})
    frozen = fingerprint(plan)
    collection_path = folder / 'collection.json'
    if collection_path.exists():
        prev = json.loads(collection_path.read_text(encoding='utf-8'))
        if prev.get('sha256') != frozen['sha256']:
            raise SystemExit('Existing collection.json fingerprint differs; use a fresh --out directory')
    else:
        collection_path.write_text(json.dumps(frozen, indent=2), encoding='utf-8')

    helpers, processes = start_helper_pools(plan, todo, folder, args.paid)
    failed = 0
    stop_errors = []
    try:
        failed, stop_errors = run_cells(plan, todo, helpers, folder, frozen, ledger, paid=args.paid, jobs=args.jobs)
    finally:
        for process in processes:
            process.terminate()
    if stop_errors:
        print('Budget cap stop:', '; '.join(stop_errors), flush=True)
    return 1 if (failed or stop_errors) else 0


if __name__ == '__main__':
    sys.exit(main())
