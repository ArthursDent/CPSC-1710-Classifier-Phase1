"""Local, identity-blind inference worker for Commander duel (no API calls)."""
import argparse
import json
import os
from pathlib import Path
import sys
import time

import numpy as np
import torch

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'experiments/neural-network-practice'))
import sc2_classifier as experiment

practice = experiment.practice
DEFAULT_BUNDLE = ROOT / 'assets/commander_networks'


def safe_sample(row, orders=True):
    """The offline export contract; provenance and outcome fields never enter features."""
    ctx = row['context']
    return {'observation': row['observation'], 'available_actions': row['available_actions'],
            'context': {k: ctx[k] for k in ('time', 'decision', 'events') if k in ctx},
            'options': row.get('options', {}), 'orders': row.get('orders', []) if orders else []}


def encode(encoder, rows):
    rows = [safe_sample(r) for r in rows]
    window = {'sample_ids': list(range(len(rows))), 'times_s': [r['context']['time'] for r in rows]}
    return encoder.encode_windows([window], dict(enumerate(rows)))


def window_agreement(probabilities, classes):
    """Agreement is a gate, not independent evidence: both windows can be wrong."""
    winners = [int(p.argmax()) for p in probabilities]
    agreed = winners[0] == winners[1]
    return {'identity': classes[winners[0]] if agreed else '',
            'confidence': float(np.mean(probabilities, axis=0)[winners[0]]) if agreed else 0.0,
            'windows': [classes[i] for i in winners]}


class Networks:
    def __init__(self, bundle=DEFAULT_BUNDLE):
        torch.set_num_threads(1)
        meta = json.loads((bundle / 'identity.json').read_text())
        self.encoder = practice.StructuredEncoder()
        self.encoder.vocabs_ = meta['vocabulary']
        self.mean = np.array(meta['mean'])
        self.scale = np.array(meta['scale'])
        saved = torch.load(bundle / 'identity.pt', map_location='cpu', weights_only=True)
        self.classes = saved['classes']
        self.window = saved['max_steps']
        self.identity = experiment.TransferClassifier(saved['input_dim'], len(self.classes), self.window, saved['sc2_dim'])
        self.identity.load_state_dict(saved['state_dict'])
        self.identity.eval()
        self.policy = None
        if (bundle / 'policy.pt').exists():
            p = torch.load(bundle / 'policy.pt', map_location='cpu', weights_only=True)
            self.policy_encoder = practice.StructuredEncoder()
            self.policy_encoder.vocabs_ = p['vocabulary']
            self.policy_mean, self.policy_scale = np.array(p['mean']), np.array(p['scale'])
            self.commanders, self.order_types = p['commanders'], p['order_types']
            self.thresholds = np.array(p['thresholds'])
            self.policy = practice.PolicyTransformer(len(self.policy_mean), len(self.commanders), len(self.order_types), p['max_steps'])
            self.policy.load_state_dict(p['state_dict'])
            self.policy.eval()

    @torch.inference_mode()
    def classify(self, rows):
        if len(rows) != 2 * self.window:
            raise ValueError('Identification needs two complete windows')
        probs = []
        for start in (0, self.window):
            x, mask = encode(self.encoder, rows[start:start + self.window])
            x = (x - self.mean) / self.scale
            if not np.isfinite(x).all():
                raise ValueError('Non-finite classifier features')
            probs.append(torch.softmax(self.identity(torch.tensor(x, dtype=torch.float32), torch.tensor(mask, dtype=torch.bool)), -1)[0].numpy())
        return window_agreement(probs, self.classes)

    @torch.inference_mode()
    def predict(self, history, current, identity):
        if self.policy is None:
            return {'error': 'Decision predictor checkpoint unavailable'}
        if identity not in self.commanders:
            return {'error': 'Identity is outside predictor classes'}
        steps = self.policy.position_embedding.shape[1]
        rows = [safe_sample(r) for r in history[-(steps - 1):]] + [safe_sample(current, orders=False)]
        full, mask = encode(self.policy_encoder, rows)
        observed, _ = encode(self.policy_encoder, [{**r, 'orders': []} for r in rows])
        previous = np.zeros_like(full)
        previous[:, 1:] = full[:, :-1]
        x = (np.concatenate([previous, observed], -1) - self.policy_mean) / self.policy_scale
        if not np.isfinite(x).all():
            raise ValueError('Non-finite predictor features')
        logits = self.policy(torch.tensor(x, dtype=torch.float32), torch.tensor(mask, dtype=torch.bool), torch.tensor([self.commanders.index(identity)]))
        probabilities = torch.sigmoid(logits[0, -1]).numpy()
        return {'orders': [kind for kind, p, threshold in zip(self.order_types, probabilities, self.thresholds) if p >= threshold]}

    def run(self, job):
        if job['kind'] == 'classify':
            return self.classify(job['history'])
        if job['kind'] == 'predict':
            return self.predict(job['history'], job['current'], job['identity'])
        raise ValueError('Unknown inference operation')


def atomic_json(path, value):
    temporary = path.with_suffix('.tmp')
    temporary.write_text(json.dumps(value, allow_nan=False), encoding='utf-8')
    os.replace(temporary, path)


def serve(directory, bundle):
    try:
        networks = Networks(bundle)
        atomic_json(directory / 'ready.json', {'window': networks.window, 'predictor': networks.policy is not None})
    except Exception as exc:
        atomic_json(directory / 'ready.json', {'error': str(exc)})
        return
    try:
        while not (directory / 'stop').exists():
            for path in sorted(directory.glob('*.request.json')):
                try:
                    job = json.loads(path.read_text(encoding='utf-8'))
                    reply = networks.run(job)
                except Exception as exc:
                    reply = {'error': str(exc)}
                atomic_json(path.with_name(path.name.replace('.request.', '.reply.')), reply)
                path.unlink()
            time.sleep(0.01)
    finally:
        # This unique directory was created exclusively for this worker.
        for path in directory.iterdir():
            if path.is_file():
                path.unlink()
        directory.rmdir()


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--directory', type=Path, required=True)
    parser.add_argument('--bundle', type=Path, default=DEFAULT_BUNDLE)
    args = parser.parse_args()
    serve(args.directory, args.bundle)
