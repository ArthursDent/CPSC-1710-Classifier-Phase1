"""Next-order-type prediction conditioned on inferred four-model identity."""
import argparse
import collections
import copy
import gzip
import itertools
import json
from pathlib import Path
import sys
import zipfile

import numpy as np
import torch
from threadpoolctl import threadpool_limits

sys.path.insert(0, str(Path(__file__).resolve().parent))
import e1_e2_transfer as transfer

core, p, ROOT = transfer.core, transfer.p, transfer.ROOT
OUT = ROOT / 'outputs/e2-identity-prediction-20261212'
IDENTITY = ROOT / 'outputs/e2-model-identity-20261212'
NAMES = ['openai/gpt-oss-20b', 'z-ai/glm-5.3-flash',
         'deepseek/deepseek-v4.1-flash-1017', 'google/gemma-3-27b-it']


def verify():
    transfer.verify_inputs()
    for directory in [transfer.OUT, IDENTITY]:
        for path, digest in core.read(directory / 'seal.json')['hashes'].items():
            assert core.sha(path) == digest, path


def data(name, names):
    part = transfer.load(name, 'policy')
    part['commander'] = torch.tensor([names.index(w['model']) for w in part['windows']], dtype=torch.long)
    return part


def model_for(arm, seed, types):
    torch.manual_seed(seed)
    cls = transfer.frozen.BlindPolicy if arm == 'none' else p.PolicyTransformer
    return cls(236, 4, len(types), 12)


def set_scores(predicted, actual):
    exact, f1 = [], []
    for guess, truth in zip(predicted, actual):
        a, b = set(guess), set(truth)
        exact.append(a == b)
        f1.append(2 * len(a & b) / (len(a) + len(b)) if a or b else 1.)
    return np.asarray(exact, dtype=float), np.asarray(f1)


def statistical_check(delta):
    # Independent implementation: enumerate all 2^N whole-group arm swaps.
    d = np.asarray(delta)
    observed = float(d.mean())
    null = np.array([np.mean(d * np.array(signs)) for signs in itertools.product([-1, 1], repeat=len(d))])
    pvalue = float((np.abs(null) >= abs(observed) - 1e-14).mean())
    rng = np.random.default_rng(20261212)
    boot = d[rng.integers(0, len(d), size=(50000, len(d)))].mean(1)
    return {'effect': observed, 'CI95_pointwise': np.quantile(boot, [.025, .975]).tolist(),
            'p_raw': pvalue, 'N': len(d), 'positive_groups': int((d > 0).sum()),
            'method': 'Two-sided exact paired whole-scenario swaps; 50000 whole-scenario percentile bootstrap resamples',
            'seed': 20261212}


def self_checks():
    a, f = set_scores([[], ['known'], ['known']], [[], ['known', 'unseen'], ['known']])
    assert a.tolist() == [1., 0., 1.] and np.allclose(f, [1, 2/3, 1])
    assert statistical_check(np.ones(8))['p_raw'] == 2 / 256
    assert statistical_check(np.zeros(8))['p_raw'] == 1
    types = ['a', 'b']
    none, true = model_for('none', 0, types), model_for('true', 0, types)
    assert torch.count_nonzero(none.commander_embedding.weight) == 0
    for key, value in none.state_dict().items():
        if key != 'commander_embedding.weight':
            assert torch.equal(value, true.state_dict()[key])


