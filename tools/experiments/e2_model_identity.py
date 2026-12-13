"""Four-model E2 classification follow-up, without changing original freezes."""
import argparse
import collections
import copy
import json
from pathlib import Path
import sys
import time

import numpy as np
import torch
from threadpoolctl import threadpool_limits

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import e1_e2_transfer as transfer

core, p = transfer.core, transfer.p
ROOT = transfer.ROOT
OUT = ROOT / 'outputs/e2-model-identity-20261212'
MODEL_NAMES = ['openai/gpt-oss-20b', 'z-ai/glm-5.3-flash',
               'deepseek/deepseek-v4.1-flash-1017', 'google/gemma-3-27b-it']
SEEDS = [0, 1, 2]


def verify_sources():
    transfer.verify_inputs()
    for path, digest in core.read(transfer.OUT / 'seal.json')['hashes'].items():
        assert core.sha(path) == digest, path


def cached(name, names):
    source = transfer.OUT
    with np.load(source / f'{name}.npz', allow_pickle=False) as z:
        sequence = torch.tensor(z['sequence'])
    meta = core.read(source / f'{name}.json')['windows']
    assert len(meta) == len(sequence) and sequence.shape[1:] == (12, 118)
    assert torch.isfinite(sequence).all()
    labels = np.array([names.index(m['model']) for m in meta], dtype=np.int64)
    return {'sequence': sequence, 'mask': torch.ones(sequence.shape[:2], dtype=torch.bool),
            'y': labels, 'windows': meta}


def group_matrix(probabilities, windows, groups):
    """Rows=actual model; columns=guess. Equal sides and windows within each run."""
    guesses = probabilities.argmax(-1)
    matrices = []
    for group in groups:
        matrix = np.zeros((4, 4), dtype=float)
        for actual, model in enumerate(MODEL_NAMES):
            sides = []
            for side in ['blue', 'red']:
                ix = [i for i, m in enumerate(windows) if m['group'] == group and m['model'] == model and m['side'] == side]
                assert ix
                sides.append(np.bincount(guesses[ix], minlength=4) / len(ix))
            matrix[actual] = np.mean(sides, axis=0)
        assert np.allclose(matrix.sum(1), 1)
        matrices.append(matrix)
    return np.asarray(matrices)


def bootstrap(values, seed=20261212):
    values = np.asarray(values)
    rng = np.random.default_rng(seed)
    boot = values[rng.integers(0, len(values), size=(50000, len(values)))].mean(1)
    return np.quantile(boot, [.025, .975]).tolist()


def blocked_permutation(matrices, permutations=199999, seed=20261212):
    """Permute identity labels within scenario, keeping both sides/windows together.

    Model training is fixed. These are conditional held-out label permutations;
    the null is no association between model identity and predictions within a
    matched scenario. Groups are fresh seeds on the fixed model/scenario families.
    """
    import itertools
    label_orders = np.array(list(itertools.permutations(range(4))))
    possible = np.array([[matrix[np.arange(4), order].mean() for order in label_orders] for matrix in matrices])
    observed = float(np.trace(matrices, axis1=1, axis2=2).mean() / 4)
    rng = np.random.default_rng(seed)
    hits = 0
    for start in range(0, permutations, 4096):
        choices = rng.integers(0, 24, size=(min(4096, permutations - start), len(matrices)))
        scores = possible[np.arange(len(matrices))[None], choices].mean(1)
        hits += int((scores >= observed - 1e-14).sum())
    return {'observed': observed, 'p_raw': (hits + 1) / (permutations + 1),
            'hits': hits, 'draws': permutations, 'seed': seed,
            'null_mean': float(possible.mean()), 'alternative': 'greater than chance association',
            'method': '199999 seeded within-scenario whole-model label permutations; same mapping across sides/windows/seeds; add-one p'}


