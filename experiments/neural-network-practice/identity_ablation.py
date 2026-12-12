"""Offline identity ablation; frozen-classifier substitution models deployment errors."""
import argparse
import copy
import hashlib
import json
from collections import defaultdict
from pathlib import Path

import numpy as np
import torch

import logistic_predictor as logistic
import neural_network_practice_codex as p
import sc2_classifier

ROOT = Path(__file__).resolve().parents[2]
BASE_POLICY = p.PolicyTransformer


class BlindPolicy(BASE_POLICY):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, **kwargs)
        # Preserve initialization RNG and all other initial weights between paired arms.
        self.commander_embedding.weight.data.zero_()
        self.commander_embedding.weight.requires_grad_(False)


def fingerprint(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def histories(dataset, windows):
    by_run = defaultdict(list)
    for sid, row in dataset['samples_by_id'].items():
        by_run[row['run_id']].append((row['decision'], sid, row['time_s']))
    previous = {}
    for run in by_run.values():
        run.sort()
        for i in range(12, len(run)):
            history = run[i-12:i]
            # Do not bridge failed/missing decisions.
            if [r[0] for r in run[i-12:i+1]] != list(range(run[i][0]-12, run[i][0]+1)):
                continue
            previous[run[i][1]] = dict(sample_ids=[r[1] for r in history], times_s=[r[2] for r in history])
    keep = np.array([i for i, w in enumerate(windows) if w['sample_ids'][-1] in previous])
    selected = [previous[windows[i]['sample_ids'][-1]] for i in keep]
    for i, h in zip(keep, selected):
        assert windows[i]['sample_ids'][-1] not in h['sample_ids']
    return keep, selected


def classifier_guesses(dataset, splits, commanders, out):
    bundle = ROOT / 'assets/commander_networks'
    meta = json.loads((bundle/'identity.json').read_text())
    assert fingerprint(bundle/'identity.pt') == meta['source_sha256']
    saved = torch.load(bundle/'identity.pt', map_location='cpu', weights_only=True)
    assert saved['classes'] == commanders
    model = sc2_classifier.TransferClassifier(saved['input_dim'], len(commanders), 12, saved['sc2_dim'])
    model.load_state_dict(saved['state_dict'])
    model.eval()
    encoder = p.StructuredEncoder()
    encoder.vocabs_ = meta['vocabulary']
    records = p.StructuredRecords(dataset['samples_by_id'])
    result, stats = {}, {}
    for split in ('dev', 'test'):
        keep, history = histories(dataset, splits[split])
        x, mask = encoder.encode_windows(history, records)
        x = torch.tensor((x-np.array(meta['mean']))/np.array(meta['scale']), dtype=torch.float32)
        mask = torch.tensor(mask, dtype=torch.bool)
        with torch.inference_mode():
            probabilities = torch.cat([model(x[ix], mask[ix]).softmax(-1) for ix in torch.arange(len(x)).split(128)]).numpy()
        guesses = probabilities.argmax(-1)
        actual = np.array([commanders.index(splits[split][i]['label']) for i in keep])
        stats[split] = dict(n=len(keep), excluded=len(splits[split])-len(keep), accuracy=float((guesses==actual).mean()))
        result[split] = (keep, guesses)
        np.savez_compressed(out/f'{split}-identity.npz', indices=keep, probabilities=probabilities,
                            targets=actual, history_sample_ids=np.array([h['sample_ids'] for h in history]))
    p.StructuredRecords.__getitem__.cache_clear()
    return result, stats


def subset(part, indices):
    return {k: v[indices] if torch.is_tensor(v) else [v[i] for i in indices] for k, v in part.items()}


def evaluate(name, probabilities, targets, order_types, out, report):
    thresholds = p.tune_thresholds(probabilities['dev'], targets['dev'])
    scores = {}
    for split in ('dev', 'test'):
        scores[split] = dict(default=p.policy_metrics(probabilities[split], targets[split], order_types),
                             tuned=p.policy_metrics(probabilities[split], targets[split], order_types, thresholds))
        np.savez_compressed(out/f'{name}-{split}.npz', probabilities=probabilities[split], targets=targets[split], thresholds=thresholds)
    report['models'][name] = scores
    (out/'results.json').write_text(json.dumps(report, indent=2)+'\n')
    print(name, json.dumps(scores['test']), flush=True)


def summarize(report, out):
    metrics = ('exact_set_match', 'micro_f1', 'macro_f1', 'log_loss')
    rows = []
    for family in ('logistic', 'transformer'):
        for arm in ('none', 'true', 'inferred'):
            scores = [v['test']['default'] for k, v in report['models'].items() if k.startswith(f'{family}-{arm}-')]
            rows.append(dict(family=family, identity=arm, seeds=len(scores),
                             **{m: float(np.mean([s[m] for s in scores])) for m in metrics}))
    report['summary'] = rows
    (out/'results.json').write_text(json.dumps(report, indent=2)+'\n')
    lines = ['# Identity ablation (exploratory)', '',
             'Historical Experiment 1; identical eligible held-out windows in every arm. Transformer results average three paired seeds. Default cutoff 0.5; development-tuned scores are in results.json.', '',
             '| Predictor | Identity input | Exact set | Micro F1 | Macro F1 | Log loss |',
             '|---|---|---:|---:|---:|---:|']
    for r in rows:
        lines.append(f"| {r['family']} | {r['identity']} | {r['exact_set_match']:.2%} | {r['micro_f1']:.2%} | {r['macro_f1']:.2%} | {r['log_loss']:.4f} |")
    lines += ['', 'Inferred identity substitutes the frozen classifier guess into the true-identity-trained predictor; it is not trained on in-sample classifier guesses. Classifier inputs contain only the preceding 12 completed decisions; current target is excluded. Predictor has 11 previous decisions plus the current observation, so classifier adds one older decision as well as its learned summary. Warm-up/gapped windows are excluded from all evaluation arms, but training uses the original full train split.', '',
              'Classifier accuracy: '+json.dumps(report['classifier']), '',
              'Thresholds and checkpoints use development only. The test set was previously examined; this is exploratory. Logistic trains on final window targets; transformer trains at every valid step. Architecture comparisons are descriptive; identity comparisons within each architecture are controlled. No new API calls, collection, or changes to live networks.']
    (out/'report.md').write_text('\n'.join(lines)+'\n')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--out', type=Path, required=True)
    args = parser.parse_args()
    out = args.out
    out.mkdir(parents=True, exist_ok=False)
    protocol = dict(epochs=30, batch_size=64, seeds=[0,1,2], logistic='C=1 liblinear max_iter=1000',
                    identity_arms=['none','true','inferred: frozen classifier substitution at evaluation'],
                    selection='lowest dev BCE; per-type thresholds from dev only',
                    exploratory=True, classifier_history='12 completed decisions strictly before target; exclude warmup and gaps',
                    script_sha256=fingerprint(__file__), sources={str(f):fingerprint(f) for f in [Path(p.__file__), Path(logistic.__file__), ROOT/'assets/commander_networks/identity.pt']})
    (out/'protocol.json').write_text(json.dumps(protocol, indent=2)+'\n')
    torch.set_num_threads(4)
    reference = json.loads(logistic.REFERENCE.read_text())
    dataset, splits = p.load_comparison(Path(reference['dataset']), Path(reference['plan']))
    preprocessing = {}
    data, commanders, order_types = p.prepare_policy_inputs(dataset, splits, include_test=True, preprocessing=preprocessing)
    assert commanders == reference['commanders'] and order_types == reference['order_types']
    (out/'preprocessing.json').write_text(json.dumps(preprocessing)+'\n')
    guesses, stats = classifier_guesses(dataset, splits, commanders, out)
    evaluation = {s: subset(data[s], guesses[s][0]) for s in ('dev','test')}
    targets = {s: logistic.inputs(evaluation[s], commanders)[1] for s in evaluation}
    report = dict(protocol=protocol, dataset=reference['dataset'], plan=reference['plan'], commanders=commanders,
                  order_types=order_types, classifier=stats, models={}, windows={s:[w['window_id'] for w in evaluation[s]['windows']] for s in evaluation})
    for arm in ('none','true'):
        xx, yy = logistic.inputs(data['train'], commanders)
        if arm == 'none':
            xx = xx[:,:-len(commanders)]
        fitted = logistic.fit(xx, yy, p.run_weights(splits['train']))
        np.savez_compressed(out/f'logistic-{arm}.npz', coef=fitted[0], intercept=fitted[1], constants=fitted[2])
        for condition in (('none',) if arm == 'none' else ('true','inferred')):
            probs = {}
            for s, part in evaluation.items():
                candidate = dict(part)
                if condition == 'inferred':
                    candidate['commander'] = torch.tensor(guesses[s][1])
                x, _ = logistic.inputs(candidate, commanders)
                probs[s] = logistic.predict(x[:,:-len(commanders)] if arm == 'none' else x, *fitted)
            evaluate(f'logistic-{condition}-seed0', probs, targets, order_types, out, report)
    for seed in range(3):
        for arm in ('none','true'):
            p.PolicyTransformer = BlindPolicy if arm == 'none' else BASE_POLICY
            print(f'Training transformer {arm} seed {seed}', flush=True)
            model = p.train_policy(data, commanders, order_types, epochs=30, batch_size=64, seed=seed)
            torch.save(dict(state_dict=model.state_dict(), identity=arm, commanders=commanders, order_types=order_types), out/f'transformer-{arm}-seed{seed}.pt')
            for condition in (('none',) if arm == 'none' else ('true','inferred')):
                probs = {}
                for s, part in evaluation.items():
                    candidate = dict(part)
                    if condition == 'inferred':
                        candidate['commander'] = torch.tensor(guesses[s][1])
                    probs[s] = p.last_step(model, candidate)[0]
                evaluate(f'transformer-{condition}-seed{seed}', probs, targets, order_types, out, report)
    p.PolicyTransformer = BASE_POLICY
    summarize(report, out)
    print('Saved', out/'report.md', flush=True)


if __name__ == '__main__':
    main()
