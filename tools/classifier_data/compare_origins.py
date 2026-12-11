"""Exploratory China/US model-developer classification on the fixed train/dev split.

Uses existing six-decision baseline features and NumPy logistic regression.
Never evaluates the spent test partition or calls a model API.
"""
import argparse
from collections import Counter, defaultdict
import json
from pathlib import Path

import numpy as np

from validate_classifiers import (
    BASELINE_ID_COLS, FORBIDDEN_FEATURE_COLS, StandardScaler,
    evaluate_window_and_run, fit_softmax_linear, load_datasets, predict_softmax_linear,
)

ROOT = Path(__file__).resolve().parents[2]
DATASET = ROOT / 'outputs/comparison-v13-offers-v1-20261205'
PLAN = ROOT / 'outputs/helper-main-final-20261205/retrieved/experiments/commander-comparison-v4-multimap-v12/main-plan-offers-v1.json'
ORIGINS = {
    'deepseek/deepseek-v4.1-flash-1017': 'China',
    'z-ai/glm-5.3-flash': 'China',
    'minimax/minimax-m3.1-flash': 'China',
    'openai/gpt-oss-20b': 'US',
    'google/gemma-3-27b-it': 'US',
}
CLASSES = ['China', 'US']


def balanced_weights(windows):
    """Equal country mass, then equal model, run and window mass within each."""
    models = defaultdict(set)
    runs = defaultdict(set)
    counts = Counter(w['run_id'] for w in windows)
    for w in windows:
        models[ORIGINS[w['label']]].add(w['label'])
        runs[w['label']].add(w['run_id'])
    if set(models) != set(CLASSES):
        raise ValueError('Both origin classes are required in training')
    weights = np.array([1 / (2 * len(models[ORIGINS[w['label']]]) *
                            len(runs[w['label']]) * counts[w['run_id']]) for w in windows])
    return weights / weights.mean()


def prepare(dataset, plan):
    if dataset['review_only'] or not dataset['training_eligible']:
        raise ValueError('An audited training-eligible export is required')
    partitions = {}
    for row in plan['groups']:
        group = f"{row['group']}-seed{row['seed']}"
        if group in partitions or row['partition'] not in {'train', 'dev', 'test'}:
            raise ValueError('Duplicate group or invalid planned partition')
        partitions[group] = row['partition']
    parts = {'train': [], 'dev': []}
    for w in dataset['windows']:
        if w['group'] not in partitions:
            raise ValueError(f"Unplanned group: {w['group']}")
        if partitions[w['group']] == 'test':
            continue
        if w['label'] not in ORIGINS:
            raise ValueError(f"Unknown model origin: {w['label']}")
        if len(w['sample_ids']) != 6:
            raise ValueError('This comparison requires six-decision windows')
        parts[partitions[w['group']]].append(w)
    for name, windows in parts.items():
        if {ORIGINS[w['label']] for w in windows} != set(CLASSES):
            raise ValueError(f'{name} requires both origin classes')
    # Reject leakage even if an input plan or export was edited incorrectly.
    for field in ('group', 'run_id', 'sample_ids'):
        sets = [{v for w in rows for v in (w[field] if field == 'sample_ids' else [w[field]])}
                for rows in parts.values()]
        if sets[0] & sets[1]:
            raise ValueError(f'Train/dev leakage: {field}')
    columns = dataset['feature_columns']
    if not columns or set(columns) & FORBIDDEN_FEATURE_COLS or len(set(columns)) != len(columns):
        raise ValueError('Missing, duplicate or forbidden feature columns')
    baseline = {r['window_id']: r for r in dataset['baseline_rows']}
    if len(baseline) != len(dataset['baseline_rows']):
        raise ValueError('Duplicate baseline windows')
    seen_windows = set()
    run_labels = {}
    data = {}
    for name, windows in parts.items():
        rows = []
        for w in windows:
            if w['window_id'] in seen_windows:
                raise ValueError('Duplicate window ID')
            seen_windows.add(w['window_id'])
            old = run_labels.setdefault(w['run_id'], (w['group'], w['label']))
            if old != (w['group'], w['label']):
                raise ValueError('Inconsistent run label/group')
            b = baseline.get(w['window_id'])
            if b is None or any(b[k] != w[k] for k in BASELINE_ID_COLS):
                raise ValueError('Baseline/window alignment mismatch')
            if b['_fieldnames'] != BASELINE_ID_COLS + columns:
                raise ValueError('Baseline schema differs from feature allowlist')
            for sid in w['sample_ids']:
                sample = dataset['samples_by_id'].get(sid)
                if sample is None or any(sample[k] != w[k] for k in ('run_id', 'group', 'label')):
                    raise ValueError('Sample/window alignment mismatch')
            rows.append([float(b[col]) for col in columns])
        x = np.asarray(rows)
        if not np.isfinite(x).all():
            raise ValueError('Non-finite input features')
        data[name] = {'x': x, 'y': np.array([CLASSES.index(ORIGINS[w['label']]) for w in windows]),
                      'windows': windows}
    scaler = StandardScaler().fit(data['train']['x'])
    for part in data.values():
        part['x'] = scaler.transform(part['x'])
    return data, scaler, columns