def self_checks():
    matrices = np.repeat(np.eye(4)[None], 8, axis=0)
    a = blocked_permutation(matrices, 999, 7)
    assert a['observed'] == 1 and a['p_raw'] == .001 and np.isclose(a['null_mean'], .25)
    constant = np.zeros((8, 4, 4)); constant[:, :, 0] = 1
    b = blocked_permutation(constant, 999, 7)
    assert b['observed'] == .25 and b['p_raw'] == 1
    assert bootstrap(np.ones(8)) == [1, 1]
    assert transfer.scoring.holm([.01, .03]) == [.02, .03]
    # Long runs cannot dominate short runs or one model dominate another.
    windows, prob = [], []
    for m, name in enumerate(MODEL_NAMES):
        for side in ['blue', 'red']:
            n = 20 if m == 0 else 1
            for _ in range(n):
                windows.append({'group': 'g', 'model': name, 'side': side})
                prob.append(np.eye(4)[m if m != 0 else 1])
    matrix = group_matrix(np.asarray(prob), windows, ['g'])[0]
    assert np.isclose(matrix.trace() / 4, .75)


def prepare():
    assert not OUT.exists(), 'Use a fresh directory; never overwrite evidence'
    verify_sources(); self_checks()
    OUT.mkdir()
    pre = core.read(transfer.OUT / 'preprocessing.json')
    e1_names = core.read(transfer.E1_DIR / 'e1_playground/metadata.json')['models']
    assert len(e1_names) == 4 and set(e1_names) != set(MODEL_NAMES)
    plan = {
        'created_utc': transfer.stamp(),
        'status': 'Fixed before four-class fitting or four-class reserved-test scoring; prior country/policy test results already exposed',
        'question': 'Can gameplay history distinguish GPT-OSS, GLM, DeepSeek and Gemma on new scenario seeds?',
        'classes': MODEL_NAMES, 'E1_pretrain_classes': e1_names,
        'cohorts': 'E1 original train only for pretraining; E2 original train/dev for fitting and checkpoint selection; same 12 reserved E2 groups for follow-up evaluation',
        'features': 'Frozen E2 train-only scaler/vocabulary; 12 strictly preceding completed successful decisions, stride 3; no current request/target reply, model/provider/country metadata or annotations',
        'architectures': 'Existing SmallTransformerClassifier, width32, heads4, one causal layer, FFN64, dropout.2, 4-way head',
        'variants': ['E2 scratch', 'E1 identity pretraining then E2 fine-tuning'],
        'training': '10 epochs each stage, AdamW lr=.001 defaults, batch64; seeds0/1/2; final E1 epoch; minimum E2 dev cross-entropy',
        'weights': 'Equal total weight per model-side run, as existing frozen E2; no country conditioning or country pretraining objective',
        'transfer_head': 'Discard E1 four-class head; restore paired random initial E2 head for all four classes. Never treat MiniMax as Gemma. Fine-tune all layers with a fresh optimizer.',
        'pairing': 'Same initial backbone/head seed; reset E2 permutation generator and post-initialization dropout RNG',
        'primary_endpoint': 'Equal-window-within-run, equal-side-within-model, equal-model-within-scenario accuracy, then equal complete scenarios; mean seed accuracies within scenario',
        'baseline': '25% balanced accuracy; any constant class / uniform random expected balanced accuracy',
        'primary_tests': 'One above-chance blocked-label-permutation test for scratch and one for transfer; one-sided, Holm over two tests, alpha .05',
        'permutation': '199999 Monte Carlo draws, seed20261212; each group independently permutes 4 model labels (24 assignments), identically across both sides, all windows and all training seeds; fixed fits, no refitting; add-one p',
        'interval': '50000 whole-scenario percentile bootstrap resamples; 95% pointwise intervals',
        'secondary': 'MacroF1, class recalls, confusion matrices, mean-probability run classification; original/added cohorts; per-seed metrics; transfer-minus-scratch descriptive only',
        'missingness': 'Existing eight complete groups primary; all 12 planned groups listed; available-side/run sensitivity descriptive; no performance exclusions',
        'acceptance': 'Source hashes; group/run disjointness; four-class head reset; current-target perturbation invariance; checkpoint reload; statistical/weighting fixtures; choices and weights sealed before scoring; independent recomputation',
        'scope': 'Known four model versions and scenario families under v19. Does not establish unseen-model or unseen-map classification. Exploratory follow-up after related E2 scores exposed; no test-driven tuning or guaranteed significance.',
        'no_paid_calls_or_deployment': True,
    }
    core.write(OUT / 'plan.json', plan)
    core.write(OUT / 'preprocessing.json', pre)
    summaries = {}
    for name, names in [('e1-train', e1_names), ('e2-train', MODEL_NAMES), ('e2-dev', MODEL_NAMES)]:
        data = cached(name, names)
        summaries[name] = {'windows': len(data['y']), 'runs': len({w['run_id'] for w in data['windows']}),
                           'groups': sorted({w['group'] for w in data['windows']}),
                           'model_run_counts': dict(collections.Counter(next(w['model'] for w in data['windows'] if w['run_id'] == run) for run in sorted({w['run_id'] for w in data['windows']})))}
    assert not (set(summaries['e2-train']['groups']) & set(summaries['e2-dev']['groups']))
    source_files = [Path(__file__), Path(transfer.__file__), OUT / 'plan.json', OUT / 'preprocessing.json']
    source_files += [transfer.OUT / f'{name}.{ext}' for name in ['e1-train', 'e2-train', 'e2-dev'] for ext in ['npz', 'json']]
    core.write(OUT / 'preparation.json', {'time_utc': transfer.stamp(), 'summaries': summaries,
        'hashes': {str(path): core.sha(path) for path in source_files},
        'statistical_self_checks_passed': True, 'reserved_identity_scores_inspected': False})
    print(json.dumps(summaries, indent=2), flush=True)


