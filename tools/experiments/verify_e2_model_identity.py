"""Independent probability-file aggregation and exact blocked-permutation audit."""
import itertools
import json
from pathlib import Path
import sys
import time
import numpy as np

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / 'outputs/e2-model-identity-20261212'


def read(path):
    return json.loads(Path(path).read_text(encoding='utf-8-sig'))


def sha(path):
    import hashlib
    h = hashlib.sha256()
    with Path(path).open('rb') as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b''):
            h.update(block)
    return h.hexdigest()


def exact_test(choices, observed):
    # Enumerate 24^4 possible sums in each half, then count qualifying pairs by
    # binary search. This covers all 24^8 assignments without a Monte Carlo RNG.
    assert choices.shape == (8, 24)
    def sums(parts):
        values = np.array([0.])
        for part in parts:
            values = (values[:, None] + part).ravel()
        return values
    left, right = sums(choices[:4]), np.sort(sums(choices[4:]))
    indices = np.searchsorted(right, observed * 8 - left - 1e-12, side='left')
    hits = int((len(right) - indices).sum())
    total = len(left) * len(right)
    return {'hits': hits, 'assignments': total, 'p_exact': hits / total}


def main():
    result = read(OUT / 'results.json')
    windows = read(OUT / 'test-windows.json')
    groups, models = result['primary_groups'], result['classes']
    labels = np.array([models.index(w['model']) for w in windows])
    records = {}
    with np.load(OUT / 'test-probabilities.npz', allow_pickle=False) as bundle:
        assert np.array_equal(labels, bundle['labels'])
        for variant in ['scratch', 'transfer']:
            probabilities = np.stack([bundle[f'{variant}_seed{s}'] for s in range(3)])
            assert np.isfinite(probabilities).all() and np.allclose(probabilities.sum(-1), 1, atol=1e-6)
            guesses = probabilities.argmax(-1)
            matrices, per_group = [], []
            for group in groups:
                matrix = np.zeros((4, 4))
                for actual, model in enumerate(models):
                    for side in ['blue', 'red']:
                        ids = np.array([i for i, w in enumerate(windows) if (w['group'], w['model'], w['side']) == (group, model, side)])
                        assert len(ids) and len({windows[i]['run_id'] for i in ids}) == 1
                        for guess in range(4):
                            matrix[actual, guess] += float((guesses[:, ids] == guess).mean()) / 2
                per_group.append(matrix.trace() / 4)
                matrices.append(matrix)
                assert abs(per_group[-1] - result['classification'][variant]['per_group'][group]) < 1e-12
            accuracy = float(np.mean(per_group))
            assert abs(accuracy - result['classification'][variant]['equal_group_accuracy']) < 1e-12
            average_matrix = np.mean(matrices, axis=0)
            assert np.allclose(average_matrix, result['classification'][variant]['equal_group_confusion_probabilities'], atol=1e-12)
            possible = []
            for matrix in matrices:
                scores = []
                for order in itertools.permutations(range(4)):
                    scores.append(sum(matrix[i, order[i]] for i in range(4)) / 4)
                possible.append(scores)
            exact = exact_test(np.asarray(possible), accuracy)
            assert exact['p_exact'] < .025
            records[variant] = {'recomputed_accuracy': accuracy, 'exact_permutation_audit': exact,
                                'reported_primary_MC_Holm_p': result['above_chance_tests'][variant]['p_holm']}
    frozen = read(ROOT / 'outputs/increase-n-execution-20261212/e2-freeze/freeze.json')
    original_hashes = {**frozen['sources_sha256'], **frozen['artifacts_sha256']}
    for path, digest in original_hashes.items():
        assert sha(path) == digest, path
    seals = []
    for directory in [OUT, ROOT / 'outputs/e1-e2-transfer-20261212']:
        seal = read(directory / 'seal.json')
        for path, digest in seal['hashes'].items():
            assert sha(path) == digest, path
        seals.append({'directory': str(directory), 'verified_files': len(seal['hashes'])})
    report = {'passed': True, 'time_utc': time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime()),
              'original_frozen_files_verified': len(original_hashes), 'seals': seals,
              'recomputed_from_probabilities': records,
              'interpretation': 'Exact enumeration audits the same blocked label-permutation null; prespecified Monte Carlo p-values remain the primary reported tests.'}
    with (OUT / 'verification.json').open('x', encoding='utf-8') as stream:
        json.dump(report, stream, indent=2)
    print(json.dumps(report, indent=2))


if __name__ == '__main__':
    main()
