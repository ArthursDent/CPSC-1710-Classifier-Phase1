"""Exploratory E2 structured-order prediction; original train/dev data only."""
import argparse
import collections
import gzip
import hashlib
import json
import copy
import math
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BASE = ROOT / 'outputs/increase-n-execution-20261212'
OUT = ROOT / 'outputs/e2-structured-orders-20261212'
TYPES = ('scout_area', 'attack_objective', 'defend_position')
FIELDS = ('route', 'priority', 'stance', 'withdraw_at')


def read(path):
    return json.loads(Path(path).read_text(encoding='utf-8-sig'))


def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def write(path, obj):
    with Path(path).open('x', encoding='utf-8') as f:
        json.dump(obj, f, indent=2, allow_nan=False)


def load_runs():
    freeze = read(BASE / 'e2-freeze/freeze.json')
    audit = read(BASE / 'audit-v2.json')
    assert sha(BASE / 'audit-v2.json') == freeze['artifacts_sha256'][str(BASE / 'audit-v2.json')]
    for row in audit['runs']:
        if row['partition'] not in ('train', 'dev') or row['eligible_windows'] == 0:
            continue
        path = BASE / 'records-v2' / (row['match_id'] + '.json.gz')
        assert sha(path) == freeze['artifacts_sha256'][str(path)]
        with gzip.open(path, 'rt', encoding='utf-8') as f:
            yield row, json.load(f)


def audit_data():
    assert not (OUT / 'coverage.json').exists()
    OUT.mkdir(exist_ok=True)
    splits = {}
    examples = {}
    for meta, rows in load_runs():
        part = splits.setdefault(meta['partition'], {'runs': 0, 'decisions': 0,
             'types': collections.Counter(), 'fields': {}, 'targets': collections.Counter(),
             'target_kinds': collections.Counter(), 'own_units': [], 'offer_keys': collections.Counter(),
             'observation_keys': collections.Counter()})
        part['runs'] += 1
        part['decisions'] += len(rows)
        for row in rows:
            obs = row['observation']
            part['observation_keys'].update(obs.keys())
            part['offer_keys'].update(row['available_actions'].keys())
            part['own_units'].append(len(obs.get('own', {}).get('units', [])))
            for order in row['orders']:
                kind = order['type']
                part['types'][kind] += 1
                part['fields'].setdefault(kind, collections.Counter()).update(order.keys())
                if kind in TYPES:
                    target = order.get('target', '')
                    part['targets'][target] += 1
                    part['target_kinds'][target.split(':')[0]] += 1
                    examples.setdefault(kind, {'order': order,
                        'observation_sections': {k: (list(v)[:12] if isinstance(v, dict) else
                                                    v[:1] if isinstance(v, list) else v)
                                                 for k, v in obs.items()},
                        'offers': row['available_actions']})
    for part in splits.values():
        counts = part.pop('own_units')
        part['own_unit_count_range'] = [min(counts), max(counts)]
        part['targets'] = part['targets'].most_common(20)
    write(OUT / 'coverage.json', splits)
    write(OUT / 'schema-examples.json', examples)
    print(json.dumps(splits, indent=2))


def expand(offer, key, available):
    value = offer.get(key, [])
    if isinstance(value, str) and value.startswith('@'):
        value = available.get('unit_groups' if key == 'units' else 'target_groups', {}).get(value[1:], [])
    return value if isinstance(value, list) else []


def bounds_of(row):
    b = row['available_actions'].get('position_targets', {}).get('bounds')
    return b or row['observation']['map_bounds']


def point(target):
    if isinstance(target, str) and target.startswith('point:'):
        try:
            xy = [float(v) for v in target[6:].split(',')]
            if len(xy) == 2 and all(math.isfinite(v) for v in xy):
                return xy
        except ValueError:
            pass
    return None


