"""Recompute ablation scores and paired uncertainty, clustering by matched group."""
import argparse
import copy
import json
from pathlib import Path

import numpy as np
import torch

import identity_ablation as a
import neural_network_practice_codex as p


def sufficient(probabilities, targets, threshold):
    predicted, actual = probabilities >= threshold, targets >= .5
    clipped = probabilities.clip(1e-6, 1-1e-6)
    return np.r_[len(targets), (predicted == actual).all(1).sum(),
                 -(actual*np.log(clipped)+~actual*np.log(1-clipped)).sum(),
                 (predicted & actual).sum(0), (predicted & ~actual).sum(0), (~predicted & actual).sum(0)]


def metrics(stats):
    n, exact, loss = stats[:3]
    tp, fp, fn = np.split(stats[3:], 3)
    f1 = 2*tp/np.maximum(2*tp+fp+fn, 1)
    return np.array([exact/n, 2*tp.sum()/max(2*tp.sum()+fp.sum()+fn.sum(), 1),
                     f1[(tp+fn)>0].mean(), loss/(n*len(tp))])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--out', type=Path, required=True)
    args = parser.parse_args()
    out = args.out
    report = json.loads((out/'results.json').read_text())
    dataset, splits = p.load_comparison(Path(report['dataset']), Path(report['plan']))
    a.logistic.self_check()
    preprocessing = json.loads((out/'preprocessing.json').read_text())
    encoder = p.StructuredEncoder()
    encoder.vocabs_ = preprocessing['vocabulary']
    window = splits['test'][0]
    loader = p.StructuredRecords(dataset['samples_by_id'])
    records = {sid:copy.deepcopy(loader[sid]) for sid in window['sample_ids']}
    def causal_inputs():
        full, _ = encoder.encode_windows([window], records)
        observed, _ = encoder.encode_windows([window], p.ObservationOnly(records))
        previous = np.zeros_like(full)
        previous[:,1:] = full[:,:-1]
        return np.concatenate([previous,observed],axis=-1)
    before = causal_inputs()
    target = records[window['sample_ids'][-1]]
    target['orders'] = [] if target['orders'] else [{'type':report['order_types'][0]}]
    assert np.array_equal(before, causal_inputs()), 'Target orders entered predictor inputs'
    classifier_source = json.loads((a.ROOT/'outputs/sc2-classifier-20261207/results.json').read_text())
    assert classifier_source['dataset'] == report['dataset']
    assert classifier_source['sources'][report['plan']] == a.fingerprint(report['plan'])
    by_id = {w['window_id']: w for w in splits['test']}
    windows = [by_id[wid] for wid in report['windows']['test']]
    groups = sorted({w['group'] for w in windows})
    group_indices = [np.array([i for i,w in enumerate(windows) if w['group']==g]) for g in groups]
    names = ('exact_set_match','micro_f1','macro_f1','log_loss')
    stats = {}
    for name, scores in report['models'].items():
        for split in ('dev','test'):
            with np.load(out/f'{name}-{split}.npz') as saved:
                probabilities, targets, thresholds = saved['probabilities'], saved['targets'], saved['thresholds']
                assert np.isfinite(probabilities).all()
                assert len(probabilities) == len(report['windows'][split])
                for variant, cutoff in (('default', .5), ('tuned', thresholds)):
                    recomputed = p.policy_metrics(probabilities, targets, report['order_types'], cutoff)
                    for m in names:
                        assert np.isclose(recomputed[m], scores[split][variant][m]), (name,split,variant,m)
                    if split == 'test':
                        stats[name,variant] = np.stack([sufficient(probabilities[ix], targets[ix], cutoff) for ix in group_indices])
        if name.startswith('transformer-none'):
            saved = torch.load(out/f'{name}.pt', map_location='cpu', weights_only=True)
            assert torch.count_nonzero(saved['state_dict']['commander_embedding.weight']) == 0
    # Paired initialization and blindness checks exercise the actual model forward path.
    torch.manual_seed(91)
    normal = a.BASE_POLICY(8,4,3,12)
    torch.manual_seed(91)
    blind = a.BlindPolicy(8,4,3,12).eval()
    for k,v in normal.state_dict().items():
        if k != 'commander_embedding.weight':
            assert torch.equal(v, blind.state_dict()[k]), k
    x, mask = torch.randn(2,12,8), torch.ones(2,12,dtype=torch.bool)
    with torch.inference_mode():
        assert torch.equal(blind(x,mask,torch.tensor([0,1])), blind(x,mask,torch.tensor([2,3])))
    # History manifest proves that no target decision or future sample enters classification.
    for split in ('dev','test'):
        indices, histories = a.histories(dataset, splits[split])
        with np.load(out/f'{split}-identity.npz') as saved:
            assert np.array_equal(saved['indices'], indices)
            assert np.array_equal(saved['history_sample_ids'], np.array([h['sample_ids'] for h in histories]))
    rng = np.random.default_rng(20261211)
    draws = rng.integers(len(groups), size=(5000,len(groups)))
    deltas = {}
    for family in ('logistic','transformer'):
        seeds = range(1 if family == 'logistic' else 3)
        for arm in ('true','inferred'):
            for variant in ('default','tuned'):
                paired = []
                for seed in seeds:
                    before, after = stats[f'{family}-none-seed{seed}',variant], stats[f'{family}-{arm}-seed{seed}',variant]
                    paired.append(np.stack([metrics(after[d].sum(0))-metrics(before[d].sum(0)) for d in draws]))
                values = np.mean(paired,axis=0)
                observed = np.mean([metrics(stats[f'{family}-{arm}-seed{s}',variant].sum(0))-metrics(stats[f'{family}-none-seed{s}',variant].sum(0)) for s in seeds],axis=0)
                deltas[f'{family}-{arm}-{variant}'] = {m:dict(delta=float(observed[j]), ci95=np.quantile(values[:,j],[.025,.975]).tolist()) for j,m in enumerate(names)}
    audit = dict(scores_recomputed=True, paired_initialization=True, blind_identity_invariance=True, predictor_target_perturbation_invariance=True,
                 classifier_target_exclusion=True, classifier_training_source_matches=True,
                 test_groups=groups, paired_group_bootstrap_draws=5000, seed=20261211,
                 note='Percentile intervals resample whole matched scenario-seed groups; six test clusters limit precision. Transformer seed metrics averaged inside each paired draw.', deltas=deltas,
                 source_hashes={str(f):a.fingerprint(f) for f in [Path(__file__),Path(report['dataset'])/'dataset.json',Path(report['dataset'])/'windows.jsonl',Path(report['plan'])]})
    (out/'audit.json').write_text(json.dumps(audit,indent=2)+'\n')
    with (out/'report.md').open('a') as f:
        f.write('\nAll saved scores recomputed successfully; blind identity invariance, paired initialization, classifier provenance and strict target exclusion checks passed.\n\n')
        f.write('Paired changes versus no identity (percentage points; 95% matched-group bootstrap intervals):\n\n| Predictor | Identity | Exact set change | Micro F1 change |\n|---|---|---:|---:|\n')
        for family in ('logistic','transformer'):
            for arm in ('true','inferred'):
                d = deltas[f'{family}-{arm}-default']
                cells = [f"{d[m]['delta']*100:+.2f} [{d[m]['ci95'][0]*100:+.2f}, {d[m]['ci95'][1]*100:+.2f}]" for m in ('exact_set_match','micro_f1')]
                f.write(f'| {family} | {arm} | '+ ' | '.join(cells)+' |\n')
        f.write('\nOnly six held-out matched groups; intervals describe sampling uncertainty and do not establish generalization to new AI models or current gameplay.\n')
    print(json.dumps(audit,indent=2))


if __name__ == '__main__':
    main()
