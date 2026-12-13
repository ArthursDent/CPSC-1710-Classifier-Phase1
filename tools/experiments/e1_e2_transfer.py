"""Isolated E1 -> E2 transfer experiment. Local CPU only; sealed inputs read-only.

prepare/train never decode reserved records. score requires a checkpoint seal.
"""
import argparse
import collections
import copy
import gzip
import json
from pathlib import Path
import sys
import time
import zipfile

import numpy as np
import torch
from threadpoolctl import threadpool_limits

ROOT = Path(__file__).resolve().parents[2]
BASE = ROOT / 'outputs/increase-n-execution-20261212'
OUT = ROOT / 'outputs/e1-e2-transfer-20261212'
sys.path.insert(0, str(BASE))
import pipeline as core
import freeze_e2 as frozen
import score_e1 as scoring

p = core.p
FROZEN = BASE / 'e2-freeze'
E1_DIR = ROOT / 'outputs/commander-colab-playground-20261212'
E2_DIR = ROOT / 'outputs/e2-colab-playground-20261212'
ARCHIVES = {'E1': E1_DIR / 'e1_all_recordings.zip', 'E2': E2_DIR / 'e2_all_recordings.zip'}


def stamp():
    return time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime())


def verify_inputs():
    freeze = scoring.verify_freeze()
    core.verify_e1()
    for cohort, folder in [('E1', E1_DIR), ('E2', E2_DIR)]:
        receipt = core.read(folder / 'export-receipt.json')
        path = ARCHIVES[cohort]
        assert core.sha(path) == receipt['artifacts'][path.name]['sha256'], path
    return freeze


def entries(cohort):
    with zipfile.ZipFile(ARCHIVES[cohort]) as z:
        return json.loads(z.read('index.json'))


def country(entry):
    return entry.get('country', 'US' if entry['model'].startswith('openai/') else 'China')


def encode(cohort, split, preprocess):
    encoder = p.StructuredEncoder()
    encoder.vocabs_ = preprocess['vocabulary']
    types, countries = preprocess['order_types'], preprocess['countries']
    xs, hs, ys, cs, meta, target_sets, repeats = [], [], [], [], [], [], []
    unknown = collections.Counter()
    with zipfile.ZipFile(ARCHIVES[cohort]) as z:
        index = json.loads(z.read('index.json'))
        for entry in index:
            if entry['source_partition'] != split:
                continue
            records = json.loads(gzip.decompress(z.read(entry['path'])))
            if not core.window_indices(records):
                continue
            x, h, sets, steps = frozen.raw_windows(records, encoder)
            y = np.array([[[t in kinds for t in types] for kinds in window] for window in sets], dtype=np.float32)
            c = countries.index(country(entry))
            xs.extend(x); hs.extend(h); ys.extend(y); cs.extend([c] * len(x))
            for wi, (hi, pi, ti) in enumerate(core.window_indices(records)):
                assert ti not in hi and len(hi) == len(pi) == 12
                if wi == 0:
                    # Target perturbation must leave classifier and causal policy input unchanged.
                    changed = list(records)
                    changed[ti] = {**records[ti], 'orders': [{'type': '__UNSEEN_TARGET__', 'quantity': 999}]}
                    cx, ch, _, _ = frozen.raw_windows(changed, encoder)
                    assert np.array_equal(cx[wi], x[wi]) and np.array_equal(ch[wi], h[wi])
                    expected, _ = encoder.encode_windows([{'sample_ids': hi, 'times_s': [records[i]['context']['time'] for i in hi]}], dict(enumerate(records)))
                    assert np.array_equal(expected[0], h[wi])
                target_sets.append(sets[wi][-1])
                repeats.append(sorted({o['type'] for o in records[pi[-2]]['orders']}))
                unknown.update(set(sets[wi][-1]) - set(types))
                meta.append({'run_id': entry['run'], 'group': entry['group'], 'model': entry['model'],
                             'side': entry['side'], 'country': country(entry), 'decision': steps[wi],
                             'technical_termination': entry.get('technical_termination')})
    x = ((np.asarray(xs) - preprocess['policy_mean']) / preprocess['policy_scale']).astype(np.float32)
    h = ((np.asarray(hs) - preprocess['classifier_mean']) / preprocess['classifier_scale']).astype(np.float32)
    assert np.isfinite(x).all() and np.isfinite(h).all()
    result = {'x': x, 'sequence': h, 'y': np.asarray(ys), 'country': np.asarray(cs, dtype=np.int64)}
    summary = {'cohort': cohort, 'partition': split, 'windows': len(meta),
               'runs': len({m['run_id'] for m in meta}), 'groups': sorted({m['group'] for m in meta}),
               'unknown_final_target_types': dict(unknown)}
    return result, {'windows': meta, 'target_sets': target_sets, 'repeat_sets': repeats, 'summary': summary}


