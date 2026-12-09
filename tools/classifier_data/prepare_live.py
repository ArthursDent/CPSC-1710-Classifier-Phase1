"""Package frozen identity weights and their training-only vocabulary for live inference."""
import argparse
import json
from pathlib import Path
import shutil

from live_inference import DEFAULT_BUNDLE, ROOT, experiment, practice
import numpy as np
import torch


def prepare(out, policy=False):
    source = ROOT / 'outputs/sc2-classifier-20261207'
    report = json.loads((source / 'results.json').read_text())
    plan = next(Path(p) for p in report['sources'] if Path(p).name == 'main-plan-offers-v1.json')
    dataset, splits = practice.load_comparison(Path(report['dataset']), plan)
    records = practice.StructuredRecords(dataset['samples_by_id'])
    ids = sorted({sid for w in splits['train'] for sid in w['sample_ids']})
    encoder = practice.StructuredEncoder().fit(records[sid] for sid in ids)
    out.mkdir(parents=True, exist_ok=True)
    with np.load(source / 'scaler.npz', allow_pickle=False) as scaler:
        meta = {'vocabulary': encoder.vocabs_, 'mean': scaler['mean'].tolist(), 'scale': scaler['scale'].tolist(),
                'checkpoint': 'scratch-seed0.pt', 'source_sha256': experiment.fingerprint(source / 'scratch-seed0.pt'),
                'note': 'Fixed seed 0, no live-result selection; trained on v13, live v16 is exploratory.'}
    (out / 'identity.json').write_text(json.dumps(meta, indent=2))
    shutil.copyfile(source / 'scratch-seed0.pt', out / 'identity.pt')
    print(f'Packaged frozen identity network in {out}', flush=True)
    if policy:
        # Reproduce the existing scratch predictor, seed 0, 30 epochs. No test rows or new choices.
        preprocessing = {}
        data, commanders, order_types = practice.prepare_policy_inputs(dataset, splits, preprocessing=preprocessing)
        torch.set_num_threads(4)
        model = practice.train_policy(data, commanders, order_types, epochs=30, batch_size=64, seed=0)
        thresholds = practice.tune_thresholds(*practice.last_step(model, data['dev'])[:2])
        saved = {'state_dict': model.state_dict(), 'commanders': commanders, 'order_types': order_types,
                 'max_steps': int(model.position_embedding.shape[1]), 'thresholds': thresholds.tolist(), **preprocessing}
        torch.save(saved, out / 'policy.pt')
        (out / 'policy-provenance.json').write_text(json.dumps({'settings': {'epochs':30,'batch_size':64,'seed':0},
            'dataset': report['dataset'], 'plan': str(plan), 'test_used': False,
            'checkpoint_sha256': experiment.fingerprint(out / 'policy.pt'),
            'dev': practice.evaluate_policy(model, data, commanders, order_types, 'dev', thresholds)}, indent=2))
        print(f'Saved decision predictor in {out}', flush=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--out', type=Path, default=DEFAULT_BUNDLE)
    parser.add_argument('--policy', action='store_true', help='Reproduce the approved seed-0 scratch predictor on train/dev only')
    args = parser.parse_args()
    prepare(args.out, args.policy)