def positions(obs):
    result = {'home': obs['home']}
    for section, prefix in [('objectives', ''), ('outposts', ''), ('holds', ''),
                            ('breaches', ''), ('reports', 'contact:'), ('expansions', 'expansion:')]:
        for obj in obs.get(section, []):
            if isinstance(obj, dict) and 'position' in obj and 'id' in obj:
                result[prefix + obj['id']] = obj['position']
    for obj in obs.get('own', {}).get('sites', []):
        if 'position' in obj:
            result['site:' + obj['id']] = obj['position']
    for key, value in obs.get('waypoints', {}).items():
        result[key] = value.get('position') if isinstance(value, dict) else value
    return result


def target_kind(target):
    # Entity IDs are used for joins only, never tokenized as learned identities.
    return 'point' if target == '@point' else target.split(':')[0]


def onehot(value, values):
    return [float(value == v) for v in values]


def field_value(order, key):
    value = order.get(key)
    return None if value is None else str(value)


def input_features(row, previous, vocab):
    import numpy as np
    obs, avail = row['observation'], row['available_actions']
    units = obs['own']['units']
    ids = [u['id'] for u in units]
    offers = [o for o in avail['orders'] if o['type'] in TYPES]
    targets = sorted({t for o in offers for t in expand(o, 'targets', avail)})
    if any(t in avail.get('position_targets', {}).get('types', []) for t in TYPES):
        targets.append('@point')
    if not targets:
        targets = ['@unavailable']
    b = bounds_of(row)
    def xy(pos):
        if not isinstance(pos, (list, tuple)) or len(pos) != 2:
            return [0., 0., 0.]
        return [(pos[0] - b[0]) / b[2], (pos[1] - b[1]) / b[3], 1.]
    pos = positions(obs)
    home = xy(obs['home'])[:2]
    old = {}
    for order in previous.get('orders', []):
        if order['type'] in TYPES:
            for uid in order.get('units', []):
                old[uid] = order
    uf = []
    for u in units:
        prior = old.get(u['id'], {})
        ongoing = u.get('order') or {}
        target = ongoing.get('target', '')
        prev_target = prior.get('target', '')
        loc = xy(u.get('position'))
        uf.append(loc + [loc[0] - home[0], loc[1] - home[1],
            float(u.get('hp', 0)) / max(float(u.get('max_hp', 1)), 1),
            float(u.get('suppression', 0)), float(bool(u.get('moving'))),
            float(u.get('fire_range', 0)) / max(b[2], b[3]),
            float(u.get('sight', 0)) / max(b[2], b[3])]
            + xy(u.get('destination'))
            + onehot(u.get('product', u.get('kind')), vocab['unit_product'])
            + onehot(u.get('role'), vocab['unit_role'])
            + onehot(prior.get('type'), [None] + list(TYPES))
            + xy(point(prev_target) or pos.get(prev_target))
            + onehot(ongoing.get('type'), [None] + list(TYPES))
            + xy(point(target) or pos.get(target)))
    tf = []
    for target in targets:
        loc = xy(pos.get(target))
        tf.append(loc + [loc[0] - home[0], loc[1] - home[1], float(target == '@point')]
                  + onehot(target_kind(target), vocab['target_kind']))
    legal = np.zeros((len(units), 3, len(targets)), dtype=bool)
    ui, ti = {v: i for i, v in enumerate(ids)}, {v: i for i, v in enumerate(targets)}
    for offer in offers:
        a = TYPES.index(offer['type'])
        ts = expand(offer, 'targets', avail)
        if offer['type'] in avail.get('position_targets', {}).get('types', []) and '@point' in ti:
            ts = ts + ['@point']
        for uid in expand(offer, 'units', avail):
            if uid in ui:
                for target in ts:
                    legal[ui[uid], a, ti[target]] = True
    return {'u': np.asarray(uf, dtype=np.float32), 't': np.asarray(tf, dtype=np.float32),
            'legal': legal, 'ids': ids, 'targets': targets, 'bounds': b}