def weights(meta, balance_country=False):
    w = p.run_weights(meta)
    if balance_country:
        totals = {c: sum(w[i] for i, m in enumerate(meta) if m['country'] == c) for c in ('China', 'US')}
        w = np.array([w[i] / totals[m['country']] for i, m in enumerate(meta)])
        w /= w.mean()
    return torch.tensor(w, dtype=torch.float32)


def self_checks():
    scoring.self_checks()
    rows = [{'run_id': r, 'country': c} for r, c, n in [('a', 'US', 2), ('b', 'China', 3), ('c', 'China', 1)] for _ in range(n)]
    w = weights(rows, True).numpy()
    assert np.isclose(w[:2].sum(), w[2:].sum())
    assert np.isclose(w[2:5].sum(), w[5:].sum())
    metric, exact, _, _ = scoring.metrics(np.array([[0.9]]), [['known', 'unknown']], ['known'])
    assert metric['unknown_target_windows'] == 1 and not exact[0]
    # Two sides/model then equal models, regardless of run lengths.
    rows = [{'group': 'g', 'model': str(m), 'v': float(m)} for m in range(4) for _ in range(2)]
    assert aggregate(rows, ['g'], 'v') == {'g': 1.5}
    assert scoring.paired_inference(np.ones(8), 0)['p_raw'] == 2 / 256


