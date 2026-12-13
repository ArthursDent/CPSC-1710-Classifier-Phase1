"""Build portable Colab notebooks and authenticated E2 exports. No scoring or fitting."""
import argparse
import ast
import collections
import gzip
import hashlib
import json
from pathlib import Path
import shutil
import sys
import zipfile

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / 'outputs/e2-structured-orders-20261212'
BASE = ROOT / 'outputs/increase-n-execution-20261212'
OUT = ROOT / 'outputs/e2-colab-playground-20261212'
HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(BASE))
import structured_orders as structured


def read(path):
    return json.loads(Path(path).read_text(encoding='utf-8-sig'))


def sha(path):
    h = hashlib.sha256()
    with Path(path).open('rb') as stream:
        for chunk in iter(lambda: stream.read(1024*1024), b''):
            h.update(chunk)
    return h.hexdigest()


def write(path, value):
    with Path(path).open('x', encoding='utf-8') as stream:
        json.dump(value, stream, indent=2, allow_nan=False)


def source_definitions(path, names):
    source = Path(path).read_text(encoding='utf-8')
    return '\n\n'.join(ast.get_source_segment(source, node) for node in ast.parse(source).body
                        if isinstance(node, (ast.FunctionDef, ast.ClassDef)) and node.name in names)


def runtime_source():
    code = '"""Portable structured scoring/batching from the verified exploratory trial."""\nimport collections\n'
    code += 'TYPES = ' + repr(structured.TYPES) + '\nFIELDS = ' + repr(structured.FIELDS) + '\n\n'
    code += source_definitions(HERE / 'structured_orders.py', {'batch_items', 'loss_for', 'metrics'})
    # Advanced-index tensors are explicitly created on the batch device for CUDA.
    code = code.replace("torch.arange(batch['a'].shape[0])", "torch.arange(batch['a'].shape[0], device=batch['a'].device)")
    code = code.replace("torch.arange(batch['a'].shape[1])", "torch.arange(batch['a'].shape[1], device=batch['a'].device)")
    return code + '\n'


def pack_split(directory, name, items, histories, policy_labels, previous_types, model_names, countries, country_map, vocab=None):
    import numpy as np
    assert items
    uoff, toff, loff = [0], [0], [0]
    for item in items:
        uoff.append(uoff[-1]+len(item['a']))
        toff.append(toff[-1]+len(item['t']))
        loff.append(loff[-1]+item['legal'].size)
    arrays = {'sequence': np.stack([i['x'] for i in items]),
              'history': np.stack([histories[(i['run'], i['decision'])] for i in items]),
              'unit_offsets': np.array(uoff, np.int64), 'target_offsets': np.array(toff, np.int64),
              'legal_offsets': np.array(loff, np.int64),
              'model_label': np.array([model_names.index(i['model']) for i in items], np.int64),
              'country_label': np.array([countries.index(country_map[i['model']]) for i in items], np.int64),
              'order_types': np.stack([policy_labels[(i['run'], i['decision'])][0] for i in items]),
              'unknown_order': np.array([policy_labels[(i['run'], i['decision'])][1] for i in items], np.int64),
              'previous_types': np.stack([previous_types[(i['run'], i['decision'])] for i in items]),
              'legal': np.concatenate([i['legal'].reshape(-1) for i in items])}
    for key in ('u', 't', 'a', 'y', 'p', 'c', 'point'):
        arrays[key] = np.concatenate([i[key] for i in items])
    vocab = vocab or read(SOURCE / 'dataset.json')['vocabulary']
    baseline = [structured.persistence(i, vocab=vocab) for i in items]
    for key in ('a', 'y', 'p', 'c'):
        arrays['baseline_' + key] = np.concatenate([i[key] for i in baseline])
    assert all(a.dtype != object for a in arrays.values())
    np.savez_compressed(directory / f'{name}.npz', **arrays)
    write(directory / f'{name}.json', [{k: i[k] for k in
        ('run', 'group', 'model', 'side', 'decision', 'ids', 'targets', 'bounds')} for i in items])


def seal(directory):
    hashes = {p.name: sha(p) for p in directory.iterdir() if p.is_file() and p.name != 'manifest.json'}
    write(directory / 'manifest.json', {'format': 1, 'files_sha256': hashes})


def archive(directory, destination):
    with zipfile.ZipFile(destination, 'x', compression=zipfile.ZIP_DEFLATED, compresslevel=5) as z:
        for path in directory.iterdir():
            if path.is_file():
                z.write(path, directory.name + '/' + path.name)