def labels(row, features, vocab):
    import numpy as np
    n = len(features['ids'])
    action = np.zeros(n, dtype=np.int64)
    target = np.full(n, -1, dtype=np.int64)
    params = np.full((n, len(FIELDS)), -1, dtype=np.int64)
    coords = np.zeros((n, 2), dtype=np.float32)
    valid_point = np.zeros(n, dtype=bool)
    by_unit, counts = {}, collections.Counter()
    missing_units = 0
    for order in row['orders']:
        if order['type'] not in TYPES:
            continue
        for uid in set(order.get('units', [])):
            counts[uid] += 1
            by_unit[uid] = order
            missing_units += uid not in features['ids']
    for i, uid in enumerate(features['ids']):
        if uid not in by_unit:
            continue
        order = by_unit[uid]
        action[i] = TYPES.index(order['type']) + 1
        p = point(order.get('target'))
        name = '@point' if p is not None else order.get('target')
        if name in features['targets']:
            j = features['targets'].index(name)
            if features['legal'][i, action[i] - 1, j]:
                target[i] = j
        if p is not None:
            b = features['bounds']
            coords[i] = [(p[0] - b[0]) / b[2], (p[1] - b[1]) / b[3]]
            valid_point[i] = bool(((coords[i] >= 0) & (coords[i] < 1)).all())
            if not valid_point[i]:
                target[i] = -1
        for j, key in enumerate(FIELDS):
            v = field_value(order, key)
            if v in vocab[key]:
                params[i, j] = vocab[key].index(v)
    return {'a': action, 'y': target, 'p': params, 'c': coords, 'point': valid_point,
            'duplicate_unit_assignments': sum(v - 1 for v in counts.values()),
            'missing_unit_assignments': missing_units}


def make_plan():
    write(OUT / 'plan.json', {
        'status': 'Exploratory structured movement/combat reply imitation; dev-only assessment',
        'actions': TYPES, 'parameters': FIELDS,
        'partitions': 'Original E2 train/dev only; no original or extra test recordings opened',
        'history': 'Frozen E2 stride-3 12-step policy windows; previous orders plus current request only',
        'representation': 'One action per own unit; last supported assignment wins; multiple units decoded separately; order grouping not modeled',
        'architecture': 'One 32-dimensional, four-head causal transformer layer; shared per-unit action and parameter heads; dynamic legal-target pointer; sigmoid coordinate head',
        'seed': 0, 'epochs': 20, 'batch_size': 24, 'optimizer': 'AdamW lr=0.001 weight_decay=0.01',
        'loss': 'Equal-run weighting; per-window mean unit action CE plus mean positive target CE, mean positive parameter CE, and coordinate smooth L1',
        'selection': 'Minimum development total loss; fixed settings, no hyperparameter search',
        'baselines': ['no new supported orders', 'repeat prior successful reply after filtering to current offered units/targets'],
        'metrics': 'Action/target/full per-unit assignment micro precision/recall/F1; named target accuracy and point distance conditional on true action; decision exact match; equal-run scores',
        'coordinate_tolerance_map_units': 50,
        'validity': 'Current offered unit/type/target compatibility and bounds only; path reachability and full game execution not validated',
        'unknowns': 'Missing candidate targets and unseen parameter values count as misses; unsupported order types outside scope',
        'source_sha256': sha(__file__), 'freeze_sha256': sha(BASE / 'e2-freeze/freeze.json')})