def train():
    verify_sources(); self_checks()
    assert not (OUT / 'seal.json').exists()
    for path, digest in core.read(OUT / 'preparation.json')['hashes'].items():
        assert core.sha(path) == digest, path
    names = core.read(OUT / 'plan.json')['E1_pretrain_classes']
    e1 = cached('e1-train', names)
    e2, dev = cached('e2-train', MODEL_NAMES), cached('e2-dev', MODEL_NAMES)
    (OUT / 'checkpoints').mkdir(exist_ok=False)
    logs = {}
    for seed in SEEDS:
        torch.manual_seed(seed)
        initial = p.SmallTransformerClassifier(118, 4, 12)
        dropout_rng = torch.get_rng_state()
        for variant in ['scratch', 'transfer']:
            model = copy.deepcopy(initial)
            torch.set_rng_state(dropout_rng)
            name = f'{variant}-seed{seed}'
            if variant == 'transfer':
                print('E1 PRETRAIN', name, flush=True)
                p.train_loop(model, e1, None, 10, 64, seed=seed)
                model.classifier.load_state_dict(initial.classifier.state_dict())
                assert all(torch.equal(v, initial.classifier.state_dict()[k]) for k, v in model.classifier.state_dict().items())
            torch.set_rng_state(dropout_rng)
            print('E2 TRAIN', name, flush=True)
            p.train_loop(model, e2, dev, 10, 64, seed=seed)
            path = OUT / 'checkpoints' / f'{name}.pt'
            torch.save({'state_dict': model.state_dict(), 'classes': MODEL_NAMES, 'input_dim': 118,
                        'max_steps': 12, 'variant': variant, 'seed': seed}, path)
            check = p.SmallTransformerClassifier(118, 4, 12)
            check.load_state_dict(torch.load(path, weights_only=True, map_location='cpu')['state_dict'])
            model.eval(); check.eval()
            with torch.inference_mode():
                a = model(dev['sequence'][:8], dev['mask'][:8]); b = check(dev['sequence'][:8], dev['mask'][:8])
                assert torch.equal(a, b)
                dev_prob = transfer.scoring.identity_prob(model, dev['sequence'])
            logs[name] = {'reload_exact': True, 'dev_window_accuracy': float((dev_prob.argmax(-1) == dev['y']).mean()),
                          'E2_head_fresh': True, 'source': 'Final E1 epoch / minimum E2 dev CE; no seed selection'}
            print('SAVED', name, logs[name], flush=True)
    core.write(OUT / 'training.json', logs)
    paths = [*sorted((OUT / 'checkpoints').glob('*.pt')), OUT / 'plan.json', OUT / 'preprocessing.json',
             OUT / 'preparation.json', OUT / 'training.json', Path(__file__)]
    core.write(OUT / 'seal.json', {'time_utc': transfer.stamp(), 'hashes': {str(path): core.sha(path) for path in paths},
                                 'reserved_identity_scores_inspected': False, 'choices_fixed': True})
    print('SEALED six four-class checkpoints before scoring', flush=True)