def notebook():
    cells = []
    def md(text):
        cells.append({'cell_type': 'markdown', 'metadata': {}, 'source': text.splitlines(True)})
    def code(text):
        cells.append({'cell_type': 'code', 'metadata': {}, 'source': text.splitlines(True),
                      'execution_count': None, 'outputs': []})
    md('''# E2 Transformer Playground

Train a transformer, inspect predictions, reset every weight and the optimizer,
change the layer count, and repeat. Four tasks: model identity, developer country,
next-order-type sets, and detailed scout/attack/defend assignments.

Upload this notebook and `e2_playground_train_dev.zip` to a Google Drive folder
named `ModernDroneRTS_E2`, then open the notebook in Google Colab. Choose a GPU
under **Runtime → Change runtime type** if available. CPU also works.

The main bundle uses 20 original training groups. The six original development
groups are split, one of each map per subset, into validation and playground test.
Both subsets are exploratory and have been inspected previously. Repeated
experiments here do not consume the separate reserved E2 test recordings.

All **304 recordings** are available in the separate raw-data archive. The
reserved tensor archive adds the original six plus six new test groups. Kimi and
Nemotron have no final evaluation recordings and are absent from these datasets.
''')
    code('''# 1. Choose where your exported ZIP lives.
import os, sys, json, hashlib, zipfile
from pathlib import Path

DATA_MODE = "drive" #@param ["drive", "upload"]
DRIVE_FOLDER = "/content/drive/MyDrive/ModernDroneRTS_E2" #@param {type:"string"}

def unpack_checked(zip_path, destination):
    destination = Path(destination).resolve()
    with zipfile.ZipFile(zip_path) as archive:
        for member in archive.infolist():
            target = (destination / member.filename).resolve()
            if not target.is_relative_to(destination):
                raise ValueError("Unsafe archive path")
        archive.extractall(destination)

def verify_bundle(directory):
    manifest = json.loads((directory / "manifest.json").read_text())
    for name, expected in manifest["files_sha256"].items():
        actual = hashlib.sha256((directory / name).read_bytes()).hexdigest()
        assert actual == expected, f"Changed or incomplete bundle file: {name}"

if os.environ.get("E2_LOCAL_BUNDLE_DIR"):
    BUNDLE = Path(os.environ["E2_LOCAL_BUNDLE_DIR"])
    RESULTS = Path(os.environ["E2_LOCAL_RESULTS_DIR"])
else:
    if DATA_MODE == "drive":
        from google.colab import drive
        drive.mount("/content/drive")
        folder = Path(DRIVE_FOLDER)
    else:
        from google.colab import files
        print("Upload e2_playground_train_dev.zip")
        files.upload()
        folder = Path("/content")
    unpack_checked(folder / "e2_playground_train_dev.zip", "/content")
    BUNDLE = Path("/content/e2_playground")
    RESULTS = (Path(DRIVE_FOLDER) / "runs") if DATA_MODE == "drive" else Path("/content/e2_runs")

verify_bundle(BUNDLE)
sys.path.insert(0, str(BUNDLE))
print("Data:", BUNDLE, "\\nSaved experiments:", RESULTS)
''')
    code('''# 2. Imports and device. No package downloads are required on a standard Colab runtime.
import random, copy
import numpy as np
import pandas as pd
import matplotlib.pyplot as plt
import torch
from torch import nn
import torch.nn.functional as F
import order_runtime as orders
import colab_lab as lab
from colab_lab import Config

DEVICE = torch.device("cuda" if torch.cuda.is_available() else "cpu")
if DEVICE.type == "cpu":
    torch.set_num_threads(4)
print("Device:", DEVICE, "PyTorch:", torch.__version__, "NumPy:", np.__version__)
SMOKE = os.environ.get("E2_NOTEBOOK_SMOKE") == "1"
limit = 48 if SMOKE else None
train_data = lab.Windows(BUNDLE, "train", limit)
validation = lab.Windows(BUNDLE, "validation", limit)
playground_test = lab.Windows(BUNDLE, "playground_test", limit)
metadata = train_data.meta
display(pd.DataFrame(metadata["splits"]).T)
display(pd.DataFrame({"model": metadata["models"], "developer_country": [metadata["model_country"][m] for m in metadata["models"]]}))
''')
    md('''## Inspect the data

`history` contains 12 strictly preceding completed decisions for classification.
`x` contains 11 earlier completed decisions plus the current request observation
for order prediction. Current reply orders are labels only. Features omit model
names, country labels, provider metadata and post-response outcomes. Model/country
labels live separately in the export. Unit IDs are dynamic joins/output references.

Arrays are ordinary NumPy `.npz` files, loaded with `allow_pickle=False`. You can
also inspect every sanitized recording in `e2_all_recordings.zip`: observations,
legal actions and complete recorded orders, plus a separate run/split index.
''')
    code('''sample = train_data[0]
print("Policy input:", sample["x"].shape, "Past-only classification input:", sample["history"].shape)
print("Friendly units:", len(sample["ids"]), "Offered targets:", len(sample["targets"]))
print("Unit feature shape:", sample["u"].shape, "Target feature shape:", sample["t"].shape)
print("Recorded order types:", [k for k, active in zip(metadata["order_types"], sample["order_types"]) if active])
display(pd.DataFrame({"unit": sample["ids"], "action_label": sample["a"]}).head(12))
print("Structured action labels: 0=no new supported command, 1=scout, 2=attack, 3=defend")
''')
    md('''## Build and edit the transformer

These are the actual model classes used below. You can edit them directly. The
history encoder uses a causal attention mask; the last token summarizes the
available history. Each transformer block is independently initialized.

The structured model additionally scores each current friendly unit, points to a
legal target candidate, regresses coordinates, and classifies optional parameters.
The target mask is per unit **and** action. It does not prove path reachability or
that a complete command would be accepted by the game.
''')
    code(source_definitions(HERE / 'colab_lab.py', {'HistoryEncoder', 'SequenceTransformer', 'StructuredTransformer'}) + '''

# Register edited classes with the training helpers.
lab.HistoryEncoder = HistoryEncoder
lab.SequenceTransformer = SequenceTransformer
lab.StructuredTransformer = StructuredTransformer
''')
    md('''## Choose a task and train from scratch

Every `run_experiment` call creates a **new model and new optimizer**. It never
loads old weights. Using the same seed and architecture reproduces the same
initialization; changing the seed gives another initialization. The checkpoint
with lowest validation loss is selected before playground-test evaluation.
''')
    code('''TASK = "structured_orders" #@param ["structured_orders", "model_identity", "country", "next_order_types"]
LAYERS = 1 #@param {type:"integer"}
WIDTH = 32 #@param {type:"integer"}
HEADS = 4 #@param {type:"integer"}
FF_MULTIPLIER = 2 #@param {type:"integer"}
DROPOUT = 0.2 #@param {type:"number"}
EPOCHS = 10 #@param {type:"integer"}
BATCH_SIZE = 24 #@param {type:"integer"}
LEARNING_RATE = 0.001 #@param {type:"number"}
SEED = 0 #@param {type:"integer"}
TASK = os.environ.get("E2_NOTEBOOK_TASK", TASK)
config = Config(task=TASK, layers=LAYERS, d_model=WIDTH, heads=HEADS,
                ff_multiplier=FF_MULTIPLIER, dropout=DROPOUT, epochs=1 if SMOKE else EPOCHS,
                batch_size=8 if SMOKE else BATCH_SIZE, learning_rate=LEARNING_RATE, seed=SEED)

model, result = lab.run_experiment(config, train_data, validation, playground_test,
                                 RESULTS, DEVICE, max_batches=2 if SMOKE else None)
experiments = [result]
display(pd.DataFrame([lab.comparison_row(result)]))
print("Baseline:", json.dumps(result["baseline"], indent=2))
''')
    code('''# Learning curves and saved predictions.
curves = pd.DataFrame(result["history"]).set_index("epoch")
curves.plot(y=["train_loss", "validation_loss"], title="Training and validation loss")
plt.show()
print("Saved checkpoint and predictions:", result["output_dir"])
print("Initial weight hash:", result["initial_weight_sha256"][:16])
print("Trained weight hash:", result["trained_weight_sha256"][:16])
if TASK == "structured_orders":
    first_prediction = Path(result["output_dir"]) / "playground_predictions.jsonl"
    with first_prediction.open() as stream:
        print(json.dumps(json.loads(next(stream)), indent=2))
elif TASK in ("model_identity", "country"):
    classes = metadata["models"] if TASK == "model_identity" else metadata["countries"]
    display(pd.DataFrame(result["playground_test"]["confusion_matrix"], index=classes, columns=classes))
''')
    md('''## Reset weights and optimizer explicitly

This constructs a fresh model without training it. Its initial hash should match
the first initialization when architecture/seed are unchanged. The trained model
above is retained separately. Re-run the training cell to fit from scratch again.
''')
    code('''fresh_model, fresh_optimizer = lab.new_model(config, train_data, DEVICE)
assert not fresh_optimizer.state
assert lab.fingerprint(fresh_model) == result["initial_weight_sha256"]
assert lab.fingerprint(fresh_model) != result["trained_weight_sha256"]
print("Weights reset; optimizer state empty. No checkpoint was reused.")
del fresh_model, fresh_optimizer
''')
    md('''## Add layers and repeat

This runs one fresh model per requested depth with the same seed and other
settings. Change the list, width, epochs or seed, or edit the class above. This
is an exploratory architecture comparison; overlapping windows are not independent
replicates and playground results are not confirmatory significance tests.
''')
    code('''DEPTHS = [1, 3]  # Edit this list, e.g. [1, 2, 4]. Each starts from scratch.
depth_results = []
for depth in DEPTHS:
    trial = copy.deepcopy(config)
    trial.layers = depth
    depth_model, trial_result = lab.run_experiment(trial, train_data, validation, playground_test,
                                                  RESULTS, DEVICE, max_batches=2 if SMOKE else None)
    depth_results.append(trial_result)
    del depth_model
    if DEVICE.type == "cuda":
        torch.cuda.empty_cache()
experiments.extend(depth_results)
comparison = pd.DataFrame([lab.comparison_row(r) for r in experiments])
display(comparison)
comparison.to_csv(RESULTS / "experiment_comparison.csv", index=False)
''')
    md('''## Optional: reserved E2 test set

Upload `e2_reserved_test.zip` to the same Drive folder. It contains 12 planned
test groups (8 complete eight-model-side groups), including the new 48 matches.
Keep this off while changing layers, seeds or features. Once used to make model
choices, these results become exploratory rather than an independent final test.

The cell evaluates the single `model` selected in the first training cell; it does
not choose whichever depth scored best. This is a playground evaluator, not the
prespecified paired country-conditioning significance analysis. Country results
here use the same four developers; no unseen Kimi/Nemotron data has been collected.
''')
    code('''ENABLE_RESERVED_TEST = False #@param {type:"boolean"}
if ENABLE_RESERVED_TEST:
    if os.environ.get("E2_LOCAL_RESERVED_DIR"):
        reserved_directory = Path(os.environ["E2_LOCAL_RESERVED_DIR"])
    else:
        if DATA_MODE == "upload":
            from google.colab import files
            print("Upload e2_reserved_test.zip")
            files.upload()
        reserved_zip = (Path(DRIVE_FOLDER) if DATA_MODE == "drive" else Path("/content")) / "e2_reserved_test.zip"
        unpack_checked(reserved_zip, "/content")
        reserved_directory = Path("/content/e2_reserved")
    verify_bundle(reserved_directory)
    reserved = lab.Windows(reserved_directory, "reserved_test")
    assert reserved.meta["preprocessing_sha256"] == metadata["preprocessing_sha256"]
    reserved_report, _, _ = lab.evaluate(model, reserved, config, DEVICE)
    print(json.dumps(reserved_report, indent=2))
    from datetime import datetime, timezone
    stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S%fZ")
    (RESULTS / f"reserved_test_{stamp}.json").write_text(json.dumps({"config": vars(config), "report": reserved_report}, indent=2))
else:
    print("Reserved test data not loaded or scored.")
''')
    md('''## Save, inspect raw data, and use all recordings

Each run saves its config, learning curves, selected checkpoint, predictions,
metrics, initial-weight hash and environment versions under `runs/` in Drive.
If using direct upload instead, download `/content/e2_runs` before the runtime
ends; Colab's local disk is temporary.

To rebuild features, extract `e2_all_recordings.zip` and read `index.json`; each
listed `.json.gz` contains ordinary JSON decision records with complete targets
and parameters. `source_partition` preserves the original train/dev/test split,
including recordings with zero eligible windows. These zero-window recordings
cannot train this 12-step architecture but remain available for other designs.

You can train a final model using all available labeled windows after evaluation.
That consumes the current holdout: you would then need new recordings for an
independent test. Do not mix windows from one scenario/seed group across splits.

Official references: [Drive I/O](https://colab.research.google.com/notebooks/io.ipynb),
[Colab FAQ](https://research.google.com/colaboratory/faq.html),
[PyTorch TransformerEncoder](https://docs.pytorch.org/docs/stable/generated/torch.nn.TransformerEncoder.html).
''')
    for i, cell in enumerate(cells):
        cell['id'] = f'e2-cell-{i:03d}'
    return {'nbformat': 4, 'nbformat_minor': 5, 'metadata': {
        'colab': {'name': 'E2_Transformer_Playground.ipynb', 'provenance': []},
        'kernelspec': {'display_name': 'Python 3', 'language': 'python', 'name': 'python3'},
        'language_info': {'name': 'python'}, 'accelerator': 'GPU'}, 'cells': cells}


