"""Fronts AI review report: one self-contained Markdown file for an outside AI to review a fronts batch.

    python tools/fronts_review.py outputs/fronts-batch/<stamp>            # writes <stamp>/review.md
    python tools/fronts_review.py outputs/fronts-batch/<stamp> --out review.md --workbook 0

Joins the batch's per-match JSON (tools/fronts_match.gd, with timelines) with the numbers the game uses, the merged
fronts personalities and the fronts map at the start (tools/fronts_review_data.gd, run once into the batch folder as
review_data.json). The goal stated to the reviewer: several viable strategies, by changing workbook numbers,
personalities or the map. tools/fronts_batch.py calls this after every batch.
"""
from pathlib import Path
import argparse
import json
import math
import subprocess
import sys
from datetime import date

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'tools'))
from run_regression import GODOT  # noqa: E402

SIDES = ('red', 'blue')
VIABLE = (0.30, 0.70)  # A strategy is viable when it wins this share of its non-mirror matches.
SHORT = {'infantry': 'inf', 'technical': 'tech', 'engineer': 'eng', 'engineer_technical': 'engtech', 'bulldozer': 'dozer',
         'cargo_truck': 'truck', 'drone_infantry': 'droneinf', 'artillery_105': 'art105', 'anti_armor': 'AT'}

BRIEF = """\
## 1. What we want from you

You are reviewing headless matches of a modern-warfare RTS (Godot). Two scripted AI commanders, each with a
*personality* (a strategy), play the one-player "fronts" map against each other: every personality as Red against every
personality as Blue, once each.

**Goal:** several viable strategies to win. A strategy counts as viable when it wins between {lo:.0%} and {hi:.0%} of
its non-mirror matches, and no single strategy should beat all the others. We also want both sides to win about equally
often (the map is meant to be mirrored), few time-limit draws, and matches that are decided by play rather than by one
early trade.

**Levers you may change.** For each proposal, name exactly which of these it uses:
1. **Workbook numbers** (`balance/RTS Buildout.xlsx`): unit, building and works stats, and the settings in section 6.
   These are the numbers the game plays with. Settings give their workbook cell; unit stats are in the unit's block on
   the tab named in section 6.
2. **AI personalities** (section 5): the keys of each personality's settings. Keep the personalities distinct, so each
   still plays a recognisably different strategy. You may propose a new personality or a new key (describe the
   behaviour); new behaviour needs code.
3. **The map** (section 7): outpost and hub positions and spacing, deposits, woods, roads. Map changes cost the most;
   propose them when numbers and personalities cannot fix the problem.

Rules the designer has already decided are listed in section 2 as **fixed**. Do not propose changing them; if you think
one is the cause, say so as a question.

**How to answer.** Start with a short diagnosis of what decides these matches today (which strategy wins, why, and
when). Then give your proposals as a JSON block in this form, most important first, followed by any notes:

```json
{{"proposals": [{{"id": "P1", "lever": "workbook | personality | map | code",
   "target": "e.g. Vehicle Information Sheet / Abrams Tank / Cost, or personality.turtle.push_after, or map.outpost spacing",
   "current": "value now", "proposed": "new value",
   "why": "the mechanism, with the matches that show it (e.g. armor-vs-turtle)",
   "expected_effect": "which matchups should move and which way", "risk": "what it could break"}}],
 "experiments": ["batches or probes that would settle an open question"],
 "questions": ["anything you need from the designer"]}}
```

Prefer a few changes with a clear mechanism over many small ones, and say which proposals depend on each other.
Each pair was run once, so a single result can be noise; weigh patterns across matchups more than any one match.
"""

