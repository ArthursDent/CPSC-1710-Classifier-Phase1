"""Offline checks for synchronized CNN, attention, and regression data. No Godot/API."""
import importlib.util
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

TOOLS = Path(__file__).resolve().parents[1] / "tools/classifier_data"
sys.path.insert(0, str(TOOLS))
import build_dataset
spec = importlib.util.spec_from_file_location("comparison", TOOLS / "prepare_comparison.py")
comparison = importlib.util.module_from_spec(spec)
spec.loader.exec_module(comparison)


def record(step=0):
    return {"side": "red", "context": {"decision": step, "time": step*10, "match_id": "not-an-input"},
            "provider": {"model": "example/model-a", "backend": "example", "cost": 99},
            "observation": {"home": [0, 0], "time": step*10, "objectives": [{"id": "enemy_base", "position": [300, 0]}],
                            "contacts": [], "reports": [{"id": "C-1", "kind": "infantry", "type": "unit", "position": [120, 0],
                                                          "age": 35, "hp_fraction": 1}],
                            "own": {"units": [{"id": "R-1", "product": "infantry", "kind": "rifle", "role": "combat",
                                               "position": [20, 0], "hp": 100, "max_hp": 100}], "economy": {}}},
            "available_actions": {"orders": [], "unavailable": []}, "options": {"total": 1, "non_move": 0},
            "decision": {"orders": [], "executions": [{"status": "rejected"}]},
            "annotation": "do not learn my words", "evaluation": {"hidden_enemy": [1, 2]}}