def metrics(prob, labels, windows):
    guesses = prob.argmax(-1)
    cm = np.zeros((4, 4), dtype=int)
    np.add.at(cm, (labels, guesses), 1)
    rc = np.zeros((4, 4), dtype=int)
    for run in sorted({w['run_id'] for w in windows}):
        ix = [i for i, w in enumerate(windows) if w['run_id'] == run]
        assert len(set(labels[ix])) == 1
        rc[labels[ix[0]], prob[ix].mean(0).argmax()] += 1
    def summarize(matrix):
        return {'accuracy': float(matrix.trace() / matrix.sum()),
                'balanced_accuracy': float(np.mean(np.diag(matrix) / np.maximum(matrix.sum(1), 1))),
                'macro_F1': float(np.mean(2 * np.diag(matrix) / np.maximum(matrix.sum(1) + matrix.sum(0), 1))),
                'class_recall': (np.diag(matrix) / np.maximum(matrix.sum(1), 1)).tolist(),
                'confusion_matrix': matrix.tolist()}
    return {'window': summarize(cm), 'run_mean_probability': summarize(rc)}


def score():
    verify_sources(); self_checks()
    seal = core.read(OUT / 'seal.json')
    for path, digest in seal['hashes'].items():
        assert core.sha(path) == digest, path
    assert not (OUT / 'results.json').exists()
    core.write(OUT / 'pre-score.json', {'time_utc': transfer.stamp(), 'seal_sha256': core.sha(OUT / 'seal.json')})
    pre = core.read(OUT / 'preprocessing.json')
    arrays, meta = transfer.encode('E2', 'test', pre)
    windows = meta['windows']; labels = np.array([MODEL_NAMES.index(w['model']) for w in windows])
    sequence = torch.tensor(arrays['sequence'])
    eligibility = core.read(transfer.OUT / 'plan.json')['test_groups']
    primary = [g['group'] for g in eligibility if g['primary_eligible']]
    assert len(primary) == 8 and len(windows) == 2379
    assert not (set(primary) & set(core.read(OUT / 'preparation.json')['summaries']['e2-train']['groups']))
    probs, reports, tests = {}, {}, {}
    for variant in ['scratch', 'transfer']:
        seed_matrices = []
        details = {}
        seed_runs = {}
        for seed in SEEDS:
            path = OUT / 'checkpoints' / f'{variant}-seed{seed}.pt'
            checkpoint = torch.load(path, weights_only=True, map_location='cpu')
            assert checkpoint['classes'] == MODEL_NAMES
            model = p.SmallTransformerClassifier(118, 4, 12)
            model.load_state_dict(checkpoint['state_dict'])
            prob = transfer.scoring.identity_prob(model, sequence)
            probs[f'{variant}_seed{seed}'] = prob
            matrices = group_matrix(prob, windows, primary)
            seed_matrices.append(matrices)
            details[str(seed)] = {}
            for cohort, selected in transfer.cohort_groups(primary).items():
                ix = np.array([i for i, w in enumerate(windows) if w['group'] in selected])
                details[str(seed)][cohort] = metrics(prob[ix], labels[ix], [windows[i] for i in ix])
                details[str(seed)][cohort]['equal_group_window_accuracy'] = float(np.mean([matrices[primary.index(g)].trace() / 4 for g in selected]))
            seed_runs[seed] = {}
            for run in sorted({w['run_id'] for w in windows}):
                ix = [i for i, w in enumerate(windows) if w['run_id'] == run]
                seed_runs[seed][run] = float((prob[ix].argmax(-1) == labels[ix]).mean())
        average_matrix = np.mean(seed_matrices, axis=0)
        values = np.trace(average_matrix, axis1=1, axis2=2) / 4
        tests[variant] = blocked_permutation(average_matrix)
        tests[variant]['CI95_pointwise'] = bootstrap(values)
        tests[variant]['N'] = len(primary)
        reports[variant] = {'equal_group_accuracy': float(values.mean()), 'CI95_pointwise': bootstrap(values),
                            'per_group': dict(zip(primary, values.tolist())),
                            'equal_group_confusion_probabilities': average_matrix.mean(0).tolist(),
                            'equal_group_class_recall': np.diag(average_matrix.mean(0)).tolist(),
                            'seeds': details}
        for cohort, selected in transfer.cohort_groups(primary).items():
            reports[variant][cohort] = {'N': len(selected), 'equal_group_accuracy': float(np.mean([values[primary.index(g)] for g in selected]))}
        available = []
        for g in eligibility:
            model_values = []
            for name in MODEL_NAMES:
                runs = sorted({w['run_id'] for w in windows if w['group'] == g['group'] and w['model'] == name})
                assert runs
                model_values.append(float(np.mean([seed_runs[seed][r] for r in runs for seed in SEEDS])))
            available.append(float(np.mean(model_values)))
        reports[variant]['available_run_sensitivity'] = {'N': 12, 'equal_group_accuracy': float(np.mean(available))}
        print('SCORED', variant, reports[variant]['equal_group_accuracy'], flush=True)
    adjusted = transfer.scoring.holm([tests[v]['p_raw'] for v in ['scratch', 'transfer']])
    for variant, value in zip(['scratch', 'transfer'], adjusted):
        tests[variant]['p_holm'] = value
    delta = [reports['transfer']['per_group'][g] - reports['scratch']['per_group'][g] for g in primary]
    np.savez_compressed(OUT / 'test-probabilities.npz', labels=labels, **probs)
    core.write(OUT / 'test-windows.json', windows)
    result = {'time_utc': transfer.stamp(), 'classes': MODEL_NAMES, 'chance_balanced_accuracy': .25,
              'primary_groups': primary, 'eligibility': eligibility,
              'primary_runs': len({w['run_id'] for w in windows if w['group'] in primary}),
              'primary_windows': sum(w['group'] in primary for w in windows),
              'available_runs': len({w['run_id'] for w in windows}), 'available_windows': len(windows),
              'classification': reports, 'above_chance_tests': tests,
              'transfer_minus_scratch_descriptive': {'effect': float(np.mean(delta)), 'CI95_pointwise': bootstrap(delta)},
              'status': 'Separate model-identity follow-up after related country/policy scores were exposed. No four-class test-driven tuning. Known-model/new-seed inference only.',
              'seal_sha256': core.sha(OUT / 'seal.json')}
    core.write(OUT / 'results.json', result)
    verify_sources()
    print(json.dumps({'classification': {v: {k: reports[v][k] for k in ['equal_group_accuracy', 'CI95_pointwise', 'equal_group_class_recall', 'original', 'added', 'available_run_sensitivity']} for v in reports}, 'tests': tests}, indent=2), flush=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('action', choices=['prepare', 'train', 'score', 'check'])
    args = parser.parse_args()
    torch.set_num_threads(4)
    with threadpool_limits(limits=4):
        {'prepare': prepare, 'train': train, 'score': score, 'check': self_checks}[args.action]()
