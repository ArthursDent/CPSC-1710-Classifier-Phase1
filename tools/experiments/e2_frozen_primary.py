"""Original frozen E2 confirmatory analysis: logistic and transformer inferred-minus-none.

Follows outputs/increase-n-execution-20261212/e2-analysis-plan.json unchanged, with the
authorized N=8 expansion. Frozen weights only; no fitting. Local CPU, sealed inputs read-only.
"""
import json
from pathlib import Path
import sys
import time

import numpy as np
import torch
from threadpoolctl import threadpool_limits

sys.path.insert(0, str(Path(__file__).resolve().parent))
import e1_e2_transfer as tx  # Shared verified encoder, aggregation and country metrics.

core, frozen, scoring, p = tx.core, tx.frozen, tx.scoring, tx.p
logistic = core.logistic
ROOT, FROZEN = tx.ROOT, tx.FROZEN
OUT = ROOT / 'outputs/e2-frozen-primary-20261213'
TRANSFER = tx.OUT
FAMILIES = ('logistic', 'transformer')


def self_checks():
    tx.self_checks()
    part = {'x': torch.ones(2, 12, 3), 'mask': torch.ones(2, 12, dtype=torch.bool),
            'commander': torch.tensor([0, 1]), 'y': torch.zeros(2, 12, 4)}
    x, _ = logistic.inputs(part, ['China', 'US'])
    # The none arm drops exactly the trailing country one-hot, as at fitting time.
    assert x.shape[1] == 12 * 3 + 12 + 2 and np.array_equal(x[:, -2:], np.eye(2))


def logistic_country_prob(sequence):
    w = dict(np.load(FROZEN / 'country-logistic.npz'))
    assert list(w['classes']) == [0, 1]
    us = 1 / (1 + np.exp(-np.clip(sequence.mean(1) @ w['coef'][0] + w['intercept'][0], -40, 40)))
    return np.stack([1 - us, us], axis=1)


def plan_record(eligible):
    original = core.read(core.OUT / 'e2-analysis-plan.json')
    return {
        'created_utc': tx.stamp(),
        'status': 'Fixed before this run scores logistic arms; frozen transformer test scores were already exposed by the transfer follow-up',
        'original_plan': str(core.OUT / 'e2-analysis-plan.json'),
        'original_plan_sha256': core.sha(core.OUT / 'e2-analysis-plan.json'),
        'primary_contrasts': original['E2_final_evaluation']['primary_policy_contrasts'],
        'endpoint': original['E2_final_evaluation']['endpoint'],
        'authorized_expansion': 'Six fresh groups appended to test only (readiness N=8 complete of 12 planned); original six-group plan preserved; original/added cohorts reported',
        'test_groups': eligible,
        'inference': 'Exact paired whole-group swaps (N=8, 256 sign patterns); Holm over the two contrasts; 50000 whole-group bootstrap pointwise 95% intervals; seeds 20261212 logistic, 20261213 transformer',
        'inference_mode': 'model.eval(): dropout off, deterministic. The transfer follow-up scored with dropout active, so its scratch numbers are not reproduced exactly; the gap is recorded',
        'cutoff': 0.5, 'classifier_for_inferred': 'Frozen scratch transformer seed 0 argmax',
        'descriptive': 'True-country arms, persistence, country balanced accuracy/macro F1/confusion/run-mean classification for logistic and three transformer seeds, training-majority baseline, available-run sensitivity',
        'no_fitting_or_search': True,
    }