def prepare():
    import numpy as np
    import torch
    sys.path.insert(0, str(BASE))
    import freeze_e2 as frozen
    if not (OUT / 'plan.json').exists():
        make_plan()
    pp = read(BASE / 'e2-freeze/preprocessing.json')
    encoder = frozen.p.StructuredEncoder()
    encoder.vocabs_ = pp['vocabulary']
    runs = list(load_runs())
    vocab = {k: [None] for k in FIELDS}
    vocab.update({k: pp['vocabulary'][k] for k in ('unit_product', 'unit_role')})
    kinds = set()
    for meta, rows in runs:
        if meta['partition'] != 'train':
            continue
        for row in rows:
            for offer in row['available_actions']['orders']:
                if offer['type'] in TYPES:
                    kinds.update(target_kind(t) for t in expand(offer, 'targets', row['available_actions']))
            for order in row['orders']:
                if order['type'] in TYPES:
                    for key in FIELDS:
                        v = field_value(order, key)
                        if v not in vocab[key]:
                            vocab[key].append(v)
    vocab['target_kind'] = sorted(kinds | {'point'})
    data = {'train': [], 'dev': []}
    coverage = {s: collections.Counter() for s in data}
    manifest = []
    for ri, (meta, rows) in enumerate(runs):
        split = meta['partition']
        xx, _, _, steps = frozen.raw_windows(rows, encoder)
        indices = frozen.core.window_indices(rows)
        assert len(xx) == len(indices)
        xx = ((xx - pp['policy_mean']) / pp['policy_scale']).astype(np.float32)
        for wi, (_, policy, end) in enumerate(indices):
            current, previous = rows[end], rows[policy[-2]]
            features = input_features(current, previous, vocab)
            if not len(features['ids']):
                continue
            lab = labels(current, features, vocab)
            item = {**features, **lab, 'x': xx[wi], 'run': meta['match_id'], 'group': meta['group'],
                    'model': meta['model'], 'side': meta['model_side'], 'decision': steps[wi],
                    'previous_orders': previous['orders']}
            data[split].append(item)
            count = coverage[split]
            count['windows'] += 1
            count['unit_slots'] += len(item['a'])
            count['positive_unit_assignments'] += int((item['a'] > 0).sum())
            count['unrepresentable_targets'] += int(((item['a'] > 0) & (item['y'] < 0)).sum())
            count['point_assignments'] += int(item['point'].sum())
            count['unseen_parameter_values'] += int(((item['a'] > 0)[:, None] & (item['p'] < 0)).sum())
            for key in ('duplicate_unit_assignments', 'missing_unit_assignments'):
                count[key] += item[key]
            if wi == 0:
                # Current target orders and post-response metadata must never enter features.
                altered = copy.deepcopy(current)
                altered['orders'] = [{'type': 'attack_objective', 'units': ['secret'], 'target': 'secret'}]
                altered['provider'] = {'model': 'secret'}
                clean = input_features(altered, previous, vocab)
                assert all(np.array_equal(features[k], clean[k]) for k in ('u', 't', 'legal'))
                mutated = copy.deepcopy(rows[policy[0]:end + 1])
                mutated[-1]['orders'] = altered['orders']
                def raw_last(records):
                    full = np.stack([encoder.encode_step(r) for r in records])
                    obs = np.stack([encoder.encode_step({**r, 'orders': []}) for r in records])
                    for arr in (full, obs):
                        arr[:, 1] = arr[:, 0] - arr[0, 0]
                        arr[:, 2] = np.r_[0, np.diff(arr[:, 0])]
                    prior = np.zeros_like(full)
                    prior[1:] = full[:-1]
                    return np.concatenate([prior, obs], -1)
                assert np.array_equal(raw_last(rows[policy[0]:end + 1]), raw_last(mutated))
        manifest.append({k: meta[k] for k in ('match_id', 'partition', 'group', 'model', 'model_side', 'decisions_sha256')})
        if (ri + 1) % 24 == 0:
            print('PREPARED', ri + 1, '/', len(runs), flush=True)
    assert not ({r['group'] for r in data['train']} & {r['group'] for r in data['dev']})
    counts = collections.Counter(r['run'] for r in data['train'])
    for split, items in data.items():
        cc = collections.Counter(r['run'] for r in items)
        for item in items:
            item['weight'] = len(items) / (len(cc) * cc[item['run']])
    checks = {'current_orders_blind': True, 'post_response_metadata_blind': True,
              'train_dev_groups_disjoint': True, 'test_recordings_opened': 0,
              'all_record_hashes_verified': True}
    write(OUT / 'dataset.json', {'coverage': coverage, 'vocabulary': vocab, 'inputs': manifest, 'checks': checks})
    torch.save({'data': data, 'vocab': vocab}, OUT / 'dataset.pt')
    print('DATASET', json.dumps(coverage), flush=True)
    return data, vocab


