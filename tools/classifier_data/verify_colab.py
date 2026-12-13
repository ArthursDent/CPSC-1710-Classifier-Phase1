"""Execute exported notebook cells locally in short mode, without reserved scoring."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / 'outputs/e2-colab-playground-20261212'


def verify(task, cohort=None):
    base = OUT if cohort is None else ROOT / 'outputs/commander-colab-playground-20261212'
    bundle = OUT / 'e2_playground' if cohort in (None, 'E2') else base / 'e1_playground'
    notebook_name = 'E2_Transformer_Playground.ipynb' if cohort is None else 'Commander_Transformer_Playground.ipynb'
    if cohort:
        os.environ['COLAB_COHORT'] = cohort
    os.environ['MPLBACKEND'] = 'Agg'
    os.environ['E2_LOCAL_BUNDLE_DIR'] = str(bundle)
    os.environ['E2_NOTEBOOK_SMOKE'] = '1'
    os.environ['E2_NOTEBOOK_TASK'] = task
    with tempfile.TemporaryDirectory(prefix='e2-notebook-') as temp:
        os.environ['E2_LOCAL_RESULTS_DIR'] = temp
        notebook = json.loads((base / notebook_name).read_text())
        assert notebook['nbformat'] == 4
        assert len({c['id'] for c in notebook['cells']}) == len(notebook['cells'])
        namespace = {'display': lambda *args, **kwargs: None, '__name__': '__colab_smoke__'}
        for i, cell in enumerate(notebook['cells']):
            if cell['cell_type'] == 'code':
                print('CELL', i, 'TASK', task, flush=True)
                exec(compile(''.join(cell['source']), f'notebook-cell-{i}', 'exec'), namespace)
        experiments = namespace['experiments']
        assert len(experiments) == 3
        assert [r['config']['layers'] for r in experiments] == [1, 1, 3]
        assert experiments[0]['initial_weight_sha256'] == experiments[1]['initial_weight_sha256']
        assert experiments[0]['initial_weight_sha256'] != experiments[2]['initial_weight_sha256']
        assert all(r['initial_weight_sha256'] != r['trained_weight_sha256'] for r in experiments)
        assert namespace['ENABLE_RESERVED_TEST'] is False
        # Reload an actual on-disk checkpoint through the same model class.
        import torch
        import colab_lab as lab
        checkpoint = torch.load(Path(experiments[0]['output_dir']) / 'best_model.pt',
                                map_location='cpu', weights_only=True)
        restored, optimizer = lab.new_model(lab.Config(**checkpoint['config']), namespace['train_data'], 'cpu')
        restored.load_state_dict(checkpoint['state_dict'])
        assert lab.fingerprint(restored) == experiments[0]['trained_weight_sha256']
        assert not optimizer.state
        # Validate all archive checksums and all 304 raw run entries without scoring.
        receipt = json.loads((base / 'export-receipt.json').read_text())
        for name, meta in receipt['artifacts'].items():
            assert hashlib.sha256((base / name).read_bytes()).hexdigest() == meta['sha256']
        count = 256 if cohort == 'E1' else 304
        raw_zip = base / 'e1_all_recordings.zip' if cohort == 'E1' else OUT / 'e2_all_recordings.zip'
        with zipfile.ZipFile(raw_zip) as archive:
            index = json.loads(archive.read('index.json'))
            assert len(index) == len({r['run'] for r in index}) == count
            assert {r['path'] for r in index} <= set(archive.namelist())
        from collections import Counter
        original = Counter(r['source_partition'] for r in index)
        assert original == {'train': 160, 'dev': 48, 'test': count - 208}
        checks = {'task': task, 'cohort': cohort or 'E2', 'executed_notebook_cells': True, 'training_runs': 3,
                  'depths': [1, 1, 3], 'fresh_weights_and_optimizer': True,
                  'checkpoint_disk_reload': True, 'all_archive_hashes_verified': True,
                  'raw_recordings': count, 'original_partition_counts': dict(original),
                  'reserved_test_performance_scored': False, 'device': 'cpu',
                  'scope': 'Smoke execution, 48 windows/split, two batches per model; not training results'}
        path = base / ('notebook-smoke-' + ((cohort + '-') if cohort else '') + task + '.json')
        with path.open('x') as stream:
            json.dump(checks, stream, indent=2)
        print('PASS', json.dumps(checks), flush=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('task', choices=['model_identity', 'country', 'next_order_types', 'structured_orders'])
    parser.add_argument('--cohort', choices=['E1', 'E2'])
    args = parser.parse_args()
    verify(args.task, args.cohort)