def prepare():
    assert not OUT.exists(), 'Never overwrite an experiment or prior result'
    verify(); self_checks(); OUT.mkdir()
    pre = core.read(transfer.OUT / 'preprocessing.json')
    assert len(pre['policy_mean']) == 236
    e1_names = core.read(IDENTITY / 'plan.json')['E1_pretrain_classes']
    plan = {
        'time_utc': transfer.stamp(),
        'status': 'Separate follow-up fixed before fitting/scoring new identity-policy models. Earlier country-policy and four-class test results already exposed.',
        'question': 'Can inferred four-model identity predict the next action-type set better than reply persistence and a matched no-identity predictor?',
        'primary_pipeline': 'E1-pretrained policy + frozen E1-pretrained four-class classifier seed0; no best-seed selection',
        'classes': NAMES, 'E1_pretrain_classes': e1_names,
        'data': 'E1 original train only for pretraining; E2 original train/dev; 8 complete groups primary, all 12 planned groups available-run sensitivity',
        'features': 'Frozen E2 training-only scalers/vocabulary; classifier 12 preceding replies, policy 11 preceding replies + current request without current reply orders; stride3',
        'architecture': 'Existing PolicyTransformer input236 width32 heads4 one causal layer FFN64 dropout.2; four identity embeddings; fixed action-type head',
        'training': 'E2 scratch:30 epochs. Transfer:30 fixed E1 epochs then30 E2 epochs. AdamW lr.001 defaults, batch64; seeds0/1/2; lowest E2 dev BCE; equal total weight per training run in both cohorts; no class weighting',
        'pairing': 'Same initial backbone/action head and dropout/minibatch stream per seed for none/identity. Zero/frozen none embedding. Restore all identity embeddings to fresh paired E2 initialization after E1 pretraining; never relabel MiniMax as Gemma. Fresh E2 optimizer, fine-tune all trainable weights.',
        'inference': 'Fixed cutoff.5; none, true identity oracle, inferred identity from own frozen scratch/transfer classifier seed0. Average three policy-seed accuracies within groups; no model selection.',
        'baselines': 'Repeat actual previous completed reply type set (primary); always-empty, train-only equal-run most frequent exact set and train-only equal-run marginal >=.5 set (descriptive)',
        'primary_contrasts': ['transfer inferred identity minus repeat-previous set', 'transfer inferred identity minus transfer no-identity predictor'],
        'statistics': 'Two-sided paired whole-group swaps, all256 for8 groups; Holm over these two comparisons; 50000 group-bootstrap pointwise95% intervals. Post-exposure follow-up, not fresh confirmatory evidence.',
        'aggregation': 'Windows within run; two sides within model; four models within group; equal complete groups. Training seeds averaged inside groups, never counted as independent samples.',
        'secondary': 'Scratch versions, true-identity oracle, original/added cohorts, each model, all-available12-group sensitivity; mean per-window setF1 (empty/empty=1) and unknown-type coverage; descriptive.',
        'scope': 'Next action-type sets only, not units/targets/coordinates or tactical success. No architecture/cutoff/seed search or significance guarantee.',
        'acceptance': 'Verify frozen sources and classifiers, causal target/previous-reply alignment, matched initialization, no MiniMax relabel, six pairs of checkpoint reloads, sealed choices/weights before new scoring, saved-probability and independent group inference checks.',
        'no_paid_calls_or_deployment': True,
    }
    core.write(OUT / 'plan.json', plan)
    core.write(OUT / 'preprocessing.json', pre)
    inputs = [Path(__file__), Path(transfer.__file__), OUT / 'plan.json', OUT / 'preprocessing.json',
              IDENTITY / 'test-probabilities.npz', IDENTITY / 'test-windows.json',
              transfer.OUT / 'test-windows.json']
    inputs += [transfer.OUT / f'{n}.{ext}' for n in ['e1-train', 'e2-train', 'e2-dev'] for ext in ['npz', 'json']]
    core.write(OUT / 'preparation.json', {'time_utc': transfer.stamp(), 'hashes': {str(path): core.sha(path) for path in inputs},
        'self_checks_passed': True, 'no_new_policy_test_scores': True})
    print('Fixed identity-prediction plan and authenticated training inputs', flush=True)


def train():
    verify(); self_checks()
    assert not (OUT / 'seal.json').exists()
    for path, digest in core.read(OUT / 'preparation.json')['hashes'].items():
        assert core.sha(path) == digest, path
    pre = core.read(OUT / 'preprocessing.json'); types = pre['order_types']
    names = core.read(OUT / 'plan.json')['E1_pretrain_classes']
    e1, e2, dev = data('e1-train', names), data('e2-train', NAMES), data('e2-dev', NAMES)
    (OUT / 'checkpoints').mkdir(exist_ok=False)
    logs = {}
    for seed in range(3):
        for arm in ['none', 'true']:
            initial = model_for(arm, seed, types)
            dropout_rng = torch.get_rng_state()
            for variant in ['scratch', 'transfer']:
                model = copy.deepcopy(initial)
                torch.set_rng_state(dropout_rng)
                name = f'{variant}-{arm}-seed{seed}'
                log = {}
                if variant == 'transfer':
                    print('PRETRAIN', name, flush=True)
                    log['pretrain'] = transfer.fit(model, e1, None, 'policy', 30, seed, balance=False)
                    model.commander_embedding.load_state_dict(initial.commander_embedding.state_dict())
                    assert torch.equal(model.commander_embedding.weight, initial.commander_embedding.weight)
                torch.set_rng_state(dropout_rng)
                print('FINETUNE', name, flush=True)
                log['finetune'] = transfer.fit(model, e2, dev, 'policy', 30, seed)
                if arm == 'none':
                    assert torch.count_nonzero(model.commander_embedding.weight) == 0
                path = OUT / 'checkpoints' / f'{name}.pt'
                torch.save({'state_dict': model.state_dict(), 'classes': NAMES, 'order_types': types,
                            'variant': variant, 'arm': arm, 'seed': seed}, path)
                check = model_for(arm, seed, types)
                check.load_state_dict(torch.load(path, map_location='cpu', weights_only=True)['state_dict'])
                model.eval(); check.eval()
                with torch.inference_mode():
                    a = model(dev['x'][:4], dev['mask'][:4], dev['commander'][:4])
                    b = check(dev['x'][:4], dev['mask'][:4], dev['commander'][:4])
                    assert torch.equal(a, b)
                log['reload_exact'] = True
                logs[name] = log
                core.write(path.with_suffix('.json'), log)
                print('SAVED', name, flush=True)
    core.write(OUT / 'training.json', logs)
    paths = [*sorted((OUT / 'checkpoints').glob('*')), OUT / 'plan.json', OUT / 'preparation.json',
             OUT / 'preprocessing.json', OUT / 'training.json', Path(__file__)]
    core.write(OUT / 'seal.json', {'time_utc': transfer.stamp(), 'hashes': {str(path): core.sha(path) for path in paths},
                                 'new_policy_test_scored': False, 'settings_fixed': True})
    print('SEALED twelve matched policy checkpoints', flush=True)


