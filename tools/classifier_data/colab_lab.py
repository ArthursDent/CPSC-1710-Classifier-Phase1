"""Portable training helpers for E2_Transformer_Playground.ipynb.

No repository paths, network calls, raw recording dependencies, or pickle datasets.
"""
from dataclasses import dataclass, asdict
from pathlib import Path
import collections
import copy
import hashlib
import json
import random
import time
import uuid

import numpy as np
import torch
from torch import nn
import torch.nn.functional as F
import order_runtime as orders


@dataclass
class Config:
    task: str = 'structured_orders'
    layers: int = 1
    d_model: int = 32
    heads: int = 4
    ff_multiplier: int = 2
    dropout: float = .2
    epochs: int = 10
    batch_size: int = 24
    learning_rate: float = .001
    weight_decay: float = .01
    seed: int = 0


class Windows:
    def __init__(self, directory, split, limit=None):
        directory = Path(directory)
        self.meta = json.loads((directory / 'metadata.json').read_text())
        with np.load(directory / f'{split}.npz', allow_pickle=False) as z:
            self.arrays = {k: z[k] for k in z.files}
        self.rows = json.loads((directory / f'{split}.json').read_text())
        self.indices = list(range(len(self.rows)))
        if limit is not None:
            # Smoke checks only. Normal notebook runs use every window.
            self.indices = self.indices[:limit]
        counts = collections.Counter(self.rows[i]['run'] for i in self.indices)
        self.weights = {r: len(self.indices) / (len(counts) * n) for r, n in counts.items()}

    def __len__(self):
        return len(self.indices)

    def __getitem__(self, index):
        i = self.indices[index]
        a = self.arrays
        u0, u1 = a['unit_offsets'][i:i + 2]
        t0, t1 = a['target_offsets'][i:i + 2]
        l0, l1 = a['legal_offsets'][i:i + 2]
        result = {**self.rows[i], 'x': a['sequence'][i], 'history': a['history'][i],
                  'model_label': a['model_label'][i], 'country_label': a['country_label'][i],
                  'order_types': a['order_types'][i], 'unknown_order': a['unknown_order'][i],
                  'previous_types': a['previous_types'][i],
                  'u': a['u'][u0:u1], 't': a['t'][t0:t1],
                  'legal': a['legal'][l0:l1].reshape(u1-u0, 3, t1-t0),
                  'weight': self.weights[self.rows[i]['run']]}
        for key in ('a', 'y', 'p', 'c', 'point', 'baseline_a', 'baseline_y', 'baseline_p', 'baseline_c'):
            result[key] = a[key][u0:u1]
        return result


def collate(items):
    return items


def batch_for(items, device, task):
    if task == 'structured_orders':
        batch = orders.batch_items(items)
    else:
        batch = {key: torch.from_numpy(np.stack([r[key] for r in items]))
                 for key in ('x', 'history', 'model_label', 'country_label', 'order_types')}
        batch['weight'] = torch.tensor([r['weight'] for r in items], dtype=torch.float32)
    return {k: v.to(device) for k, v in batch.items()}


class HistoryEncoder(nn.Module):
    def __init__(self, input_dim, cfg):
        super().__init__()
        self.project = nn.Linear(input_dim, cfg.d_model)
        self.position = nn.Parameter(torch.randn(1, 12, cfg.d_model) * .02)
        layer = nn.TransformerEncoderLayer(cfg.d_model, cfg.heads,
            cfg.d_model * cfg.ff_multiplier, cfg.dropout, activation='gelu', batch_first=True)
        self.transformer = nn.TransformerEncoder(layer, cfg.layers, enable_nested_tensor=False)
        # PyTorch clones layers at construction; initialize them independently.
        for block in self.transformer.layers:
            nn.init.xavier_uniform_(block.self_attn.in_proj_weight)
            nn.init.zeros_(block.self_attn.in_proj_bias)
            for sub in block.modules():
                if isinstance(sub, nn.Linear):
                    nn.init.xavier_uniform_(sub.weight)
                    if sub.bias is not None:
                        nn.init.zeros_(sub.bias)

    def forward(self, sequence):
        steps = sequence.shape[1]
        causal = torch.triu(torch.ones(steps, steps, dtype=torch.bool, device=sequence.device), diagonal=1)
        h = self.project(sequence) + self.position[:, :steps]
        return self.transformer(h, mask=causal)[:, -1]