def prepare():
    assert not OUT.exists(), 'Never overwrite a completed experiment'
    verify_inputs(); self_checks()
    OUT.mkdir()
    pre = core.read(FROZEN / 'preprocessing.json')
    plan = {
        'created_utc': stamp(), 'status': 'Fixed before training and reserved E2 scoring',
        'question': 'Does E1 pretraining improve E2 fine-tuning compared with the frozen E2 scratch models?',
        'baseline': 'Unchanged frozen E2 scratch seed 0/1/2 country and none/true-country policy checkpoints',
        'preprocessing': 'Both cohorts use frozen E2 train-only vocabulary and classifier/policy scalers; no refitting',
        'pretrain': 'Original E1 train groups only; fixed 10 classifier / 30 policy epochs; final epoch; no E1 dev/test access',
        'E1_weighting': 'Equal runs within developer country, equal total country weight, both tasks',
        'finetune': 'Original E2 train/dev; 10 classifier / 30 policy epochs; lowest dev CE/BCE; same architecture and optimizer settings as frozen baseline',
        'optimizer': 'AdamW lr=.001 weight_decay=.01 defaults; batch=64; fresh optimizer at E2 transition; all parameters fine-tuned',
        'pairing': 'Same initialization seed 0/1/2; reset minibatch generator and post-initialization dropout RNG at E2 transition',
        'country': 'China/US = developer country; classifier seed 0 supplies window argmax to own true-country-trained predictor',
        'primary': ['transfer minus scratch, no-country exact order-type-set accuracy', 'transfer minus scratch, inferred-country exact order-type-set accuracy'],
        'secondary': 'True-country policy; country balanced accuracy/macro F1/confusion/run-mean classification; persistence baseline; all descriptive',
        'scoring': 'Fixed cutoff .5; unknown types force exact misses; mean seeds inside groups, then equal groups',
        'aggregation': 'Windows within run; sides within model; four models within complete group; equal groups',
        'test_groups': core.read(ROOT / 'outputs/experiment2-integration-prep-20261212/readiness.json')['groups'],
        'inference': 'Two-sided exact paired group swaps; Holm over two transfer contrasts; 50000 group bootstrap pointwise 95% intervals',
        'reporting': 'Original / added / combined complete-group results, all available runs descriptive; no seed selection',
        'acceptance': 'Verify immutable hashes, causal exclusion, country/run weights, checkpoint reload, scratch seed-0 reproduction; freeze all choices/checkpoints before test; report results regardless of direction',
        'limitations': 'Extra E1 optimization has no compute-matched control. Fixed known model/scenario families; N=8 conditional on technical eligibility. Follow-up is separate from original E2 confirmatory analysis.',
        'no_network_or_paid_collection': True,
    }
    core.write(OUT / 'plan.json', plan)
    core.write(OUT / 'preprocessing.json', pre)
    summaries = {}
    for cohort, split in [('E1', 'train'), ('E2', 'train'), ('E2', 'dev')]:
        print('ENCODING', cohort, split, flush=True)
        arrays, meta = encode(cohort, split, pre)
        name = f'{cohort.lower()}-{split}'
        np.savez_compressed(OUT / f'{name}.npz', **arrays)
        core.write(OUT / f'{name}.json', meta)
        summaries[name] = meta['summary']
        print(meta['summary'], flush=True)
    assert summaries['e2-train']['windows'] == 3594 and summaries['e2-dev']['windows'] == 1155
    e1 = entries('E1'); e2 = entries('E2')
    assert not ({m['run'] for m in e1} & {m['run'] for m in e2})
    # E1/E2 groups use different simulation seeds, though fixtures are related.
    old_plan = core.read(core.read(core.E1 / 'results.json')['plan'])
    new_plan = core.read(ROOT / 'outputs/experiment2-main-20261211/main-plan.json')
    extra = core.read(ROOT / 'outputs/experiment2-extra48-20261212/cells.json')
    assert not ({g['seed'] for g in old_plan['groups']} & ({g['seed'] for g in new_plan['groups']} | {g['seed'] for g in extra}))
    core.write(OUT / 'preparation.json', {'time_utc': stamp(), 'summaries': summaries,
        'hashes': {str(path): core.sha(path) for path in [Path(__file__), OUT / 'plan.json', OUT / 'preprocessing.json', *ARCHIVES.values()]},
        'self_checks_passed': True, 'reserved_records_decoded': False, 'E1_dev_test_decoded': False})


def load(name, kind):
    with np.load(OUT / f'{name}.npz', allow_pickle=False) as z:
        arrays = {k: torch.tensor(z[k]) for k in z.files}
    meta = core.read(OUT / f'{name}.json')
    arrays['windows'] = meta['windows']
    arrays['mask'] = torch.ones(arrays['sequence'].shape[:2], dtype=torch.bool)
    arrays['commander'] = arrays['country']
    if kind == 'country':
        arrays['y'] = arrays['country']
    return arrays


def make_model(kind, arm, pre, seed):
    torch.manual_seed(seed)
    if kind == 'country':
        model = p.SmallTransformerClassifier(len(pre['classifier_mean']), 2, 12)
    else:
        model = (frozen.BlindPolicy if arm == 'none' else p.PolicyTransformer)(len(pre['policy_mean']), 2, len(pre['order_types']), 12)
    return model


