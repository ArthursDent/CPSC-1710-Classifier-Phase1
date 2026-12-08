"""Fronts batch: scripted Red against scripted Blue on the fronts start (version 1 step 1, planning/M1.md).

    python tools/fronts_batch.py                              # six strategies, every Red against every Blue
    python tools/fronts_batch.py --red balanced --blue air armor --limit 1200 --jobs 5
    python tools/fronts_batch.py --out outputs/fronts-batch/<stamp> --resume  # finish an interrupted batch

One Godot process per match (tools/fronts_match.gd). Each match's JSON summary goes to
outputs/fronts-batch/<stamp>/<red>-vs-<blue>.json, then results.json, summary.md and the AI review report review.md
(tools/fronts_review.py) for the set. Matches use the balance workbook unless --workbook 0.
Set the GODOT environment variable to use another Godot executable.
"""
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path
import argparse
import json
import os
import re
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'tools'))
from run_regression import GODOT, build_csharp  # noqa: E402

PERSONALITIES = ['balanced', 'infantry_technical', 'armor', 'air', 'turtle', 'infantry_rush', 'helicopter_flank', 'drone_raid']
STRATEGIES = ['infantry_rush', 'armor', 'air', 'helicopter_flank', 'turtle', 'drone_raid']


def run_match(red, blue, limit, folder, workbook=True, resume=False):
    out = folder / f'{red}-vs-{blue}.json'
    log = folder / f'{red}-vs-{blue}.log'
    command = [GODOT, '--headless', '--path', str(ROOT), '--script', 'res://tools/fronts_match.gd', '--',
               f'red={red}', f'blue={blue}', f'limit={limit}', f'out={out.as_posix()}', 'progress=120'] + ([] if workbook else ['workbook=0'])
    started = time.time()
    if resume and out.exists() and log.exists():  # Finished in an earlier, interrupted batch: reuse it.
        code = 0
    else:
        out.unlink(missing_ok=True)
        with open(log, 'w', encoding='utf-8') as handle:
            try:
                code = subprocess.call(command, stdout=handle, stderr=subprocess.STDOUT, timeout=limit * 1.5 + 600)
            except subprocess.TimeoutExpired:
                code = -1
    if code != 0 or not out.exists():
        return {'red': red, 'blue': blue, 'result': 'error', 'code': code, 'wall_seconds': time.time() - started}
    text = log.read_text(encoding='utf-8', errors='replace')
    summary = json.loads(out.read_text(encoding='utf-8'))
    summary['script_errors'] = len(re.findall(r'SCRIPT ERROR:', text))
    return summary


def works(row):
    """Unit-seconds in Trench/Bunker cover at a side's own outposts and at the enemy's (tools/fronts_match.gd)."""
    out = []
    for side in ('red', 'blue'):
        data = row.get('works', {}).get(side, {})
        out.append('/'.join(str(sum(data.get(k, {}).values())) for k in ('own', 'enemy')))
    return '; '.join(out)


def table(rows):
    lines = ['| Red | Blue | Winner | Time s | Lost R/B | Peak R/B | Outpost changes | New buildings R / B | Rejected R/B | Works own/enemy R; B (unit-s) | Script errors |',
             '|---|---|---|---|---|---|---|---|---|---|---|']
    for row in rows:
        if row['result'] == 'error':
            lines.append(f"| {row['red']} | {row['blue']} | error (exit {row.get('code')}) | | | | | | | | |")
            continue
        changes = ', '.join(f"{c['site']}@{round(c['time'])}" for c in row['changes']) or '-'
        rejected = '/'.join(str(sum(row['rejected'][s].values())) for s in ('red', 'blue'))
        lines.append(f"| {row['red']} | {row['blue']} | {row['result']} | {round(row['time'])} | {row['lost']['red']}/{row['lost']['blue']} | "
                     f"{row['peak_fighting']['red']}/{row['peak_fighting']['blue']} | {changes} | "
                     f"{', '.join(row['new_buildings']['red']) or '-'} / {', '.join(row['new_buildings']['blue']) or '-'} | {rejected} | {works(row)} | {row.get('script_errors', 0)} |")
    wins = {k: sum(1 for r in rows if r['result'] == k) for k in ('red', 'blue', 'time_limit', 'error')}
    lines.append('')
    lines.append(f"Red wins {wins['red']}, Blue wins {wins['blue']}, time limit {wins['time_limit']}, errors {wins['error']}.")
    return '\n'.join(lines)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--red', nargs='+', default=STRATEGIES, choices=PERSONALITIES)
    parser.add_argument('--blue', nargs='+', default=STRATEGIES, choices=PERSONALITIES)
    parser.add_argument('--limit', type=float, default=1800.0, help='simulated seconds per match')
    parser.add_argument('--jobs', type=int, default=5)
    parser.add_argument('--out', default='')
    parser.add_argument('--workbook', type=int, default=1, help='0: built-in values instead of the balance workbook')
    parser.add_argument('--resume', action='store_true', help='with --out: keep matches that already have a result there, run the rest')
    parser.add_argument('--no-review', action='store_true', help='skip the AI review report (review.md)')
    args = parser.parse_args()
    folder = Path(args.out) if args.out else ROOT / 'outputs' / 'fronts-batch' / time.strftime('%Y%m%d-%H%M%S')
    folder.mkdir(parents=True, exist_ok=True)
    build_csharp()
    pairs = [(r, b) for r in args.red for b in args.blue]
    print(f'{len(pairs)} matches, {args.jobs} at a time, limit {args.limit:.0f} s -> {folder}', flush=True)
    rows = []
    with ThreadPoolExecutor(max_workers=args.jobs) as pool:
        futures = {pool.submit(run_match, r, b, args.limit, folder, bool(args.workbook), args.resume): (r, b) for r, b in pairs}
        for future in as_completed(futures):
            row = future.result()
            rows.append(row)
            print(f"[{len(rows)}/{len(pairs)}] {row['red']} vs {row['blue']}: {row['result']}"
                  f"{' at %d s' % row['time'] if 'time' in row else ''} ({row.get('wall_seconds', 0):.0f} s wall)", flush=True)
    rows.sort(key=lambda r: (PERSONALITIES.index(r['red']), PERSONALITIES.index(r['blue'])))
    (folder / 'results.json').write_text(json.dumps(rows, indent=2), encoding='utf-8')
    text = table(rows)
    (folder / 'summary.md').write_text(text + '\n', encoding='utf-8')
    print(text)
    if not args.no_review:
        import fronts_review
        review = folder / 'review.md'
        review.write_text(fronts_review.build(folder, bool(args.workbook)), encoding='utf-8')
        print(f'AI review report: {review}')
    return 0 if all(r['result'] != 'error' for r in rows) else 1


if __name__ == '__main__':
    sys.exit(main())
