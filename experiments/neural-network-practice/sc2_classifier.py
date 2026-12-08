"""Paired StarCraft action pretraining -> commander identity, dev only.

Run in outputs/neural-practice-adaptation-20261205/venv. Reuses the existing
classifier unchanged, with source-domain projections for the auxiliary task.
"""
import argparse
import copy
import hashlib
import json
from pathlib import Path

import numpy as np
import torch
from torch import nn

import neural_network_practice_codex as practice

ROOT = Path(__file__).resolve().parents[2]
SC2 = ROOT / 'outputs/sc2motion-20k-20261205/sc2-train-20k.npz'
DATASET = ROOT / 'outputs/comparison-v13-offers-v1-w12-20261205'


class TransferClassifier(practice.SmallTransformerClassifier):
    """Identical target classifier, plus a source-only input projection and head."""
    def __init__(self, input_dim, num_classes, max_steps, sc2_dim):
        super().__init__(input_dim, num_classes, max_steps)
        self.sc2_projection = nn.Linear(sc2_dim, self.d_model)
        self.sc2_head = nn.Linear(self.d_model, len(practice.SC2_CLASSES))

    def source_logits(self, x, mask):
        steps = x.shape[1]
        if steps > self.max_steps or mask.shape != x.shape[:2]:
            raise ValueError('Source length/mask does not fit classifier positions')
        hidden = self.sc2_projection(x) + self.position_embedding[:, :steps]
        causal = torch.triu(torch.ones((steps, steps), dtype=torch.bool, device=x.device), diagonal=1)
        hidden = self.encoder(hidden, mask=causal, src_key_padding_mask=~mask)
        return self.sc2_head(self.norm(hidden))


def pretrain(model, source, epochs, batch_size, seed):
    if epochs < 1 or batch_size < 1:
        raise ValueError('Positive pretraining epochs/batch size required')
    train, dev = source['train'], source['dev']
    opt = torch.optim.AdamW(model.parameters(), lr=.001)
    generator = torch.Generator().manual_seed(seed)
    history = []
    rate = train['y'].mean((0, 1)).clamp(1e-4, 1-1e-4)
    base_loss = nn.functional.binary_cross_entropy_with_logits(torch.logit(rate).expand_as(dev['y']), dev['y']).item()
    for epoch in range(epochs):
        model.train()
        for idx in torch.randperm(len(train['y']), generator=generator).split(batch_size):
            opt.zero_grad()
            logits = model.source_logits(train['x'][idx], train['mask'][idx])
            loss = nn.functional.binary_cross_entropy_with_logits(logits, train['y'][idx], reduction='none').mean(-1)
            loss = (loss * train['mask'][idx]).sum() / train['mask'][idx].sum()
            loss.backward()
            opt.step()
        model.eval()
        with torch.no_grad():
            total = count = 0
            for idx in torch.arange(len(dev['y'])).split(batch_size):
                logits = model.source_logits(dev['x'][idx], dev['mask'][idx])
                losses = nn.functional.binary_cross_entropy_with_logits(logits, dev['y'][idx], reduction='none').mean(-1)
                total += float((losses * dev['mask'][idx]).sum())
                count += int(dev['mask'][idx].sum())
        history.append(total/count)
        print(f'SC2 epoch {epoch+1}/{epochs}: dev BCE {history[-1]:.4f}, base-rate {base_loss:.4f}', flush=True)
    return {'dev_bce': history, 'base_rate_dev_bce': base_loss}


