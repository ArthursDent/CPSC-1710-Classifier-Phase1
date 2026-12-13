"""Add a separate E1 cohort and a two-cohort Colab notebook. No model scoring."""
import collections
import gzip
import hashlib
import json
from pathlib import Path
import shutil
import sys
import zipfile

import numpy as np
import torch

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(HERE))
import export_colab as shared
import structured_orders as structured
sys.path.insert(0, str(shared.BASE))
import freeze_e2 as frozen

OUT = ROOT / 'outputs/commander-colab-playground-20261212'
E2 = shared.OUT
E1 = ROOT / 'outputs/identity-ablation-20261211'
RETRIEVED = ROOT / 'outputs/helper-main-final-20261205/retrieved'


def cleaned_run(mid, info, expected):
    path = RETRIEVED / 'data/matches' / mid / 'decisions.jsonl'
    assert shared.sha(path) == expected, path
    rows = []
    with path.open(encoding='utf-8-sig') as stream:
        for line in stream:
            if not line.strip():
                continue
            record = json.loads(line)
            provider = record.get('provider') or {}
            if provider.get('error') or provider.get('backend') == 'mock' or provider.get('model') != info['model']:
                continue
            if record.get('side', record['context'].get('side', 'red')) != info['side']:
                continue
            ctx = record['context']
            rows.append({'observation': record['observation'], 'available_actions': record['available_actions'],
                'context': {'time': float(ctx['time']), 'decision': int(ctx['decision']), 'events': ctx.get('events', [])},
                'options': record.get('options', {}), 'orders': record['decision']['orders']})
    assert len(rows) == info['samples'], (mid, len(rows), info['samples'])
    return rows


def feature_row(row):
    # v13 did not include map_bounds. Carry its public spatial bounds into the adapter.
    obs = dict(row['observation'])
    if 'map_bounds' not in obs:
        obs['map_bounds'] = obs['spatial']['bounds']
    obs['own'] = dict(obs['own'])
    obs['own']['units'] = [dict(u) for u in obs['own']['units']]
    for unit in obs['own']['units']:
        if not isinstance(unit.get('order'), dict):
            unit['order'] = {'type': unit['order']} if unit.get('order') else {}
    return {**row, 'observation': obs}