class SequenceTransformer(nn.Module):
    def __init__(self, item, meta, cfg):
        super().__init__()
        self.task = cfg.task
        key = 'history' if cfg.task in ('model_identity', 'country') else 'x'
        self.key = key
        self.encoder = HistoryEncoder(item[key].shape[-1], cfg)
        classes = len(meta['models']) if cfg.task == 'model_identity' else len(meta['countries'])
        if cfg.task == 'next_order_types':
            classes = len(meta['order_types'])
        self.output = nn.Linear(cfg.d_model, classes)

    def forward(self, batch):
        return self.output(self.encoder(batch[self.key]))


class StructuredTransformer(nn.Module):
    def __init__(self, item, meta, cfg):
        super().__init__()
        d = cfg.d_model
        self.encoder = HistoryEncoder(item['x'].shape[-1], cfg)
        self.unit = nn.Sequential(nn.Linear(d + item['u'].shape[-1], 2*d), nn.GELU(), nn.Linear(2*d, d), nn.GELU())
        self.action = nn.Linear(d, 4)
        self.action_embedding = nn.Parameter(torch.randn(3, d) * .02)
        self.query = nn.Linear(d, d)
        self.key = nn.Linear(item['t'].shape[-1], d)
        self.coord = nn.Linear(d, 2)
        self.param_heads = nn.ModuleList(nn.Linear(d, len(meta['structured_vocabulary'][k])) for k in orders.FIELDS)

    def forward(self, batch):
        context = self.encoder(batch['x'])
        h = self.unit(torch.cat([batch['u'], context[:, None].expand(-1, batch['u'].shape[1], -1)], -1))
        allowed = torch.cat([torch.ones_like(batch['umask'][..., None]), batch['legal'].any(-1)], -1)
        a = self.action(h).masked_fill(~allowed, -10000.)
        q = torch.tanh(self.query(h[:, :, None] + self.action_embedding[None, None]))
        y = torch.einsum('buad,btd->buat', q, self.key(batch['t'])) / q.shape[-1]**.5
        return {'a': a, 'y': y.masked_fill(~batch['legal'], -10000.),
                'c': torch.sigmoid(self.coord(q)), 'p': [head(q) for head in self.param_heads]}


def new_model(cfg, data, device):
    """A fresh model and optimizer every call. Nothing is loaded from old checkpoints."""
    assert cfg.task in ('model_identity', 'country', 'next_order_types', 'structured_orders')
    assert cfg.layers >= 1 and cfg.d_model % cfg.heads == 0 and cfg.epochs >= 1
    random.seed(cfg.seed)
    np.random.seed(cfg.seed)
    torch.manual_seed(cfg.seed)
    if torch.cuda.is_available():
        torch.cuda.manual_seed_all(cfg.seed)
    cls = StructuredTransformer if cfg.task == 'structured_orders' else SequenceTransformer
    model = cls(data[0], data.meta, cfg).to(device)
    optimizer = torch.optim.AdamW(model.parameters(), lr=cfg.learning_rate, weight_decay=cfg.weight_decay)
    assert not optimizer.state  # No momentum/optimizer state carries across runs.
    return model, optimizer


def fingerprint(model):
    digest = hashlib.sha256()
    for name, value in model.state_dict().items():
        digest.update(name.encode())
        digest.update(value.detach().cpu().contiguous().numpy().tobytes())
    return digest.hexdigest()


def loss_per_window(output, batch, task):
    if task == 'structured_orders':
        return orders.loss_for(output, batch)
    if task == 'next_order_types':
        return F.binary_cross_entropy_with_logits(output, batch['order_types'].float(), reduction='none').mean(-1)
    label = batch['model_label' if task == 'model_identity' else 'country_label'].long()
    return F.cross_entropy(output, label, reduction='none')


def predict(model, dataset, cfg, device):
    model.eval()
    predictions, items, losses = [], [], []
    loader = torch.utils.data.DataLoader(dataset, batch_size=cfg.batch_size, collate_fn=collate, shuffle=False)
    with torch.inference_mode():
        for chunk in loader:
            batch = batch_for(chunk, device, cfg.task)
            output = model(batch)
            losses.extend(loss_per_window(output, batch, cfg.task).cpu().tolist())
            items.extend(chunk)
            if cfg.task != 'structured_orders':
                probs = output.sigmoid() if cfg.task == 'next_order_types' else output.softmax(-1)
                predictions.extend(probs.cpu().numpy())
                continue
            for bi, item in enumerate(chunk):
                n = len(item['a'])
                ui = torch.arange(n, device=device)
                def decode(a):
                    ai = (a[:n] - 1).clamp(0, 2)
                    return {'a': a[:n].cpu().numpy(), 'y': output['y'][bi, ui, ai].argmax(-1).cpu().numpy(),
                            'p': np.stack([v[bi, ui, ai].argmax(-1).cpu().numpy() for v in output['p']], -1),
                            'c': output['c'][bi, ui, ai].cpu().numpy()}
                pred = decode(output['a'][bi].argmax(-1))
                pred['oracle'] = decode(batch['a'][bi])
                predictions.append(pred)
    return predictions, items, float(np.average(losses, weights=[i['weight'] for i in items]))


