"""Free six-strategy scripted batches on Original, Two-site and Fronts.

python tools/strategy_batch.py --maps original two_site --out outputs/strategy-batch/prepared --resume
python tools/strategy_batch.py --maps original two_site fronts --mirrors-only --limit 120 --jobs 3 --out outputs/strategy-batch/smoke
python tools/strategy_batch.py --maps original two_site fronts --difficulties easy medium hard --starts start_1 start_2 start_3 start_4 --out outputs/strategy-batch/gate1
"""
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path
import argparse
import hashlib
import json
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'tools'))
from run_regression import GODOT, _has_fatal_marker, _terminate_tree, build_csharp

STRATEGIES = ['infantry_rush', 'armor', 'air', 'helicopter_flank', 'turtle', 'drone_raid']
MAPS = ['original', 'two_site', 'fronts']
DIFFICULTIES = ['easy', 'medium', 'hard']
STARTS = ['start_1', 'start_2', 'start_3', 'start_4']


def _match_stem(map_name, red, blue, difficulty='easy', start='start_1', blue_difficulty=None):
    b_diff = blue_difficulty or difficulty
    if difficulty == 'easy' and b_diff == 'easy' and start == 'start_1':
        return f'{map_name}-{red}-vs-{blue}'
    diff_tag = difficulty if difficulty == b_diff else f'{difficulty}_vs_{b_diff}'
    return f'{map_name}-{diff_tag}-{start}-{red}-vs-{blue}'


def _parse_difficulty_pair(text):
    parts = [p.strip() for p in text.split(':')]
    if len(parts) != 2 or parts[0] not in DIFFICULTIES or parts[1] not in DIFFICULTIES:
        raise ValueError(f'Invalid difficulty pair {text!r}; expected red:blue from {DIFFICULTIES}')
    return parts[0], parts[1]


def _difficulty_sort_key(label):
    if label in DIFFICULTIES:
        return (0, DIFFICULTIES.index(label), 0)
    if '/' in label:
        red, blue = label.split('/', 1)
        if red in DIFFICULTIES and blue in DIFFICULTIES:
            return (1, DIFFICULTIES.index(red), DIFFICULTIES.index(blue))
    return (2, 0, 0)


def _row_difficulty(row):
    diff = row.get('difficulty')
    if isinstance(diff, dict):
        red = diff.get('red', 'easy')
        blue = diff.get('blue', red)
        return red if red == blue else f'{red}/{blue}'
    return str(diff or 'easy')


def _row_start(row):
    return str(row.get('start_preset') or 'start_1')


def fingerprint():
    paths = [ROOT / 'balance/RTS Buildout.xlsx', Path(__file__).resolve(), ROOT / 'tools/fronts_match.gd']
    for folder in ['campaign', 'shared', 'world', 'simulation', 'tools/strategy_maps', 'tools/two_site_review']:
        paths.extend(p for p in (ROOT / folder).rglob('*') if p.suffix in ['.gd', '.tscn', '.json'])
    return {p.relative_to(ROOT).as_posix(): hashlib.sha256(p.read_bytes()).hexdigest() for p in sorted(set(paths))}


def run_match(map_name, red, blue, limit, seed, folder, resume, wall_timeout, difficulty='easy', start='start_1', red_flags='', blue_flags='', blue_difficulty=None):
    b_diff = blue_difficulty or difficulty
    stem = _match_stem(map_name, red, blue, difficulty, start, b_diff)
    out, log = folder / (stem + '.json'), folder / (stem + '.log')
    if resume and out.exists() and log.exists():
        try:
            row = json.loads(out.read_text(encoding='utf-8'))
        except (OSError, ValueError):
            row = {}
        if row.get('result') in ['red', 'blue', 'time_limit', 'draw'] and not _has_fatal_marker(log.read_text(encoding='utf-8', errors='replace')):
            row.setdefault('map', map_name)
            row.setdefault('difficulty', {'red': difficulty, 'blue': b_diff})
            row.setdefault('start_preset', start)
            return row
    script = 'tools/fronts_match.gd' if map_name == 'fronts' else 'tools/strategy_maps/match.gd'
    command = [GODOT, '--headless', '--path', str(ROOT), '--script', 'res://' + script, '--',
               f'map={map_name}', f'red={red}', f'blue={blue}',
               f'red_difficulty={difficulty}', f'blue_difficulty={b_diff}', f'start={start}',
               f'seed={seed}', f'limit={limit}', f'out={out.as_posix()}', f'id={folder.name}-{stem}', 'progress=120']
    if red_flags:
        command.append(f'red_flags={red_flags}')
    if blue_flags:
        command.append(f'blue_flags={blue_flags}')
    out.unlink(missing_ok=True)
    started = time.monotonic()
    error = ''
    with log.open('w', encoding='utf-8') as handle:
        process = subprocess.Popen(command, stdout=handle, stderr=subprocess.STDOUT, cwd=ROOT)
        try:
            while process.poll() is None:
                time.sleep(0.25)
                if _has_fatal_marker(log.read_text(encoding='utf-8', errors='replace')):
                    error = 'Godot script error'
                    break
                if time.monotonic() - started > wall_timeout:
                    error = 'Wall timeout'
                    break
        finally:
            if process.poll() is None:
                _terminate_tree(process)
            process.wait(timeout=15)
    if error or process.returncode or not out.exists():
        row = dict(map=map_name, red=red, blue=blue, difficulty={'red': difficulty, 'blue': b_diff},
                   start_preset=start, seed=seed, limit=limit, result='error',
                   error=error or f'Exit {process.returncode}; completed result {out.exists()}')
    else:
        row = json.loads(out.read_text(encoding='utf-8'))
        row.update(map=map_name, seed=seed)
        row.setdefault('difficulty', {'red': difficulty, 'blue': b_diff})
        row.setdefault('start_preset', start)
        if _has_fatal_marker(log.read_text(encoding='utf-8', errors='replace')):
            row.update(result='error', error='Godot script error')
    row['wall_seconds'] = round(time.monotonic() - started, 2)
    out.write_text(json.dumps(row, indent=2) + '\n', encoding='utf-8')
    return row