RULES = """\
## 2. The game, as these matches play it

**Map and win.** 10 x 6 km. Each side has a rear hub (all production and the shared economy) 3.5 km behind its two
forward outposts (north and south), joined by built roads. Infantry standing in an enemy outpost's take zone (the middle
of its trench) for 30 s unopposed capture it. **Holding both enemy outposts wins.** A lost own outpost can be retaken.

**Economy.** Both sides start with the same gold, population and stock (section 6). Gold comes from a flat base income,
a flat amount per held outpost (`fronts_base_income`, `outpost_gold`; each held outpost also adds population), and
Miners hauling from Gold Mines and deposits. Steel (needed for Abrams and some other units) comes only by import trade
through an Embassy, which a personality must build. Population limits recruiting.

**Outposts.** Each has a trench, a bunker at each end and a Logistics Center; only defensive works may be built there.

**Combat (fixed rules).**
- Direct fire does 1x from a ground formation's front 90 degrees, `flank_side_damage` from the sides,
  `flank_rear_damage` from the rear.
- Accuracy is full out to `full_accuracy_range` of weapon range, falling linearly to `max_range_accuracy` at maximum
  range.
- Stopped infantry in a trench get dug-in protection. One squad in a bunker takes 25% of enemy fire, and it keeps the
  bunker while it holds it.
- Infantry that stand still in woods for the settle time get 30% cover; vehicles get no woods cover.
- Aimed fire suppresses (capped at 50% for infantry) and pins; area fire is for unseen targets.
- Smoke blocks sight and fire; a commander sees only what its own units see.

**Known asymmetry (fixed for now).** Blue's factories deliver through Cargo Trucks (8 free trucks; units and goods are
hauled from producers), while Red's production is instant. Blue also has an Export Hub on its map edge; Red does not.
Otherwise the start is mirrored east-west.

**The commanders.** Both sides run the same scripted commander code with a personality. Each decision it:
1. keeps its Miners and engineers up;
2. buys its unit mix, filling the biggest gap first (it waits and saves when the next unit needs materials that are
   on the way);
3. scouts once with a Technical;
4. masses at its staging point, which is the take zone of its own outpost nearest the target;
5. attacks the nearest enemy-held outpost once its home strength reaches `attack_at` HP and the match time is past
   `push_after`;
6. withdraws a wave that falls below `withdraw_at` of its starting HP, regroups and goes again.

Idle rifle squads near a held outpost stand in its works (`hold_works`).
Fronts strategies add explicit support missions and breaching, hub pickup and flank landings, independent Apache/jet
sorties, and supplied UAV raids against observed valuable targets. They can buy up to two S300s after sighting aircraft.
"""

KEYS = """\
Keys: `attack_at` home HP needed to launch a wave; `push_after` earliest wave (s); `withdraw_at` share of a wave's HP at
which it pulls back; `builds` units queued per decision; `miners`/`engineers` kept; `mix` target unit ratio (filled by
biggest gap, among units the side can build); `trade` supplier and batch kept in stock (Steel); `focus` replaces the mix
(armor: Abrams/Bradley/BMP-2/infantry); `air` builds the helicopter supply chain; `jets` adds an Air Factory and F18s;
`transport` reserves hub infantry for a single Chinook flank lift; `siege` builds the Artillery Facility;
`breach` adds a Breacher and smoke support; `raid` builds and allocates the UAV Factory; `rush` uses early flanking routes;
`hold_works` idle rifles stand in held outposts' works; `works`/`garrison`/`expand` are old-map keys (empty or unused on
fronts). Units a side cannot build here (for example 105 mm artillery without an Artillery Factory) are skipped.
"""


def load(path):
    return json.loads(Path(path).read_text(encoding='utf-8'))


def metres(data, units):
    return units * data['map']['metres_per_unit']


def dist(a, b):
    return math.hypot(a[0] - b[0], a[1] - b[1])


def army(kinds):
    return ' '.join(f"{SHORT.get(k, k)}{n}" for k, n in sorted(kinds.items(), key=lambda kv: -kv[1])) or '-'


def spent(built, products):
    return round(sum(products.get(kind, {}).get('cost', 0) * n for kind, n in built.items()))


def personality_stats(rows, products):
    names = sorted({r['red'] for r in rows} | {r['blue'] for r in rows})
    out = []
    for name in names:
        s = {'name': name, 'red_w': 0, 'red_n': 0, 'blue_w': 0, 'blue_n': 0, 'nm_w': 0, 'nm_n': 0, 'draws': 0,
             'win_times': [], 'lost': 0, 'killed': 0, 'gold': 0, 'own_works': 0, 'enemy_works': 0, 'games': 0}
        for r in rows:
            for side, other in (('red', 'blue'), ('blue', 'red')):
                if r[side] != name or r['result'] == 'error':
                    continue
                s['games'] += 1
                s[side + '_n'] += 1
                won = r['result'] == side
                s[side + '_w'] += won
                if r['red'] != r['blue']:
                    s['nm_n'] += 1
                    s['nm_w'] += won
                s['draws'] += r['result'] == 'time_limit'
                if won:
                    s['win_times'].append(r['time'])
                s['lost'] += r['lost'][side]
                s['killed'] += r['lost'][other]
                s['gold'] += spent(r['built'][side], products)
                w = r.get('works', {}).get(side, {})
                s['own_works'] += sum(w.get('own', {}).values())
                s['enemy_works'] += sum(w.get('enemy', {}).values())
        out.append(s)
    return out