def fit(model, train, dev, kind, epochs, seed, balance=False):
    optimizer = torch.optim.AdamW(model.parameters(), lr=.001)
    w = weights(train['windows'], balance)
    generator = torch.Generator().manual_seed(seed)
    best_loss, best_state, best_epoch = float('inf'), None, None
    history = []

    def loss(part, ix, ww):
        if kind == 'country':
            values = torch.nn.functional.cross_entropy(model(part['sequence'][ix], part['mask'][ix]), part['country'][ix], reduction='none')
            return (values * ww).sum() / ww.sum()
        return p.policy_loss(model(part['x'][ix], part['mask'][ix], part['commander'][ix]), part, ix, ww)

    for epoch in range(epochs):
        started = time.monotonic()
        model.train()
        for ix in torch.randperm(len(w), generator=generator).split(64):
            optimizer.zero_grad()
            value = loss(train, ix, w[ix]); value.backward(); optimizer.step()
        if dev is not None:
            model.eval()
            with torch.no_grad():
                v = float(loss(dev, torch.arange(len(dev['windows'])), torch.ones(len(dev['windows']))))
            if v < best_loss:
                best_loss, best_state, best_epoch = v, copy.deepcopy(model.state_dict()), epoch + 1
        else:
            v = None
        history.append({'epoch': epoch + 1, 'dev_loss': v, 'seconds': time.monotonic() - started})
        if (epoch + 1) % 5 == 0 or epoch == 0:
            print('EPOCH', kind, epoch + 1, '/', epochs, 'dev', v, flush=True)
    if best_state is not None:
        model.load_state_dict(best_state)
    return {'epochs': history, 'selected_epoch': best_epoch or epochs, 'best_dev_loss': best_loss if dev else None}


def train():
    verify_inputs(); self_checks()
    assert not (OUT / 'seal.json').exists()
    receipt = core.read(OUT / 'preparation.json')
    for path, digest in receipt['hashes'].items():
        assert core.sha(path) == digest, path
    pre = core.read(OUT / 'preprocessing.json')
    (OUT / 'checkpoints').mkdir(exist_ok=True)
    logs = {}
    for kind, arms, epochs in [('country', ['country'], 10), ('policy', ['none', 'true'], 30)]:
        e1, e2, dev = (load(name, kind) for name in ['e1-train', 'e2-train', 'e2-dev'])
        for seed in range(3):
            for arm in arms:
                name = f'{kind}-{arm}-seed{seed}'
                destination = OUT / 'checkpoints' / f'{name}.pt'
                if destination.exists():
                    assert (OUT / 'checkpoints' / f'{name}.json').exists()
                    continue
                model = make_model(kind, arm, pre, seed)
                dropout_rng = torch.get_rng_state()
                # Verify the baseline trainer matches the sealed original before transfer.
                if seed == 0:
                    print('REPRODUCE SCRATCH', name, flush=True)
                    check = copy.deepcopy(model)
                    log = fit(check, e2, dev, kind, epochs, seed)
                    baseline = torch.load(baseline_path(kind, arm, seed), map_location='cpu', weights_only=True)['state_dict']
                    max_error = max(float((v - baseline[k]).abs().max()) for k, v in check.state_dict().items())
                    assert max_error < 1e-6, (name, max_error)
                    logs[name + '-scratch-reproduction'] = {'max_parameter_error': max_error, **log}
                torch.set_rng_state(dropout_rng)
                print('PRETRAIN E1', name, flush=True)
                prelog = fit(model, e1, None, kind, epochs, seed, balance=True)
                torch.set_rng_state(dropout_rng)
                print('FINETUNE E2', name, flush=True)
                finelog = fit(model, e2, dev, kind, epochs, seed)
                torch.save({'state_dict': model.state_dict(), 'preprocessing_sha256': core.sha(OUT / 'preprocessing.json'),
                            'kind': kind, 'arm': arm, 'seed': seed}, destination)
                restored = make_model(kind, arm, pre, seed)
                restored.load_state_dict(torch.load(destination, map_location='cpu', weights_only=True)['state_dict'])
                model.eval(); restored.eval()
                with torch.inference_mode():
                    if kind == 'country':
                        a = model(dev['sequence'][:4], dev['mask'][:4]); b = restored(dev['sequence'][:4], dev['mask'][:4])
                    else:
                        a = model(dev['x'][:4], dev['mask'][:4], dev['commander'][:4]); b = restored(dev['x'][:4], dev['mask'][:4], dev['commander'][:4])
                    assert torch.equal(a, b)
                logs[name] = {'pretrain': prelog, 'finetune': finelog, 'reload_exact': True}
                core.write(destination.with_suffix('.json'), logs[name])
                print('SAVED', name, flush=True)
    core.write(OUT / 'training.json', logs)
    paths = [*sorted((OUT / 'checkpoints').glob('*')), OUT / 'plan.json', OUT / 'preprocessing.json', Path(__file__), OUT / 'training.json']
    core.write(OUT / 'seal.json', {'time_utc': stamp(), 'hashes': {str(path): core.sha(path) for path in paths},
                                 'reserved_test_scored': False, 'settings_frozen': True})
    print('SEALED all transfer checkpoints before test access', flush=True)


