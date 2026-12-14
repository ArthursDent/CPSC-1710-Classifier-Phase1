"""One fronts GPT-OSS-20B pilot, persistent $1 cap. --dry-run uses only a free mock helper."""
import argparse
import importlib.util
import json
import os
import shutil
from pathlib import Path
import sys
import time

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'tools'))
import run_regression as checks

spec = importlib.util.spec_from_file_location('fronts_experiments', ROOT / 'tools/experiments/run_experiment.py')
experiment = importlib.util.module_from_spec(spec)
spec.loader.exec_module(experiment)
MODEL = 'openai/gpt-oss-20b'
PLAN = dict(name='fronts-pilot-gptoss-20261129', models=[MODEL], providers={MODEL: 'Darkbloom'},
            helper_port_base=18971, model_side='blue', opponent='balanced', time_limit_s=300, decision_interval_s=10,
            budget=dict(per_model_max_cost_usd={MODEL: 1.0}, per_model_max_calls=40, max_tokens=8192,
                        effort='low', request_timeout_s={MODEL: 180}))
RULES = ('You command Blue on the 10 x 6 km fronts map. Win by holding both enemy outposts; '
         'you lose if Red holds both of yours. An unopposed infantry formation captures an outpost after 30 seconds. '
         'The rear hub supplies your two forward outposts. Your sites share one economy; production is hauled. '
         'This pilot ends after 300 simulated seconds or an outpost victory. The simulation pauses while you decide. '
         'Decisions occur at t=0 and every 10 simulated seconds. Use only your faction observations and offered legal orders. '
         'An order accepted now may still fail or be interrupted later. There are no extra pilot grants.')


def fingerprint(plan):
    frozen = experiment.collection_manifest(plan, experiment.git_revision())
    for folder in ['world', 'shared', 'tools/fronts_pilot']:
        for path in (ROOT / folder).rglob('*'):
            if path.suffix in ['.gd', '.py', '.tscn', '.json']:
                frozen['source_sha256'][path.relative_to(ROOT).as_posix()] = experiment.hashlib.sha256(path.read_bytes()).hexdigest()
    frozen.pop('sha256')
    frozen['sha256'] = experiment.hashlib.sha256(json.dumps(frozen, sort_keys=True).encode()).hexdigest()
    return frozen


def save_status(recording, value):
    path = recording / 'recording-status.json'
    pending = path.with_suffix('.tmp')
    pending.write_text(json.dumps(value, indent=2) + '\n', encoding='utf-8')
    pending.replace(path)


