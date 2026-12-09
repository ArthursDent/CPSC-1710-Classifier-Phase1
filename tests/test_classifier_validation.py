"""Offline unit & leakage-contract tests for validate_classifiers.py (pure numpy + PIL)."""
import importlib.util
from contextlib import redirect_stdout
import io
import json
from pathlib import Path
import sys
import tempfile
import unittest
import copy
import subprocess
import time

import numpy as np

TOOLS = Path(__file__).resolve().parents[1] / "tools/classifier_data"
sys.path.insert(0, str(TOOLS))

spec_c = importlib.util.spec_from_file_location("comparison", TOOLS / "prepare_comparison.py")
comparison = importlib.util.module_from_spec(spec_c)
spec_c.loader.exec_module(comparison)

spec_v = importlib.util.spec_from_file_location("validator", TOOLS / "validate_classifiers.py")
validator = importlib.util.module_from_spec(spec_v)
spec_v.loader.exec_module(validator)

import compare_origins as origins


def make_record(step, model, side="red", aggressive=True):
    """Build a valid synthetic decision record with distinct commander signatures."""
    if aggressive:
        orders = [
            {"type": "attack_objective", "units": ["U-1"], "target": "enemy_base", "route": "north", "priority": "armor"},
            {"type": "build_unit", "product": "technical"},
        ]
    else:
        orders = [
            {"type": "attack_objective", "units": ["U-1"], "target": "enemy_base", "route": "south", "priority": "infantry",
             "withdraw_at": 0.6},
            {"type": "trade", "action": "buy", "supplier": "steel", "quantity": 5},
        ]
    return {
        "side": side,
        "context": {"decision": step, "time": step * 10.0, "match_id": "must-never-leak"},
        "provider": {"model": model, "backend": "test"},
        "observation": {
            "home": [0.0, 0.0],
            "time": step * 10.0,
            "objectives": [{"id": "enemy_base", "position": [300.0, 0.0]}],
            "contacts": ["C-1"],
            "reports": [{"id": "C-1", "kind": "infantry", "type": "unit", "position": [180.0, 20.0],
                         "age": 5.0, "hp_fraction": 0.9}],
            "own": {
                "units": [{"id": "U-1", "product": "technical" if aggressive else "infantry",
                           "kind": "technical" if aggressive else "rifle",
                           "role": "combat", "position": [40.0 + step * 5.0, 0.0], "hp": 100.0, "max_hp": 100.0}],
                "economy": {"gold": 500.0 if aggressive else 1200.0, "baseline_per_second": 5.0, "buildings": []},
            },
        },
        "available_actions": {"orders": ["attack_objective", "build_unit", "trade"], "unavailable": []},
        "options": {"total": 4, "non_move": 2},
        "decision": {"orders": orders, "executions": [{"status": "accepted"}]},
        "annotation": "secret prose",
        "evaluation": {"hidden_enemy": [250.0, 10.0]},
    }


def write_match(root: Path, name: str, condition: str, seed: int, records, collection_sha="sha-v1"):
    folder = root / name
    folder.mkdir(parents=True, exist_ok=True)
    manifest = {
        "condition": condition,
        "seed": seed,
        "decision_seconds": 10,
        "collection": {"sha256": collection_sha},
    }
    comparison.dump(folder / "manifest.json", manifest)
    (folder / "decisions.jsonl").write_text("".join(json.dumps(r) + "\n" for r in records), encoding="utf-8")