def validate_repeats(meta):
    # Check every evaluation target and previous reply directly against the
    # authenticated raw archive, including terminated-run valid prefixes.
    by_run = collections.defaultdict(list)
    for i, window in enumerate(meta['windows']):
        by_run[window['run_id']].append(i)
    count = 0
    with zipfile.ZipFile(transfer.ARCHIVES['E2']) as z:
        for entry in json.loads(z.read('index.json')):
            if entry['run'] not in by_run:
                continue
            assert entry['source_partition'] == 'test'
            records = json.loads(gzip.decompress(z.read(entry['path'])))
            steps = {r['context']['decision']: r for r in records}
            for i in by_run[entry['run']]:
                step = meta['windows'][i]['decision']
                assert step - 1 in steps
                actual = sorted({o['type'] for o in steps[step]['orders']})
                previous = sorted({o['type'] for o in steps[step - 1]['orders']})
                assert actual == meta['target_sets'][i] and previous == meta['repeat_sets'][i]
                assert abs(steps[step]['context']['time'] - steps[step - 1]['context']['time'] - 10) < .1
                count += 1
    assert count == len(meta['windows'])
    return count


def baseline_sets(train):
    weights = transfer.weights(train['windows']).numpy()
    rates = collections.Counter()
    for kinds, weight in zip(train['target_sets'], weights):
        rates[tuple(sorted(kinds))] += float(weight)
    most_frequent = sorted(rates, key=lambda k: (-rates[k], k))[0]
    types = core.read(OUT / 'preprocessing.json')['order_types']
    probabilities = {kind: sum(float(w) for s, w in zip(train['target_sets'], weights) if kind in s) / float(weights.sum()) for kind in types}
    return {'always_empty': [], 'train_frequent_set': list(most_frequent),
            'train_marginal_set': [t for t in types if probabilities[t] >= .5]}