def model_factory(udim, tdim, xdim, vocab):
    import torch
    from torch import nn
    class StructuredPolicy(nn.Module):
        def __init__(self):
            super().__init__()
            self.project = nn.Linear(xdim, 32)
            self.position = nn.Parameter(torch.randn(1, 12, 32) * .02)
            layer = nn.TransformerEncoderLayer(32, 4, 64, .2, activation='gelu', batch_first=True)
            self.history = nn.TransformerEncoder(layer, 1, enable_nested_tensor=False)
            self.unit = nn.Sequential(nn.Linear(32 + udim, 64), nn.GELU(), nn.Linear(64, 32), nn.GELU())
            self.action = nn.Linear(32, 4)
            self.action_embedding = nn.Parameter(torch.randn(3, 32) * .02)
            self.query = nn.Linear(32, 32)
            self.key = nn.Linear(tdim, 32)
            self.coord = nn.Linear(32, 2)
            self.parameters_out = nn.ModuleList(nn.Linear(32, len(vocab[k])) for k in FIELDS)

        def forward(self, batch):
            x = self.project(batch['x']) + self.position
            causal = torch.triu(torch.ones(12, 12, dtype=torch.bool), diagonal=1)
            context = self.history(x, mask=causal)[:, -1]
            h = self.unit(torch.cat([batch['u'], context[:, None].expand(-1, batch['u'].shape[1], -1)], -1))
            actions = self.action(h)
            allowed = torch.cat([torch.ones_like(batch['umask'][..., None]), batch['legal'].any(-1)], -1)
            actions = actions.masked_fill(~allowed, -10000.)
            q = torch.tanh(self.query(h[:, :, None] + self.action_embedding[None, None]))
            target = torch.einsum('buad,btd->buat', q, self.key(batch['t'])) / math.sqrt(32)
            target = target.masked_fill(~batch['legal'], -10000.)
            return {'a': actions, 'y': target, 'c': torch.sigmoid(self.coord(q)),
                    'p': [head(q) for head in self.parameters_out]}
    return StructuredPolicy()


def batch_items(items):
    import numpy as np
    import torch
    b, nu, nt = len(items), max(len(i['a']) for i in items), max(len(i['t']) for i in items)
    first = items[0]
    arrays = {'u': np.zeros((b, nu, first['u'].shape[-1]), np.float32),
              't': np.zeros((b, nt, first['t'].shape[-1]), np.float32),
              'legal': np.zeros((b, nu, 3, nt), bool), 'umask': np.zeros((b, nu), bool),
              'a': np.full((b, nu), -100, np.int64), 'y': np.full((b, nu), -1, np.int64),
              'p': np.full((b, nu, 4), -1, np.int64), 'c': np.zeros((b, nu, 2), np.float32),
              'point': np.zeros((b, nu), bool), 'x': np.stack([i['x'] for i in items]),
              'weight': np.asarray([i['weight'] for i in items], np.float32)}
    for bi, item in enumerate(items):
        n, t = len(item['a']), len(item['t'])
        for key in ('u', 'a', 'y', 'p', 'c', 'point'):
            arrays[key][bi, :n] = item[key]
        arrays['t'][bi, :t] = item['t']
        arrays['legal'][bi, :n, :, :t] = item['legal']
        arrays['umask'][bi, :n] = True
    return {key: torch.from_numpy(value) for key, value in arrays.items()}


def loss_for(output, batch):
    import torch
    import torch.nn.functional as F
    labels_a = batch['a'].clone()
    chosen = (labels_a - 1).clamp(0, 2)
    allowed = batch['legal'].any(-1).gather(-1, chosen[..., None]).squeeze(-1)
    labels_a[(labels_a > 0) & ~allowed] = -100
    def per_window(loss, mask):
        return (loss * mask).sum(1) / mask.sum(1).clamp_min(1)
    def ce(logits, labels):
        return F.cross_entropy(logits.transpose(1, 2), labels, reduction='none', ignore_index=-100)
    total = per_window(ce(output['a'], labels_a), labels_a != -100)
    positive = (batch['a'] > 0) & batch['umask']
    bi = torch.arange(batch['a'].shape[0])[:, None]
    ui = torch.arange(batch['a'].shape[1])[None, :]
    target_logits = output['y'][bi, ui, chosen]
    ty = batch['y'].clone()
    ty[(ty < 0) | ~positive] = -100
    total += per_window(ce(target_logits, ty), ty >= 0)
    for j, logits in enumerate(output['p']):
        lab = batch['p'][..., j].clone()
        lab[(lab < 0) | ~positive] = -100
        total += per_window(ce(logits[bi, ui, chosen], lab), lab >= 0) / len(FIELDS)
    cl = F.smooth_l1_loss(output['c'][bi, ui, chosen], batch['c'], reduction='none').mean(-1)
    total += per_window(cl, batch['point'] & positive)
    return total