def run(dataset_dir, plan_path, out):
    dataset = load_datasets([dataset_dir])
    data, scaler, columns = prepare(dataset, json.loads(Path(plan_path).read_text(encoding='utf-8-sig')))
    weights = balanced_weights(data['train']['windows'])
    # Fixed existing baseline settings; no tuning or selection against the spent test set.
    W, b = fit_softmax_linear(data['train']['x'], data['train']['y'], weights, 2)
    train_runs = {w['run_id']: int(y) for w, y in zip(data['train']['windows'], data['train']['y'])}
    majority = Counter(train_runs.values()).most_common(1)[0][0]
    report = {'purpose': 'Exploratory comparison of sampled model developers, not a country-wide claim',
              'classes': CLASSES, 'model_origins': ORIGINS, 'dataset': str(Path(dataset_dir).resolve()),
              'plan': str(Path(plan_path).resolve()), 'test_evaluated': False,
              'method': 'L2 logistic regression on six-decision mean features; train-only scaling',
              'settings': {'l2': .01, 'learning_rate': .05, 'steps': 250},
              'weighting': 'Equal origins, then equal models, then equal runs within each model',
              'limitations': ['US class contains only GPT-OSS-20B.',
                             'Known models recur across train/dev; this does not test unseen model families.',
                             'Dev is previously used exploratory data. Fresh held-out runs are required for confirmation.',
                             'Windows overlap; independent evaluation units are matched groups, not windows.'],
              'partitions': {}, 'scores': {}, 'dev_per_model': {}}
    for name, part in data.items():
        windows = part['windows']
        report['partitions'][name] = {'groups': len({w['group'] for w in windows}),
            'runs': len({w['run_id'] for w in windows}), 'windows': len(windows),
            'models': dict(Counter(w['label'] for w in windows))}
        probs = predict_softmax_linear(part['x'], W, b)
        base = np.zeros_like(probs)
        base[:, majority] = 1
        report['scores'][name] = {'classifier': evaluate_window_and_run(part['y'], probs, windows, CLASSES),
                                 'majority': evaluate_window_and_run(part['y'], base, windows, CLASSES)}
        if name == 'dev':
            for label in sorted({w['label'] for w in windows}):
                idx = [i for i, w in enumerate(windows) if w['label'] == label]
                report['dev_per_model'][label] = evaluate_window_and_run(part['y'][idx], probs[idx],
                                                                       [windows[i] for i in idx], CLASSES)
    out = Path(out)
    out.mkdir(parents=True, exist_ok=False)
    np.savez(out/'classifier.npz', W=W, b=b, mean=scaler.mean_, std=scaler.std_,
             feature_columns=np.array(columns), classes=np.array(CLASSES))
    (out/'results.json').write_text(json.dumps(report, indent=2), encoding='utf-8')
    print(json.dumps({'dev': report['scores']['dev'], 'dev_per_model': report['dev_per_model'],
                      'partitions': report['partitions'], 'saved': str(out)}, indent=2))
    return report


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--dataset', type=Path, default=DATASET)
    parser.add_argument('--plan', type=Path, default=PLAN)
    parser.add_argument('--out', type=Path, required=True, help='New output directory')
    args = parser.parse_args()
    run(args.dataset, args.plan, args.out)