def combined_notebook():
    book = shared.notebook()
    book['metadata']['colab']['name'] = 'Commander_Transformer_Playground.ipynb'
    def change(cell, old, new):
        source = ''.join(cell['source'])
        assert old in source, old
        cell['source'] = source.replace(old, new).splitlines(True)
    book['cells'][0]['source'] = '''# Commander Transformer Playground — Experiment 1 and Experiment 2

Select **E1** or **E2** below. Build a transformer, train, evaluate, reset all
weights and the optimizer, add layers, and repeat. Both cohorts support model
identity, developer country, next-order types, and detailed movement/combat orders.

**560 recordings total:** E1's original 256 (v13) and E2's 256 + 48 (v19).
The experiments are separate datasets with separate vocabularies, labels, scalers
and splits. E1 has MiniMax; E2 has Gemma. E1 has three Chinese developers and one
US developer, so raw country accuracy must be compared with its majority baseline.

Create a Google Drive folder named `ModernDroneRTS_E2` and upload this notebook
plus `e1_playground_train_dev.zip` and `e2_playground_train_dev.zip`. Open this
notebook in Colab; select a GPU under Runtime → Change runtime type if available.
Upload the two reserved-test ZIPs and two all-recordings ZIPs too if desired.

Both cohorts use their original 20 training groups. Their six original development
groups are split into validation and playground test, one of each map per subset.
These subsets are exploratory and were inspected previously. E1's historical test
was already examined; E2 reserved test performance remains unscored in this export.
Neither dataset contains final held-out Kimi/Nemotron recordings.
'''.splitlines(True)
    boot = book['cells'][1]
    change(boot, 'DATA_MODE = "drive"', 'COHORT = "E2" #@param ["E1", "E2"]\nCOHORT = os.environ.get("COLAB_COHORT", COHORT)\nprefix = COHORT.lower()\nDATA_MODE = "drive"')
    change(boot, 'folder / "e2_playground_train_dev.zip"', 'folder / f"{prefix}_playground_train_dev.zip"')
    change(boot, 'Path("/content/e2_playground")', 'Path(f"/content/{prefix}_playground")')
    change(boot, 'print("Upload e2_playground_train_dev.zip")', 'print(f"Upload {prefix}_playground_train_dev.zip")')
    change(boot, 'Path(DRIVE_FOLDER) / "runs"', 'Path(DRIVE_FOLDER) / "runs" / prefix')
    change(boot, 'Path("/content/e2_runs")', 'Path(f"/content/{prefix}_runs")')
    book['cells'][14]['source'] = '''## Optional: the selected cohort's original test set

Upload `e1_reserved_test.zip` or `e2_reserved_test.zip` to the same Drive folder.
Keep evaluation disabled while changing architecture. E1's historical six-group
test was already examined. E2 has 12 planned groups, of which eight have complete
eight-run coverage. Its test performance was not scored during export.

This evaluates the single `model` from the first training cell, rather than
choosing whichever depth scored best. The helper reports exploratory available-run
metrics; it is not the prespecified paired country-conditioning significance
analysis. Selecting architectures based on test results consumes that holdout.
'''.splitlines(True)
    reserved = book['cells'][15]
    change(reserved, '"Upload e2_reserved_test.zip"', 'f"Upload {prefix}_reserved_test.zip"')
    change(reserved, '/ "e2_reserved_test.zip"', '/ f"{prefix}_reserved_test.zip"')
    change(reserved, 'Path("/content/e2_reserved")', 'Path(f"/content/{prefix}_reserved")')
    for cell in book['cells']:
        source = ''.join(cell['source'])
        source = source.replace('e2_all_recordings.zip', 'the selected cohort’s all_recordings ZIP')
        source = source.replace('**304 recordings**', '**560 recordings across both cohorts**')
        cell['source'] = source.splitlines(True)
    return book