def persistence(item, vocab):
    import numpy as np
    fake = {'orders': item['previous_orders']}
    lab = labels(fake, item, vocab)
    valid = lab['y'] >= 0
    lab['a'][~valid] = 0
    return lab


def metrics(items, predictions):
    import numpy as np
    rows = []
    for item, pred in zip(items, predictions):
        true_a, pa = item['a'], pred['a']
        positive, proposed = true_a > 0, pa > 0
        type_hit = positive & (pa == true_a)
        named = positive & ~item['point']
        pts = positive & item['point']
        b = item['bounds']
        errors = np.linalg.norm((pred['c'] - item['c']) * np.array(b[2:4]), axis=-1)
        target_hit = (item['y'] >= 0) & (pred['y'] == item['y'])
        target_hit &= ~pts | (errors <= 50.)
        parameter_hit = (item['p'] >= 0).all(-1) & (pred['p'] == item['p']).all(-1)
        detail_hit = type_hit & target_hit
        full_hit = detail_hit & parameter_hit
        oracle = pred.get('oracle', pred)
        oracle_errors = np.linalg.norm((oracle['c'] - item['c']) * np.array(b[2:4]), axis=-1)
        row = {'run': item['run'], 'group': item['group'], 'model': item['model'],
               'side': item['side'], 'decision': item['decision'], 'slots': len(true_a),
               'truth': int(positive.sum()), 'predicted': int(proposed.sum()),
               'action_tp': int(type_hit.sum()), 'target_tp': int(detail_hit.sum()),
               'full_tp': int(full_hit.sum()),
               'action_slot_correct': int((pa == true_a).sum()),
               'action_decision_exact': bool((pa == true_a).all()),
               'full_decision_exact': bool((~positive | full_hit).all() and not (proposed & ~positive).any()),
               'nonempty': bool(positive.any()),
               'named_count': int(named.sum()),
               'named_oracle_correct': int((named & (item['y'] >= 0) & (oracle['y'] == item['y'])).sum()),
               'point_count': int(pts.sum()), 'point_error_sum': float(oracle_errors[pts].sum()),
               'point_within50': int((oracle_errors[pts] <= 50).sum())}
        for j, key in enumerate(FIELDS):
            row[key + '_oracle_correct'] = int((positive & (item['p'][:, j] >= 0) &
                                               (oracle['p'][:, j] == item['p'][:, j])).sum())
        rows.append(row)
    def summarize(rs):
        totals = collections.Counter()
        for row in rs:
            for k, v in row.items():
                if isinstance(v, (int, float, bool)) and k != 'decision':
                    totals[k] += v
        truth, pred = totals['truth'], totals['predicted']
        report = {'windows': len(rs), 'true_assignments': truth, 'predicted_assignments': pred}
        for key in ('action', 'target', 'full'):
            tp = totals[key + '_tp']
            report[key] = {'precision': tp / pred if pred else 0., 'recall': tp / truth if truth else 0.,
                           'F1': 2 * tp / (truth + pred) if truth + pred else 0.}
        report['action_slot_accuracy'] = totals['action_slot_correct'] / max(totals['slots'], 1)
        report['action_decision_exact'] = totals['action_decision_exact'] / len(rs)
        report['full_decision_exact'] = totals['full_decision_exact'] / len(rs)
        nonempty = [r for r in rs if r['nonempty']]
        report['nonempty_full_decision_exact'] = sum(r['full_decision_exact'] for r in nonempty) / max(len(nonempty), 1)
        report['named_target_accuracy_given_true_action'] = totals['named_oracle_correct'] / max(totals['named_count'], 1)
        report['point_mean_error_map_units_given_true_action'] = totals['point_error_sum'] / max(totals['point_count'], 1)
        report['point_within50_given_true_action'] = totals['point_within50'] / max(totals['point_count'], 1)
        report['point_assignments'] = totals['point_count']
        report['parameters_given_true_action'] = {k: totals[k + '_oracle_correct'] / max(truth, 1) for k in FIELDS}
        return report
    report = summarize(rows)
    by_run = {run: summarize([r for r in rows if r['run'] == run]) for run in sorted({r['run'] for r in rows})}
    report['equal_run'] = {k + '_F1': float(np.mean([v[k]['F1'] for v in by_run.values()])) for k in ('action', 'target', 'full')}
    report['per_group'] = {g: summarize([r for r in rows if r['group'] == g]) for g in sorted({r['group'] for r in rows})}
    return report, rows