def verdict(s):
    if s['nm_n'] == 0:
        return '-'
    share = s['nm_w'] / s['nm_n']
    if share > VIABLE[1]:
        return '**dominant**'
    if share < VIABLE[0]:
        return '**not viable**'
    return 'viable'


def results_section(rows, products, folder):
    names = sorted({r['red'] for r in rows} | {r['blue'] for r in rows})
    lines = ['## 3. Results', '']
    counts = {k: sum(1 for r in rows if r['result'] == k) for k in ('red', 'blue', 'time_limit', 'error')}
    limit = rows[0].get('limit', '?') if rows else '?'
    lines.append(f"{len(rows)} matches, time limit {limit} s simulated. Red won {counts['red']}, Blue {counts['blue']}, "
                 f"time limit {counts['time_limit']}, errors {counts['error']}.")
    lines.append('')
    lines.append('### 3.1 Strategies')
    lines.append('')
    lines.append('| Personality | Non-mirror wins | Verdict | As Red | As Blue | Draws | Median win time s | '
                 'Units lost / killed | Gold into units (all games) | Works use own / at enemy (unit-s) |')
    lines.append('|---|---|---|---|---|---|---|---|---|---|')
    for s in personality_stats(rows, products):
        times = sorted(s['win_times'])
        median = round(times[len(times) // 2]) if times else '-'
        lines.append(f"| {s['name']} | {s['nm_w']}/{s['nm_n']} | {verdict(s)} | {s['red_w']}/{s['red_n']} | "
                     f"{s['blue_w']}/{s['blue_n']} | {s['draws']} | {median} | {s['lost']} / {s['killed']} | {s['gold']} | "
                     f"{s['own_works']} / {s['enemy_works']} |")
    lines.append('')
    lines.append('### 3.2 Win matrix (rows: Red personality, columns: Blue personality; winner and seconds)')
    lines.append('')
    lines.append('| Red \\ Blue | ' + ' | '.join(names) + ' |')
    lines.append('|---|' + '---|' * len(names))
    by = {(r['red'], r['blue']): r for r in rows}
    for red in names:
        cells = []
        for blue in names:
            r = by.get((red, blue))
            if r is None:
                cells.append('')
            elif r['result'] == 'error':
                cells.append('error')
            else:
                win = {'red': 'R', 'blue': 'B', 'time_limit': 'draw'}[r['result']]
                cells.append(f"{win} {round(r['time'])}")
        lines.append(f"| {red} | " + ' | '.join(cells) + ' |')
    lines.append('')
    lines.append(f"Raw per-match JSON with full timelines: `{shown(folder)}/<red>-vs-<blue>.json` (available on request).")
    return lines


def match_section(rows, products):
    lines = ['## 4. Each match', '',
             'Timeline rows every 60 s: outposts held, fighting units\' total HP, army by kind (fighting units only), '
             'gold, Steel, and the commander phase (massing, attacking, regrouping). Phase events list each wave: its '
             'size in formations, starting HP and target.', '']
    for r in rows:
        title = f"### {r['red']} (Red) vs {r['blue']} (Blue)"
        if r['result'] == 'error':
            lines += [title, '', f"Error (exit {r.get('code')}).", '']
            continue
        winner = {'red': 'Red wins', 'blue': 'Blue wins', 'time_limit': 'time limit'}[r['result']]
        lines += [title, '', f"**{winner} at {round(r['time'])} s.** Outpost changes: "
                  + (', '.join(f"{c['site']} to {c['to']} at {round(c['time'])} s" for c in r['changes']) or 'none') + '.', '']
        for side in SIDES:
            built = r['built'][side]
            lk = r.get('lost_kinds', {}).get(side, {})
            lines.append(f"- {side.title()} ({r[side]}): built {army(built)} ({spent(built, products)} g); lost "
                         f"{r['lost'][side]} ({army(lk) if lk else 'by kind not recorded'}); new buildings "
                         f"{', '.join(r['new_buildings'][side]) or 'none'}; peak {r['peak_fighting'][side]} fighting units.")
        waves = [p for p in r.get('phases', []) if p['to'] in ('attacking', 'regrouping') or p['from'] == 'attacking']
        if waves:
            lines.append('- Waves: ' + '; '.join(
                f"{p['time']} s {p['side']} {p['to']}" + (f" ({p['wave']} formations, {p['wave_hp']} HP, {p['target'].replace('outpost:', '')})"
                                                          if p['to'] == 'attacking' else '') for p in waves))
        timeline = [t for t in r.get('timeline', []) if t['t'] % 60 == 0 or t is r['timeline'][-1]]
        if timeline:
            lines += ['', '| t s | Outposts R / B | HP R / B | Red army | Blue army | Gold R / B | Steel R / B | Phase R / B |',
                      '|---|---|---|---|---|---|---|---|']
            for t in timeline:
                red, blue = t['red'], t['blue']
                lines.append(f"| {t['t']} | {len(red['outposts'])} / {len(blue['outposts'])} | {red['hp']} / {blue['hp']} | "
                             f"{army(red['army'])} | {army(blue['army'])} | {red['gold']} / {blue['gold']} | "
                             f"{red['steel']} / {blue['steel']} | {red['phase']} / {blue['phase']} |")
        lines.append('')
    return lines


def personalities_section(data):
    lines = ['## 5. AI personalities (merged settings as the fronts commander uses them)', '', KEYS,
             '| Personality | Settings |', '|---|---|']
    for name, p in data['personalities'].items():
        shown = {k: v for k, v in p.items() if k != 'name' and v not in ([], {}, '')}
        lines.append(f"| {name} | `{json.dumps(shown, separators=(', ', ': '))}` |")
    lines.append('')
    lines.append(f"Staging point: the held outpost's take zone (`STAGING_BACK` = {data['staging_back']}).")
    return lines


UNIT_FIELDS = [('cost', 'Cost g'), ('seconds', 'Build s'), ('building', 'Built at'), ('health', 'Health'), ('members', 'Members')]
SHEET_FIELDS = [('attack', 'Attack'), ('shots_per_second', 'Shots/s'), ('range', 'Range'), ('observation', 'Sight'),
                ('armor', 'Armor'), ('armor_pen', 'Pen'), ('accuracy', 'Acc %'), ('suppression', 'Suppr'), ('movement', 'Move road/open/forest'),
                ('targets', 'Targets')]
UNIT_TABS = {'barracks': 'Infantry', 'vehicle_factory': 'Vehicle Information Sheet', 'helo_factory': 'Vehicle Information Sheet',
             'gold_mine': 'Vehicle Information Sheet', 'construction_center': 'Vehicle Information Sheet'}


def balance_section(data, rows):
    products = data['products']
    used = set()
    for p in data['personalities'].values():
        used |= set(p.get('mix', {}))
    for side in SIDES:
        used |= {u['kind'] for u in data['map']['units'][side]}
    for r in rows:
        for side in SIDES:
            used |= set(r.get('built', {}).get(side, {}))
    used = sorted(k for k in used if k in products)
    b = data['balance']
    lines = ['## 6. Balance numbers in use', '', f"Workbook state: {b['summary']}.", '',
             '### 6.1 Units (every unit in a starting army, a mix or built in these matches)', '',
             '| Unit | ' + ' | '.join(h for _, h in UNIT_FIELDS + SHEET_FIELDS) + ' | Workbook tab |',
             '|---|' + '---|' * (len(UNIT_FIELDS) + len(SHEET_FIELDS) + 1)]
    for kind in used:
        p = products[kind]
        sheet = p.get('sheet', {})
        cells = [str(p.get(f, '')) for f, _ in UNIT_FIELDS] + [
            '/'.join(str(round(v)) for v in sheet[f]) if isinstance(sheet.get(f), list) else str(sheet.get(f, '')) for f, _ in SHEET_FIELDS]
        extra = []
        if sheet.get('secondary'):
            extra.append(f"secondary {json.dumps(sheet['secondary'])}")
        if p.get('requires'):
            extra.append('requires ' + ', '.join(p['requires']))
        if sheet.get('required_facility'):
            extra.append('facility: ' + sheet['required_facility'])
        name = p.get('name', kind) + (f" ({'; '.join(extra)})" if extra else '')
        lines.append(f"| {name} | " + ' | '.join(cells) + f" | {UNIT_TABS.get(p.get('building', ''), '?')} |")
    lines += ['', 'Range, sight and movement are workbook values; the game scales them by the scale settings below '
              '(`range_scale`, `move_scale`, `ground_weapon_range_scale` and so on).', '']
    kinds = sorted({x['kind'] for s in SIDES for x in data['map']['buildings'][s]} | {'embassy', 'iron_mine', 'steel_mill', 'helo_factory'})
    lines += ['### 6.2 Buildings on the fronts map or built by a personality', '', '| Building | Cost g | Build s | Health | Makes |', '|---|---|---|---|---|']
    for kind in kinds:
        x = data['buildings'].get(kind)
        if x:
            lines.append(f"| {x.get('name', kind)} | {x.get('cost', '')} | {x.get('seconds', '')} | {x.get('health', '')} | "
                         f"{', '.join(x.get('products', []))} |")
    lines += ['', '### 6.3 Works', '', '| Work | Cost g | Build s | Health | Effect |', '|---|---|---|---|---|']
    for kind, x in data['works'].items():
        lines.append(f"| {x.get('name', kind)} | {x.get('cost', '')} | {x.get('seconds', '')} | {x.get('health', '')} | {x.get('blurb', '')} |")
    cells = b['setting_cells']
    lines += ['', '### 6.4 Settings (workbook cell, or built-in when the workbook has no row)', '', '| Setting | Value | Cell |', '|---|---|---|']
    for key, value in data['settings'].items():
        lines.append(f"| `{key}` | {value} | {cells.get(key, 'built-in')} |")
    if b['changes']:
        lines += ['', '### 6.5 Where the workbook differs from the built-in values', ''] + [f"- {c}" for c in b['changes']]
    if b['warnings']:
        lines += ['', 'Workbook warnings: ' + '; '.join(b['warnings']) + '.']
    return lines


def map_section(data):
    m = data['map']
    mpu = m['metres_per_unit']
    out = m['outposts']
    hubs = m['hubs']
    w, h = m['bounds']
    lines = ['## 7. The map at the start', '',
             f"Revision `{m['revision']}`, {round(w * mpu / 1000, 1)} x {round(h * mpu / 1000, 1)} km. Positions in metres "
             f"from the north-west corner (x east, y south). Blue is west, Red east.", '',
             '| Place | Owner | x m | y m |', '|---|---|---|---|']
    for side in SIDES:
        lines.append(f"| {side} hub | {side} | {round(hubs[side][0] * mpu)} | {round(hubs[side][1] * mpu)} |")
    for site, o in out.items():
        lines.append(f"| outpost {site} | {o['owner']} | {round(o['position'][0] * mpu)} | {round(o['position'][1] * mpu)} |")
    lines += ['', 'Straight-line distances (m):', '']
    pairs = [('blue hub', hubs['blue'], 'blue_north', out['blue_north']['position']),
             ('blue_north', out['blue_north']['position'], 'red_north', out['red_north']['position']),
             ('blue_north', out['blue_north']['position'], 'red_south', out['red_south']['position']),
             ('blue_north', out['blue_north']['position'], 'blue_south', out['blue_south']['position']),
             ('blue hub', hubs['blue'], 'red hub', hubs['red']),
             ('red hub', hubs['red'], 'red_north', out['red_north']['position'])]
    for a, pa, b, pb in pairs:
        lines.append(f"- {a} to {b}: {round(dist(pa, pb) * mpu)}")
    lines += ['', '### Deposits', '', '| Deposit | Resource | x m | y m | To Blue hub m | To Red hub m |', '|---|---|---|---|---|---|']
    for d in m['deposits']:
        p = d['position']
        lines.append(f"| {d['id']} | {d.get('resource', 'gold')} | {round(p[0] * mpu)} | {round(p[1] * mpu)} | "
                     f"{round(dist(p, hubs['blue']) * mpu)} | {round(dist(p, hubs['red']) * mpu)} |")
    lines += ['', '### Starting buildings and armies', '']
    for side in SIDES:
        kinds = {}
        for x in m['buildings'][side]:
            kinds[x['kind']] = kinds.get(x['kind'], 0) + 1
        units = {}
        for u in m['units'][side]:
            units[u['kind']] = units.get(u['kind'], 0) + 1
        e = data['economy'][side]
        lines.append(f"- {side.title()}: buildings {army(kinds)}; units {army(units)}; gold {e['gold']}, base income "
                     f"{e['income_per_minute']}/min, population {e['population']} (working age {e['working_age']}), "
                     f"stock {', '.join(f'{k} {v}' for k, v in e['stockpiles'].items() if v) or 'none'}.")
    # Terrain grid with places marked.
    cell = m['grid_cell']
    grid = [list(row) for row in m['terrain_grid']]

    def mark(pos, ch):
        x, y = int(pos[0] // cell), int(pos[1] // cell)
        if 0 <= y < len(grid) and 0 <= x < len(grid[y]):
            grid[y][x] = ch
    for d in m['deposits']:
        mark(d['position'], {'gold': 'g', 'iron': 'i', 'oil': 'o', 'rare_earth': 'e'}.get(d.get('resource', 'gold'), 'd'))
    for site, o in out.items():
        mark(o['position'], 'b' if site.startswith('blue') else 'r')
    mark(hubs['blue'], 'B')
    mark(hubs['red'], 'R')
    lines += ['', f"### Terrain (one character = {round(cell * mpu)} m square)", '',
              'Legend: `.` open, `T` woods, `h` hills, `^` mountain; `B`/`R` hubs, `b`/`r` outposts, `g` gold, `i` iron, '
              '`o` oil, `e` rare earth. Roads are not drawn: each hub has a straight road to each of its outposts.', '', '```']
    lines += [''.join(row) for row in grid]
    lines += ['```']
    return lines


def caveats(rows):
    workbook = sorted({r.get('workbook', 'not recorded (before 2026-11-29: built-in values)') for r in rows if r['result'] != 'error'})
    return ['## 8. Limits of this evidence', '',
            '- Scripted commanders only. A human uses micro, flanking formations and the works far better; conclusions are about '
            'the strategies, not about human play.',
            '- One match per pairing. The simulation is close to deterministic, but small changes can flip a close match.',
            "- Blue's hauled production against Red's instant production (section 2) can bias the side results.",
            '- Numbers the matches ran with: ' + '; '.join(workbook) + '.', '']


def ensure_data(folder, workbook):
    path = folder / 'review_data.json'
    if path.exists() and load(path).get('workbook') != bool(workbook):  # stale: other flag, or written before the flag was stored
        path.unlink()
    if not path.exists():
        command = [GODOT, '--headless', '--path', str(ROOT), '--script', 'res://tools/fronts_review_data.gd', '--',
                   f'out={path.as_posix()}'] + (['workbook=0'] if not workbook else [])
        subprocess.call(command, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=300)
    if not path.exists():
        raise SystemExit(f'fronts_review: could not write {path}')
    return load(path)


def shown(folder):
    """The folder as the report prints it: relative to the project, never a local absolute path (the report is shared)."""
    try:
        return folder.resolve().relative_to(ROOT).as_posix()
    except ValueError:
        return folder.name


def build(folder, workbook=True):
    folder = Path(folder)
    results = folder / 'results.json'
    rows = load(results) if results.exists() else [load(p) for p in sorted(folder.glob('*-vs-*.json'))]
    data = ensure_data(folder, workbook)
    lines = [f"# Fronts AI review: {folder.name}", '',
             f"Generated {date.today().isoformat()} by `tools/fronts_review.py` from `{shown(folder)}`. "
             'Self-contained: everything you need is below.', '',
             BRIEF.format(lo=VIABLE[0], hi=VIABLE[1]), RULES]
    lines += results_section(rows, data['products'], folder) + ['']
    lines += match_section(rows, data['products'])
    lines += personalities_section(data) + ['']
    lines += balance_section(data, rows) + ['']
    lines += map_section(data) + ['']
    lines += caveats(rows)
    return '\n'.join(lines)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('folder')
    parser.add_argument('--out', default='')
    parser.add_argument('--workbook', type=int, default=1, help='0: describe the built-in values instead of the workbook')
    args = parser.parse_args()
    text = build(args.folder, bool(args.workbook))
    out = Path(args.out) if args.out else Path(args.folder) / 'review.md'
    out.write_text(text, encoding='utf-8')
    print(f'{out} ({len(text) // 1024} KB)')


if __name__ == '__main__':
    main()
