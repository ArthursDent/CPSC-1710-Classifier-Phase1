"""Independent saved-probability, baseline and paired-inference audit."""
import hashlib
import itertools
import json
import collections
from pathlib import Path
import time
import numpy as np

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / 'outputs/e2-identity-prediction-20261212'


def read(path):
    return json.loads(Path(path).read_text(encoding='utf-8-sig'))


def sha(path):
    h = hashlib.sha256()
    with Path(path).open('rb') as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b''):
            h.update(block)
    return h.hexdigest()


def main():
    result = read(OUT / 'results.json')
    meta = read(OUT / 'test-windows.json')
    rows = read(OUT / 'run-scores.json')
    types = read(OUT / 'preprocessing.json')['order_types']
    groups = result['primary_groups']
    windows = meta['windows']
    truth = [set(s) for s in meta['target_sets']]
    training = read(ROOT / 'outputs/e1-e2-transfer-20261212/e2-train.json')
    counts = collections.Counter(w['run_id'] for w in training['windows'])
    weights = np.array([1 / counts[w['run_id']] for w in training['windows']])
    weights = (weights / weights.mean()).astype(np.float32)
    frequencies = collections.Counter()
    for target, weight in zip(training['target_sets'], weights):
        frequencies[tuple(sorted(target))] += float(weight)
    common = sorted(frequencies, key=lambda k: (-frequencies[k], k))[0]
    marginal = [t for t in types if sum(float(w) for target, w in zip(training['target_sets'], weights) if t in target) / float(weights.sum()) >= .5]
    assert result['constant_baselines'] == {'always_empty': [], 'train_frequent_set': list(common), 'train_marginal_set': marginal}
    ix_run = {r['run_id']: np.array([i for i, w in enumerate(windows) if w['run_id'] == r['run_id']]) for r in rows}
    metrics = {}

    def calculate(guesses):
        e = np.array([a == b for a, b in zip(guesses, truth)], float)
        f = np.array([2*len(a & b)/(len(a)+len(b)) if a or b else 1. for a, b in zip(guesses, truth)])
        return e, f

    with np.load(OUT / 'test-predictions.npz', allow_pickle=False) as bundle:
        for variant in ['scratch', 'transfer']:
            for condition in ['none', 'true', 'inferred']:
                exact, f1 = [], []
                for seed in range(3):
                    prob = bundle[f'{variant}_{condition}_seed{seed}']
                    assert prob.shape == (len(windows), len(types)) and np.isfinite(prob).all()
                    assert (prob >= 0).all() and (prob <= 1).all()
                    guesses = [{t for t, v in zip(types, row) if v >= .5} for row in prob]
                    e, f = calculate(guesses); exact.append(e); f1.append(f)
                metrics[f'{variant}_{condition}'] = (np.mean(exact, axis=0), np.mean(f1, axis=0))
        metrics['repeat'] = calculate([set(s) for s in meta['repeat_sets']])
        for name, constant in result['constant_baselines'].items():
            metrics[name] = calculate([set(constant)] * len(truth))
        group_values = {}
        for name, (exact, f1) in metrics.items():
            for suffix, values in [('exact', exact), ('setF1', f1)]:
                key = name + '_' + suffix
                assert np.allclose(bundle[key], values, atol=1e-12), key
                for row in rows:
                    assert abs(values[ix_run[row['run_id']]].mean() - row[key]) < 1e-12
                group_values[key] = {}
                for group in groups:
                    members = [r for r in rows if r['group'] == group]
                    assert len(members) == 8
                    # All four identities/two sides present: equal run mean is
                    # independently equivalent to side/model/group aggregation.
                    v = float(np.mean([values[ix_run[r['run_id']]].mean() for r in members]))
                    group_values[key][group] = v
                    assert abs(v - result['per_group'][key][group]) < 1e-12
                assert abs(np.mean(list(group_values[key].values())) - result['reports']['combined']['metrics'][key]) < 1e-12
    tests = {}
    for baseline in ['repeat', 'transfer_none']:
        d = np.array([group_values['transfer_inferred_exact'][g] - group_values[baseline + '_exact'][g] for g in groups])
        observed = d.mean()
        null = [np.mean(d * signs) for signs in itertools.product([-1, 1], repeat=8)]
        pvalue = sum(abs(v) >= abs(observed)-1e-14 for v in null) / 256
        test = result['primary_tests_transfer_inferred_minus_baseline'][baseline]
        assert abs(pvalue - test['p_raw']) < 1e-12 and abs(observed - test['effect']) < 1e-12
        tests[baseline] = {'effect': float(observed), 'p_raw': pvalue}
    order = sorted(tests, key=lambda key: tests[key]['p_raw'])
    maximum = 0
    for rank, key in enumerate(order):
        maximum = min(1, max(maximum, (2-rank)*tests[key]['p_raw']))
        assert abs(maximum - result['primary_tests_transfer_inferred_minus_baseline'][key]['p_holm']) < 1e-12
    verified = {}
    original = read(ROOT / 'outputs/increase-n-execution-20261212/e2-freeze/freeze.json')
    maps = {'original': {**original['sources_sha256'], **original['artifacts_sha256']}}
    for directory in ['e1-e2-transfer-20261212', 'e2-model-identity-20261212', 'e2-identity-prediction-20261212']:
        maps[directory] = read(ROOT / 'outputs' / directory / 'seal.json')['hashes']
    for name, mapping in maps.items():
        for path, digest in mapping.items():
            assert sha(path) == digest, path
        verified[name] = len(mapping)
    report = {'passed': True, 'time_utc': time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime()),
              'probability_sets_recomputed': 18, 'baseline_sets_recomputed': 4,
              'grouped_metrics_recomputed': len(group_values), 'paired_tests_recomputed': tests,
              'frozen_files_verified': verified,
              'raw_previous_reply_alignment_checked_by_evaluator': result['raw_causal_repeat_windows_checked']}
    with (OUT / 'verification.json').open('x', encoding='utf-8') as stream:
        json.dump(report, stream, indent=2)
    print(json.dumps(report, indent=2))


if __name__ == '__main__':
    main()