def score():
    tx.verify_inputs(); self_checks()
    assert not OUT.exists(), 'Never overwrite a completed analysis'
    readiness = core.read(ROOT / 'outputs/experiment2-integration-prep-20261212/readiness.json')['groups']
    eligible = [g['group'] for g in readiness if g['primary_eligible']]
    assert len(eligible) == 8
    OUT.mkdir()
    core.write(OUT / 'plan.json', plan_record(eligible))
    core.write(OUT / 'pre-score.json', {'time_utc': tx.stamp(), 'plan_sha256': core.sha(OUT / 'plan.json'),
                                        'script_sha256': core.sha(Path(__file__))})
    pre = core.read(FROZEN / 'preprocessing.json')
    arrays, meta = tx.encode('E2', 'test', pre)
    windows, sets, labels = meta['windows'], meta['target_sets'], pre['countries']
    assert meta['summary']['windows'] == 2379 and meta['summary']['runs'] == 92
    part = {k: torch.tensor(v) for k, v in arrays.items()}
    part['mask'] = torch.ones(part['sequence'].shape[:2], dtype=torch.bool)
    run_ix = {r: np.array([i for i, w in enumerate(windows) if w['run_id'] == r]) for r in sorted({w['run_id'] for w in windows})}
    rows = [{**{k: windows[ix[0]][k] for k in ['run_id', 'group', 'model', 'side', 'country', 'technical_termination']},
             'windows': len(ix)} for ix in run_ix.values()]

    classifiers = {}
    for seed in range(3):
        model = tx.make_model('country', 'country', pre, seed)
        model.load_state_dict(torch.load(tx.baseline_path('country', 'country', seed), map_location='cpu', weights_only=True)['state_dict'])
        model.eval()
        classifiers[f'transformer_seed{seed}'] = scoring.identity_prob(model, part['sequence'])
    classifiers['logistic'] = logistic_country_prob(arrays['sequence'])
    guess = classifiers['transformer_seed0'].argmax(-1)

    predictions, coverage = {}, {}
    for family in FAMILIES:
        for condition in ('none', 'true', 'inferred'):
            arm = 'none' if condition == 'none' else 'true'
            part['commander'] = torch.tensor(guess) if condition == 'inferred' else part['country']
            exacts = []
            for seed in ([0] if family == 'logistic' else range(3)):
                if family == 'logistic':
                    x, _ = logistic.inputs(part, labels)
                    if condition == 'none':
                        x = x[:, :-len(labels)]
                    w = dict(np.load(FROZEN / f'policy-logistic-{arm}.npz'))
                    probs = logistic.predict(x, w['coef'], w['intercept'], w['constants'])
                else:
                    model = tx.make_model('policy', arm, pre, seed)
                    model.load_state_dict(torch.load(tx.baseline_path('policy', arm, seed), map_location='cpu', weights_only=True)['state_dict'])
                    model.eval()
                    probs = scoring.policy_prob(model, part)
                assert np.isfinite(probs).all()
                metric, exact, _, _ = scoring.metrics(probs, sets, pre['order_types'])
                coverage[f'{family}_{condition}'] = metric['unknown_target_windows']
                predictions[f'{family}_{condition}_seed{seed}'] = probs
                exacts.append(exact)
            correct = np.mean(exacts, axis=0)  # Seeds averaged per window = averaged inside groups (linear).
            for row in rows:
                row[f'{family}_{condition}'] = float(correct[run_ix[row['run_id']]].mean())
    repeat = np.array([set(a) == set(b) for a, b in zip(meta['repeat_sets'], sets)])
    for row in rows:
        row['persistence'] = float(repeat[run_ix[row['run_id']]].mean())
        for name, prob in classifiers.items():
            row[f'country_{name}'] = float((prob[run_ix[row['run_id']]].argmax(-1) == labels.index(row['country'])).mean())

    keys = [f'{f}_{c}' for f in FAMILIES for c in ('none', 'true', 'inferred')] + ['persistence'] + [f'country_{n}' for n in classifiers]
    group_scores = {key: tx.aggregate(rows, eligible, key) for key in keys}
    # The transfer follow-up scored without model.eval() (dropout active); record, not assert, the gap.
    prior = core.read(TRANSFER / 'results.json')['per_group']
    transfer_gap = {c: float(np.mean([group_scores[f'transformer_{c}'][g] - prior[f'scratch_{c}'][g] for g in eligible]))
                    for c in ('none', 'true', 'inferred')}

    primary = {}
    for i, family in enumerate(FAMILIES):
        delta = [group_scores[f'{family}_inferred'][g] - group_scores[f'{family}_none'][g] for g in eligible]
        primary[family] = {**scoring.paired_inference(delta, 20261212 + i),
                           'none_accuracy': float(np.mean(list(group_scores[f'{family}_none'].values()))),
                           'inferred_accuracy': float(np.mean(list(group_scores[f'{family}_inferred'].values()))),
                           'practical_target_pp': 5}
    for family, adj in zip(FAMILIES, scoring.holm([primary[f]['p_raw'] for f in FAMILIES])):
        primary[family]['p_holm'] = adj

    cohorts = {}
    for cohort, selected in tx.cohort_groups(eligible).items():
        cohorts[cohort] = {'N': len(selected), 'accuracy': {k: float(np.mean([group_scores[k][g] for g in selected])) for k in keys}}
        for family in FAMILIES:
            cohorts[cohort][f'{family}_inferred_minus_none'] = float(np.mean([group_scores[f'{family}_inferred'][g] - group_scores[f'{family}_none'][g] for g in selected]))
    all_groups = [g['group'] for g in readiness]
    cohorts['available_run_sensitivity'] = {'N': len(all_groups), 'accuracy': {k: float(np.mean(list(tx.aggregate(rows, all_groups, k, complete=False).values()))) for k in keys}}

    train = core.read(TRANSFER / 'e2-train.json')['windows']  # Frozen train partition, prepared before any test access.
    train_w = p.run_weights(train)
    majority = max(labels, key=lambda c: sum(w for w, m in zip(train_w, train) if m['country'] == c))
    country = {'majority_baseline': {'class': majority, 'equal_group_accuracy': float(np.mean(list(tx.aggregate(
        [{**r, 'm': float(r['country'] == majority)} for r in rows], eligible, 'm').values()))), 'balanced_accuracy': 0.5}}
    for name, prob in classifiers.items():
        country[name] = {}
        for cohort, selected in tx.cohort_groups(eligible).items():
            ix = np.array([i for i, w in enumerate(windows) if w['group'] in selected])
            country[name][cohort] = tx.country_metrics(prob[ix], arrays['country'][ix], [windows[i] for i in ix])
        values = np.array([group_scores[f'country_{name}'][g] for g in eligible])
        boot = values[np.random.default_rng(20261214).integers(0, len(values), (50000, len(values)))].mean(1)
        country[name]['equal_group_accuracy'] = {'value': float(values.mean()), 'CI95': np.quantile(boot, [.025, .975]).tolist()}

    np.savez_compressed(OUT / 'test-predictions.npz', **predictions, **{f'country_{k}': v for k, v in classifiers.items()})
    core.write(OUT / 'run-scores.json', rows)
    core.write(OUT / 'results.json', {
        'time_utc': tx.stamp(), 'test': meta['summary'], 'eligibility': readiness, 'primary': primary,
        'policy': cohorts, 'per_group': group_scores, 'country': country, 'unknown_target_windows': coverage,
        'eval_mode_minus_transfer_scratch_mean': transfer_gap, 'frozen_artifacts_unchanged': True,
        'warning': 'Transformer test scores (dropout-noisy) were exposed by the transfer follow-up before this run; logistic arms scored here for the first time. No tuning on these scores.'})
    tx.verify_inputs()
    print(json.dumps({'primary': primary, 'combined': cohorts['combined']}, indent=2), flush=True)


if __name__ == '__main__':
    torch.set_num_threads(4)
    with threadpool_limits(limits=4):
        (self_checks if sys.argv[1:] == ['check'] else score)()