def classification_metrics(probs, labels, items):
    probs, labels = np.asarray(probs), np.asarray(labels)
    pred = probs.argmax(-1)
    cm = np.zeros((probs.shape[1], probs.shape[1]), dtype=int)
    for actual, guess in zip(labels, pred):
        cm[int(actual), int(guess)] += 1
    recall = np.diag(cm) / np.maximum(cm.sum(1), 1)
    f1 = 2*np.diag(cm) / np.maximum(cm.sum(1)+cm.sum(0), 1)
    runs = sorted({i['run'] for i in items})
    run_correct, equal_run = [], []
    for run in runs:
        ix = [j for j, i in enumerate(items) if i['run'] == run]
        assert len(set(labels[ix])) == 1
        run_correct.append(int(probs[ix].mean(0).argmax() == labels[ix[0]]))
        equal_run.append(float((pred[ix] == labels[ix]).mean()))
    return {'window_accuracy': float((pred == labels).mean()), 'balanced_accuracy': float(recall.mean()),
            'macro_F1': float(f1.mean()), 'run_mean_probability_accuracy': float(np.mean(run_correct)),
            'equal_run_window_accuracy': float(np.mean(equal_run)), 'confusion_matrix': cm.tolist()}


def policy_metrics(probs, items):
    pred = np.asarray(probs) >= .5
    truth = np.stack([i['order_types'] for i in items]).astype(bool)
    correct = (pred == truth).all(-1) & ~np.asarray([i['unknown_order'] for i in items], bool)
    tp = int((pred & truth).sum())
    fp, fn = int((pred & ~truth).sum()), int((~pred & truth).sum())
    # Unknown types cannot be represented, force exact-set misses, and add false negatives.
    fn += int(sum(i['unknown_order'] for i in items))
    eq = [float(correct[[j for j, i in enumerate(items) if i['run'] == r]].mean()) for r in sorted({i['run'] for i in items})]
    return {'exact_order_type_set_accuracy': float(correct.mean()), 'micro_F1': 2*tp/max(2*tp+fp+fn, 1),
            'equal_run_exact_set_accuracy': float(np.mean(eq)), 'unknown_type_windows': int(sum(i['unknown_order'] for i in items))}


def evaluate(model, dataset, cfg, device):
    pred, items, loss = predict(model, dataset, cfg, device)
    if cfg.task == 'structured_orders':
        report = orders.metrics(items, pred)[0]
    elif cfg.task == 'next_order_types':
        report = policy_metrics(pred, items)
    else:
        key = 'model_label' if cfg.task == 'model_identity' else 'country_label'
        report = classification_metrics(pred, [i[key] for i in items], items)
    return {'loss': loss, **report}, pred, items


def baseline(train_data, eval_data, cfg):
    items = [eval_data[i] for i in range(len(eval_data))]
    if cfg.task == 'structured_orders':
        pred = [{k: i['baseline_' + k] for k in ('a', 'y', 'p', 'c')} for i in items]
        return orders.metrics(items, pred)[0]
    if cfg.task == 'next_order_types':
        return policy_metrics([i['previous_types'] for i in items], items)
    key = 'model_label' if cfg.task == 'model_identity' else 'country_label'
    majority = collections.Counter(int(train_data[i][key]) for i in range(len(train_data))).most_common(1)[0][0]
    n = len(train_data.meta['models' if cfg.task == 'model_identity' else 'countries'])
    pp = np.zeros((len(items), n))
    pp[:, majority] = 1
    return classification_metrics(pp, [i[key] for i in items], items)