def baseline_path(kind, arm, seed):
    name = f'country-transformer-seed{seed}.pt' if kind == 'country' else f'policy-transformer-{arm}-seed{seed}.pt'
    return FROZEN / name


def aggregate(rows, groups, key, complete=True):
    result = {}
    for group in groups:
        rs = [r for r in rows if r['group'] == group]
        models = sorted({r['model'] for r in rs})
        assert len(models) == 4
        values = []
        for model in models:
            sides = [r[key] for r in rs if r['model'] == model]
            if complete:
                assert len(sides) == 2
            assert 1 <= len(sides) <= 2
            values.append(np.mean(sides))
        result[group] = float(np.mean(values))
    return result


def country_metrics(prob, labels, windows):
    pred = prob.argmax(-1)
    cm = np.zeros((2, 2), dtype=int)
    np.add.at(cm, (labels, pred), 1)
    run_cm = np.zeros((2, 2), dtype=int)
    for run in sorted({w['run_id'] for w in windows}):
        ix = [i for i, w in enumerate(windows) if w['run_id'] == run]
        run_cm[labels[ix[0]], prob[ix].mean(0).argmax()] += 1
    def metrics(c):
        return {'accuracy': float(c.trace() / c.sum()),
                'balanced_accuracy': float(np.mean(np.diag(c) / np.maximum(c.sum(1), 1))),
                'macro_F1': float(np.mean(2 * np.diag(c) / np.maximum(c.sum(1) + c.sum(0), 1))),
                'confusion_matrix': c.tolist()}
    return {'window': metrics(cm), 'run_mean_probability': metrics(run_cm)}