def score():
    verify(); self_checks()
    seal = core.read(OUT / 'seal.json')
    for path, digest in seal['hashes'].items():
        assert core.sha(path) == digest, path
    assert not (OUT / 'results.json').exists()
    core.write(OUT / 'pre-score.json', {'time_utc': transfer.stamp(), 'seal_sha256': core.sha(OUT / 'seal.json')})
    pre = core.read(OUT / 'preprocessing.json'); types = pre['order_types']
    arrays, meta = transfer.encode('E2', 'test', pre)
    checked = validate_repeats(meta)
    windows, sets = meta['windows'], meta['target_sets']
    prior = core.read(transfer.OUT / 'test-windows.json')
    identity_windows = core.read(IDENTITY / 'test-windows.json')
    assert windows == prior['windows'] == identity_windows
    eligibility = core.read(transfer.OUT / 'plan.json')['test_groups']
    complete = [g['group'] for g in eligibility if g['primary_eligible']]
    all_groups = [g['group'] for g in eligibility]
    part = {k: torch.tensor(v) for k, v in arrays.items()}
    part['mask'] = torch.ones(part['x'].shape[:2], dtype=torch.bool)
    actual_identity = torch.tensor([NAMES.index(w['model']) for w in windows])
    run_ix = {r: np.array([i for i, w in enumerate(windows) if w['run_id'] == r]) for r in sorted({w['run_id'] for w in windows})}
    rows = [{**{k: windows[ix[0]][k] for k in ['run_id', 'group', 'model', 'side']}, 'windows': len(ix)} for r, ix in run_ix.items()]
    predictions = {}; score_arrays = {}
    def add(name, guesses):
        e, f = set_scores(guesses, sets)
        return e, f
    constants = baseline_sets(core.read(transfer.OUT / 'e2-train.json'))
    for name, guesses in [('repeat', meta['repeat_sets'])] + [(k, [v] * len(windows)) for k, v in constants.items()]:
        score_arrays[name] = add(name, guesses)
    with np.load(IDENTITY / 'test-probabilities.npz', allow_pickle=False) as classifier:
        for variant in ['scratch', 'transfer']:
            inferred = torch.tensor(classifier[f'{variant}_seed0'].argmax(-1))
            for condition in ['none', 'true', 'inferred']:
                arm = 'none' if condition == 'none' else 'true'
                part['commander'] = inferred if condition == 'inferred' else actual_identity
                exacts, f1s = [], []
                for seed in range(3):
                    path = OUT / 'checkpoints' / f'{variant}-{arm}-seed{seed}.pt'
                    saved = torch.load(path, map_location='cpu', weights_only=True)
                    assert saved['classes'] == NAMES and saved['order_types'] == types
                    model = model_for(arm, seed, types); model.load_state_dict(saved['state_dict'])
                    probs = transfer.scoring.policy_prob(model, part)
                    predictions[f'{variant}_{condition}_seed{seed}'] = probs
                    guesses = [[types[j] for j in np.flatnonzero(row >= .5)] for row in probs]
                    e, f = add('unused', guesses); exacts.append(e); f1s.append(f)
                score_arrays[f'{variant}_{condition}'] = (np.mean(exacts, axis=0), np.mean(f1s, axis=0))
            print('SCORED', variant, flush=True)
    for name, (exact, f1) in score_arrays.items():
        predictions[name + '_exact'] = exact
        predictions[name + '_setF1'] = f1
        for row in rows:
            ix = run_ix[row['run_id']]
            row[name + '_exact'] = float(exact[ix].mean())
            row[name + '_setF1'] = float(f1[ix].mean())
    group_scores = {key: transfer.aggregate(rows, complete, key) for key in rows[0] if key.endswith(('_exact', '_setF1'))}
    reports = {}
    for cohort, groups in transfer.cohort_groups(complete).items():
        reports[cohort] = {'N': len(groups), 'metrics': {key: float(np.mean([values[g] for g in groups])) for key, values in group_scores.items()}}
    reports['available_runs'] = {'N': 12, 'metrics': {key: float(np.mean(list(transfer.aggregate(rows, all_groups, key, complete=False).values()))) for key in group_scores}}
    by_model = {name: {key: float(np.mean([r[key] for r in rows if r['model'] == name and r['group'] in complete])) for key in group_scores} for name in NAMES}
    tests = {}
    for baseline in ['repeat', 'transfer_none']:
        delta = [group_scores['transfer_inferred_exact'][g] - group_scores[baseline + '_exact'][g] for g in complete]
        tests[baseline] = statistical_check(delta)
        prior_check = transfer.scoring.paired_inference(delta, 20261212)
        assert abs(prior_check['p_raw'] - tests[baseline]['p_raw']) < 1e-14
        assert abs(prior_check['effect'] - tests[baseline]['effect']) < 1e-14
    adjusted = transfer.scoring.holm([tests[b]['p_raw'] for b in ['repeat', 'transfer_none']])
    for value, adj in zip(tests.values(), adjusted):
        value['p_holm'] = adj
    unknown = collections.Counter(t for s in sets for t in s if t not in types)
    np.savez_compressed(OUT / 'test-predictions.npz', **predictions)
    core.write(OUT / 'test-windows.json', meta)
    core.write(OUT / 'run-scores.json', rows)
    result = {'time_utc': transfer.stamp(), 'classes': NAMES, 'reports': reports,
              'primary_tests_transfer_inferred_minus_baseline': tests, 'per_group': group_scores,
              'per_model': by_model, 'constant_baselines': constants, 'unknown_target_types': dict(unknown),
              'primary_groups': complete, 'eligibility': eligibility, 'primary_runs': 64, 'primary_windows': 1636,
              'available_runs': len(rows), 'available_windows': len(windows), 'raw_causal_repeat_windows_checked': checked,
              'status': 'Post-exposure follow-up; fixed new identity-policy training and cutoff; no test-driven tuning. Action-type-set prediction only.'}
    assert sum(r['windows'] for r in rows if r['group'] in complete) == result['primary_windows']
    core.write(OUT / 'results.json', result)
    verify()
    print(json.dumps({'reports': reports, 'tests': tests, 'baselines': constants}, indent=2), flush=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(); parser.add_argument('action', choices=['prepare', 'train', 'score', 'check'])
    args = parser.parse_args(); torch.set_num_threads(4)
    with threadpool_limits(limits=4):
        {'prepare': prepare, 'train': train, 'score': score, 'check': self_checks}[args.action]()