def inspect_recording(recording, result, model_side=None):
    manifest = json.loads((recording / 'manifest.json').read_text(encoding='utf-8')) if (recording / 'manifest.json').exists() else {}
    side = model_side or manifest.get('model_side', 'blue')
    decisions = [json.loads(line) for line in (recording / 'decisions.jsonl').read_text().splitlines()]
    model_rows = [row for row in decisions if row.get('side') == side]
    if len(model_rows) != result['decisions'][side] or not model_rows:
        raise ValueError('Model decision recording count does not match the result')
    times = [row['context']['time'] for row in model_rows]
    if any(abs(b - a - 10) > 0.06 for a, b in zip(times, times[1:])):
        raise ValueError('Model cadence is not 10 simulated seconds')
    if side == 'blue':
        if any(row['observation']['side'] != 'blue' or any(u['id'].startswith('E_') or u['id'].startswith('E-')
                                                         for u in row['observation']['own']['units']) for row in model_rows):
            raise ValueError('Model own-unit observations have the wrong faction')
    else:
        if any(row['observation']['side'] != 'red' for row in model_rows):
            raise ValueError('Model own-unit observations have the wrong faction')
    if manifest.get('capture_spatial') and any(not row['observation'].get('spatial') for row in model_rows):
        raise ValueError('Missing spatial-v1 capture on Fronts decision')
    if any('MAP BRIEFING' not in row['provider']['usage']['prompt']['system'] for row in model_rows):
        raise ValueError('A model decision was sent without the map briefing')
    for row in model_rows:
        prompt = row['provider']['usage']['prompt']
        compacted = json.loads(prompt['user'].split('OBSERVATION:\n')[1].split('\nLEGAL ORDERS:')[0])
        # Godot's HTTP JSON and recorder JSON use slightly different float precision.
        def rounded(value):
            if isinstance(value, dict):
                return {k: ([round(p[0]), round(p[1])] if k == 'position' and isinstance(p, list) else rounded(p))
                        for k, p in value.items()}
            if isinstance(value, list):
                return [rounded(item) for item in value]
            return round(float(value), 6) if isinstance(value, float) else value
        for key in ('outposts', 'holds', 'waypoints'):
            if key not in compacted or rounded(compacted[key]) != rounded(row['observation'].get(key)):
                raise ValueError('Prompt omitted factual observation field: ' + key)
        has_breach_action = any(o.get('type') == 'breach' for o in row.get('available_actions', {}).get('orders', []))
        if has_breach_action:
            if 'breaches' not in compacted or rounded(compacted['breaches']) != rounded(row['observation'].get('breaches')):
                raise ValueError('Prompt omitted factual observation field: breaches')
        elif row['observation'].get('breaches'):
            expected_counts = {}
            for b in row['observation']['breaches']:
                obj = b.get('objective', 'unknown') if isinstance(b, dict) else 'unknown'
                expected_counts[obj] = expected_counts.get(obj, 0) + 1
            if compacted.get('breaches_summary') != expected_counts:
                raise ValueError('Prompt omitted factual observation field: breaches_summary')
        if '## Scenario reference' not in prompt['system']:
            raise ValueError('Prompt system omitted Scenario reference')
        if 'STATE SUMMARY:' not in prompt['user']:
            raise ValueError('Prompt user omitted STATE SUMMARY')
        if 'breach' not in prompt['schema']['properties']['orders']['items']['properties']['type']['enum']:
            raise ValueError('Prompt schema omitted breach')
        if 'build_pipeline' not in prompt['schema']['properties']['orders']['items']['properties']['type']['enum']:
            raise ValueError('Prompt schema omitted build_pipeline')
        if 'woods' not in prompt['schema']['properties']['orders']['items']['properties']['route']['anyOf'][0]['enum']:
            raise ValueError('Prompt schema omitted woods route')
    executions = [json.loads(line) for line in (recording / 'execution.jsonl').read_text().splitlines()]
    initial = [row for row in executions if row.get('side') == side and 'type' not in row]
    expected = sum(len(row['decision']['orders']) for row in model_rows)
    if len(initial) != expected:
        raise ValueError('Missing model execution records')
    outcomes = [json.loads(line) for line in (recording / 'outcome.jsonl').read_text().splitlines()]
    if not outcomes or not outcomes[-1].get('final') or outcomes[-1]['result'] != result['result']:
        raise ValueError('Missing final outcome')
    return dict(decisions=len(model_rows), accepted=sum(r['status'] == 'accepted' for r in initial),
                rejected=sum(r['status'] == 'rejected' for r in initial), decision_times=times)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument('--paid', action='store_true')
    mode.add_argument('--dry-run', action='store_true')
    parser.add_argument('--cleanup', action='store_true', help='with --dry-run: delete the mock evidence and recording after a clean pass')
    parser.add_argument('--opponent-difficulty', choices=('easy', 'medium', 'hard'), default='easy')
    args = parser.parse_args(argv)
    name = PLAN['name'] if args.paid else PLAN['name'] + '-mock-' + str(time.time_ns())
    folder = ROOT / 'outputs' / name
    clean = False
    if folder.exists():
        raise SystemExit('Pilot evidence/ledger already exists; refusing another allowance or overwrite')
    recording = ROOT / 'data/matches' / name
    if recording.exists():
        raise SystemExit('Pilot recording already exists; refusing overwrite')
    plan = dict(PLAN, name=name, time_limit_s=300 if args.paid else 20)
    folder.mkdir(parents=True)
    frozen = fingerprint(plan)
    (folder / 'plan.json').write_text(json.dumps(plan, indent=2))
    (folder / 'collection.json').write_text(json.dumps(frozen, indent=2))
    helpers, processes = experiment.start_helpers(plan, folder, args.paid)
    try:
        info = helpers[MODEL]['info']
        if args.paid and (info.get('provider') != 'Darkbloom' or info.get('effort') != 'low' or info['budget']['max_calls'] != 40):
            raise ValueError('Helper provider/effort/call cap differs from the pilot plan')
        seconds = plan['time_limit_s']
        config = dict(match_id=name, port=helpers[MODEL]['port'], seconds=seconds,
                      opponent_difficulty=args.opponent_difficulty,
                      mission='Command Blue to capture both enemy outposts while defending your own.',
                      rules=RULES.replace('300 simulated seconds', f'{seconds} simulated seconds'), collection=frozen)
        config_path = folder / 'config.json'
        config_path.write_text(json.dumps(config, indent=2))
        recording.mkdir(parents=True)
        save_status(recording, dict(match_id=name, recording_status='running', training_eligible=False))
        if fingerprint(plan) != frozen:
            raise ValueError('Pilot sources changed before launch')
        os.environ['FRONTS_PILOT_CONFIG'] = str(config_path)
        print(f'Starting {"PAID $1 capped" if args.paid else "FREE mock"} fronts pilot; model Blue vs balanced Red; {seconds} simulated seconds', flush=True)
        run = checks.run_suite('test_fronts_pilot', ROOT / 'tools/fronts_pilot/match.gd', folder, timeout=2400 if args.paid else 180)
        content = (folder / 'test_fronts_pilot.log').read_text(encoding='utf-8', errors='replace')
        result_lines = [line for line in content.splitlines() if line.startswith('RESULT_JSON ')]
        result = json.loads(result_lines[-1].split(' ', 1)[1]) if result_lines else dict(error='No completed result')
        complete = run['passed'] and result.get('match_id') == name and not result.get('model_errors') and 'error' not in result
        if complete:
            try:
                result['execution'] = inspect_recording(recording, result)
            except (OSError, ValueError, KeyError) as error:
                result['recording_error'] = str(error)
                complete = False
        result.update(model=MODEL if args.paid else 'mock-gpt-oss-20b', recording_status='complete' if complete else 'interrupted' if run['timed_out'] else 'failed',
                      training_eligible=False, run=run, collection_sha256=frozen['sha256'])
        (folder / 'result.json').write_text(json.dumps(result, indent=2) + '\n')
        save_status(recording, result)
        print(json.dumps(result), flush=True)
        clean = complete and args.cleanup and not args.paid
        return 0 if complete else 1
    finally:
        os.environ.pop('FRONTS_PILOT_CONFIG', None)
        for process in processes:
            process.terminate()
            process.wait(timeout=10)
        if clean:
            shutil.rmtree(recording, ignore_errors=True)
            shutil.rmtree(folder, ignore_errors=True)


if __name__ == '__main__':
    sys.exit(main())