def infer(model, items):
    import numpy as np
    import torch
    predictions, losses = [], []
    model.eval()
    with torch.inference_mode():
        for start in range(0, len(items), 24):
            chunk = items[start:start + 24]
            batch = batch_items(chunk)
            output = model(batch)
            losses.extend(loss_for(output, batch).tolist())
            actions = output['a'].argmax(-1)
            for bi, item in enumerate(chunk):
                n = len(item['a'])
                def decode(a):
                    ai = (a[:n] - 1).clamp(0, 2)
                    ui = torch.arange(n)
                    return {'a': a[:n].numpy(), 'y': output['y'][bi, ui, ai].argmax(-1).numpy(),
                            'p': np.stack([v[bi, ui, ai].argmax(-1).numpy() for v in output['p']], -1),
                            'c': output['c'][bi, ui, ai].numpy()}
                pred = decode(actions[bi])
                pred['oracle'] = decode(batch['a'][bi])
                predictions.append(pred)
    weights = np.asarray([i['weight'] for i in items])
    return predictions, float(np.average(losses, weights=weights))


def train():
    import numpy as np
    import torch
    from threadpoolctl import threadpool_limits
    torch.set_num_threads(4)
    torch.manual_seed(0)
    np.random.seed(0)
    assert not (OUT / 'results.json').exists(), 'Never overwrite a completed exploratory run'
    assert not (OUT / 'model.pt').exists(), 'Never overwrite trained exploratory weights'
    packed = torch.load(OUT / 'dataset.pt', weights_only=False)
    data, vocab = packed['data'], packed['vocab']
    first = data['train'][0]
    model = model_factory(first['u'].shape[-1], first['t'].shape[-1], first['x'].shape[-1], vocab)
    optimizer = torch.optim.AdamW(model.parameters(), lr=.001, weight_decay=.01)
    rng = np.random.default_rng(0)
    history, best, best_state = [], float('inf'), None
    with threadpool_limits(limits=4):
        for epoch in range(20):
            model.train()
            order = rng.permutation(len(data['train']))
            losses = []
            for start in range(0, len(order), 24):
                chunk = [data['train'][int(i)] for i in order[start:start + 24]]
                batch = batch_items(chunk)
                optimizer.zero_grad()
                loss = (loss_for(model(batch), batch) * batch['weight']).mean()
                assert torch.isfinite(loss)
                loss.backward()
                torch.nn.utils.clip_grad_norm_(model.parameters(), 1.)
                optimizer.step()
                losses.append(float(loss.detach()))
            _, dev = infer(model, data['dev'])
            row = {'epoch': epoch + 1, 'train_loss': float(np.mean(losses)), 'dev_loss': dev}
            history.append(row)
            print('EPOCH', json.dumps(row), flush=True)
            if dev < best:
                best = dev
                best_state = copy.deepcopy(model.state_dict())
        model.load_state_dict(best_state)
        predictions, dev = infer(model, data['dev'])
        report, per_window = metrics(data['dev'], predictions)
        baselines = {}
        for name in ('none', 'persistence'):
            pp = []
            for item in data['dev']:
                pred = persistence(item, vocab)
                if name == 'none':
                    pred['a'] = np.zeros_like(item['a'])
                pp.append(pred)
            baselines[name] = metrics(data['dev'], pp)[0]
        checks = model_checks(model, data['dev'][0])
        sources = {'script': sha(__file__), 'dataset': sha(OUT / 'dataset.pt'), 'plan': sha(OUT / 'plan.json')}
        torch.save({'state_dict': best_state, 'vocabulary': vocab,
                    'dimensions': [first['u'].shape[-1], first['t'].shape[-1], first['x'].shape[-1]],
                    'sources_sha256': sources}, OUT / 'model.pt')
        write(OUT / 'results.json', {'status': 'Exploratory development results only; not reserved-test evidence',
              'selected_epoch': min(history, key=lambda r: r['dev_loss'])['epoch'],
              'history': history, 'transformer': report, 'baselines': baselines, 'checks': checks,
              'sources_sha256': sources, 'model_sha256': sha(OUT / 'model.pt')})
        with (OUT / 'development-predictions.jsonl').open('x', encoding='utf-8') as f:
            for item, pred, score in zip(data['dev'], predictions, per_window):
                decoded = []
                for ui, a in enumerate(pred['a']):
                    if not a:
                        continue
                    target = item['targets'][int(pred['y'][ui])]
                    if target == '@point':
                        b = item['bounds']
                        target = 'point:' + ','.join(str(float(b[j] + pred['c'][ui, j] * b[j + 2])) for j in range(2))
                    out = {'type': TYPES[int(a) - 1], 'units': [item['ids'][ui]], 'target': target}
                    for j, k in enumerate(FIELDS):
                        v = vocab[k][int(pred['p'][ui, j])]
                        if v is not None:
                            out[k] = float(v) if k == 'withdraw_at' else v
                    decoded.append(out)
                f.write(json.dumps({'metrics': score, 'predicted_orders': decoded}) + '\n')
        print('RESULT', json.dumps({k: v for k, v in report.items() if k != 'per_group'}, indent=2), flush=True)