class ComparisonTests(unittest.TestCase):
    def test_current_orders_and_coordinates_survive_export(self):
        import ast
        helper = ast.parse((TOOLS.parent/'commander_helper/helper.py').read_text(encoding='utf-8'))
        current = next(ast.literal_eval(n.value) for n in helper.body if isinstance(n, ast.Assign)
                       and any(isinstance(t, ast.Name) and t.id == 'ORDER_TYPES' for t in n.targets))
        self.assertTrue(set(current) <= set(build_dataset.ORDER_TYPES))
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            r = record()
            r['decision']['orders'] = [{'type':t,'units':['R-1']} for t in current]
            r['decision']['orders'][0]['target'] = 'point:150,0'
            self.source(root,'current',[r])
            out = root/'export'
            summary = comparison.prepare(root,['current'],out,window=1)
            row = json.loads((out/'index.jsonl').read_text())
            self.assertEqual(row['unresolved_order_targets'],0)
            inputs = json.loads((out/row['structured_path']).read_text())
            self.assertEqual(inputs['orders'],r['decision']['orders'])
            with (out/'baseline.csv').open() as stream:
                numeric = next(comparison.csv.DictReader(stream))
            for kind in current:
                self.assertEqual(float(numeric['order_'+kind]),1)
            self.assertEqual(float(numeric['target_point']),1)
            self.assertEqual(float(numeric['target_point_distance_home_mean']),0.5)
            self.assertFalse({'country','provider','model'} & set(summary['feature_columns']))
            end = comparison.project([150,0],[0,0],[300,0])
            with comparison.Image.open(out/row['image_path']) as image:
                self.assertEqual(image.getpixel((end[0]-2,end[1]-2)),(207,130,255))

    def test_invalid_coordinate_targets_are_not_drawn(self):
        for target in ('point:nan,0','point:1,inf','point:1','point:1,2,3','point:a,b'):
            self.assertIsNone(build_dataset.coordinate_target(target))

    def test_v5_breach_survives_all_export_modalities(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            r = record()
            order = {"type": "breach", "units": ["R-1"], "target": "breach:obstacle"}
            r["decision"]["orders"] = [order]
            self.source(root, "breach", [r])
            out = root / "export"
            summary = comparison.prepare(root, ["breach"], out, window=1)
            self.assertEqual(summary["version"], "commander-comparison-v6")
            self.assertIn("order_breach", summary["feature_columns"])
            row = json.loads((out / "index.jsonl").read_text())
            self.assertEqual(row["label"], "example/model-a")
            inputs = json.loads((out / row["structured_path"]).read_text())
            self.assertEqual(inputs["orders"], [order])
            with (out / "baseline.csv").open() as stream:
                baseline = next(comparison.csv.DictReader(stream))
            self.assertEqual(float(baseline["order_breach"]), 1.0)
            self.assertEqual(float(baseline["order_fire_mission"]), 0.0)
            y = summary["action_panel_rows"].index("breach") * 11 + 4
            with comparison.Image.open(out / row["image_path"]) as image:
                self.assertEqual(image.getpixel((comparison.MAP_WIDTH + 4, y)), (207, 130, 255))

    def test_interrupted_valid_json_is_not_a_completed_training_recording(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            self.source(root,"interrupted",[record(i) for i in range(6)])
            comparison.dump(root/"interrupted/recording-status.json",{"recording_status":"interrupted"})
            with self.assertRaisesRegex(ValueError,"completed recordings"):
                comparison.prepare(root,["interrupted"],root/"blocked")
            self.assertFalse((root/"blocked").exists())
            summary = comparison.prepare(root,["interrupted"],root/"inspection",review_only=True)
            self.assertFalse(summary["training_eligible"])
            with patch.object(sys,"argv",["build_dataset","--matches",str(root),"--out",str(root/"baseline")]):
                with self.assertRaisesRegex(SystemExit,"No eligible decisions"):
                    build_dataset.main()

    def test_pilot_inspection_is_explicit_and_ineligible_for_training(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            self.source(root, "pilot-a", [record(i) for i in range(6)])
            with self.assertRaisesRegex(ValueError, "research recordings"):
                comparison.prepare(root, ["pilot-a"], root/"blocked")
            self.assertFalse((root/"blocked").exists())
            summary = comparison.prepare(root, ["pilot-a"], root/"inspection", review_only=True)
            self.assertTrue(summary["review_only"])
            self.assertFalse(summary["training_eligible"])
            self.assertEqual(summary["windows"], 1)
            self.assertEqual(summary["groups"], 1)
            comparison.dump(root/"pilot-a/manifest.json", {"pilot": True})
            (root/"pilot-a").rename(root/"renamed")
            with self.assertRaisesRegex(ValueError, "research recordings"):
                comparison.prepare(root, ["renamed"], root/"still-blocked")

    def test_prompt_provenance_is_archived_outside_inputs(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            r = record()
            prompt = {"version": "test", "system": "provenance-only marker", "user": "test", "schema": {}}
            prompt["sha256"] = comparison.hashlib.sha256(json.dumps(prompt, sort_keys=True, separators=(",", ":")).encode()).hexdigest()
            r["provider"]["usage"] = {"prompt": prompt}
            self.source(root, "a", [r])
            comparison.prepare(root, ["a"], root/"out", window=1)
            row = json.loads((root/"out/index.jsonl").read_text())
            self.assertEqual(row["prompt_sha256"], prompt["sha256"])
            self.assertTrue((root/"out/provenance/prompts"/(prompt["sha256"]+".json")).exists())
            self.assertNotIn("provenance-only marker", (root/"out"/row["structured_path"]).read_text())

    def test_different_collection_versions_are_not_silently_pooled(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            for name in ("a", "b"):
                self.source(root, name, [record()])
                comparison.dump(root/name/"manifest.json", {"collection": {"sha256": name}})
            with self.assertRaisesRegex(ValueError, "fingerprints"):
                comparison.prepare(root, ["a", "b"], root/"out", window=1)

    def test_spatial_layers_are_synchronized_and_change_the_snapshot(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            r = record()
            r["observation"]["spatial"] = {"version": "spatial-v1", "encoding": "row-major-rle-value-count",
                "time": 0, "tick": 0, "columns": 2, "rows": 2, "bounds": [0, -150, 300, 300],
                "terrain_types": ["Open", "Woods"], "terrain": [[0, 2], [1, 2]], "hills": [[0, 4]],
                "infantry_visible": [[1, 1], [0, 3]], "vehicle_visible": [[1, 2], [0, 2]]}
            comparison.snapshot(r, [0, 0], [300, 0], root/"a.png")
            r["observation"]["spatial"]["terrain"] = [[1, 4]]
            comparison.snapshot(r, [0, 0], [300, 0], root/"b.png")
            self.assertNotEqual((root/"a.png").read_bytes(), (root/"b.png").read_bytes())
            r["observation"]["spatial"]["time"] = 10
            with self.assertRaisesRegex(ValueError, "synchronized"):
                comparison.spatial_layers(r)

    def test_model3_draws_and_exports_order_parameters_model4_image_stays_count_only(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            images = {}
            for route in ("north", "south"):
                r = record()
                r["decision"]["orders"] = [{"type": "attack_objective", "units": ["R-1"], "target": "enemy_base", "route": route}]
                for parameters in (False, True):
                    path = root / ("%s-%s.png" % (route, parameters))
                    comparison.snapshot(r, [0, 0], [300, 0], path, parameters=parameters)
                    images[route, parameters] = path.read_bytes()
            self.assertEqual(images["north", False], images["south", False])  # Model 4: route is invisible.
            self.assertNotEqual(images["north", True], images["south", True])  # Model 3: route bends the path.
            r = record()
            r["decision"]["orders"] = [{"type": "attack_objective", "units": ["R-1"], "target": "enemy_base", "route": "north"},
                                       {"type": "trade", "action": "buy", "supplier": "steel", "quantity": 4}]
            self.source(root, "a", [r])
            summary = comparison.prepare(root, ["a"], root / "out", window=1)
            self.assertEqual(summary["models"]["4"], "cnn_image_only")
            row = json.loads((root / "out/index.jsonl").read_text())
            self.assertTrue((root / "out" / row["param_image_path"]).exists())
            with (root / "out/params.csv").open() as stream:
                params = next(comparison.csv.DictReader(stream))
            self.assertEqual(params["sample_id"], row["sample_id"])
            self.assertEqual((float(params["route_north"]), float(params["trade_quantity"])), (1.0, 4.0))
            self.assertEqual(list(params)[1:], summary["param_columns"])

    def test_build_pipeline_and_woods_route_survive_export(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            r = record()
            r["decision"]["orders"] = [{"type": "build_pipeline", "units": ["R-1"], "site": "pipe-1"},
                                       {"type": "defend_position", "units": ["R-1"], "target": "enemy_base", "route": "woods"}]
            self.source(root, "woods", [r])
            summary = comparison.prepare(root, ["woods"], root / "out", window=1)
            self.assertIn("build_pipeline", summary["action_panel_rows"])
            self.assertIn("order_build_pipeline", summary["feature_columns"])
            self.assertIn("route_woods", summary["param_columns"])
            with (root / "out/baseline.csv").open() as stream:
                self.assertEqual(float(next(comparison.csv.DictReader(stream))["order_build_pipeline"]), 1.0)
            with (root / "out/params.csv").open() as stream:
                self.assertEqual(float(next(comparison.csv.DictReader(stream))["route_woods"]), 1.0)
            images = {}
            for route in ("woods", "north"):
                r["decision"]["orders"] = [{"type": "defend_position", "units": ["R-1"], "target": "enemy_base", "route": route}]
                images[route] = root / (route + ".png")
                comparison.snapshot(r, [0, 0], [300, 0], images[route], parameters=True)
            self.assertNotEqual(images["woods"].read_bytes(), images["north"].read_bytes())

    def test_scripted_labels_only_in_inspection_exports(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            r = record()
            r["provider"] = {}
            self.source(root, "s", [r])
            comparison.dump(root / "s/manifest.json", {"condition": "test", "seed": 7, "decision_seconds": 10,
                                                       "commander": {"id": "scripted-commander", "personality": {"name": "armor"}}})
            with self.assertRaisesRegex(ValueError, "No eligible"):
                comparison.prepare(root, ["s"], root / "blocked", window=1)
            summary = comparison.prepare(root, ["s"], root / "inspection", window=1, review_only=True)
            self.assertEqual(summary["labels"], {"scripted:armor": 1})
            self.assertFalse(summary["training_eligible"])

    def test_scripted_only_export_drops_model_decisions_and_uses_opponent_fallback(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            scripted = record()
            scripted["side"], scripted["provider"] = "blue", {}
            scripted["context"]["side"] = "blue"
            self.source(root, "f", [record(), scripted])
            comparison.dump(root / "f/manifest.json", {"condition": "test", "seed": 7, "decision_seconds": 10, "opponent": "turtle",
                                                       "commander": {"id": "external-commander"}, "blue": {"id": "human"}})
            summary = comparison.prepare(root, ["f"], root / "out", window=1, scripted_only=True)
            self.assertEqual(summary["labels"], {"scripted:turtle": 1})
            self.assertEqual(summary["exclusions"].get("model_decision"), 1)
            self.assertTrue(summary["scripted_only"])

    def source(self, root, name, records):
        folder = root / name
        folder.mkdir()
        comparison.dump(folder / "manifest.json", {"condition": "test", "seed": 7, "decision_seconds": 10})
        (folder / "decisions.jsonl").write_text("".join(json.dumps(r)+"\n" for r in records), encoding="utf-8")

    def test_synchronized_modalities_failures_and_matched_groups(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            rows = [record(i) for i in range(7)]
            rows[2]["provider"]["error"] = "request failed"
            rows[4]["decision"]["orders"] = [{"type": "lay_guns", "units": ["R-1"]}]
            self.source(root, "a", rows)
            other = [record(i) for i in range(2)]
            for r in other:
                r["provider"]["model"] = "example/model-b"
                r["side"] = "blue"
            self.source(root, "b", other)
            out = root / "export"
            summary = comparison.prepare(root, ["a", "b"], out, window=2, stride=1)
            self.assertEqual(summary["samples"], 8)
            self.assertEqual(summary["windows"], 5)
            self.assertEqual(summary["groups"], 1)
            index = [json.loads(line) for line in (out / "index.jsonl").read_text().splitlines()]
            by_id = {r["sample_id"]: r for r in index}
            self.assertEqual(len(by_id), 8)
            for row in index:
                inputs = json.loads((out / row["structured_path"]).read_text())
                self.assertEqual(set(inputs), {"observation", "available_actions", "context", "options", "orders"})
                self.assertNotIn("match_id", inputs["context"])
                self.assertNotIn("executions", inputs)
                with comparison.Image.open(out / row["image_path"]) as image:
                    self.assertEqual(image.size, (comparison.SIZE, comparison.SIZE))
            for line in (out / "windows.jsonl").read_text().splitlines():
                window = json.loads(line)
                decisions = [by_id[s]["decision"] for s in window["sample_ids"]]
                self.assertEqual(decisions[1]-decisions[0], 1)
            with (out / "baseline.csv").open() as stream:
                baseline = list(comparison.csv.DictReader(stream))
            self.assertEqual(len(baseline), summary["windows"])
            self.assertNotIn("rejected_share", baseline[0])
            self.assertTrue(any(float(r["order_lay_guns"]) > 0 for r in baseline))
            self.assertIn("order_subsidize_birthrate", baseline[0])
            with self.assertRaisesRegex(ValueError, "new or empty"):
                comparison.prepare(root, ["a"], out)

    def test_images_ignore_privileged_state_and_execution_outcomes(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            a, b = record(), record()
            b["evaluation"] = {"hidden_enemy": [200, 200]}
            b["provider"]["model"] = "another/model"
            b["annotation"] = "different words"
            b["decision"]["executions"] = [{"status": "accepted"}]
            comparison.snapshot(a, [0, 0], [300, 0], root/"a.png")
            comparison.snapshot(b, [0, 0], [300, 0], root/"b.png")
            self.assertEqual((root/"a.png").read_bytes(), (root/"b.png").read_bytes())
            b["decision"]["orders"] = [{"type": "scout_area", "units": ["R-1"], "target": "contact:C-1"}]
            comparison.snapshot(b, [0, 0], [300, 0], root/"b.png")
            self.assertNotEqual((root/"a.png").read_bytes(), (root/"b.png").read_bytes())

    def test_mirrored_factions_have_identical_projection(self):
        self.assertEqual(comparison.project([30, 20], [0, 0], [300, 0]),
                         comparison.project([270, -20], [300, 0], [0, 0]))

    def test_missing_recordings_and_invalid_windows_are_refused(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            with self.assertRaises(FileNotFoundError):
                comparison.prepare(root, ["missing"], root/"out")
            self.assertFalse((root/"out").exists())
            with self.assertRaisesRegex(ValueError, "positive"):
                comparison.prepare(root, [], root/"out", window=0)

    def test_time_gaps_break_windows_and_duplicate_sources_are_refused(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            rows = [record(i) for i in range(3)]
            rows[2]["context"]["time"] = 40
            rows[2]["observation"]["time"] = 40
            self.source(root, "a", rows)
            summary = comparison.prepare(root, ["a"], root/"out", window=2, stride=1)
            self.assertEqual(summary["windows"], 1)
            self.assertEqual(summary["exclusions"]["sequence_gap"], 1)
            with self.assertRaisesRegex(ValueError, "only once"):
                comparison.prepare(root, ["a", "a"], root/"duplicate")


    def test_fronts_outpost_capture_keeps_static_mirrored_anchor(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            outposts = [
                {"id": "outpost:blue_north", "position": [885.0, 300.0], "owner": "blue"},
                {"id": "outpost:blue_south", "position": [885.0, 1140.0], "owner": "blue"},
                {"id": "outpost:red_north", "position": [1515.0, 300.0], "owner": "red"},
                {"id": "outpost:red_south", "position": [1515.0, 1140.0], "owner": "red"},
            ]
            r0, r1 = record(0), record(1)
            for r in (r0, r1):
                r["side"] = "blue"
                r["observation"]["side"] = "blue"
                r["observation"]["outposts"] = json.loads(json.dumps(outposts))
            r0["observation"]["home"] = [885.0, 300.0]
            r0["observation"]["objectives"] = [{"id": "outpost:red_north", "position": [1515.0, 300.0]}]
            # Outpost flips on step 1: home and objectives[0] shift, but static Fronts anchor stays fixed
            r1["observation"]["home"] = [885.0, 1140.0]
            r1["observation"]["objectives"] = [{"id": "outpost:red_south", "position": [1515.0, 1140.0]}]
            r1["observation"]["outposts"][0]["owner"] = "red"
            self.source(root, "fronts", [r0, r1])
            summary = comparison.prepare(root, ["fronts"], root / "out", window=2, stride=1)
            self.assertEqual(summary["samples"], 2)
            self.assertEqual(summary["windows"], 1)
            # Mirrored anchor check
            h_blue, e_blue = comparison.map_anchor(r0["observation"], "blue")
            h_red, e_red = comparison.map_anchor(r0["observation"], "red")
            self.assertEqual((h_blue, e_blue), (e_red, h_red))


    def test_two_site_corridor_viewport_is_symmetric_and_magnifies_active_zone(self):
        # Horizontal mirror symmetry (North stays up for both Blue and Red) under TWO_SITE_VIEWPORT
        p_blue = comparison.project([30, 20], [0, 0], [300, 0], viewport=comparison.TWO_SITE_VIEWPORT, mirror_y=True)
        p_red = comparison.project([270, 20], [300, 0], [0, 0], viewport=comparison.TWO_SITE_VIEWPORT, mirror_y=True)
        self.assertEqual(p_blue, p_red)
        # Magnification vs full 2400x1440 bounds
        full_a = comparison.project([860, 1140], [860, 1140], [1540, 1140], bounds=[0, 0, 2400, 1440])
        full_b = comparison.project([1540, 1140], [860, 1140], [1540, 1140], bounds=[0, 0, 2400, 1440])
        crop_a = comparison.project([860, 1140], [860, 1140], [1540, 1140], bounds=[0, 0, 2400, 1440],
                                    viewport=comparison.TWO_SITE_VIEWPORT, mirror_y=True)
        crop_b = comparison.project([1540, 1140], [860, 1140], [1540, 1140], bounds=[0, 0, 2400, 1440],
                                    viewport=comparison.TWO_SITE_VIEWPORT, mirror_y=True)
        self.assertGreater(crop_b[0] - crop_a[0], (full_b[0] - full_a[0]) * 1.45)


class StructuredOrderTests(unittest.TestCase):
    def fixture(self):
        import structured_orders as structured
        row = record()
        row['observation']['map_bounds'] = [0, 0, 300, 200]
        row['orders'] = [{'type': 'attack_objective', 'units': ['R-1'],
                          'target': 'enemy_base', 'route': 'north'}]
        row['available_actions'] = {'orders': [
            {'type': 'attack_objective', 'units': ['R-1'], 'targets': ['enemy_base']},
            {'type': 'scout_area', 'units': ['R-1'], 'targets': ['home']}],
            'position_targets': {'types': list(structured.TYPES), 'bounds': [0, 0, 300, 200]}}
        vocab = {'unit_product': ['infantry'], 'unit_role': ['combat'],
                 'target_kind': ['enemy_base', 'home', 'point'],
                 **{key: [None] for key in structured.FIELDS}}
        vocab['route'].append('north')
        return structured, row, vocab

    def test_structured_inputs_exclude_current_orders_and_entity_id_spelling(self):
        import copy
        import numpy as np
        structured, row, vocab = self.fixture()
        previous = {'orders': row['orders']}
        before = structured.input_features(row, previous, vocab)
        changed = copy.deepcopy(row)
        changed['orders'] = [{'type': 'secret', 'target': 'hidden_truth'}]
        changed['provider'] = {'model': 'different_model'}
        changed['evaluation'] = {'winner': 'hidden_truth'}
        after = structured.input_features(changed, previous, vocab)
        for key in ('u', 't', 'legal'):
            np.testing.assert_array_equal(before[key], after[key])
        renamed = json.loads(json.dumps(row).replace('R-1', 'arbitrary-new-identifier'))
        renamed_previous = json.loads(json.dumps(previous).replace('R-1', 'arbitrary-new-identifier'))
        after = structured.input_features(renamed, renamed_previous, vocab)
        for key in ('u', 't', 'legal'):
            np.testing.assert_array_equal(before[key], after[key])

    def test_structured_target_candidates_obey_unit_action_offer_pairs(self):
        structured, row, vocab = self.fixture()
        features = structured.input_features(row, {'orders': []}, vocab)
        home = features['targets'].index('home')
        enemy = features['targets'].index('enemy_base')
        self.assertTrue(features['legal'][0, 0, home])
        self.assertFalse(features['legal'][0, 1, home])
        self.assertTrue(features['legal'][0, 1, enemy])
        row['orders'][0]['target'] = 'point:nan,0'
        self.assertEqual(structured.labels(row, features, vocab)['y'][0], -1)

    def test_structured_metrics_penalize_wrong_targets_parameters_and_coordinates(self):
        import copy
        structured, row, vocab = self.fixture()
        features = structured.input_features(row, {'orders': []}, vocab)
        lab = structured.labels(row, features, vocab)
        item = {**features, **lab, 'run': 'r', 'group': 'g', 'model': 'm', 'side': 'red', 'decision': 12}
        pred = copy.deepcopy(lab)
        report, _ = structured.metrics([item], [pred])
        self.assertEqual(report['full']['F1'], 1)
        pred['y'][0] = features['targets'].index('home')
        report, _ = structured.metrics([item], [pred])
        self.assertEqual(report['action']['F1'], 1)
        self.assertEqual(report['target']['F1'], 0)
        pred = copy.deepcopy(lab)
        pred['p'][0, 0] = 0
        report, _ = structured.metrics([item], [pred])
        self.assertEqual(report['target']['F1'], 1)
        self.assertEqual(report['full']['F1'], 0)
        row['orders'][0]['target'] = 'point:100,100'
        lab = structured.labels(row, features, vocab)
        item.update(lab)
        pred = copy.deepcopy(lab)
        pred['c'][0, 0] += .5  # 150 map units; beyond the fixed 50-unit tolerance.
        report, _ = structured.metrics([item], [pred])
        self.assertEqual(report['target']['F1'], 0)
        self.assertAlmostEqual(report['point_mean_error_map_units_given_true_action'], 150, places=4)


if __name__ == "__main__":
    unittest.main()