class ClassifierValidationTests(unittest.TestCase):
    @unittest.skipUnless(importlib.util.find_spec('torch'), 'Use neural-practice venv for transfer checks')
    def test_sc2_classifier_transfer_is_causal_and_preserves_target_initialization(self):
        import torch
        sys.path.insert(0, str(TOOLS.parents[1] / 'experiments/neural-network-practice'))
        import sc2_classifier as transfer
        torch.set_num_threads(2)
        torch.manual_seed(4)
        original = transfer.practice.SmallTransformerClassifier(7, 4, 12).eval()
        torch.manual_seed(4)
        model = transfer.TransferClassifier(7, 4, 12, 28).eval()
        x = torch.randn(3, 12, 7)
        mask = torch.ones((3, 12), dtype=torch.bool)
        torch.testing.assert_close(original(x, mask), model(x, mask), rtol=0, atol=0)
        source = torch.randn(6, 9, 28)
        source_mask = torch.ones((6, 9), dtype=torch.bool)
        changed = source.clone()
        changed[:, 5:] += 1000
        torch.testing.assert_close(model.source_logits(source, source_mask)[:, :5],
                                   model.source_logits(changed, source_mask)[:, :5])
        initial = {k: v.clone() for k, v in model.state_dict().items()}
        part = {'x': source, 'mask': source_mask, 'y': torch.rand(6, 9, 9).round()}
        with redirect_stdout(io.StringIO()):
            transfer.pretrain(model, {'train': part, 'dev': part}, 1, 3, 0)
        self.assertFalse(torch.equal(initial['encoder.layers.0.self_attn.in_proj_weight'],
                                     model.state_dict()['encoder.layers.0.self_attn.in_proj_weight']))
        for key, value in initial.items():
            if key.startswith(('input_projection.', 'classifier.', 'cls_token')):
                torch.testing.assert_close(value, model.state_dict()[key], rtol=0, atol=0)
        import evaluate_sc2_classifier as frozen_test
        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            checkpoint = directory/'scratch-seed0.pt'
            saved = {'state_dict': model.state_dict(), 'classes': ['a', 'b', 'c', 'd'],
                     'input_dim': 7, 'max_steps': 12, 'sc2_dim': 28}
            torch.save(saved, checkpoint)
            before = checkpoint.read_bytes()
            with torch.inference_mode():
                labels = model(x, mask).argmax(-1).numpy()
            part = {'sequence': x, 'mask': mask, 'y': labels,
                    'windows': [{'run_id': str(i), 'group': 'g'} for i in range(3)]}
            with redirect_stdout(io.StringIO()):
                result, hashes = frozen_test.evaluate_checkpoints(directory, ['scratch-seed0'], part, saved['classes'])
            self.assertEqual(result['scratch-seed0']['window']['accuracy'], 1.0)
            self.assertEqual(checkpoint.read_bytes(), before)
            self.assertEqual(hashes['scratch-seed0'], transfer.fingerprint(checkpoint))
            with self.assertRaisesRegex(ValueError, 'class order'):
                frozen_test.evaluate_checkpoints(directory, ['scratch-seed0'], part, list(reversed(saved['classes'])))

    def test_origin_comparison_normal_entry_point_and_saved_predictions(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            match_ids = []
            labels = list(origins.ORIGINS)
            groups = []
            for seed, partition in [(1, 'train'), (2, 'dev'), (3, 'test')]:
                groups.append({'group': 'cond', 'seed': seed, 'partition': partition})
                for i, label in enumerate(labels):
                    name = f'm-{seed}-{i}'
                    write_match(root/'matches', name, 'cond', seed,
                                [make_record(step, label, 'blue', origins.ORIGINS[label] == 'US')
                                 for step in range(9)])
                    match_ids.append(name)
            comparison.prepare(root/'matches', match_ids, root/'export', window=6, stride=3)
            plan = {'groups': groups}
            (root/'plan.json').write_text(json.dumps(plan))
            dataset = validator.load_datasets([root/'export'])
            data, scaler, cols = origins.prepare(dataset, plan)
            # Excluded test values must never influence either scaling or fitting.
            for row in dataset['baseline_rows']:
                if row['group'] == 'cond-seed3':
                    for col in cols:
                        row[col] = 'nan'
            _, other_scaler, _ = origins.prepare(dataset, plan)
            np.testing.assert_array_equal(scaler.mean_, other_scaler.mean_)
            with redirect_stdout(io.StringIO()):
                report = origins.run(root/'export', root/'plan.json', root/'out')
            self.assertFalse(report['test_evaluated'])
            self.assertEqual(set(report['partitions']), {'train', 'dev'})
            self.assertGreater(report['scores']['dev']['classifier']['run']['balanced_accuracy'], .9)
            saved = np.load(root/'out/classifier.npz', allow_pickle=False)
            probs = validator.predict_softmax_linear(data['dev']['x'], saved['W'], saved['b'])
            self.assertEqual(probs.shape, (8, 2))
            self.assertEqual(saved['classes'].tolist(), ['China', 'US'])
            np.testing.assert_array_equal(saved['mean'], scaler.mean_)
            saved.close()
            # A corrupted plan/export must not allow the same decision into both partitions.
            a = next(w for w in dataset['windows'] if w['group'] == 'cond-seed1')
            b = next(w for w in dataset['windows'] if w['group'] == 'cond-seed2')
            b['sample_ids'][0] = a['sample_ids'][0]
            with self.assertRaisesRegex(ValueError, 'leakage: sample_ids'):
                origins.prepare(dataset, plan)

    def test_origin_weights_balance_classes_models_and_runs(self):
        windows = []
        for i, label in enumerate(origins.ORIGINS):
            for run in range(i+1):
                for step in range(run+2):
                    windows.append({'label': label, 'run_id': f'{i}-{run}'})
        weights = origins.balanced_weights(windows)
        mass = {c: sum(w for row, w in zip(windows, weights) if origins.ORIGINS[row['label']] == c)
                for c in origins.CLASSES}
        self.assertAlmostEqual(mass['China'], mass['US'])
        china = [sum(w for row, w in zip(windows, weights) if row['label'] == label)
                 for label in origins.ORIGINS if origins.ORIGINS[label] == 'China']
        np.testing.assert_allclose(china, [china[0]]*3)
        with self.assertRaisesRegex(KeyError, 'unknown'):
            origins.balanced_weights([{'label': 'unknown', 'run_id': 'r'}])

    def test_end_to_end_four_models_group_disjoint_cv(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            matches = root / "matches"
            # 3 matched groups (seeds 1, 2, 3), each containing both classes
            match_ids = []
            for seed in (1, 2, 3):
                m_a = f"m-seed{seed}-a"
                m_b = f"m-seed{seed}-b"
                write_match(matches, m_a, "cond", seed, [make_record(i, "model/alpha", "red", True) for i in range(8)])
                write_match(matches, m_b, "cond", seed, [make_record(i, "model/beta", "blue", False) for i in range(8)])
                match_ids.extend([m_a, m_b])

            export_dir = root / "export"
            comparison.prepare(matches, match_ids, export_dir, window=3, stride=2)

            ds = validator.load_datasets([export_dir])
            self.assertTrue(ds["training_eligible"])
            self.assertFalse(ds["mixed_collections"])
            report = validator.run_validation(ds, max_folds=3, cnn_size=32, seed=7)

            self.assertTrue(report["audit"]["passed"])
            self.assertTrue(report["audit"]["cv_ready"])
            self.assertEqual(len(report["folds"]), 3)
            self.assertEqual(report["audit"]["checks"]["group_structure"]["groups"], 3)
            self.assertEqual(report["audit"]["checks"]["group_structure"]["runs"], 6)
            self.assertGreater(report["audit"]["checks"]["image_integrity"]["param_vs_image_only_differ"], 0)

            expected_models = {
                "0_majority_baseline",
                "1_logistic_regression",
                "2_structured_attention",
                "3_cnn_with_order_parameters",
                "4_cnn_image_only",
            }
            self.assertEqual(set(report["models"].keys()), expected_models)
            for name in ("1_logistic_regression", "2_structured_attention", "3_cnn_with_order_parameters", "4_cnn_image_only"):
                m = report["models"][name]
                self.assertEqual(m["window"]["n"], len(ds["windows"]))
                self.assertEqual(m["run"]["n"], 6)
                self.assertEqual(m["run"]["n_groups"], 3)
                self.assertGreaterEqual(m["window"]["balanced_accuracy"], 0.85, f"{name} failed on separable synthetic data")
                self.assertEqual(sum(sum(row) for row in m["window"]["confusion_matrix"]), len(ds["windows"]))

    def test_causal_attention_has_zero_future_leakage(self):
        rng = np.random.default_rng(123)
        X1 = rng.normal(size=(2, 5, 10))
        X2 = X1.copy()
        # Mutate future steps 3 and 4 strongly
        X2[:, 3:, :] += 50.0
        mask = np.ones((2, 5), dtype=np.float64)
        model = validator.CausalSelfAttentionClassifier(d_in=10, n_classes=2, d_model=16, seed=9)
        _, Z1, _ = model.forward_sequence(X1, mask)
        _, Z2, _ = model.forward_sequence(X2, mask)
        # Earlier steps 0, 1, 2 must be bit-for-bit identical
        np.testing.assert_allclose(Z1[:, :3, :], Z2[:, :3, :], atol=1e-12, rtol=0.0)
        # Future steps 3, 4 should differ
        self.assertGreater(float(np.max(np.abs(Z1[:, 3:, :] - Z2[:, 3:, :]))), 1e-3)

    def test_structured_encoder_is_entity_id_and_faction_invariant(self):
        rec1 = make_record(0, "model/alpha", "red", True)
        inp1 = {
            "observation": rec1["observation"],
            "available_actions": rec1["available_actions"],
            "context": {"time": 0.0, "decision": 0, "events": []},
            "options": rec1["options"],
            "orders": rec1["decision"]["orders"],
        }
        inp2 = json.loads(json.dumps(inp1))
        # Rename unit and contact IDs consistently everywhere
        inp2["observation"]["own"]["units"][0]["id"] = "RENAMED_UNIT_999"
        inp2["orders"][0]["units"] = ["RENAMED_UNIT_999"]
        inp2["observation"]["contacts"] = ["RENAMED_CONTACT_777"]
        inp2["observation"]["reports"][0]["id"] = "RENAMED_CONTACT_777"
        inp2["observation"]["side"] = "blue"  # faction label must be ignored

        enc = validator.StructuredEncoder().fit([inp1])
        v1 = enc.encode_step(inp1)
        v2 = enc.encode_step(inp2)
        np.testing.assert_allclose(v1, v2, atol=1e-12, rtol=0.0)

    def test_leakage_audit_detects_forbidden_keys_and_columns(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            matches = root / "matches"
            write_match(matches, "m1", "c", 1, [make_record(i, "model/a", "red", True) for i in range(4)])
            export_dir = root / "export"
            comparison.prepare(matches, ["m1"], export_dir, window=2, stride=1)

            # Inject forbidden key into one sample JSON
            first_sample = next((export_dir / "samples").glob("*.json"))
            data = json.loads(first_sample.read_text(encoding="utf-8"))
            data["annotation"] = "leaked prose"
            first_sample.write_text(json.dumps(data), encoding="utf-8")

            ds = validator.load_datasets([export_dir])
            audit = validator.audit_dataset(ds)
            self.assertFalse(audit["passed"])
            self.assertFalse(audit["checks"]["sample_json_leakage"]["passed"])

            # Inject forbidden column into baseline feature list
            ds["feature_columns"].append("rejected_share")
            audit2 = validator.audit_dataset(ds)
            self.assertFalse(audit2["checks"]["baseline_schema"]["passed"])

    def test_mixed_collections_require_explicit_opt_in(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            matches = root / "matches"
            write_match(matches, "m1", "", 1, [make_record(i, "model/a", "blue", True) for i in range(4)], "sha-1")
            write_match(matches, "m2", "", 2, [make_record(i, "model/a", "blue", True) for i in range(4)], "sha-1")
            write_match(matches, "m3", "", 3, [make_record(i, "model/b", "blue", False) for i in range(4)], "sha-2")
            write_match(matches, "m4", "", 4, [make_record(i, "model/b", "blue", False) for i in range(4)], "sha-2")

            exp1 = root / "exp1"
            exp2 = root / "exp2"
            comparison.prepare(matches, ["m1", "m2"], exp1, window=2, stride=1)
            comparison.prepare(matches, ["m3", "m4"], exp2, window=2, stride=1)

            with self.assertRaisesRegex(ValueError, "allow-mixed-collections"):
                validator.load_datasets([exp1, exp2], allow_mixed_collections=False)

            ds = validator.load_datasets([exp1, exp2], allow_mixed_collections=True)
            self.assertTrue(ds["mixed_collections"])
            self.assertFalse(ds["training_eligible"])
            report = validator.run_validation(ds, max_folds=2, cnn_size=32, seed=5)
            self.assertTrue(report["audit"]["passed"])
            self.assertEqual(len(report["folds"]), 2)
            # Every fold must have both classes in training
            for fold in validator.make_group_folds(ds["windows"], max_folds=2):
                tr_labels = {ds["windows"][i]["label"] for i in fold["train_indices"]}
                self.assertEqual(tr_labels, {"model/a", "model/b"})

    def test_train_only_scalers_do_not_depend_on_test_data(self):
        rng = np.random.default_rng(1)
        X_tr = rng.normal(0.0, 1.0, (20, 5))
        s1 = validator.StandardScaler().fit(X_tr)
        # Transforming extreme test values must not mutate fitted stats
        _ = s1.transform(np.full((10, 5), 1e6))
        np.testing.assert_allclose(s1.mean_, np.mean(X_tr, axis=0))

        imgs_tr = rng.uniform(0.0, 1.0, (4, 32, 32, 3)).astype(np.float32)
        cnn = validator.NumpyCNNExtractor(seed=3).fit_normalization(imgs_tr)
        mean_before = cnn.mean_.copy()
        _ = cnn.extract(np.full((2, 32, 32, 3), 100.0, dtype=np.float32))
        np.testing.assert_allclose(cnn.mean_, mean_before)


class TestLiveNetworks(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        try:
            import live_inference
        except ModuleNotFoundError as exc:
            raise unittest.SkipTest(f'Live network runtime unavailable: {exc}')
        cls.live = live_inference
        if not (live_inference.DEFAULT_BUNDLE / 'policy.pt').exists():
            raise unittest.SkipTest('Live network bundle has not been prepared')
        cls.networks = live_inference.Networks()

    def rows(self):
        rows = []
        for i in range(24):
            row = make_record(i, 'secret-model')
            row['orders'] = row['decision']['orders']
            rows.append(row)
        return rows

    def test_identity_is_blind_and_needs_two_windows(self):
        rows = self.rows()
        prediction = self.networks.classify(rows)
        self.assertIn(prediction['identity'], self.networks.classes)
        self.assertTrue(0 <= prediction['confidence'] <= 1)
        altered = copy.deepcopy(rows)
        for row in altered:
            row['provider'] = {'model': 'another-model', 'cost': 999999}
            row['annotation'] = 'I am another-model'
            row['context']['match_id'] = 'another-model'
            row['executions'] = [{'status': 'rejected'}]
            row['observation']['side'] = 'red' if row['observation'].get('side') == 'blue' else 'blue'
        self.assertEqual(prediction, self.networks.classify(altered))
        with self.assertRaises(ValueError):
            self.networks.classify(rows[:-1])

    def test_window_agreement_overrules_average(self):
        # The average strongly favours A, but the second window independently chooses B.
        result = self.live.window_agreement([np.array([0.99, 0.01]), np.array([0.49, 0.51])], ['A', 'B'])
        self.assertEqual(result, {'identity': '', 'confidence': 0.0, 'windows': ['A', 'B']})
        result = self.live.window_agreement([np.array([0.8, 0.2]), np.array([0.6, 0.4])], ['A', 'B'])
        self.assertEqual(result['identity'], 'A')
        self.assertEqual(result['windows'], ['A', 'A'])
        self.assertAlmostEqual(result['confidence'], 0.7)

    def test_prediction_cannot_see_current_orders(self):
        rows = self.rows()
        identity = self.networks.classes[0]
        before = self.networks.predict(rows[:-1], rows[-1], identity)
        changed = copy.deepcopy(rows[-1])
        changed['orders'] = [{'type': 'fire_mission', 'salvos': 99999}]
        changed['provider'] = {'model': 'secret'}
        after = self.networks.predict(rows[:-1], changed, identity)
        self.assertEqual(before, after)
        self.assertTrue(set(before['orders']) <= set(self.networks.order_types))
        self.assertIn('error', self.networks.predict(rows[:-1], changed, 'untrained-model'))

    def test_worker_protocol_and_shutdown(self):
        with tempfile.TemporaryDirectory() as temporary:
            directory = Path(temporary) / 'session'
            directory.mkdir()
            process = subprocess.Popen([sys.executable, str(TOOLS / 'live_inference.py'), '--directory', str(directory)])
            try:
                deadline = time.monotonic() + 30
                while not (directory / 'ready.json').exists() and time.monotonic() < deadline:
                    self.assertIsNone(process.poll())
                    time.sleep(0.02)
                info = json.loads((directory / 'ready.json').read_text())
                self.assertEqual(info, {'window': 12, 'predictor': True})
                self.live.atomic_json(directory / '00000001.request.json', {'kind': 'classify', 'history': self.rows()})
                while not (directory / '00000001.reply.json').exists() and time.monotonic() < deadline:
                    time.sleep(0.02)
                reply = json.loads((directory / '00000001.reply.json').read_text())
                self.assertIn(reply['identity'], self.networks.classes)
                (directory / 'stop').touch()
                self.assertEqual(process.wait(timeout=10), 0)
                self.assertFalse(directory.exists(), 'Worker cleans only its own session directory')
            finally:
                if process.poll() is None:
                    process.terminate()
                    process.wait(timeout=10)


if __name__ == "__main__":
    unittest.main()