def model_checks(model, item):
    import numpy as np
    import torch
    batch = batch_items([item])
    model.eval()
    with torch.inference_mode():
        original = model(batch)
        permutation = torch.arange(batch['t'].shape[1] - 1, -1, -1)
        changed = dict(batch)
        changed['t'] = batch['t'][:, permutation]
        changed['legal'] = batch['legal'][..., permutation]
        alternative = model(changed)
        assert torch.allclose(original['a'], alternative['a'], atol=1e-6)
        assert torch.allclose(original['y'][..., permutation], alternative['y'], atol=1e-5)
        up = torch.arange(batch['u'].shape[1] - 1, -1, -1)
        changed = dict(batch)
        changed['u'] = batch['u'][:, up]
        changed['legal'] = batch['legal'][:, up]
        changed['umask'] = batch['umask'][:, up]
        alternative = model(changed)
        assert torch.allclose(original['a'][:, up], alternative['a'], atol=1e-5)
        assert torch.allclose(original['y'][:, up], alternative['y'], atol=1e-5)
        saved = copy.deepcopy(model.state_dict())
        restored = model_factory(item['u'].shape[-1], item['t'].shape[-1], item['x'].shape[-1],
                                 read(OUT / 'dataset.json')['vocabulary'])
        restored.load_state_dict(saved)
        restored.eval()
        assert torch.equal(original['a'], restored(batch)['a'])
    return {'candidate_permutation_equivariant': True, 'unit_permutation_equivariant': True,
            'checkpoint_roundtrip': True, 'finite_training_loss': True,
            'test_recordings_opened': 0, 'test_metrics_computed': False}


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('action', choices=['audit', 'prepare', 'train'])
    args = parser.parse_args()
    if args.action == 'audit':
        audit_data()
    elif args.action == 'prepare':
        prepare()
    else:
        train()