def fingerprint(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def run(args):
    if min(args.seeds, args.pretrain_epochs, args.epochs, args.batch_size) < 1:
        raise ValueError('Seeds and epoch/batch counts must be positive')
    args.out.mkdir(parents=True, exist_ok=False)
    torch.set_num_threads(4)
    dataset, splits = practice.load_comparison(args.dataset, args.plan)
    # No test rows enter preprocessing, training or evaluation.
    splits.pop('test', None)
    data, classes, baseline_scaler, scaler = practice.prepare_inputs(dataset, splits)
    source = practice.load_sc2(args.sc2)
    if source['train']['x'].shape[1] > data['train']['sequence'].shape[1]:
        raise ValueError('Source sequences exceed classifier window length')
    report = {'experiment': 'SC2 action pretraining for commander identity', 'test_evaluated': False,
              'dataset': str(args.dataset), 'classes': classes,
              'settings': {'seeds': list(range(args.seeds)), 'pretrain_epochs': args.pretrain_epochs,
                           'classifier_epochs': args.epochs, 'batch_size': args.batch_size,
                           'learning_rate': .001, 'selection': 'Lowest classifier dev cross-entropy per arm',
                           'paired': 'Identical initial weights, fine-tuning dropout seed and minibatch order',
                           'transfer': 'Encoder, normalization and first 9 learned positions; source-specific projection/head',
                           'source_task': '9-class multilabel action prediction at each SC2 step, BCE',
                           'target_task': '4-class commander identity from final CLS, cross-entropy'},
              'sources': {str(p): fingerprint(p) for p in [Path(__file__), Path(practice.__file__),
                          args.sc2, args.dataset/'dataset.json', args.plan]},
              'partitions': {name: {'windows': len(rows), 'runs': len({w['run_id'] for w in rows}),
                                   'groups': len({w['group'] for w in rows})} for name, rows in splits.items()},
              'source_sequences': {name: len(part['y']) for name, part in source.items()},
              'models': {}, 'pretraining': {}}
    logistic = practice.train_basic_logistic_regression(data)
    report['logistic'] = practice.evaluate(logistic.predict_proba(data['dev']['baseline']), data['dev'], classes)
    majority = np.bincount(data['train']['y'], weights=practice.run_weights(data['train']['windows'])).argmax()
    base = np.zeros((len(data['dev']['y']), len(classes)))
    base[:, majority] = 1
    report['majority'] = practice.evaluate(base, data['dev'], classes)
    np.savez(args.out/'scaler.npz', mean=scaler.mean_, scale=scaler.scale_)
    for seed in range(args.seeds):
        torch.manual_seed(seed)
        initial = TransferClassifier(data['train']['sequence'].shape[-1], len(classes),
                                     data['train']['sequence'].shape[1], source['train']['x'].shape[-1])
        for arm in ('scratch', 'sc2_pretrained'):
            print(f'\n--- {arm}, seed {seed} ---', flush=True)
            model = copy.deepcopy(initial)
            if arm == 'sc2_pretrained':
                torch.manual_seed(seed+2000)
                report['pretraining'][str(seed)] = pretrain(model, source, args.pretrain_epochs, args.batch_size, seed)
                # Auxiliary learning must not modify the target-specific projection/head/CLS.
                for key, value in initial.state_dict().items():
                    if key.startswith(('input_projection.', 'classifier.', 'cls_token')):
                        assert torch.equal(model.state_dict()[key], value), key
            torch.manual_seed(seed+1000)
            practice.train_loop(model, data['train'], data['dev'], args.epochs, args.batch_size, seed=seed)
            model.eval()
            with torch.no_grad():
                probs = torch.softmax(model(data['dev']['sequence'], data['dev']['mask']), -1).numpy()
            key = f'{arm}-seed{seed}'
            metrics = practice.evaluate(probs, data['dev'], classes)
            report['models'][key] = {'dev': metrics}
            torch.save({'state_dict': model.state_dict(), 'classes': classes,
                        'input_dim': data['train']['sequence'].shape[-1], 'max_steps': model.max_steps,
                        'sc2_dim': source['train']['x'].shape[-1]}, args.out/f'{key}.pt')
            print(json.dumps({'arm': key, 'window': metrics['window']['balanced_accuracy'],
                              'run': metrics['run']['balanced_accuracy']}), flush=True)
            (args.out/'results.json').write_text(json.dumps(report, indent=2))
    report['summary'] = {}
    for arm in ('scratch', 'sc2_pretrained'):
        report['summary'][arm] = {level: {'mean': float(np.mean(values)), 'std': float(np.std(values))}
            for level in ('window', 'run')
            for values in [[report['models'][f'{arm}-seed{s}']['dev'][level]['balanced_accuracy'] for s in range(args.seeds)]]}
    (args.out/'results.json').write_text(json.dumps(report, indent=2))
    print(json.dumps(report['summary'], indent=2), flush=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--dataset', type=Path, default=DATASET)
    parser.add_argument('--plan', type=Path, default=practice.MAIN_PLAN)
    parser.add_argument('--sc2', type=Path, default=SC2)
    parser.add_argument('--out', type=Path, required=True)
    parser.add_argument('--seeds', type=int, default=3)
    parser.add_argument('--pretrain-epochs', type=int, default=5)
    parser.add_argument('--epochs', type=int, default=10)
    parser.add_argument('--batch-size', type=int, default=64)
    run(parser.parse_args())