def build():
    import numpy as np
    import torch
    import freeze_e2 as frozen
    assert not OUT.exists(), 'Never overwrite a completed export; choose a fresh directory'
    result = read(SOURCE / 'results.json')
    assert sha(SOURCE / 'dataset.pt') == result['sources_sha256']['dataset']
    assert sha(HERE / 'structured_orders.py') == result['sources_sha256']['script']
    packed = torch.load(SOURCE / 'dataset.pt', weights_only=False)
    data, vocab = packed['data'], packed['vocab']
    pp = read(BASE / 'e2-freeze/preprocessing.json')
    freeze = read(BASE / 'e2-freeze/freeze.json')
    for path, digest in {**freeze['sources_sha256'], **freeze['artifacts_sha256']}.items():
        assert sha(path) == digest, path
    plan = read(ROOT / 'outputs/experiment2-main-20261211/main-plan.json')
    model_names, country_map = plan['models'], plan['model_developer_country']
    encoder = frozen.p.StructuredEncoder()
    encoder.vocabs_ = pp['vocabulary']
    histories, policy_labels, previous_types = {}, {}, {}
    existing = {(i['run'], i['decision']): i for split in data.values() for i in split}
    data['reserved_test'] = []
    OUT.mkdir()
    public = OUT / 'e2_playground'
    reserved = OUT / 'e2_reserved'
    public.mkdir()
    reserved.mkdir()
    raw_index, selected_sample = [], None
    raw_archive = zipfile.ZipFile(OUT / 'e2_all_recordings.zip', 'x', compression=zipfile.ZIP_STORED)
    old = read(BASE / 'audit-v2.json')['runs']
    new = read(ROOT / 'outputs/experiment2-integration-prep-20261212/readiness.json')['new_runs']
    for ri, meta in enumerate(old + new):
        mid = meta['match_id']
        rawpath = BASE / 'records-v2' / (mid + '.json.gz')
        if ri < len(old):
            assert sha(rawpath) == freeze['artifacts_sha256'][str(rawpath)]
            with gzip.open(rawpath, 'rt', encoding='utf-8') as stream:
                rows = json.load(stream)
            raw_archive.write(rawpath, 'recordings/' + rawpath.name)
        else:
            folder = Path(meta['recording_path'])
            assert sha(folder / 'decisions.jsonl') == meta['decisions_sha256']
            rows, _, schema, line_errors = frozen.core.selected_records(meta, folder, encoder)
            assert not schema and line_errors == 0
            content = gzip.compress(json.dumps(rows, separators=(',', ':'), allow_nan=False).encode(), mtime=0)
            raw_archive.writestr('recordings/' + rawpath.name, content)
        raw_index.append({'run': mid, 'group': meta['group'], 'source_partition': meta['partition'],
            'model': meta['model'], 'country': country_map[meta['model']], 'side': meta['model_side'],
            'successful_decisions': len(rows), 'technical_termination': meta['technical_termination'],
            'path': 'recordings/' + rawpath.name, 'source_decisions_sha256': meta['decisions_sha256']})
        if selected_sample is None and rows:
            # Small human-readable sample; no spatial raster bulk in the main ZIP.
            selected_sample = json.loads(json.dumps(rows[0]))
            selected_sample['observation'].pop('spatial', None)
        if not frozen.core.window_indices(rows):
            continue
        xx, hh, targets, steps = frozen.raw_windows(rows, encoder)
        xx = ((xx - pp['policy_mean']) / pp['policy_scale']).astype(np.float32)
        hh = ((hh - pp['classifier_mean']) / pp['classifier_scale']).astype(np.float32)
        indices = frozen.core.window_indices(rows)
        for wi, (_, policy, end) in enumerate(indices):
            key = (mid, steps[wi])
            histories[key] = hh[wi]
            actual = targets[wi][-1]
            policy_labels[key] = (np.array([t in actual for t in pp['order_types']], np.float32),
                                  len(set(actual) - set(pp['order_types'])))
            previous_types[key] = np.array([any(o['type'] == t for o in rows[policy[-2]]['orders'])
                                            for t in pp['order_types']], np.float32)
            if meta['partition'] in ('train', 'dev'):
                assert key in existing
                assert np.array_equal(xx[wi], existing[key]['x'])
                continue
            features = structured.input_features(rows[end], rows[policy[-2]], vocab)
            if not features['ids']:
                continue
            lab = structured.labels(rows[end], features, vocab)
            data['reserved_test'].append({**features, **lab, 'x': xx[wi], 'run': mid,
                'group': meta['group'], 'model': meta['model'], 'side': meta['model_side'],
                'decision': steps[wi], 'previous_orders': rows[policy[-2]]['orders']})
        if (ri+1) % 32 == 0:
            print('EXPORTED', ri+1, '/ 304', flush=True)
    raw_archive.writestr('index.json', json.dumps(raw_index, indent=2))
    raw_archive.writestr('README.txt', 'All 304 sanitized E2 recordings. Original partitions preserved in index.json. No model scores computed. No API credentials or raw helper logs.\n')
    raw_archive.close()
    val_groups = {'e2-F-07', 'e2-O-08', 'e2-T-08'}
    splits = {'train': data['train'], 'validation': [i for i in data['dev'] if i['group'] in val_groups],
              'playground_test': [i for i in data['dev'] if i['group'] not in val_groups]}
    split_info = {s: {'windows': len(items), 'groups': len({i['group'] for i in items}),
                     'runs': len({i['run'] for i in items})} for s, items in splits.items()}
    reserved_info = {'windows': len(data['reserved_test']), 'groups': len({i['group'] for i in data['reserved_test']}),
                     'runs': len({i['run'] for i in data['reserved_test']})}
    meta = {'format': 1, 'models': model_names, 'countries': pp['countries'], 'model_country': country_map,
            'order_types': pp['order_types'], 'structured_vocabulary': vocab, 'window': 12, 'stride': 3,
            'splits': split_info, 'source_recordings': 304,
            'preprocessing_sha256': sha(BASE / 'e2-freeze/preprocessing.json'),
            'split_note': 'validation and playground_test both come from original E2 development groups; reserved_test separate',
            'feature_note': 'history: strictly previous 12 completed decisions; sequence: 11 previous plus current request, no current orders',
            'coordinate_tolerance_map_units': 50, 'reserved_test': reserved_info,
            'sources_sha256': {'exporter': sha(__file__), 'lab': sha(HERE / 'colab_lab.py'), 'structured_source': sha(HERE / 'structured_orders.py')}}
    for name, items in splits.items():
        pack_split(public, name, items, histories, policy_labels, previous_types, model_names, pp['countries'], country_map)
    pack_split(reserved, 'reserved_test', data['reserved_test'], histories, policy_labels, previous_types, model_names, pp['countries'], country_map)
    for directory in (public, reserved):
        write(directory / 'metadata.json', meta)
    shutil.copyfile(HERE / 'colab_lab.py', public / 'colab_lab.py')
    (public / 'order_runtime.py').write_text(runtime_source(), encoding='utf-8')
    write(public / 'sample_record.json', selected_sample)
    write(OUT / 'E2_Transformer_Playground.ipynb', notebook())
    shutil.copyfile(OUT / 'E2_Transformer_Playground.ipynb', public / 'E2_Transformer_Playground.ipynb')
    seal(public)
    seal(reserved)
    archive(public, OUT / 'e2_playground_train_dev.zip')
    archive(reserved, OUT / 'e2_reserved_test.zip')
    artifacts = {p.name: {'bytes': p.stat().st_size, 'sha256': sha(p)} for p in OUT.iterdir() if p.is_file()}
    write(OUT / 'export-receipt.json', {'artifacts': artifacts, 'splits': split_info, 'reserved': reserved_info,
        'raw_recordings': len(raw_index), 'reserved_performance_scored': False,
        'original_freeze_unchanged': True, 'pickle_free_portable_data': True})
    print(json.dumps(read(OUT / 'export-receipt.json'), indent=2), flush=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('action', choices=['build'])
    parser.parse_args()
    build()