def score():
    verify_inputs(); self_checks()
    seal = core.read(OUT / 'seal.json')
    for path, digest in seal['hashes'].items():
        assert core.sha(path) == digest, path
    assert not (OUT / 'results.json').exists(), 'No overwriting scored results'
    core.write(OUT / 'pre-score.json', {'time_utc': stamp(), 'seal_sha256': core.sha(OUT / 'seal.json'),
                                       'plan_sha256': core.sha(OUT / 'plan.json')})
    pre = core.read(OUT / 'preprocessing.json')
    arrays, meta = encode('E2', 'test', pre)
    windows, sets = meta['windows'], meta['target_sets']
    assert meta['summary']['windows'] == 2379 and meta['summary']['runs'] == 92
    part = {k: torch.tensor(v) for k, v in arrays.items()}
    part['mask'] = torch.ones(part['sequence'].shape[:2], dtype=torch.bool)
    part['commander'] = part['country']
    groups = core.read(OUT / 'plan.json')['test_groups']
    eligible = [g['group'] for g in groups if g['primary_eligible']]
    assert len(eligible) == 8
    rows = []
    run_ix = {r: np.array([i for i, w in enumerate(windows) if w['run_id'] == r]) for r in sorted({w['run_id'] for w in windows})}
    for run, ix in run_ix.items():
        w = windows[ix[0]]
        rows.append({k: w[k] for k in ['run_id', 'group', 'model', 'side', 'country', 'technical_termination']})
        rows[-1]['windows'] = len(ix)
    predictions = {}
    country_report = {}
    for variant in ['scratch', 'transfer']:
        classifiers, policies = {}, {}
        for seed in range(3):
            for kind, arms in [('country', ['country']), ('policy', ['none', 'true'])]:
                for arm in arms:
                    path = baseline_path(kind, arm, seed) if variant == 'scratch' else OUT / 'checkpoints' / f'{kind}-{arm}-seed{seed}.pt'
                    model = make_model(kind, arm, pre, seed)
                    model.load_state_dict(torch.load(path, map_location='cpu', weights_only=True)['state_dict'])
                    if kind == 'country':
                        classifiers[seed] = scoring.identity_prob(model, part['sequence'])
                    else:
                        policies[arm, seed] = model
        cguess = classifiers[0].argmax(-1)
        country_report[variant] = {}
        for seed, probs in classifiers.items():
            predictions[f'{variant}_country_seed{seed}'] = probs
            country_report[variant][str(seed)] = {}
            for cohort, selected in cohort_groups(eligible).items():
                ix = np.array([i for i, w in enumerate(windows) if w['group'] in selected])
                country_report[variant][str(seed)][cohort] = country_metrics(probs[ix], arrays['country'][ix], [windows[i] for i in ix])
        for condition in ['none', 'true', 'inferred']:
            arm = 'none' if condition == 'none' else 'true'
            part['commander'] = torch.tensor(cguess) if condition == 'inferred' else part['country']
            all_exact = []
            for seed in range(3):
                probs = scoring.policy_prob(policies[arm, seed], part)
                metric, exact, _, unknown = scoring.metrics(probs, sets, pre['order_types'])
                predictions[f'{variant}_{condition}_seed{seed}'] = probs
                predictions[f'{variant}_{condition}_seed{seed}_exact'] = exact
                all_exact.append(exact)
            correct = np.mean(all_exact, axis=0)
            for row in rows:
                row[f'{variant}_{condition}'] = float(correct[run_ix[row['run_id']]].mean())
        print('SCORED', variant, flush=True)
    repeat_exact = np.array([set(a) == set(b) for a, b in zip(meta['repeat_sets'], sets)])
    for row in rows:
        row['persistence'] = float(repeat_exact[run_ix[row['run_id']]].mean())
    keys = [f'{v}_{c}' for v in ['scratch', 'transfer'] for c in ['none', 'true', 'inferred']] + ['persistence']
    group_scores = {key: aggregate(rows, eligible, key) for key in keys}
    reports = {}
    for cohort, selected in cohort_groups(eligible).items():
        reports[cohort] = {'N': len(selected), 'accuracy': {key: float(np.mean([group_scores[key][g] for g in selected])) for key in keys}}
    all_groups = [g['group'] for g in groups]
    reports['available_run_sensitivity'] = {'N': 12, 'accuracy': {key: float(np.mean(list(aggregate(rows, all_groups, key, complete=False).values()))) for key in keys}}
    contrasts = {}
    for condition in ['none', 'inferred']:
        delta = [group_scores[f'transfer_{condition}'][g] - group_scores[f'scratch_{condition}'][g] for g in eligible]
        contrasts[condition] = scoring.paired_inference(delta, 20261212)
    adjusted = scoring.holm([v['p_raw'] for v in contrasts.values()])
    for value, adj in zip(contrasts.values(), adjusted):
        value['p_holm'] = adj
    np.savez_compressed(OUT / 'test-predictions.npz', **predictions)
    core.write(OUT / 'test-windows.json', meta)
    core.write(OUT / 'run-scores.json', rows)
    core.write(OUT / 'results.json', {'time_utc': stamp(), 'test': meta['summary'], 'eligibility': groups,
        'policy': reports, 'primary_transfer_contrasts': contrasts, 'per_group': group_scores,
        'country': country_report, 'seal_sha256': core.sha(OUT / 'seal.json'),
        'original_E2_artifacts_unchanged': True, 'E1_dev_test_used_for_training': False,
        'warning': 'Separate transfer follow-up; original E2 confirmatory two-contrast analysis not performed here. E2 holdout performance is now exposed; future choices on these scores are exploratory.'})
    verify_inputs()
    print(json.dumps({'policy': reports, 'contrasts': contrasts}, indent=2), flush=True)


def cohort_groups(eligible):
    return {'original': [g for g in eligible if not g.startswith('e2-extra-')],
            'added': [g for g in eligible if g.startswith('e2-extra-')], 'combined': eligible}


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('action', choices=['prepare', 'train', 'score', 'check'])
    args = parser.parse_args()
    torch.set_num_threads(4)
    with threadpool_limits(limits=4):
        {'prepare': prepare, 'train': train, 'score': score, 'check': self_checks}[args.action]()
