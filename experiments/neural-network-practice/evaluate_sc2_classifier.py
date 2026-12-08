"""Evaluate the frozen SC2 classifier experiment on its previously used test split.

No optimization, epoch selection or test-fitted preprocessing is performed.
"""
import argparse
import json
from pathlib import Path

import numpy as np
import torch

import sc2_classifier as experiment

practice = experiment.practice


def restore_test_inputs(dataset, splits, directory, classes):
    """Reconstruct only the training-fitted vocabulary; reuse saved normalization."""
    records = practice.StructuredRecords(dataset['samples_by_id'])
    train_ids = sorted({sid for w in splits['train'] for sid in w['sample_ids']})
    print(f'Reconstructing vocabulary from {len(train_ids)} training decisions', flush=True)
    encoder = practice.StructuredEncoder().fit(records[sid] for sid in train_ids)
    print('Encoding test decisions with the frozen training vocabulary', flush=True)
    raw, mask = encoder.encode_windows(splits['test'], records)
    with np.load(directory/'scaler.npz', allow_pickle=False) as scaler:
        mean, scale = scaler['mean'], scaler['scale']
    if raw.shape[-1] != len(mean) or not np.isfinite(raw).all() or not (scale > 0).all():
        raise ValueError('Test features do not match saved normalizer')
    scaled = ((raw-mean)/scale) * mask[:, :, None]
    practice.StructuredRecords.__getitem__.cache_clear()
    return {'sequence': torch.tensor(scaled, dtype=torch.float32),
            'mask': torch.tensor(mask, dtype=torch.bool),
            'y': np.array([classes.index(w['label']) for w in splits['test']]),
            'windows': splits['test']}


def evaluate_checkpoints(directory, keys, part, classes):
    results, hashes = {}, {}
    for key in keys:
        path = directory/f'{key}.pt'
        before = experiment.fingerprint(path)
        saved = torch.load(path, map_location='cpu', weights_only=True)
        if saved['classes'] != classes or saved['input_dim'] != part['sequence'].shape[-1]:
            raise ValueError('Checkpoint class order or feature width mismatch')
        model = experiment.TransferClassifier(saved['input_dim'], len(classes), saved['max_steps'], saved['sc2_dim'])
        model.load_state_dict(saved['state_dict'])
        model.eval()
        with torch.inference_mode():
            probs = torch.cat([torch.softmax(model(part['sequence'][idx], part['mask'][idx]), -1)
                               for idx in torch.arange(len(part['y'])).split(128)]).numpy()
        if not np.isfinite(probs).all() or experiment.fingerprint(path) != before:
            raise ValueError('Invalid predictions or modified checkpoint')
        results[key] = practice.evaluate(probs, part, classes)
        hashes[key] = before
        print(json.dumps({'model': key, 'window': results[key]['window']['balanced_accuracy'],
                          'run': results[key]['run']['balanced_accuracy']}), flush=True)
    return results, hashes


def run(directory, out):
    if out.exists():
        raise ValueError('Refusing to overwrite an existing test report')
    dev = json.loads((directory/'results.json').read_text())
    for file, sha in dev['sources'].items():
        if experiment.fingerprint(file) != sha:
            raise ValueError(f'Training source changed: {file}')
    torch.set_num_threads(4)
    plan = next(Path(p) for p in dev['sources'] if Path(p).name == 'main-plan-offers-v1.json')
    dataset, splits = practice.load_comparison(Path(dev['dataset']), plan)
    classes = sorted({w['label'] for w in splits['train']})
    if classes != dev['classes']:
        raise ValueError('Training class order changed')
    part = restore_test_inputs(dataset, splits, directory, classes)
    keys = [f'{arm}-seed{seed}' for arm in ('scratch', 'sc2_pretrained') for seed in dev['settings']['seeds']]
    if set(keys) != set(dev['models']):
        raise ValueError('The original paired experiment is incomplete')
    models, hashes = evaluate_checkpoints(directory, keys, part, classes)
    summary = {}
    for arm in ('scratch', 'sc2_pretrained'):
        summary[arm] = {level: {'mean': float(np.mean(values)), 'std': float(np.std(values))}
            for level in ('window', 'run')
            for values in [[models[f'{arm}-seed{s}'][level]['balanced_accuracy'] for s in dev['settings']['seeds']]]}
    # Reference the original logistic evaluation, without fitting another model.
    baseline_path = Path('C:/dev/neural-network-practice/w12-test-logistic-results.json')
    baseline = json.loads(baseline_path.read_text())
    if (Path(baseline['dataset']).resolve() != Path(dev['dataset']).resolve() or baseline['classes'] != classes
            or baseline['partitions']['test']['windows'] != len(part['y'])):
        raise ValueError('Historical baseline uses a different evaluation cohort')
    baselines = baseline['models']['logistic']['test']
    report = {'experiment': 'Frozen SC2-pretrained commander classifier test evaluation',
              'test_previously_used': True, 'retrained': False, 'checkpoint_selection_changed': False,
              'preprocessing': 'Training-only reconstructed vocabulary; saved mean/scale; no test fit',
              'checkpoint_sha256': hashes, 'classes': classes,
              'test': {'windows': len(part['y']), 'runs': len({w['run_id'] for w in part['windows']}),
                       'groups': len({w['group'] for w in part['windows']})},
              'models': models, 'summary': summary, 'logistic': baselines['model'],
              'majority': baselines['majority_baseline'],
              'baseline_source': str(baseline_path), 'baseline_sha256': experiment.fingerprint(baseline_path),
              'dev_report_sha256': experiment.fingerprint(directory/'results.json')}
    out.write_text(json.dumps(report, indent=2))
    print(json.dumps({'test': report['test'], 'summary': summary,
                      'logistic': {k: baselines['model'][k]['balanced_accuracy'] for k in ('window', 'run')}}, indent=2), flush=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--experiment', type=Path, default=experiment.ROOT/'outputs/sc2-classifier-20261207')
    parser.add_argument('--out', type=Path, required=True)
    args = parser.parse_args()
    run(args.experiment, args.out)