def summary(rows):
    lines = ['# Six-strategy map batches', '',
             'Targets: 30-70% non-mirror wins per strategy; fewer than 20% time limits. Each pairing is one observation.', '',
             '| Map | Complete | Red wins | Blue wins | Time limits | Errors |', '|---|---:|---:|---:|---:|---:|']
    for map_name in MAPS:
        group = [r for r in rows if r['map'] == map_name]
        if not group:
            continue
        counts = {key: sum(r['result'] == key for r in group) for key in ['red', 'blue', 'time_limit', 'error']}
        lines.append(f"| {map_name} | {len(group) - counts['error']} | {counts['red']} | {counts['blue']} | {counts['time_limit']} | {counts['error']} |")
    lines += ['', '| Map | Strategy | Non-mirror wins / games | Red wins / games | Blue wins / games | Rejected orders |',
              '|---|---|---:|---:|---:|---:|']
    for map_name in MAPS:
        for name in STRATEGIES:
            games = [(r, side) for r in rows if r['map'] == map_name and r['result'] != 'error'
                     for side in ['red', 'blue'] if r[side] == name]
            if not games:
                continue
            non_mirrors = [(r, side) for r, side in games if r['red'] != r['blue']]
            score = lambda cells: f"{sum(r['result'] == side for r, side in cells)}/{len(cells)}"
            rejected = sum(sum(r.get('rejected', {}).get(side, {}).values()) for r, side in games)
            lines.append(f"| {map_name} | {name} | {score(non_mirrors)} | {score([(r, s) for r, s in games if s == 'red'])} | {score([(r, s) for r, s in games if s == 'blue'])} | {rejected} |")
    diff_labels = sorted({_row_difficulty(r) for r in rows}, key=_difficulty_sort_key)
    slices = {(_row_difficulty(r), _row_start(r)) for r in rows}
    if slices and slices != {('easy', 'start_1')}:
        lines += ['', '## By difficulty and start', '',
                  '| Map | Difficulty | Start | Complete | Red wins | Blue wins | Time limits | Errors |',
                  '|---|---|---|---:|---:|---:|---:|---:|']
        for map_name in MAPS:
            for diff in diff_labels:
                for start in STARTS:
                    group = [r for r in rows if r['map'] == map_name and _row_difficulty(r) == diff and _row_start(r) == start]
                    if not group:
                        continue
                    counts = {key: sum(r['result'] == key for r in group) for key in ['red', 'blue', 'time_limit', 'error']}
                    lines.append(f"| {map_name} | {diff} | {start} | {len(group) - counts['error']} | {counts['red']} | {counts['blue']} | {counts['time_limit']} | {counts['error']} |")
        lines += ['', '## Strategy breakdown by difficulty and start', '',
                  '| Map | Difficulty | Start | Strategy | Non-mirror wins / games | Red wins / games | Blue wins / games | Rejected orders |',
                  '|---|---|---|---|---:|---:|---:|---:|']
        for map_name in MAPS:
            for diff in diff_labels:
                for start in STARTS:
                    cell = [r for r in rows if r['map'] == map_name and _row_difficulty(r) == diff and _row_start(r) == start and r['result'] != 'error']
                    if not cell:
                        continue
                    for name in STRATEGIES:
                        games = [(r, side) for r in cell for side in ['red', 'blue'] if r[side] == name]
                        if not games:
                            continue
                        non_mirrors = [(r, side) for r, side in games if r['red'] != r['blue']]
                        score = lambda cells: f"{sum(r['result'] == side for r, side in cells)}/{len(cells)}"
                        rejected = sum(sum(r.get('rejected', {}).get(side, {}).values()) for r, side in games)
                        lines.append(f"| {map_name} | {diff} | {start} | {name} | {score(non_mirrors)} | {score([(r, s) for r, s in games if s == 'red'])} | {score([(r, s) for r, s in games if s == 'blue'])} | {rejected} |")
    asym_rows = [r for r in rows if r['result'] != 'error' and '/' in _row_difficulty(r)]
    if asym_rows:
        tier_rank = {name: idx for idx, name in enumerate(DIFFICULTIES)}
        pair_keys = sorted({tuple(sorted(_row_difficulty(r).split('/', 1), key=lambda x: tier_rank.get(x, -1), reverse=True))
                            for r in asym_rows})
        lines += ['', '## Difficulty head-to-head', '',
                  '| Map | Matchup | Complete | Higher wins | Lower wins | Time limits | Higher Outpost-s | Lower Outpost-s |',
                  '|---|---|---:|---:|---:|---:|---:|---:|']
        for hi, lo in pair_keys:
            for map_name in MAPS + ['ALL']:
                group = [r for r in asym_rows
                         if (map_name == 'ALL' or r['map'] == map_name)
                         and set(_row_difficulty(r).split('/', 1)) == {hi, lo}]
                if not group:
                    continue
                hi_wins = lo_wins = tls = 0
                hi_os, lo_os = [], []
                for r in group:
                    rd, bd = _row_difficulty(r).split('/', 1)
                    hi_side, lo_side = ('red', 'blue') if rd == hi else ('blue', 'red')
                    if r['result'] == hi_side:
                        hi_wins += 1
                    elif r['result'] == lo_side:
                        lo_wins += 1
                    elif r['result'] == 'time_limit':
                        tls += 1
                    os_map = r.get('outpost_seconds', {})
                    if hi_side in os_map and lo_side in os_map:
                        hi_os.append(os_map[hi_side])
                        lo_os.append(os_map[lo_side])
                hi_os_s = f'{round(sum(hi_os) / len(hi_os))}' if hi_os else '-'
                lo_os_s = f'{round(sum(lo_os) / len(lo_os))}' if lo_os else '-'
                lines.append(f"| {map_name} | {hi} vs {lo} | {len(group)} | {hi_wins} | {lo_wins} | {tls} | {hi_os_s} | {lo_os_s} |")
    if any(r.get('army_hp') or r.get('outpost_seconds') for r in rows if r['result'] != 'error'):
        lines += ['', '## Scoring telemetry (mean Army HP @300/600/900s & Outpost-seconds)', '',
                  '| Map | Difficulty | Start | Strategy | Mean HP @300s | Mean HP @600s | Mean HP @900s | Mean Outpost-s |',
                  '|---|---|---|---|---:|---:|---:|---:|']
        for map_name in MAPS:
            for diff in diff_labels:
                for start in STARTS:
                    cell = [r for r in rows if r['map'] == map_name and _row_difficulty(r) == diff and _row_start(r) == start and r['result'] != 'error']
                    if not cell:
                        continue
                    for name in STRATEGIES:
                        games = [(r, side) for r in cell for side in ['red', 'blue'] if r[side] == name]
                        if not games:
                            continue
                        def _mean_hp(cp):
                            vals = [r['army_hp'][cp][side] for r, side in games if cp in r.get('army_hp', {})]
                            return f'{round(sum(vals) / len(vals))}' if vals else '-'
                        os_vals = [r['outpost_seconds'][side] for r, side in games if side in r.get('outpost_seconds', {})]
                        os_mean = f'{round(sum(os_vals) / len(os_vals))}' if os_vals else '-'
                        lines.append(f"| {map_name} | {diff} | {start} | {name} | {_mean_hp('300')} | {_mean_hp('600')} | {_mean_hp('900')} | {os_mean} |")
    lines += ['', 'Per-match JSON contains decisions, rejected-order reasons and resource/army timelines. ',
              'Original uses the matched accelerated fixture plus a connected oil chain on each side; Two-site uses ',
              'the opposing southern review fixture with equal Bulldozers. Fronts uses its existing world runner. ',
              'These results describe their declared batch starts, not ordinary new-game balance.']
    return '\n'.join(lines) + '\n'


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--maps', nargs='+', choices=MAPS, default=MAPS)
    parser.add_argument('--red', nargs='+', choices=STRATEGIES, default=STRATEGIES)
    parser.add_argument('--blue', nargs='+', choices=STRATEGIES, default=STRATEGIES)
    parser.add_argument('--difficulties', nargs='+', choices=DIFFICULTIES, default=['easy'])
    parser.add_argument('--difficulty-pairs', nargs='+', default=[],
                        help='Asymmetric red:blue difficulty pairs, e.g. hard:easy easy:hard (overrides --difficulties)')
    parser.add_argument('--starts', nargs='+', choices=STARTS, default=['start_1'])
    parser.add_argument('--red-flags', default='', help='Comma-separated ablation toggles for Red, e.g. active_defense=0,tempo_economy=1')
    parser.add_argument('--blue-flags', default='', help='Comma-separated ablation toggles for Blue')
    parser.add_argument('--mirrors-only', action='store_true')
    parser.add_argument('--limit', type=float, default=1800)
    parser.add_argument('--seed', type=int, default=1, help='Fronts currently supports its existing fixed seed 1 only')
    parser.add_argument('--jobs', type=int, default=3)
    parser.add_argument('--wall-timeout', type=float, default=3600)
    parser.add_argument('--out', required=True)
    parser.add_argument('--resume', action='store_true')
    args = parser.parse_args(argv)
    if min(args.limit, args.jobs, args.wall_timeout) <= 0 or ('fronts' in args.maps and args.seed != 1):
        parser.error('positive limits/jobs required; Fronts supports only seed 1')
    args.maps = list(dict.fromkeys(args.maps))
    args.red = list(dict.fromkeys(args.red))
    args.blue = list(dict.fromkeys(args.blue))
    args.difficulties = list(dict.fromkeys(args.difficulties))
    args.starts = list(dict.fromkeys(args.starts))
    if args.difficulty_pairs:
        try:
            diff_pairs = list(dict.fromkeys(_parse_difficulty_pair(p) for p in args.difficulty_pairs))
        except ValueError as exc:
            parser.error(str(exc))
    else:
        diff_pairs = [(d, d) for d in args.difficulties]
    pairs = [(m, rd, bd, s, r, b)
             for m in args.maps
             for rd, bd in diff_pairs
             for s in args.starts
             for r in args.red
             for b in args.blue
             if not args.mirrors_only or r == b]
    if not pairs:
        parser.error('No matching strategy pairs selected')
    build_csharp()
    folder = Path(args.out).resolve()
    folder.mkdir(parents=True, exist_ok=True)
    manifest = dict(maps=args.maps, red=args.red, blue=args.blue, difficulties=args.difficulties,
                    starts=args.starts, mirrors_only=args.mirrors_only,
                    limit=args.limit, seed=args.seed, source_sha256=fingerprint())
    if args.difficulty_pairs:
        manifest['difficulty_pairs'] = [f'{rd}:{bd}' for rd, bd in diff_pairs]
    if args.red_flags:
        manifest['red_flags'] = args.red_flags
    if args.blue_flags:
        manifest['blue_flags'] = args.blue_flags
    manifest_path = folder / 'manifest.json'
    if manifest_path.exists():
        previous = json.loads(manifest_path.read_text(encoding='utf-8'))
        if not args.resume or previous != manifest:
            parser.error('Output already exists or sources/settings differ; choose a new folder or resume the unchanged batch')
    elif args.resume and list(folder.glob('*.json')):
        parser.error('Cannot resume results without a manifest')
    manifest_path.write_text(json.dumps(manifest, indent=2) + '\n', encoding='utf-8')
    rows = []
    print(f'{len(pairs)} scripted matches, {args.jobs} jobs -> {folder}', flush=True)
    with ThreadPoolExecutor(max_workers=args.jobs) as pool:
        futures = [pool.submit(run_match, m, r, b, args.limit, args.seed, folder, args.resume, args.wall_timeout, rd, s, args.red_flags, args.blue_flags, *([] if rd == bd else [bd]))
                   for m, rd, bd, s, r, b in pairs]
        for future in as_completed(futures):
            row = future.result()
            rows.append(row)
            (folder / 'results.json').write_text(json.dumps(rows, indent=2) + '\n', encoding='utf-8')
            (folder / 'summary.md').write_text(summary(rows), encoding='utf-8')
            print(f"[{len(rows)}/{len(pairs)}] {row['map']} [{_row_difficulty(row)}/{_row_start(row)}] {row['red']} vs {row['blue']}: {row['result']}", flush=True)
    return int(any(r['result'] == 'error' for r in rows))


if __name__ == '__main__':
    sys.exit(main())