def save_predictions(path, predictions, items, cfg, meta):
    if cfg.task != 'structured_orders':
        np.savez_compressed(path / 'playground_predictions.npz', probabilities=np.asarray(predictions))
        (path / 'prediction_rows.json').write_text(json.dumps([
            {k: i[k] for k in ('run', 'group', 'decision')} for i in items], indent=2))
        return
    with (path / 'playground_predictions.jsonl').open('w') as stream:
        for pred, item in zip(predictions, items):
            result = []
            for ui, a in enumerate(pred['a']):
                if a == 0:
                    continue
                target = item['targets'][int(pred['y'][ui])]
                if target == '@point':
                    b = item['bounds']
                    target = 'point:' + ','.join(str(float(b[j]+pred['c'][ui, j]*b[j+2])) for j in range(2))
                order = {'type': orders.TYPES[int(a)-1], 'units': [item['ids'][ui]], 'target': target}
                for j, key in enumerate(orders.FIELDS):
                    v = meta['structured_vocabulary'][key][int(pred['p'][ui, j])]
                    if v is not None:
                        order[key] = float(v) if key == 'withdraw_at' else v
                result.append(order)
            stream.write(json.dumps({'run': item['run'], 'decision': item['decision'], 'orders': result})+'\n')


def run_experiment(cfg, train_data, validation, playground_test, output_dir, device=None, max_batches=None):
    device = torch.device(device or ('cuda' if torch.cuda.is_available() else 'cpu'))
    directory = Path(output_dir) / (time.strftime('%Y%m%dT%H%M%SZ', time.gmtime()) + '-' + uuid.uuid4().hex[:8])
    directory.mkdir(parents=True, exist_ok=False)
    (directory / 'config.json').write_text(json.dumps(asdict(cfg), indent=2))
    model, optimizer = new_model(cfg, train_data, device)
    initial = fingerprint(model)
    history, best_loss, best_state, best_epoch = [], float('inf'), None, None
    generator = torch.Generator().manual_seed(cfg.seed)
    loader = torch.utils.data.DataLoader(train_data, batch_size=cfg.batch_size, shuffle=True,
        collate_fn=collate, generator=generator)
    print(f'Fresh {cfg.layers}-layer model, {sum(p.numel() for p in model.parameters()):,} parameters; {device}')
    for epoch in range(cfg.epochs):
        model.train()
        losses = []
        for step, items in enumerate(loader):
            if max_batches is not None and step >= max_batches:
                break
            batch = batch_for(items, device, cfg.task)
            optimizer.zero_grad(set_to_none=True)
            loss = (loss_per_window(model(batch), batch, cfg.task) * batch['weight']).mean()
            if not torch.isfinite(loss):
                raise ValueError('Non-finite loss; reduce learning rate or inspect edited model')
            loss.backward()
            nn.utils.clip_grad_norm_(model.parameters(), 1.)
            optimizer.step()
            losses.append(float(loss.detach()))
        _, _, validation_loss = predict(model, validation, cfg, device)
        row = {'epoch': epoch+1, 'train_loss': float(np.mean(losses)), 'validation_loss': validation_loss}
        history.append(row)
        (directory / 'history.json').write_text(json.dumps(history, indent=2))
        print(row)
        if validation_loss < best_loss:
            best_loss, best_epoch = validation_loss, epoch+1
            best_state = {k: v.detach().cpu().clone() for k, v in model.state_dict().items()}
            torch.save({'state_dict': best_state, 'config': asdict(cfg), 'metadata': train_data.meta,
                         'selected_epoch': best_epoch}, directory / 'best_model.pt')
    model.load_state_dict(best_state)
    report, predictions, items = evaluate(model, playground_test, cfg, device)
    baseline_report = baseline(train_data, playground_test, cfg)
    result = {'config': asdict(cfg), 'selected_epoch': best_epoch, 'history': history,
              'playground_test': report, 'baseline': baseline_report, 'initial_weight_sha256': initial,
              'trained_weight_sha256': fingerprint(model), 'output_dir': str(directory),
              'torch_version': torch.__version__, 'numpy_version': np.__version__, 'device': str(device),
              'status': 'Exploratory original-development subset; NOT reserved E2 test evidence'}
    (directory / 'results.json').write_text(json.dumps(result, indent=2, allow_nan=False))
    save_predictions(directory, predictions, items, cfg, train_data.meta)
    return model, result


def comparison_row(result):
    cfg, r = result['config'], result['playground_test']
    row = {'task': cfg['task'], 'layers': cfg['layers'], 'width': cfg['d_model'],
           'seed': cfg['seed'], 'best_epoch': result['selected_epoch']}
    if cfg['task'] == 'structured_orders':
        row.update(action_F1=r['action']['F1'], target_F1=r['target']['F1'], full_F1=r['full']['F1'],
                   equal_run_full_F1=r['equal_run']['full_F1'], point_error=r['point_mean_error_map_units_given_true_action'])
    else:
        row.update({k: v for k, v in r.items() if isinstance(v, (int, float))})
    return row