def main():
    assert not OUT.exists(), 'Use a fresh directory; do not replace a completed export'
    # Verify old E1 fitted-protocol artifacts without opening its performance metrics.
    frozen.core.verify_e1()
    reference = shared.read(E1 / 'results.json')
    ds = Path(reference['dataset'])
    source_meta = shared.read(ds / 'dataset.json')
    assert source_meta['window'] == 12 and source_meta['stride'] == 3 and source_meta['runs'] == 256
    plan = shared.read(reference['plan'])
    groups = {f"{g['group']}-seed{g['seed']}": g for g in plan['groups']}
    info = {}
    for index in frozen.core.jsonl(ds / 'index.jsonl'):
        mid, side = index['run_id'].rsplit('/', 1)
        entry = info.setdefault(mid, {'model': index['label'], 'side': side, 'group': index['group'],
                    'partition': groups[index['group']]['partition'], 'samples': 0})
        assert entry['model'] == index['label'] and entry['side'] == side
        entry['samples'] += 1
    assert len(info) == len(source_meta['source_sha256']) == 256
    OUT.mkdir()
    public, reserved = OUT / 'e1_playground', OUT / 'e1_reserved'
    public.mkdir()
    reserved.mkdir()
    raw_index = []
    rawzip = zipfile.ZipFile(OUT / 'e1_all_recordings.zip', 'x', compression=zipfile.ZIP_STORED)
    all_rows = {}
    # Gzip-cache clean records locally, so fitting vocab then encoding does not reparse provider logs.
    cache = OUT / 'clean_records'
    cache.mkdir()
    for ri, (mid, entry) in enumerate(sorted(info.items())):
        rows = cleaned_run(mid, entry, source_meta['source_sha256'][mid])
        blob = gzip.compress(json.dumps(rows, separators=(',', ':'), allow_nan=False).encode(), mtime=0)
        filename = mid + '.json.gz'
        (cache / filename).write_bytes(blob)
        rawzip.writestr('recordings/' + filename, blob)
        raw_index.append({'run': mid, **entry, 'source_partition': entry['partition'],
            'path': 'recordings/' + filename, 'source_decisions_sha256': source_meta['source_sha256'][mid]})
        if (ri+1) % 32 == 0:
            print('AUTHENTICATED E1', ri+1, '/ 256', flush=True)
    rawzip.writestr('index.json', json.dumps(raw_index, indent=2))
    rawzip.writestr('README.txt', '256 Experiment 1 v13 model-side recordings; cleaned successful decisions, original partitions, no helper logs or credentials. Historical E1 test was previously inspected.\n')
    rawzip.close()
    def rows_for(mid):
        with gzip.open(cache / (mid + '.json.gz'), 'rt') as stream:
            return json.load(stream)
    pp = shared.read(E1 / 'preprocessing.json')
    encoder = frozen.p.StructuredEncoder()
    encoder.vocabs_ = pp['vocabulary']
    vocab = {k: [None] for k in structured.FIELDS}
    vocab.update({k: pp['vocabulary'][k] for k in ('unit_product', 'unit_role')})
    kinds = set()
    for mid, entry in info.items():
        if entry['partition'] != 'train':
            continue
        for row in rows_for(mid):
            for offer in row['available_actions']['orders']:
                if offer['type'] in structured.TYPES:
                    kinds.update(structured.target_kind(t) for t in structured.expand(offer, 'targets', row['available_actions']))
            for order in row['orders']:
                if order['type'] in structured.TYPES:
                    for key in structured.FIELDS:
                        value = structured.field_value(order, key)
                        if value not in vocab[key]:
                            vocab[key].append(value)
    vocab['target_kind'] = sorted(kinds | {'point'})
    model_names = plan['models']
    country_map = {m: 'US' if m.startswith('openai/') else 'China' for m in model_names}
    countries, types = ['China', 'US'], reference['order_types']
    data = {s: [] for s in ('train', 'dev', 'test')}
    histories, labels, previous = {}, {}, {}
    coverage = {s: collections.Counter() for s in data}
    for ri, (mid, entry) in enumerate(sorted(info.items())):
        rows = rows_for(mid)
        indices = frozen.core.window_indices(rows)
        if not indices:
            continue
        xx, hh, targets, steps = frozen.raw_windows(rows, encoder)
        xx = ((xx - pp['mean']) / pp['scale']).astype(np.float32)
        for wi, (_, policy, end) in enumerate(indices):
            features = structured.input_features(feature_row(rows[end]), rows[policy[-2]], vocab)
            if not features['ids']:
                continue
            lab = structured.labels(rows[end], features, vocab)
            run = mid + '/' + entry['side']
            key = (run, steps[wi])
            histories[key] = hh[wi].astype(np.float32)
            actual = targets[wi][-1]
            labels[key] = (np.array([t in actual for t in types], np.float32), len(set(actual)-set(types)))
            previous[key] = np.array([any(o['type'] == t for o in rows[policy[-2]]['orders']) for t in types], np.float32)
            item = {**features, **lab, 'x': xx[wi], 'run': run, 'group': entry['group'],
                    'model': entry['model'], 'side': entry['side'], 'decision': steps[wi],
                    'previous_orders': rows[policy[-2]]['orders']}
            data[entry['partition']].append(item)
            coverage[entry['partition']]['positive_assignments'] += int((lab['a'] > 0).sum())
            coverage[entry['partition']]['unrepresentable_targets'] += int(((lab['a'] > 0) & (lab['y'] < 0)).sum())
        if (ri+1) % 32 == 0:
            print('ENCODED E1', ri+1, '/ 256', flush=True)
    # A new train-only classifier normalizer; no old checkpoint is being reused.
    fit = np.stack([histories[(i['run'], i['decision'])] for i in data['train']]).reshape(-1, 118)
    mean, scale = fit.mean(0), fit.std(0)
    scale[scale < 1e-8] = 1
    for key in histories:
        histories[key] = ((histories[key]-mean)/scale).astype(np.float32)
    write_pp = {'vocabulary': pp['vocabulary'], 'policy_mean': pp['mean'], 'policy_scale': pp['scale'],
                'classifier_mean': mean.tolist(), 'classifier_scale': scale.tolist(),
                'note': 'E1 saved train-only policy preprocessing; new classifier scaler fitted to E1 train histories only'}
    for folder in (public, reserved):
        shared.write(folder / 'preprocessing.json', write_pp)
    val_groups = {f"{g['group']}-seed{g['seed']}" for g in plan['groups']
                  if g['partition'] == 'dev' and g['group'] in ('F-07', 'O-08', 'T-08')}
    assert len(val_groups) == 3
    splits = {'train': data['train'], 'validation': [i for i in data['dev'] if i['group'] in val_groups],
              'playground_test': [i for i in data['dev'] if i['group'] not in val_groups]}
    split_info = {s: {'windows': len(items), 'groups': len({i['group'] for i in items}),
                     'runs': len({i['run'] for i in items})} for s, items in splits.items()}
    reserved_info = {'windows': len(data['test']), 'groups': len({i['group'] for i in data['test']}),
                     'runs': len({i['run'] for i in data['test']})}
    meta = {'format': 1, 'cohort': 'E1', 'game_version': 'v13', 'models': model_names, 'countries': countries,
            'model_country': country_map, 'order_types': types, 'structured_vocabulary': vocab,
            'window': 12, 'stride': 3, 'splits': split_info, 'reserved_test': reserved_info,
            'source_recordings': 256, 'preprocessing_sha256': shared.sha(public / 'preprocessing.json'),
            'coverage': coverage, 'historical_test_previously_examined': True,
            'split_note': 'validation/playground test both from original development groups; historical test separate',
            'country_note': 'E1 has three Chinese models and one US model; compare majority/balanced metrics',
            'adapter_note': 'v13 public spatial.bounds adapted to map_bounds; no missing legal offers invented',
            'source_sha256': {'index': shared.sha(ds / 'index.jsonl'), 'dataset_metadata': shared.sha(ds / 'dataset.json'),
                             'plan': shared.sha(Path(reference['plan'])), 'exporter': shared.sha(__file__)}}
    for name, items in splits.items():
        shared.pack_split(public, name, items, histories, labels, previous, model_names, countries, country_map, vocab)
    shared.pack_split(reserved, 'reserved_test', data['test'], histories, labels, previous, model_names, countries, country_map, vocab)
    for folder in (public, reserved):
        shared.write(folder / 'metadata.json', meta)
    shutil.copyfile(HERE / 'colab_lab.py', public / 'colab_lab.py')
    (public / 'order_runtime.py').write_text(shared.runtime_source(), encoding='utf-8')
    sample = rows_for(next(iter(sorted(info))))[0]
    sample['observation'].pop('spatial', None)
    shared.write(public / 'sample_record.json', sample)
    book = combined_notebook()
    shared.write(OUT / 'Commander_Transformer_Playground.ipynb', book)
    shutil.copyfile(OUT / 'Commander_Transformer_Playground.ipynb', public / 'Commander_Transformer_Playground.ipynb')
    shared.seal(public)
    shared.seal(reserved)
    shared.archive(public, OUT / 'e1_playground_train_dev.zip')
    shared.archive(reserved, OUT / 'e1_reserved_test.zip')
    for name in ('e2_playground_train_dev.zip', 'e2_reserved_test.zip'):
        shutil.copyfile(E2 / name, OUT / name)
    artifact_paths = list(OUT.glob('*.zip')) + list(OUT.glob('*.ipynb'))
    artifacts = {p.name: {'bytes': p.stat().st_size, 'sha256': shared.sha(p)} for p in artifact_paths}
    shared.write(OUT / 'export-receipt.json', {'E1': {'raw_recordings': 256, 'splits': split_info, 'reserved': reserved_info},
        'E2': shared.read(E2 / 'export-receipt.json'), 'total_recordings': 560, 'artifacts': artifacts,
        'E2_raw_archive': str(E2 / 'e2_all_recordings.zip'), 'reserved_test_performance_scored': False,
        'cohorts_combined_for_training': False})
    print('COMPLETE', json.dumps({'E1_splits': split_info, 'E1_reserved': reserved_info, 'total_recordings': 560}), flush=True)


if __name__ == '__main__':
    main()
